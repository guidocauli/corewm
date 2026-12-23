// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// I caratteri fuori dalla shell: le famiglie installate, quelli delle app
// GTK e GNOME (gsettings) e dei terminali aperti da Core:WM. Le zone sono in
// internal/config (FontZones).

package fonts

import (
	"encoding/json"
	"errors"
	"io/fs"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strconv"
	"strings"

	"corewm/internal/config"
)

// Family è una famiglia installata.
type Family struct {
	Name string `json:"name"`
	// Mono: a larghezza fissa
	Mono bool `json:"mono"`
}

var run = func(name string, args ...string) (string, error) {
	out, err := exec.Command(name, args...).Output()
	return strings.TrimSpace(string(out)), err
}

// Families: le famiglie installate, in ordine alfabetico (fontconfig).
func Families() ([]Family, error) {
	out, err := run("fc-list", "--format", "%{family[0]}\t%{spacing}\t%{scalable}\n")
	if err != nil {
		return nil, err
	}
	return parse(out), nil
}

func parse(out string) []Family {
	mono := map[string]bool{}
	for _, r := range strings.Split(out, "\n") {
		c := strings.Split(r, "\t")
		n := strings.TrimSpace(c[0])
		// niente caratteri a mappa di punti, né nomi nascosti di sistema
		if len(c) < 3 || strings.EqualFold(c[2], "false") || strings.HasPrefix(n, ".") {
			continue
		}
		if _, err := config.ValidateFonts("titles", n); err != nil {
			continue
		}
		// 100 = mono, 90 = dual (larghezza doppia per i caratteri asiatici), 110 = cella
		s, _ := strconv.Atoi(strings.TrimSpace(c[1]))
		mono[n] = mono[n] || s >= 90
	}
	l := make([]Family, 0, len(mono))
	for n, m := range mono {
		// molti caratteri a larghezza fissa non lo dichiarano
		l = append(l, Family{n, m || strings.HasSuffix(n, " Mono") || strings.Contains(n, " Mono ")})
	}
	sort.Slice(l, func(i, j int) bool { return strings.ToLower(l[i].Name) < strings.ToLower(l[j].Name) })
	return l
}

// --- le app GTK e GNOME ---------------------------------------------------------

const scheme = "org.gnome.desktop.interface"

// le chiavi di gsettings e la zona da cui prendono il carattere
var keys = []struct{ key, zone string }{
	{"font-name", "apps"},
	{"document-font-name", "apps"},
	{"monospace-font-name", "apps_mono"},
}

func stateFile() string {
	d := os.Getenv("XDG_STATE_HOME")
	if !filepath.IsAbs(d) {
		home, _ := os.UserHomeDir()
		d = filepath.Join(home, ".local", "state")
	}
	return filepath.Join(d, "corewm", "fonts.json")
}

// splitPango divide "Noto Sans Bold 10.5" in nome e corpo (0 = assente).
func splitPango(v string) (string, float64) {
	v = strings.TrimSpace(v)
	if i := strings.LastIndexByte(v, ' '); i > 0 {
		if f, err := strconv.ParseFloat(v[i+1:], 64); err == nil && f > 0 {
			return strings.TrimSpace(v[:i]), f
		}
	}
	return v, 0
}

// gvariant: un valore di testo come lo stampa gsettings ('…' o "…")
func unquote(v string) string {
	v = strings.TrimSpace(v)
	if len(v) >= 2 && (v[0] == '\'' || v[0] == '"') && v[len(v)-1] == v[0] {
		return v[1 : len(v)-1]
	}
	return v
}

