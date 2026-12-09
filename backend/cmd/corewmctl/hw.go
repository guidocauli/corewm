// corewmctl — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Tasti Fn e dintorni:
//
//	corewmctl brightness [screen|keyboard] [get|+N|-N|N|toggle]
//	corewmctl airplane [status|on|off|toggle]
//	corewmctl bluetooth [status|on|off|toggle]
//	corewmctl output-mode [status|extend|duplicate|internal|external|next]
//
// Luminosità: retroilluminazione da /sys/class/backlight (schermo) o dai LED
// *kbd_backlight (tastiera); si scrive con logind (SetBrightness, senza
// permessi speciali), poi direttamente nel file, poi con brightnessctl. Senza
// retroilluminazione (monitor esterni) si prova ddcutil.
// Radio: rfkill (/dev/rfkill, che logind dà all'utente della sessione), poi il
// comando rfkill, poi nmcli.
package main

import (
	"encoding/binary"
	"errors"
	"fmt"
	"math"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strconv"
	"strings"

	"corewm/internal/comp"
	"corewm/internal/i18n"
)

// radice di /sys: nei test una cartella finta (COREWM_SYSFS)
func sysRoot() string {
	if r := os.Getenv("COREWM_SYSFS"); r != "" {
		return r
	}
	return "/sys"
}

func readInt(p string) (int, error) {
	b, err := os.ReadFile(p)
	if err != nil {
		return 0, err
	}
	return strconv.Atoi(strings.TrimSpace(string(b)))
}

// --- luminosità ---

type lightDevice struct {
	Kind      string `json:"kind"` // screen, keyboard
	Subsystem string `json:"subsystem"`
	Name      string `json:"name"`
	Value     int    `json:"value"`
	Max       int    `json:"max"`
	Percent   int    `json:"percent"`
	Via       string `json:"via,omitempty"`
}

// la retroilluminazione da usare: firmware prima di platform prima di raw,
// a parità quella con più passi
func findBacklight() (*lightDevice, error) {
	base := filepath.Join(sysRoot(), "class", "backlight")
	l, _ := os.ReadDir(base)
	rank := map[string]int{"firmware": 0, "platform": 1, "raw": 2}
	var best *lightDevice
	bestRank := 9
	for _, e := range l {
		d := filepath.Join(base, e.Name())
		max, err := readInt(filepath.Join(d, "max_brightness"))
		if err != nil || max <= 0 {
			continue
		}
		v, _ := readInt(filepath.Join(d, "brightness"))
		t, _ := os.ReadFile(filepath.Join(d, "type"))
		r, ok := rank[strings.TrimSpace(string(t))]
		if !ok {
			r = 3
		}
		if best == nil || r < bestRank || (r == bestRank && max > best.Max) {
			best = &lightDevice{Kind: "screen", Subsystem: "backlight", Name: e.Name(), Value: v, Max: max}
			bestRank = r
		}
	}
	if best == nil {
		return nil, errors.New("no backlight")
	}
	return best, nil
}

func findKbdLight() (*lightDevice, error) {
	base := filepath.Join(sysRoot(), "class", "leds")
	l, _ := os.ReadDir(base)
	names := []string{}
	for _, e := range l {
		if strings.Contains(e.Name(), "kbd_backlight") {
			names = append(names, e.Name())
		}
	}
	sort.Strings(names)
	for _, n := range names {
		d := filepath.Join(base, n)
		max, err := readInt(filepath.Join(d, "max_brightness"))
		if err != nil || max <= 0 {
			continue
		}
		v, _ := readInt(filepath.Join(d, "brightness"))
		return &lightDevice{Kind: "keyboard", Subsystem: "leds", Name: n, Value: v, Max: max}, nil
	}
	return nil, errors.New("no keyboard backlight")
}

func percentOf(v, max int) int {
	if max <= 0 {
		return 0
	}
	return int(math.Round(float64(v) * 100 / float64(max)))
}

