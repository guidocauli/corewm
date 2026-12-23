package config

import (
	"os"
	"path/filepath"
	"testing"
)

func TestFonts(t *testing.T) {
	for _, c := range [][2]string{{"titles", "Inter"}, {"titles", "DejaVu Sans Mono"}, {"text_size", "14"}, {"apps_size", "10.5"}, {"windows_size", "18"}} {
		if _, err := ValidateFonts(c[0], c[1]); err != nil {
			t.Errorf("%v: %v", c, err)
		}
	}
	for _, c := range [][2]string{{"titles", ""}, {"titles", "a:size=90"}, {"terminal", "-e sh"}, {"titles", "a\nb"}, {"text_size", "40"},
		{"text_size", "x"}, {"text_size", "NaN"}, {"boh", "Inter"}, {"titles", `a"b`}} {
		if v, err := ValidateFonts(c[0], c[1]); err == nil {
			t.Errorf("%v accettato: %q", c, v)
		}
	}
	d := t.TempDir()
	t.Setenv("COREWM_CONFIG", d)
	os.WriteFile(filepath.Join(d, "corewm.toml"), []byte("[fonts]\ntitles = \"Inter\"\ntitles_size = 14\ntext_size = 99\nboh = \"x\"\n"), 0o644)
	g, err := Load()
	if err != nil {
		t.Fatal(err)
	}
	z := g.FontsByZone()
	if z["titles"] != (Font{"Inter", 14}) || len(z) != 1 {
		t.Errorf("zone: %+v", z)
	}
	if err := Set("fonts.bar_size", "13", "", ""); err != nil {
		t.Fatal(err)
	}
	g, _ = Load()
	if g.FontsByZone()["bar"].Size != 13 {
		t.Errorf("bar: %+v", g.Fonts)
	}
	if err := Set("fonts.bar_size", "", "", ""); err != nil {
		t.Fatal(err)
	}
	g, _ = Load()
	if _, c := g.FontsByZone()["bar"]; c {
		t.Error("bar: la scelta tolta c'è ancora")
	}
}
