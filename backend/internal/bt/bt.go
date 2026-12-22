// Package bt: il Bluetooth di Core:WM su BlueZ (bluetoothctl): adattatore,
// dispositivi abbinati e nelle vicinanze, ricerca, abbinamento, connessione.
//
// Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// bluetoothctl non sempre esce con un codice d'errore quando un'operazione
// fallisce: si guarda anche il testo («Failed to …», «not available»).
// L'abbinamento usa l'agente KeyboardDisplay: conferma da solo le richieste
// (telefoni: «Confirm passkey», servizi: «Authorize service») e passa il
// codice da digitare (tastiere: «Passkey: 123456») a chi l'ha chiesto, che lo
// mostra; i vecchi dispositivi con PIN fisso ricevono 0000.
package bt

import (
	"bufio"
	"errors"
	"io"
	"os"
	"os/exec"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"time"

	"corewm/internal/i18n"
)

// Esegui lancia bluetoothctl; nei test se ne mette uno finto.
var Esegui = func(args ...string) (string, error) {
	cmd := exec.Command("bluetoothctl", args...)
	cmd.Env = append(os.Environ(), "LC_ALL=C")
	out, err := cmd.CombinedOutput()
	return pulisci(string(out)), err
}

// i colori e i prompt che bluetoothctl mette anche senza terminale
var codiciANSI = regexp.MustCompile(`\x1b\[[0-9;?]*[A-Za-z]|\x01|\x02|\r`)

func pulisci(s string) string { return codiciANSI.ReplaceAllString(s, "") }

var macRe = regexp.MustCompile(`^[0-9A-Fa-f]{2}(:[0-9A-Fa-f]{2}){5}$`)

// MACValido: un indirizzo Bluetooth.
func MACValido(m string) error {
	if !macRe.MatchString(m) {
		return i18n.Errorf("invalid Bluetooth address: %q", m)
	}
	return nil
}

// fallito: il testo di un errore di bluetoothctl, o ""
func fallito(out string) string {
	for _, r := range strings.Split(out, "\n") {
		r = strings.TrimSpace(r)
		l := strings.ToLower(r)
		if strings.HasPrefix(l, "failed") || strings.Contains(l, "not available") || strings.HasPrefix(l, "no default controller") ||
			strings.Contains(l, "org.bluez.error") {
			return r
		}
	}
	return ""
}

// esito: errore se bluetoothctl ha fallito (codice o testo)
func esito(out string, err error) error {
	if m := fallito(out); m != "" {
		return errors.New(traduci(m))
	}
	if err != nil {
		if s := strings.TrimSpace(out); s != "" {
			return errors.New(traduci(s))
		}
		return err
	}
	return nil
}

// traduci: i messaggi più comuni di BlueZ in parole
func traduci(m string) string {
	switch {
	case strings.Contains(m, "AuthenticationFailed") || strings.Contains(m, "AuthenticationRejected"):
		return i18n.Sprintf("the device refused the pairing: put it in pairing mode and try again")
	case strings.Contains(m, "ConnectionAttemptFailed") || strings.Contains(m, "Page Timeout") || strings.Contains(m, "page-timeout"):
		return i18n.Sprintf("the device does not answer: is it on and nearby?")
	case strings.Contains(m, "AlreadyExists"):
		return i18n.Sprintf("the device is already paired")
	case strings.Contains(m, "No default controller"):
		return i18n.Sprintf("no Bluetooth adapter")
	case strings.Contains(m, "br-connection-profile-unavailable"):
		return i18n.Sprintf("no supported profile: for audio devices PipeWire's Bluetooth support is needed")
	}
	return m
}

// Disponibile: c'è bluetoothctl e risponde (BlueZ attivo).
func Disponibile() error {
	if _, err := exec.LookPath("bluetoothctl"); err != nil {
		return i18n.Errorf("bluetoothctl not found: BlueZ is needed")
	}
	return nil
}

// --- adattatore ------------------------------------------------------------------

type Adattatore struct {
	Presente  bool   `json:"present"`
	MAC       string `json:"address,omitempty"`
	Nome      string `json:"name,omitempty"`
	Acceso    bool   `json:"powered"`
	Visibile  bool   `json:"discoverable"`
	InRicerca bool   `json:"discovering"`
	Bloccato  bool   `json:"blocked,omitempty"` // rfkill: si sblocca con «acceso»
}

func campi(out string) map[string]string {
	m := map[string]string{}
	for _, r := range strings.Split(out, "\n") {
		r = strings.TrimSpace(r)
		if i := strings.Index(r, ": "); i > 0 {
			k := r[:i]
			if _, ok := m[k]; !ok {
				m[k] = strings.TrimSpace(r[i+2:])
			}
		}
	}
	return m
}