// ApplyApps porta le zone "apps" e "apps_mono" alle app GTK e GNOME. Il
// valore di prima si conserva: tolta la scelta, torna quello. Senza scelte
// (e senza niente da rimettere) non tocca niente.
func ApplyApps(g config.General) error {
	z := g.FontsByZone()
	before := map[string]string{}
	if b, err := os.ReadFile(stateFile()); err == nil {
		_ = json.Unmarshal(b, &before)
	}
	if z["apps"] == (config.Font{}) && z["apps_mono"] == (config.Font{}) && len(before) == 0 {
		return nil
	}
	if _, err := exec.LookPath("gsettings"); err != nil {
		return nil
	}
	dirty := false
	for _, k := range keys {
		f := z[k.zone]
		old, saved := before[k.key]
		if f == (config.Font{}) {
			if saved {
				if _, err := run("gsettings", "set", scheme, k.key, old); err != nil {
					return err
				}
				delete(before, k.key)
				dirty = true
			}
			continue
		}
		now, err := run("gsettings", "get", scheme, k.key)
		if err != nil {
			return err
		}
		now = unquote(now)
		if !saved {
			before[k.key], old, dirty = now, now, true
		}
		// ciò che non è scelto resta com'era
		name, size := splitPango(old)
		if f.Family != "" {
			name = f.Family
		}
		if f.Size > 0 {
			size = f.Size
		}
		if size == 0 {
			size = 11
		}
		if v := name + " " + strconv.FormatFloat(size, 'f', -1, 64); v != now {
			// prima lo stato: se ci si interrompe, il valore di prima resta noto
			if dirty {
				if err := save(before); err != nil {
					return err
				}
				dirty = false
			}
			if _, err := run("gsettings", "set", scheme, k.key, v); err != nil {
				return err
			}
		}
	}
	if dirty {
		return save(before)
	}
	return nil
}

func save(m map[string]string) error {
	p := stateFile()
	if len(m) == 0 {
		if err := os.Remove(p); err != nil && !errors.Is(err, fs.ErrNotExist) {
			return err
		}
		return nil
	}
	if err := os.MkdirAll(filepath.Dir(p), 0o700); err != nil {
		return err
	}
	b, err := json.MarshalIndent(m, "", "  ")
	if err != nil {
		return err
	}
	if err := os.WriteFile(p+".tmp", append(b, '\n'), 0o600); err != nil {
		return err
	}
	return os.Rename(p+".tmp", p)
}

// --- i terminali ----------------------------------------------------------------

// Terminal: gli argomenti che danno a un terminale il carattere della zona
// "terminal", da mettere subito dopo il nome del programma. Per i terminali
// che non lo prendono dalla riga di comando, niente.
func Terminal(program string, f config.Font) []string {
	size := strconv.FormatFloat(f.Size, 'f', -1, 64)
	switch filepath.Base(program) {
	case "foot", "footclient":
		// footclient: il carattere è del server
		if filepath.Base(program) == "footclient" || f == (config.Font{}) {
			return nil
		}
		family := f.Family
		if family == "" {
			family = "monospace"
		}
		if f.Size > 0 {
			family += ":size=" + size
		}
		return []string{"--font=" + family}
	case "kitty":
		return pairs("-o", "=", f, "font_family", "font_size", size)
	case "alacritty":
		return pairs("-o", "=", quoted(f), "font.normal.family", "font.size", size)
	case "ghostty":
		var a []string
		if f.Family != "" {
			a = append(a, "--font-family="+f.Family)
		}
		if f.Size > 0 {
			a = append(a, "--font-size="+size)
		}
		return a
	}
	return nil
}

// alacritty: il valore è TOML
func quoted(f config.Font) config.Font {
	if f.Family != "" {
		f.Family = strconv.Quote(f.Family)
	}
	return f
}

func pairs(opt, sep string, f config.Font, fam, siz, size string) []string {
	var a []string
	if f.Family != "" {
		a = append(a, opt, fam+sep+f.Family)
	}
	if f.Size > 0 {
		a = append(a, opt, siz+sep+size)
	}
	return a
}

// Command mette il carattere scelto in una riga di comando che apre un
// terminale (anche dopo «systemd-cat … --»); le altre restano com'erano.
func Command(argv []string, f config.Font) []string {
	if len(argv) == 0 || f == (config.Font{}) {
		return argv
	}
	i := 0
	if filepath.Base(argv[0]) == "systemd-cat" {
		for i < len(argv) && argv[i] != "--" {
			i++
		}
		i++
	}
	if i >= len(argv) {
		return argv
	}
	a := Terminal(argv[i], f)
	if len(a) == 0 {
		return argv
	}
	out := append([]string{}, argv[:i+1]...)
	return append(append(out, a...), argv[i+1:]...)
}
