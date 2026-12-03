// Core:WM — Guido Cauli <guido.cauli@gmail.com>
package themes

import (
	"os"
	"path/filepath"
	"testing"
)

func TestLuminance(t *testing.T) {
	if l := Luminance("#000000"); l != 0 {
		t.Fatalf("nero: %v", l)
	}
	if l := Luminance("#ffffff"); l < 0.999 {
		t.Fatalf("bianco: %v", l)
	}
	if Luminance("#fff") != -1 || Luminance("zz") != -1 {
		t.Fatal("colori non validi")
	}
}

func TestBuiltinSchemes(t *testing.T) {
	dir := t.TempDir()
	expectedItems := map[string]string{"next": Dark, "ambra": Dark, "contrasto": Dark, "chiaro": Light}
	for name, scheme := range expectedItems {
		tm, err := Load(dir, name)
		if err != nil {
			t.Fatal(err)
		}
		if tm.Scheme != scheme {
			t.Errorf("%s: schema %q, atteso %q", name, tm.Scheme, scheme)
		}
	}
}

func TestDetectionWithoutDeclaration(t *testing.T) {
	dir := t.TempDir()
	// un tema dell'utente chiaro che non dichiara lo schema: non deve ereditare "scuro" da next
	os.WriteFile(filepath.Join(dir, "carta.toml"), []byte("nome = \"carta\"\n[colori]\nfondo = \"#fafafa\"\n"), 0o644)
	tm, err := Load(dir, "carta")
	if err != nil {
		t.Fatal(err)
	}
	if tm.Scheme != Light || tm.Twin != "" {
		t.Fatalf("schema %q gemello %q", tm.Scheme, tm.Twin)
	}
	os.WriteFile(filepath.Join(dir, "notte.toml"), []byte("nome = \"notte\"\nschema = \"dark\"\n[colori]\nfondo = \"#fafafa\"\n"), 0o644)
	tm, _ = Load(dir, "notte")
	if tm.Scheme != Dark {
		t.Fatalf("lo schema dichiarato deve vincere: %q", tm.Scheme)
	}
}

func TestForScheme(t *testing.T) {
	dir := t.TempDir()
	next, _ := Load(dir, "next")
	if n, _ := ForScheme(dir, next, Light); n != "chiaro" {
		t.Fatalf("gemello di next: %q", n)
	}
	if n, _ := ForScheme(dir, next, Dark); n != "next" {
		t.Fatalf("già scuro: %q", n)
	}
	light, _ := Load(dir, "chiaro")
	if n, _ := ForScheme(dir, light, Dark); n != "next" {
		t.Fatalf("gemello di chiaro: %q", n)
	}
	if _, err := ForScheme(dir, next, "grigio"); err == nil {
		t.Fatal("schema non valido accettato")
	}
	// tema utente senza gemello: si ripiega su next / chiaro
	os.WriteFile(filepath.Join(dir, "carta.toml"), []byte("nome = \"carta\"\n[colori]\nfondo = \"#fafafa\"\n"), 0o644)
	paper, _ := Load(dir, "carta")
	if n, _ := ForScheme(dir, paper, Dark); n != "next" {
		t.Fatalf("ripiego scuro: %q", n)
	}
}

func TestPrimarySecondaryInTheme(t *testing.T) {
	dir := t.TempDir()
	os.WriteFile(filepath.Join(dir, "verde.toml"), []byte(`nome = "verde"
titolo = "Verde"
[colori]
primario = "#39ff88"
secondario = "#ffb000"
pannello = "#102010"
`), 0o644)
	tm, err := Load(dir, "verde")
	if err != nil {
		t.Fatal(err)
	}
	c := tm.Colors
	if c.Accent != "#39ff88" || c.Test != "#39ff88" || c.Critical != "#ffb000" || c.Production != "#ffb000" {
		t.Fatalf("primario e secondario non applicati: %+v", c)
	}
	if c.Panel != "#102010" {
		t.Fatalf("il colore scritto nel tema deve vincere: %s", c.Panel)
	}
	// ricavati dal primario sul fondo di Next: verdastri, non i ciano di Next
	if c.InactiveLine == "#1f3242" || c.Text == "#d8f6ff" {
		t.Fatalf("colori non ricavati: %+v", c)
	}
	if c.Maintenance != "#ffb020" {
		t.Fatalf("manutenzione non dipende dai colori principali: %s", c.Maintenance)
	}
	// un tema senza primario resta com'è
	n, _ := Load(dir, "next")
	if n.Colors.Accent != "#19f0ff" || n.Colors.Panel != "#0f2a36" || n.Colors.Primary != "" {
		t.Fatalf("next cambiato: %+v", n.Colors)
	}
}