// LeggiAdattatore: l'adattatore predefinito.
func LeggiAdattatore() (*Adattatore, error) {
	out, err := Esegui("show")
	if strings.Contains(out, "No default controller") {
		return &Adattatore{}, nil
	}
	if err != nil && !strings.Contains(out, "Controller ") {
		return nil, esito(out, err)
	}
	a := &Adattatore{Presente: true}
	for _, r := range strings.Split(out, "\n") {
		if strings.HasPrefix(r, "Controller ") {
			if f := strings.Fields(r); len(f) > 1 {
				a.MAC = f[1]
			}
			break
		}
	}
	c := campi(out)
	a.Nome = c["Alias"]
	if a.Nome == "" {
		a.Nome = c["Name"]
	}
	a.Acceso, a.Visibile, a.InRicerca = c["Powered"] == "yes", c["Discoverable"] == "yes", c["Discovering"] == "yes"
	if s := c["PowerState"]; strings.Contains(s, "off-blocked") {
		a.Bloccato = true
	}
	return a, nil
}

// Accendi accende o spegne l'adattatore.
func Accendi(si bool) error {
	v := "off"
	if si {
		v = "on"
	}
	return esito(Esegui("power", v))
}

// --- dispositivi ---------------------------------------------------------------------

type Dispositivo struct {
	MAC      string `json:"address"`
	Nome     string `json:"name"`
	Icona    string `json:"icon"` // audio-headset, input-mouse, phone…
	Abbinato bool   `json:"paired"`
	Fidato   bool   `json:"trusted"`
	Connesso bool   `json:"connected"`
	Batteria int    `json:"battery"` // -1: non nota
	Audio    bool   `json:"audio"`   // cuffie, altoparlanti
	SoloMAC  bool   `json:"unnamed"` // senza nome (solo l'indirizzo): di solito non interessa
}

// elenco: righe «Device MAC Nome» → MAC → nome
func elenco(out string) map[string]string {
	m := map[string]string{}
	for _, r := range strings.Split(out, "\n") {
		r = strings.TrimSpace(r)
		if !strings.HasPrefix(r, "Device ") {
			continue
		}
		f := strings.SplitN(r[len("Device "):], " ", 2)
		if len(f) == 0 || !macRe.MatchString(f[0]) {
			continue
		}
		n := ""
		if len(f) > 1 {
			n = strings.TrimSpace(f[1])
		}
		m[strings.ToUpper(f[0])] = n
	}
	return m
}

// senzaNome: BlueZ dà come nome l'indirizzo con i trattini
func senzaNome(mac, nome string) bool {
	return nome == "" || strings.EqualFold(strings.ReplaceAll(nome, "-", ":"), mac)
}

var batteriaRe = regexp.MustCompile(`\((\d+)\)`)

// Dispositivi: tutti quelli che BlueZ conosce (abbinati e visti nella
// ricerca), con stato; i dettagli (icona, batteria) solo per abbinati e
// connessi, per non lanciare un processo per ogni dispositivo visto.
func Dispositivi() ([]Dispositivo, error) {
	out, err := Esegui("devices")
	if err := esito(out, err); err != nil {
		return nil, err
	}
	tutti := elenco(out)
	abbinati, connessi := map[string]string{}, map[string]string{}
	if o, err := Esegui("devices", "Paired"); err == nil && fallito(o) == "" {
		abbinati = elenco(o)
	}
	if o, err := Esegui("devices", "Connected"); err == nil && fallito(o) == "" {
		connessi = elenco(o)
	}
	l := make([]Dispositivo, 0, len(tutti))
	for mac, nome := range tutti {
		d := Dispositivo{MAC: mac, Nome: nome, Batteria: -1, SoloMAC: senzaNome(mac, nome)}
		_, d.Abbinato = abbinati[mac]
		_, d.Connesso = connessi[mac]
		if d.Abbinato || d.Connesso {
			dettagliDi(&d)
		}
		if d.SoloMAC {
			d.Nome = mac
		}
		l = append(l, d)
	}
	sort.SliceStable(l, func(i, j int) bool {
		a, b := l[i], l[j]
		if a.Connesso != b.Connesso {
			return a.Connesso
		}
		if a.Abbinato != b.Abbinato {
			return a.Abbinato
		}
		if a.SoloMAC != b.SoloMAC {
			return !a.SoloMAC
		}
		return strings.ToLower(a.Nome) < strings.ToLower(b.Nome)
	})
	return l, nil
}

func dettagliDi(d *Dispositivo) {
	out, err := Esegui("info", d.MAC)
	if err != nil && fallito(out) != "" {
		return
	}
	c := campi(out)
	if n := c["Alias"]; n != "" && !senzaNome(d.MAC, n) {
		d.Nome, d.SoloMAC = n, false
	}
	d.Icona = c["Icon"]
	d.Abbinato = d.Abbinato || c["Paired"] == "yes"
	d.Fidato = c["Trusted"] == "yes"
	d.Connesso = d.Connesso || c["Connected"] == "yes"
	if b := batteriaRe.FindStringSubmatch(c["Battery Percentage"]); b != nil {
		d.Batteria, _ = strconv.Atoi(b[1])
	}
	d.Audio = strings.HasPrefix(d.Icona, "audio-") || strings.Contains(out, "Audio Sink") || strings.Contains(out, "0000110b-")
}

