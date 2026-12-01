// Core:WM — Guido Cauli <guido.cauli@gmail.com>
package tasti

import (
	"testing"
)

func TestAnalizza(t *testing.T) {
	casi := map[string]string{
		"Super":           "Super",
		"super":           "Super",
		"Win":             "Super",
		"super+space":     "Super+Space",
		"Alt+Ctrl+h":      "Ctrl+Alt+H",
		"Menu":            "Menu",
		"F12":             "F12",
		"Shift+Super+a":   "Super+Shift+A",
		" Super + Space ": "Super+Space",
	}
	for in, atteso := range casi {
		c, err := Analizza(in)
		if err != nil {
			t.Fatalf("%q: %v", in, err)
		}
		if c.String() != atteso {
			t.Errorf("%q -> %q, atteso %q", in, c.String(), atteso)
		}
	}
	for _, sbagliato := range []string{"", "a", "Super+Alt", "Super+Super", "h+Super", "Super+blabla", "F99", "+", "Super+"} {
		if _, err := Analizza(sbagliato); err == nil {
			t.Errorf("%q accettato", sbagliato)
		}
	}
}
