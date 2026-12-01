// Package tasti: combinazioni di tasti di Core:WM ("Super", "Super+Space",
// "Ctrl+Alt+H", "Menu", "F12"…), controllo e traduzione per Sway.
//
// Una combinazione fatta del solo modificatore ("Super") scatta quando il
// tasto viene premuto e rilasciato da solo, senza altri tasti in mezzo.
//
// Core:WM — Guido Cauli <guido.cauli@gmail.com>
// Licenza GPL-3.0
package tasti

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"
)

// Predefinito è il tasto dell'anello: Super da solo.
const Predefinito = "Super"

// Combinazione analizzata.
type Combinazione struct {
	Modificatori []string // nomi canonici: Super, Ctrl, Alt, Shift (in quest'ordine)
	Tasto        string   // nome keysym xkb (space, Menu, F12, h…); vuoto se solo modificatore
}

var modificatori = map[string]string{
	"super": "Super", "logo": "Super", "win": "Super", "mod4": "Super", "meta": "Super",
	"ctrl": "Ctrl", "control": "Ctrl", "ctl": "Ctrl",
	"alt": "Alt", "mod1": "Alt",
	"shift": "Shift",
}

var ordine = []string{"Super", "Ctrl", "Alt", "Shift"}

// nomi comodi -> keysym xkb
var tastiNoti = map[string]string{
	"space": "space", "spazio": "space", "menu": "Menu", "return": "Return", "invio": "Return",
	"enter": "Return", "tab": "Tab", "escape": "Escape", "esc": "Escape", "print": "Print",
	"stamp": "Print", "pause": "Pause", "insert": "Insert", "home": "Home", "end": "End",
	"grave": "grave", "backslash": "backslash",
}

// Analizza legge una combinazione; gli errori sono in italiano semplice.
func Analizza(s string) (Combinazione, error) {
	var c Combinazione
	s = strings.TrimSpace(s)
	if s == "" {
		return c, fmt.Errorf("combinazione vuota")
	}
	visti := map[string]bool{}
	parti := strings.Split(s, "+")
	for i, p := range parti {
		p = strings.TrimSpace(p)
		if p == "" {
			return c, fmt.Errorf("combinazione non valida: %q", s)
		}
		if m, ok := modificatori[strings.ToLower(p)]; ok {
			if visti[m] {
				return c, fmt.Errorf("%s ripetuto in %q", m, s)
			}
			visti[m] = true
			continue
		}
		if i != len(parti)-1 {
			return c, fmt.Errorf("in %q il tasto %q deve stare per ultimo", s, p)
		}
		t, err := keysym(p)
		if err != nil {
			return c, err
		}
		c.Tasto = t
	}
	for _, m := range ordine {
		if visti[m] {
			c.Modificatori = append(c.Modificatori, m)
		}
	}
	if c.Tasto == "" && len(c.Modificatori) != 1 {
		return c, fmt.Errorf("da solo si può usare un modificatore alla volta: %q", s)
	}
	if c.Tasto != "" && len(c.Modificatori) == 0 && !tastoDaSolo(c.Tasto) {
		return c, fmt.Errorf("%q da solo interferirebbe con la scrittura: aggiungi un modificatore", s)
	}
	return c, nil
}

func keysym(p string) (string, error) {
	if t, ok := tastiNoti[strings.ToLower(p)]; ok {
		return t, nil
	}
	l := strings.ToLower(p)
	if len(l) >= 2 && l[0] == 'f' {
		n := 0
		if _, err := fmt.Sscanf(l[1:], "%d", &n); err == nil && n >= 1 && n <= 24 && fmt.Sprint(n) == l[1:] {
			return fmt.Sprintf("F%d", n), nil
		}
	}
	if len(p) == 1 {
		r := p[0]
		if r >= 'a' && r <= 'z' || r >= '0' && r <= '9' {
			return string(r), nil
		}
		if r >= 'A' && r <= 'Z' {
			return string(r + 32), nil
		}
	}
	return "", fmt.Errorf("tasto sconosciuto: %q (esempi: Super, Super+Space, Menu, F12, Ctrl+Alt+H)", p)
}

// tasti che si possono usare senza modificatori
func tastoDaSolo(t string) bool {
	return t == "Menu" || t == "Print" || t == "Pause" || strings.HasPrefix(t, "F")
}

// String restituisce la forma canonica ("Super+space" diventa "Super+Space").
func (c Combinazione) String() string {
	parti := append([]string{}, c.Modificatori...)
	if c.Tasto != "" {
		t := c.Tasto
		if t == "space" {
			t = "Space"
		} else if len(t) == 1 {
			t = strings.ToUpper(t)
		}
		parti = append(parti, t)
	}
	return strings.Join(parti, "+")
}

var modSway = map[string]string{"Super": "Mod4", "Ctrl": "Control", "Alt": "Mod1", "Shift": "Shift"}
var tastiSoli = map[string][]string{"Super": {"Super_L", "Super_R"}, "Ctrl": {"Control_L", "Control_R"},
	"Alt": {"Alt_L", "Alt_R"}, "Shift": {"Shift_L", "Shift_R"}}

// Sway restituisce le righe bindsym di Sway che eseguono comando.
func (c Combinazione) Sway(comando string) []string {
	if c.Tasto == "" {
		righe := []string{}
		for _, k := range tastiSoli[c.Modificatori[0]] {
			// --release: scatta al rilascio, solo se nel frattempo non è stato premuto altro
			righe = append(righe, fmt.Sprintf("bindsym --no-warn --release %s exec %s", k, comando))
		}
		return righe
	}
	parti := []string{}
	for _, m := range c.Modificatori {
		parti = append(parti, modSway[m])
	}
	parti = append(parti, c.Tasto)
	return []string{fmt.Sprintf("bindsym --no-warn %s exec %s", strings.Join(parti, "+"), comando)}
}

// ScriviSway scrive il file incluso dalla configurazione di Sway di Core:WM.
func ScriviSway(percorso, tastoAnello, comandoAnello string) error {
	c, err := Analizza(tastoAnello)
	if err != nil {
		return err
	}
	righe := []string{
		"# Core:WM — tasti scelti nelle Impostazioni (file generato da corewmctl: non modificare)",
		"# Guido Cauli <guido.cauli@gmail.com>",
		"# anello: " + c.String(),
	}
	righe = append(righe, c.Sway(comandoAnello)...)
	if err := os.MkdirAll(filepath.Dir(percorso), 0o755); err != nil {
		return err
	}
	tmp := percorso + ".nuovo"
	if err := os.WriteFile(tmp, []byte(strings.Join(righe, "\n")+"\n"), 0o644); err != nil {
		return err
	}
	return os.Rename(tmp, percorso)
}