// nuovoValore: da "+5", "-5", "40" o "toggle" al valore grezzo. Lo schermo non
// scende sotto l'1% (nero = sembra spento); la tastiera può spegnersi.
func newLightValue(d *lightDevice, req string, lastOn int) (int, error) {
	p := percentOf(d.Value, d.Max)
	switch {
	case req == "toggle":
		if d.Value > 0 {
			return 0, nil
		}
		if lastOn > 0 {
			return lastOn, nil
		}
		return d.Max, nil
	case strings.HasPrefix(req, "+") || strings.HasPrefix(req, "-"):
		n, err := strconv.Atoi(req)
		if err != nil {
			return 0, i18n.Errorf("invalid value: %s", req)
		}
		if d.Kind == "keyboard" && d.Max <= 10 {
			// pochi livelli: un passo per pressione
			step := 1
			if n < 0 {
				step = -1
			}
			return clampInt(d.Value+step, 0, d.Max), nil
		}
		p += n
	default:
		n, err := strconv.Atoi(strings.TrimSuffix(req, "%"))
		if err != nil {
			return 0, i18n.Errorf("invalid value: %s", req)
		}
		p = n
	}
	min := 0
	if d.Kind == "screen" {
		min = 1
	}
	p = clampInt(p, min, 100)
	v := int(math.Round(float64(p) * float64(d.Max) / 100))
	if d.Kind == "screen" && v < 1 {
		v = 1
	}
	return clampInt(v, 0, d.Max), nil
}

func clampInt(v, a, b int) int {
	if v < a {
		return a
	}
	if v > b {
		return b
	}
	return v
}

// scrive il valore: logind, file, brightnessctl
func setLight(d *lightDevice, v int) (string, error) {
	if sysRoot() == "/sys" {
		if b, err := exec.LookPath("busctl"); err == nil {
			c := exec.Command(b, "call", "org.freedesktop.login1", "/org/freedesktop/login1/session/auto",
				"org.freedesktop.login1.Session", "SetBrightness", "ssu", d.Subsystem, d.Name, strconv.Itoa(v))
			if c.Run() == nil {
				return "logind", nil
			}
		}
	}
	p := filepath.Join(sysRoot(), "class", d.Subsystem, d.Name, "brightness")
	if err := os.WriteFile(p, []byte(strconv.Itoa(v)), 0o644); err == nil {
		return "sysfs", nil
	}
	if b, err := exec.LookPath("brightnessctl"); err == nil {
		if out, err := exec.Command(b, "-d", d.Name, "set", strconv.Itoa(v)).CombinedOutput(); err != nil {
			return "", fmt.Errorf("brightnessctl: %s", strings.TrimSpace(string(out)))
		}
		return "brightnessctl", nil
	}
	return "", i18n.Errorf("cannot change the brightness of %s (logind, permissions or brightnessctl)", d.Name)
}

// file dove si ricorda l'ultimo livello acceso della tastiera (per toggle)
func lightMemo(name string) string {
	d := os.Getenv("XDG_RUNTIME_DIR")
	if d == "" {
		d = os.TempDir()
	}
	return filepath.Join(d, "corewm", "light-"+name)
}

// monitor esterno con DDC/CI (lento: ~0,3 s a lettura)
func ddcLight(req string) (*lightDevice, error) {
	b, err := exec.LookPath("ddcutil")
	if err != nil {
		return nil, i18n.Errorf("no backlight found (and ddcutil is not installed for external monitors)")
	}
	out, err := exec.Command(b, "getvcp", "10", "--brief").Output()
	if err != nil {
		return nil, i18n.Errorf("no backlight found and the monitor does not answer DDC/CI")
	}
	// "VCP 10 C 50 100"
	f := strings.Fields(string(out))
	if len(f) < 5 {
		return nil, i18n.Errorf("no backlight found and the monitor does not answer DDC/CI")
	}
	v, _ := strconv.Atoi(f[3])
	max, _ := strconv.Atoi(f[4])
	d := &lightDevice{Kind: "screen", Subsystem: "ddc", Name: "ddc", Value: v, Max: max, Via: "ddcutil"}
	if req != "get" && req != "" {
		nv, err := newLightValue(d, req, 0)
		if err != nil {
			return nil, err
		}
		if out, err := exec.Command(b, "setvcp", "10", strconv.Itoa(nv)).CombinedOutput(); err != nil {
			return nil, fmt.Errorf("ddcutil: %s", strings.TrimSpace(string(out)))
		}
		d.Value = nv
	}
	d.Percent = percentOf(d.Value, d.Max)
	return d, nil
}

