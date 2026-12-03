// Package tasti: combinazioni di tasti di Core:WM ("Super", "Super+Space",
// "Ctrl+Alt+H", "Menu", "F12"…), controllo e forma canonica (le legge corewm-ion).
//
// Una combinazione fatta del solo modificatore ("Super") scatta quando il
// tasto viene premuto e rilasciato da solo, senza altri tasti in mezzo.
//
// Core:WM — Guido Cauli <guido.cauli@gmail.com>
// Licenza GPL-3.0
package keymap

import (
	"fmt"
	"strings"

	"corewm/internal/i18n"
)

// Predefinito è il tasto dell'anello: Super da solo.
const Default = "Super"

// Combinazione analizzata.
type Combo struct {
	Modifiers []string // nomi canonici: Super, Ctrl, Alt, Shift (in quest'ordine)
	Key       string   // nome keysym xkb (space, Menu, F12, h…); vuoto se solo modificatore
}

var modifiers = map[string]string{
	"super": "Super", "logo": "Super", "win": "Super", "mod4": "Super", "meta": "Super",
	"ctrl": "Ctrl", "control": "Ctrl", "ctl": "Ctrl",
	"alt": "Alt", "mod1": "Alt",
	"shift": "Shift",
}

var order = []string{"Super", "Ctrl", "Alt", "Shift"}

// nomi comodi -> keysym xkb
var knownKeys = map[string]string{
	"space": "space", "spazio": "space", "menu": "Menu", "return": "Return", "enter": "Return",
	"invio": "Return", "tab": "Tab", "escape": "Escape", "esc": "Escape", "print": "Print",
	"stamp": "Print", "pause": "Pause", "insert": "Insert", "home": "Home", "end": "End",
	"grave": "grave", "backslash": "backslash",
}

// Analizza legge una combinazione; gli errori sono in italiano semplice.
func Parse(s string) (Combo, error) {
	var c Combo
	s = strings.TrimSpace(s)
	if s == "" {
		return c, i18n.Errorf("empty key combination")
	}
	seen := map[string]bool{}
	parts := strings.Split(s, "+")
	for i, p := range parts {
		p = strings.TrimSpace(p)
		if p == "" {
			return c, i18n.Errorf("invalid key combination: %q", s)
		}
		if m, ok := modifiers[strings.ToLower(p)]; ok {
			if seen[m] {
				return c, i18n.Errorf("%s repeated in %q", m, s)
			}
			seen[m] = true
			continue
		}
		if i != len(parts)-1 {
			return c, i18n.Errorf("in %q the key %q must come last", s, p)
		}
		t, err := keysym(p)
		if err != nil {
			return c, err
		}
		c.Key = t
	}
	for _, m := range order {
		if seen[m] {
			c.Modifiers = append(c.Modifiers, m)
		}
	}
	if c.Key == "" && len(c.Modifiers) != 1 {
		return c, i18n.Errorf("only one modifier at a time can be used alone: %q", s)
	}
	if c.Key != "" && len(c.Modifiers) == 0 && !keyAlone(c.Key) {
		return c, i18n.Errorf("%q alone would interfere with typing: add a modifier", s)
	}
	return c, nil
}

func keysym(p string) (string, error) {
	if t, ok := knownKeys[strings.ToLower(p)]; ok {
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
	return "", i18n.Errorf("unknown key: %q (examples: Super, Super+Space, Menu, F12, Ctrl+Alt+H)", p)
}

// tasti che si possono usare senza modificatori
func keyAlone(t string) bool {
	return t == "Menu" || t == "Print" || t == "Pause" || strings.HasPrefix(t, "F")
}

// String restituisce la forma canonica ("Super+space" diventa "Super+Space").
func (c Combo) String() string {
	parts := append([]string{}, c.Modifiers...)
	if c.Key != "" {
		t := c.Key
		if t == "space" {
			t = "Space"
		} else if len(t) == 1 {
			t = strings.ToUpper(t)
		}
		parts = append(parts, t)
	}
	return strings.Join(parts, "+")
}
