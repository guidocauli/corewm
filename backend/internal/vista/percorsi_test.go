package vista

import (
	"image"
	"image/color"
	"image/png"
	"os"
	"path/filepath"
	"testing"
	"time"
)

func TestDataLocale(t *testing.T) {
	time.Local = time.FixedZone("CET", 3600)
	for in, out := range map[string]string{
		"2026-12-24T17:36:00Z":     "2026-12-24 18:36",
		"2026-12-24T17:36:00+01":   "2026-12-24 17:36",
		"2026-12-24T17:36:00+0100": "2026-12-24T17:36:00+0100",
		"ieri":                     "ieri",
	} {
		if v := dataLocale(in); v != out {
			t.Errorf("%s: %s, atteso %s", in, v, out)
		}
	}
}

// la copia locale: contenuto uguale, estensione tenuta, rifatta se il file cambia
func TestCopiaLocale(t *testing.T) {
	t.Setenv("XDG_CACHE_HOME", t.TempDir())
	t.Setenv("HOME", t.TempDir())
	f := filepath.Join(t.TempDir(), "Foto è #1 100%.JPG")
	for i, c := range []string{"uno", "due, più lungo"} {
		os.WriteFile(f, []byte(c), 0o600)
		d := time.Now().Add(time.Duration(i) * time.Hour)
		os.Chtimes(f, d, d)
		p, err := CopiaLocale(f)
		if err != nil {
			t.Fatal(err)
		}
		if b, _ := os.ReadFile(p); string(b) != c || filepath.Ext(p) != ".jpg" {
			t.Fatalf("%s: %q", p, b)
		}
	}
	if _, err := CopiaLocale(f + "x"); err == nil {
		t.Fatal("un file che non c'è")
	}
}

func TestTaglia(t *testing.T) {
	f := filepath.Join(t.TempDir(), "a.png")
	im := image.NewNRGBA(image.Rect(0, 0, 12, 9))
	im.Set(9, 7, color.NRGBA{255, 0, 0, 255})
	o, _ := os.Create(f)
	png.Encode(o, im)
	o.Close()
	// largo diversamente dall'atteso: non si tocca
	if w, ok, err := Taglia(f, 10, 8, 20); w != 12 || ok || err != nil {
		t.Fatal(w, ok, err)
	}
	if w, ok, err := Taglia(f, 10, 8, 12); w != 12 || !ok || err != nil {
		t.Fatal(w, ok, err)
	}
	r, _ := os.Open(f)
	defer r.Close()
	g, err := png.Decode(r)
	if err != nil || g.Bounds().Dx() != 10 || g.Bounds().Dy() != 8 {
		t.Fatal(err, g.Bounds())
	}
	if c, _, _, _ := g.At(9, 7).RGBA(); c != 0xffff {
		t.Fatal("pixel spostato")
	}
}
