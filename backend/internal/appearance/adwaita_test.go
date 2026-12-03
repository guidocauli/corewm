// Core:WM — Guido Cauli <guido.cauli@gmail.com>
package appearance

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

var next = Palette{
	Background: "#06080e", Surface: "#0a1018", Panel: "#0f2a36", Line: "#1f3242",
	Text: "#d8f6ff", DimText: "#7f97ab", Accent: "#19f0ff", Critical: "#ff2bd6",
}

func TestGnomeAccent(t *testing.T) {
	cases := map[string]string{
		"#19f0ff": "teal", "#00788f": "teal", "#ffb020": "yellow",
		"#ff2bd6": "pink", "#3584e4": "blue", "#808080": "slate", "broken": "blue",
	}
	for c, expected := range cases {
		if a := GnomeAccent(c); a != expected {
			t.Errorf("%s: %s, atteso %s", c, a, expected)
		}
	}
}

func TestTextOnAccent(t *testing.T) {
	// ciano chiaro: testo scuro; magenta scuro: bianco
	if c := textOn("#19f0ff", next); c != next.Background {
		t.Errorf("su ciano: %s", c)
	}
	if c := textOn("#00788f", next); c != "#ffffff" {
		t.Errorf("su petrolio: %s", c)
	}
}

func TestSheets(t *testing.T) {
	c4 := CSS4(next)
	for _, expected := range []string{"--accent-bg-color: #19f0ff;", "--window-bg-color: #0a1018;", "@define-color headerbar_bg_color #0f2a36;", "Guido Cauli"} {
		if !strings.Contains(c4, expected) {
			t.Errorf("CSS4 senza %q", expected)
		}
	}
	c3 := CSS3(next)
	if strings.Contains(c3, "--") && strings.Contains(c3, ":root") {
		t.Error("GTK3 non conosce le variabili CSS")
	}
	if !strings.Contains(c3, "@define-color theme_selected_bg_color #19f0ff;") {
		t.Error("CSS3 senza i nomi di GTK3")
	}
}

func TestAdwaitaApplyAndRemove(t *testing.T) {
	v := map[string]string{}
	fake(t, v)
	dir := t.TempDir()
	DirGtk = func() string { return dir }

	// gtk.css dell'utente in GTK4, assente in GTK3
	g4 := filepath.Join(dir, "gtk-4.0", "gtk.css")
	os.MkdirAll(filepath.Dir(g4), 0o755)
	os.WriteFile(g4, []byte("window { font-size: 12px; }\n"), 0o644)

	done, err := Adwaita(next, true)
	if err != nil || len(done) == 0 {
		t.Fatalf("applica: %v %v", done, err)
	}
	if v["accent-color"] != "teal" {
		t.Errorf("accent-color = %q", v["accent-color"])
	}
	b, _ := os.ReadFile(g4)
	if !strings.HasPrefix(string(b), importLine+"\n") || !strings.Contains(string(b), "font-size") {
		t.Errorf("gtk.css GTK4: %q", b)
	}
	if _, err := os.Stat(filepath.Join(dir, "gtk-3.0", CSSSheet)); err != nil {
		t.Error("manca il foglio GTK3")
	}

	// seconda volta: niente da cambiare (tranne gsettings), import non duplicato
	done, _ = Adwaita(next, true)
	for _, f := range done {
		if strings.Contains(f, ".css") {
			t.Errorf("riscritto senza motivo: %s", f)
		}
	}
	b, _ = os.ReadFile(g4)
	if strings.Count(string(b), CSSSheet) != 1 {
		t.Errorf("import duplicato: %q", b)
	}

	// togliere: il file dell'utente torna com'era, quello creato sparisce
	if _, err := Adwaita(next, false); err != nil {
		t.Fatal(err)
	}
	b, _ = os.ReadFile(g4)
	if string(b) != "window { font-size: 12px; }\n" {
		t.Errorf("gtk.css GTK4 dopo: %q", b)
	}
	if _, err := os.Stat(filepath.Join(dir, "gtk-3.0", "gtk.css")); !os.IsNotExist(err) {
		t.Error("gtk.css GTK3 creato da Core:WM non rimosso")
	}
	if _, err := os.Stat(filepath.Join(dir, "gtk-4.0", CSSSheet)); !os.IsNotExist(err) {
		t.Error("foglio GTK4 non rimosso")
	}
}