func cmdBrightness(args []string) error {
	kind, req := "screen", "get"
	for _, a := range args {
		switch a {
		case "screen", "keyboard", "kbd":
			kind = a
		default:
			req = a
		}
	}
	var d *lightDevice
	var err error
	if kind == "screen" {
		d, err = findBacklight()
		if err != nil {
			d, err = ddcLight(req)
			if err != nil {
				return err
			}
			return printLight(d)
		}
	} else {
		d, err = findKbdLight()
		if err != nil {
			return i18n.Errorf("no keyboard backlight found")
		}
	}
	if req != "get" {
		lastOn, _ := readInt(lightMemo(d.Name))
		v, err := newLightValue(d, req, lastOn)
		if err != nil {
			return err
		}
		if v != d.Value {
			if d.Value > 0 {
				_ = os.MkdirAll(filepath.Dir(lightMemo(d.Name)), 0o700)
				_ = os.WriteFile(lightMemo(d.Name), []byte(strconv.Itoa(d.Value)), 0o600)
			}
			via, err := setLight(d, v)
			if err != nil {
				return err
			}
			d.Value, d.Via = v, via
		}
	}
	d.Percent = percentOf(d.Value, d.Max)
	return printLight(d)
}

func printLight(d *lightDevice) error {
	if jsonOut {
		return printJSON(d)
	}
	fmt.Printf("%s %d%% (%d/%d)\n", d.Name, d.Percent, d.Value, d.Max)
	return nil
}

// --- radio (rfkill) ---

type radio struct {
	Index int    `json:"index"`
	Type  string `json:"type"`
	Name  string `json:"name"`
	Soft  bool   `json:"soft"`
	Hard  bool   `json:"hard"`
}

type radioState struct {
	Airplane  bool    `json:"airplane"`
	Wifi      *bool   `json:"wifi"`      // nil: nessun adattatore
	Bluetooth *bool   `json:"bluetooth"` // true = acceso
	Hard      bool    `json:"hard_blocked"`
	Radios    []radio `json:"radios"`
	Via       string  `json:"via,omitempty"`
}

func readRadios() []radio {
	base := filepath.Join(sysRoot(), "class", "rfkill")
	l, _ := os.ReadDir(base)
	var out []radio
	for _, e := range l {
		d := filepath.Join(base, e.Name())
		idx, err := strconv.Atoi(strings.TrimPrefix(e.Name(), "rfkill"))
		if err != nil {
			continue
		}
		t, _ := os.ReadFile(filepath.Join(d, "type"))
		n, _ := os.ReadFile(filepath.Join(d, "name"))
		soft, _ := readInt(filepath.Join(d, "soft"))
		hard, _ := readInt(filepath.Join(d, "hard"))
		out = append(out, radio{Index: idx, Type: strings.TrimSpace(string(t)), Name: strings.TrimSpace(string(n)), Soft: soft == 1, Hard: hard == 1})
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Index < out[j].Index })
	return out
}

// tipi di rfkill: quelli di linux/rfkill.h
var rfkillTypes = map[string]uint8{"all": 0, "wlan": 1, "bluetooth": 2, "uwb": 3, "wimax": 4, "wwan": 5, "gps": 6, "fm": 7, "nfc": 8}

func radioStateOf(l []radio) radioState {
	s := radioState{Radios: l}
	if s.Radios == nil {
		s.Radios = []radio{}
	}
	all := len(l) > 0
	for _, r := range l {
		on := !r.Soft && !r.Hard
		if on {
			all = false
		}
		if r.Hard {
			s.Hard = true
		}
		switch r.Type {
		case "wlan":
			if s.Wifi == nil || on {
				v := on
				s.Wifi = &v
			}
		case "bluetooth":
			if s.Bluetooth == nil || on {
				v := on
				s.Bluetooth = &v
			}
		}
	}
	s.Airplane = all
	return s
}