func TestCustomize(t *testing.T) {
	dir := t.TempDir()
	for _, name := range []string{"next", "chiaro"} {
		tm, _ := Load(dir, name)
		first := tm.Colors
		Customize(&tm, "#ff5a1f", "")
		c := tm.Colors
		if c.Accent != "#ff5a1f" || c.Primary != "#ff5a1f" || c.Critical != first.Critical {
			t.Fatalf("%s: %+v", name, c)
		}
		if c.Panel == first.Panel || c.Background != first.Background {
			t.Fatalf("%s: pannello da ricalcolare, fondo da lasciare: %+v", name, c)
		}
		// lo schema non cambia: il testo resta leggibile sul fondo
		if (Luminance(c.Text) > Luminance(c.Background)) != (name == "next") {
			t.Fatalf("%s: testo %s su fondo %s", name, c.Text, c.Background)
		}
	}
	tm, _ := Load(dir, "next")
	first := tm.Colors
	Customize(&tm, "rosso", "#12345")
	if tm.Colors != first {
		t.Fatal("colori non validi applicati")
	}
}

func TestSaveAndDelete(t *testing.T) {
	dir := t.TempDir()
	tm, _ := Load(dir, "next")
	Customize(&tm, "#39ff88", "#ffb000")
	if err := Save(dir, "next", "Next", tm); err == nil {
		t.Fatal("un tema di serie non si sovrascrive")
	}
	if err := Save(dir, NameFrom("Verde Notte è!"), "Verde Notte è!", tm); err != nil {
		t.Fatal(err)
	}
	s, err := Load(dir, "verde-notte-e")
	if err != nil {
		t.Fatal(err)
	}
	if !s.User || s.Title != "Verde Notte è!" || s.Colors.Accent != "#39ff88" || s.Colors.Critical != "#ffb000" || s.Colors.Panel != tm.Colors.Panel {
		t.Fatalf("tema salvato diverso: %+v", s)
	}
	if s.Scheme != Dark || s.Shapes.Bevel != tm.Shapes.Bevel {
		t.Fatalf("schema o forme persi: %+v", s)
	}
	if n, _ := Load(dir, "next"); n.User {
		t.Fatal("next non è dell'utente")
	}
	if err := Delete(dir, "verde-notte-e"); err != nil {
		t.Fatal(err)
	}
	if _, err := Load(dir, "verde-notte-e"); err == nil {
		t.Fatal("tema non eliminato")
	}
	if Delete(dir, "next") == nil {
		t.Fatal("eliminato un tema di serie")
	}
	if NameFrom("  ") != "" || NameFrom("Ciano/Magenta 2") != "ciano-magenta-2" {
		t.Fatalf("NomeDa: %q", NameFrom("Ciano/Magenta 2"))
	}
}

func TestOverride(t *testing.T) {
	tm, _ := Load(t.TempDir(), "next")
	Customize(&tm, "#39ff88", "")
	Override(&tm, map[string]string{"pannello": "#102030", "testo": "#FFEEDD", "ignoto": "#000000", "critico": "rosso"})
	c := tm.Colors
	if c.Panel != "#102030" || c.Text != "#ffeedd" || c.Accent != "#39ff88" || c.Critical != "#ff2bd6" {
		t.Fatalf("%+v", c)
	}
	// un fondo chiaro cambia lo schema
	Override(&tm, map[string]string{"fondo": "#f0f0f0"})
	if tm.Scheme != Light {
		t.Fatalf("schema: %s", tm.Scheme)
	}
}
