// Core:WM — Guido Cauli <guido.cauli@gmail.com>
package tasti

import (
	"os"
	"path/filepath"
	"strings"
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

func TestSway(t *testing.T) {
	c, _ := Analizza("Super")
	r := c.Sway("qs ipc")
	if len(r) != 2 || !strings.Contains(r[0], "--release Super_L exec qs ipc") {
		t.Fatalf("%v", r)
	}
	c, _ = Analizza("Ctrl+Alt+space")
	if r := c.Sway("x"); r[0] != "bindsym --no-warn Mod4+x exec x" && r[0] != "bindsym --no-warn Control+Mod1+space exec x" {
		t.Fatalf("%v", r)
	}
}

func TestScriviSway(t *testing.T) {
	p := filepath.Join(t.TempDir(), "sotto", "sway-tasti.conf")
	if err := ScriviSway(p, "Super+Space", "qs -c corewm ipc call anello alterna"); err != nil {
		t.Fatal(err)
	}
	b, _ := os.ReadFile(p)
	if !strings.Contains(string(b), "bindsym --no-warn Mod4+space exec qs -c corewm ipc call anello alterna") {
		t.Fatalf("%s", b)
	}
	if err := ScriviSway(p, "Super+Super", "x"); err == nil {
		t.Fatal("combinazione sbagliata accettata")
	}
}