// blocca o sblocca un tipo di radio ("all" per tutte)
func setRadio(kind string, block bool) (string, error) {
	t := rfkillTypes[kind]
	// struct rfkill_event { u32 idx; u8 type, op, soft, hard; } — op 3 = CHANGE_ALL
	if sysRoot() == "/sys" {
		if f, err := os.OpenFile("/dev/rfkill", os.O_WRONLY, 0); err == nil {
			ev := make([]byte, 8)
			binary.LittleEndian.PutUint32(ev[0:4], 0)
			ev[4], ev[5] = t, 3
			if block {
				ev[6] = 1
			}
			_, werr := f.Write(ev)
			f.Close()
			if werr == nil {
				return "rfkill", nil
			}
		}
		if b, err := exec.LookPath("rfkill"); err == nil {
			verb := "unblock"
			if block {
				verb = "block"
			}
			name := kind
			if kind == "wlan" {
				name = "wifi"
			}
			if exec.Command(b, verb, name).Run() == nil {
				return "rfkill", nil
			}
		}
		if b, err := exec.LookPath("nmcli"); err == nil && kind != "bluetooth" {
			what := "all"
			if kind == "wlan" {
				what = "wifi"
			}
			state := "on"
			if block {
				state = "off"
			}
			if out, err := exec.Command(b, "radio", what, state).CombinedOutput(); err != nil {
				return "", fmt.Errorf("nmcli: %s", strings.TrimSpace(string(out)))
			}
			return "nmcli", nil
		}
		return "", i18n.Errorf("cannot change the radios (no access to /dev/rfkill, rfkill or nmcli)")
	}
	// /sys finto dei test: si scrive soft
	for _, r := range readRadios() {
		if kind == "all" || r.Type == kind {
			v := "0"
			if block {
				v = "1"
			}
			if err := os.WriteFile(filepath.Join(sysRoot(), "class", "rfkill", fmt.Sprintf("rfkill%d", r.Index), "soft"), []byte(v), 0o644); err != nil {
				return "", err
			}
		}
	}
	return "sysfs", nil
}

// airplane / bluetooth [status|on|off|toggle]
func cmdRadio(cmd string, args []string) error {
	req := "status"
	if len(args) > 0 {
		req = args[0]
	}
	s := radioStateOf(readRadios())
	kind := "all"
	current := s.Airplane // airplane: on = tutto bloccato
	if cmd == "bluetooth" {
		kind = "bluetooth"
		if s.Bluetooth == nil {
			return i18n.Errorf("no Bluetooth adapter")
		}
		current = *s.Bluetooth // bluetooth: on = acceso
	}
	if len(s.Radios) == 0 && req != "status" {
		return i18n.Errorf("no radio devices (rfkill)")
	}
	want := current
	switch req {
	case "status":
	case "on":
		want = true
	case "off":
		want = false
	case "toggle":
		want = !current
	default:
		return errors.New(cmd + " [status|on|off|toggle]")
	}
	if want != current {
		block := want
		if cmd == "bluetooth" {
			block = !want
		}
		via, err := setRadio(kind, block)
		if err != nil {
			return err
		}
		s = radioStateOf(readRadios())
		s.Via = via
		if via != "sysfs" {
			// il kernel non aggiorna /sys prima di rispondere: si dice ciò che si è chiesto
			if cmd == "airplane" {
				s.Airplane = want
			} else {
				s.Bluetooth = &want
			}
		}
	}
	if jsonOut {
		return printJSON(s)
	}
	onOff := func(b bool) string {
		if b {
			return "on"
		}
		return "off"
	}
	if cmd == "bluetooth" {
		fmt.Println("bluetooth", onOff(*s.Bluetooth))
	} else {
		fmt.Println("airplane", onOff(s.Airplane))
	}
	for _, r := range s.Radios {
		state := "on"
		if r.Hard {
			state = "hard-blocked"
		} else if r.Soft {
			state = "blocked"
		}
		fmt.Printf("  %-10s %-14s %s\n", r.Type, r.Name, state)
	}
	return nil
}

// --- modalità dei monitor (tasto Fn dello schermo) ---

// interno: pannello del portatile
func isInternal(name string) bool {
	for _, p := range []string{"eDP", "LVDS", "DSI"} {
		if strings.HasPrefix(name, p) {
			return true
		}
	}
	return false
}

var outputModes = []string{"extend", "duplicate", "external", "internal"}