// Cerca: ricerca dei dispositivi vicini per qualche secondo (BlueZ li
// tiene poi in elenco).
func Cerca(secondi int) error {
	if secondi < 3 || secondi > 60 {
		secondi = 10
	}
	out, err := Esegui("--timeout", strconv.Itoa(secondi), "scan", "on")
	if m := fallito(out); m != "" && !strings.Contains(m, "InProgress") {
		return errors.New(traduci(m))
	}
	_ = err // bluetoothctl esce con un codice anche quando il tempo scade
	return nil
}

// EseguiInterattivo lancia bluetoothctl leggendone l'uscita riga per riga:
// risposta(riga) dice che cosa scrivergli («» = niente). Nei test se ne mette
// uno finto.
var EseguiInterattivo = func(risposta func(string) string, args ...string) (string, error) {
	cmd := exec.Command("bluetoothctl", args...)
	cmd.Env = append(os.Environ(), "LC_ALL=C")
	in, err := cmd.StdinPipe()
	if err != nil {
		return "", err
	}
	out, err := cmd.StdoutPipe()
	if err != nil {
		return "", err
	}
	cmd.Stderr = cmd.Stdout
	if err := cmd.Start(); err != nil {
		return "", err
	}
	var tutto strings.Builder
	// le domande dell'agente non finiscono con un a capo: si legge a pezzi
	r := bufio.NewReader(out)
	buf := make([]byte, 4096)
	var riga strings.Builder
	for {
		n, e := r.Read(buf)
		for _, b := range buf[:n] {
			tutto.WriteByte(b)
			riga.WriteByte(b)
			t := pulisci(riga.String())
			// fine riga, o una domanda dell'agente che aspetta la risposta
			// sulla stessa riga (le altre righe con «:» si aspettano intere)
			domanda := strings.HasSuffix(t, "(yes/no): ") || strings.Contains(strings.ToLower(t), "pin code:")
			if b == '\n' || domanda {
				if w := risposta(strings.TrimSpace(t)); w != "" {
					io.WriteString(in, w+"\n")
				}
				riga.Reset()
			}
		}
		if e != nil {
			break
		}
	}
	in.Close()
	err = cmd.Wait()
	return pulisci(tutto.String()), err
}

var passkeyRe = regexp.MustCompile(`(?i)passkey:?\s*(\d{4,6})`)

// Abbina: abbinamento, fiducia (si ricollega da solo) e connessione.
// codice, se non è nil, riceve il codice da digitare sul dispositivo.
func Abbina(mac string, codice func(string)) error {
	if err := MACValido(mac); err != nil {
		return err
	}
	risposta := func(r string) string {
		l := strings.ToLower(r)
		switch {
		case strings.Contains(l, "confirm passkey") || strings.Contains(l, "authorize service") || strings.Contains(l, "(yes/no)"):
			if m := passkeyRe.FindStringSubmatch(r); m != nil && codice != nil {
				codice(m[1])
			}
			return "yes"
		case strings.Contains(l, "enter pin code"):
			return "0000"
		case strings.Contains(l, "passkey") && !strings.Contains(l, "confirm"):
			if m := passkeyRe.FindStringSubmatch(r); m != nil && codice != nil {
				codice(m[1])
			}
		}
		return ""
	}
	if err := esito(EseguiInterattivo(risposta, "--agent", "KeyboardDisplay", "--timeout", "45", "pair", mac)); err != nil &&
		!strings.Contains(err.Error(), i18n.Sprintf("the device is already paired")) {
		return err
	}
	if err := esito(Esegui("trust", mac)); err != nil {
		return err
	}
	// la connessione subito dopo l'abbinamento a volte fallisce la prima
	// volta (il dispositivo sta ancora negoziando): un secondo tentativo
	if err := Collega(mac, true); err != nil {
		time.Sleep(2 * time.Second)
		return Collega(mac, true)
	}
	return nil
}

// Collega connette o disconnette un dispositivo abbinato.
func Collega(mac string, si bool) error {
	if err := MACValido(mac); err != nil {
		return err
	}
	a := "disconnect"
	if si {
		a = "connect"
	}
	return esito(Esegui("--timeout", "20", a, mac))
}

// Rimuovi: dimentica un dispositivo (abbinamento compreso).
func Rimuovi(mac string) error {
	if err := MACValido(mac); err != nil {
		return err
	}
	return esito(Esegui("remove", mac))
}

// Fida: il dispositivo si ricollega da solo (trust) o no.
func Fida(mac string, si bool) error {
	if err := MACValido(mac); err != nil {
		return err
	}
	a := "untrust"
	if si {
		a = "trust"
	}
	return esito(Esegui(a, mac))
}

// NomeAudio: il pezzo che PipeWire e PulseAudio mettono nel nome del
// dispositivo audio Bluetooth (bluez_output.AA_BB_CC_DD_EE_FF.1)
func NomeAudio(mac string) string { return strings.ReplaceAll(strings.ToUpper(mac), ":", "_") }
