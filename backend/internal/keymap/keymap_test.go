// Core:WM — Guido Cauli <guido.cauli@gmail.com>
package keymap

import (
	"testing"
)

func TestParse(t *testing.T) {
	cases := map[string]string{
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
	for in, expected := range cases {
		c, err := Parse(in)
		if err != nil {
			t.Fatalf("%q: %v", in, err)
		}
		if c.String() != expected {
			t.Errorf("%q -> %q, atteso %q", in, c.String(), expected)
		}
	}
	for _, wrong := range []string{"", "a", "Super+Alt", "Super+Super", "h+Super", "Super+blabla", "F99", "+", "Super+"} {
		if _, err := Parse(wrong); err == nil {
			t.Errorf("%q accettato", wrong)
		}
	}
}