// modalità attuale dall'elenco: duplicate se qualcuno duplica, internal o
// external se è acceso solo un tipo, altrimenti extend
func currentOutputMode(l []monitorInfo) string {
	internal, external := 0, 0
	for _, m := range l {
		if !m.Active {
			continue
		}
		if m.Mirror != nil && *m.Mirror != "" {
			return "duplicate"
		}
		if isInternal(m.Name) {
			internal++
		} else {
			external++
		}
	}
	hasInt := false
	for _, m := range l {
		if isInternal(m.Name) {
			hasInt = true
		}
	}
	switch {
	case !hasInt:
		return "extend"
	case internal > 0 && external == 0:
		return "internal"
	case internal == 0 && external > 0:
		return "external"
	}
	return "extend"
}

// modalità possibili: con un solo monitor nessuna; senza pannello interno
// solo estesa e duplicata
func availableOutputModes(l []monitorInfo) []string {
	if len(l) < 2 {
		return []string{}
	}
	hasInt := false
	for _, m := range l {
		if isInternal(m.Name) {
			hasInt = true
		}
	}
	if !hasInt {
		return []string{"extend", "duplicate"}
	}
	return outputModes
}

// cambi per ION: chi resta acceso e chi duplica chi
func outputModeChanges(l []monitorInfo, mode string, primary string) ([]map[string]any, error) {
	if len(l) < 2 {
		return nil, i18n.Errorf("only one monitor connected")
	}
	// la sorgente della duplicazione: il pannello interno, o il principale, o il primo
	src := ""
	for _, m := range l {
		if isInternal(m.Name) {
			src = m.Name
			break
		}
	}
	if src == "" {
		src = primary
	}
	if src == "" {
		src = l[0].Name
	}
	var out []map[string]any
	hasInt := false
	for _, m := range l {
		if isInternal(m.Name) {
			hasInt = true
		}
	}
	if (mode == "internal" || mode == "external") && !hasInt {
		return nil, i18n.Errorf("no internal panel: only extend and duplicate")
	}
	for _, m := range l {
		c := map[string]any{"name": m.Name, "mirror": ""}
		switch mode {
		case "extend":
			c["active"] = true
		case "duplicate":
			c["active"] = true
			if m.Name != src {
				c["mirror"] = src
			}
		case "internal":
			c["active"] = isInternal(m.Name)
		case "external":
			c["active"] = !isInternal(m.Name)
		default:
			return nil, i18n.Errorf("unknown mode: %s (extend, duplicate, internal, external)", mode)
		}
		out = append(out, c)
	}
	return out, nil
}

func cmdOutputMode(args []string) error {
	if err := requireION(); err != nil {
		return err
	}
	var r struct {
		Monitor *monitorState `json:"monitor"`
	}
	if err := comp.Ask(map[string]any{"cmd": "outputs"}, &r); err != nil {
		return err
	}
	if r.Monitor == nil {
		return errors.New("outputs: no answer")
	}
	st := *r.Monitor
	cur := currentOutputMode(st.List)
	req := "status"
	if len(args) > 0 {
		req = args[0]
	}
	if req == "next" {
		av := availableOutputModes(st.List)
		if len(av) == 0 {
			return i18n.Errorf("only one monitor connected")
		}
		i := 0
		for k, m := range av {
			if m == cur {
				i = (k + 1) % len(av)
			}
		}
		req = av[i]
	}
	if req != "status" && req != cur {
		prim := ""
		if st.Primary != nil {
			prim = *st.Primary
		}
		changes, err := outputModeChanges(st.List, req, prim)
		if err != nil {
			return err
		}
		if err := comp.Ask(map[string]any{"cmd": "output-set", "outputs": changes}, &r); err != nil {
			return err
		}
		if req == "extend" {
			// accanto, senza buchi né sovrapposizioni lasciate dalla duplicazione
			_ = comp.Ask(map[string]any{"cmd": "output-arrange", "vertical": false}, &r)
		}
		if r.Monitor != nil {
			st = *r.Monitor
		}
		cur = currentOutputMode(st.List)
	}
	res := map[string]any{"mode": cur, "available": availableOutputModes(st.List), "outputs": len(st.List)}
	if jsonOut {
		return printJSON(res)
	}
	fmt.Println(cur)
	return nil
}
