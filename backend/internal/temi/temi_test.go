// Core:WM — Guido Cauli <guido.cauli@gmail.com>
package temi

import (
	"os"
	"path/filepath"
	"testing"
)

func TestLuminanza(t *testing.T) {
	if l := Luminanza("#000000"); l != 0 {
		t.Fatalf("nero: %v", l)
	}
	if l := Luminanza("#ffffff"); l < 0.999 {
		t.Fatalf("bianco: %v", l)
	}
	if Luminanza("#fff") != -1 || Luminanza("zz") != -1 {
		t.Fatal("colori non validi")
	}
}

func TestSchemiDiSerie(t *testing.T) {
	dir := t.TempDir()
	attesi := map[string]string{"next": Scuro, "ambra": Scuro, "contrasto": Scuro, "chiaro": Chiaro}
	for nome, schema := range attesi {
		tm, err := Carica(dir, nome)
		if err != nil {
			t.Fatal(err)
		}
		if tm.Schema != schema {
			t.Errorf("%s: schema %q, atteso %q", nome, tm.Schema, schema)
		}
	}
}

func TestRiconoscimentoSenzaDichiarazione(t *testing.T) {
	dir := t.TempDir()
	// un tema dell'utente chiaro che non dichiara lo schema: non deve ereditare "scuro" da next
	os.WriteFile(filepath.Join(dir, "carta.toml"), []byte("nome = \"carta\"\n[colori]\nfondo = \"#fafafa\"\n"), 0o644)
	tm, err := Carica(dir, "carta")
	if err != nil {
		t.Fatal(err)
	}
	if tm.Schema != Chiaro || tm.Gemello != "" {
		t.Fatalf("schema %q gemello %q", tm.Schema, tm.Gemello)
	}
	os.WriteFile(filepath.Join(dir, "notte.toml"), []byte("nome = \"notte\"\nschema = \"dark\"\n[colori]\nfondo = \"#fafafa\"\n"), 0o644)
	tm, _ = Carica(dir, "notte")
	if tm.Schema != Scuro {
		t.Fatalf("lo schema dichiarato deve vincere: %q", tm.Schema)
	}
}

func TestPerSchema(t *testing.T) {
	dir := t.TempDir()
	next, _ := Carica(dir, "next")
	if n, _ := PerSchema(dir, next, Chiaro); n != "chiaro" {
		t.Fatalf("gemello di next: %q", n)
	}
	if n, _ := PerSchema(dir, next, Scuro); n != "next" {
		t.Fatalf("già scuro: %q", n)
	}
	chiaro, _ := Carica(dir, "chiaro")
	if n, _ := PerSchema(dir, chiaro, Scuro); n != "next" {
		t.Fatalf("gemello di chiaro: %q", n)
	}
	if _, err := PerSchema(dir, next, "grigio"); err == nil {
		t.Fatal("schema non valido accettato")
	}
	// tema utente senza gemello: si ripiega su next / chiaro
	os.WriteFile(filepath.Join(dir, "carta.toml"), []byte("nome = \"carta\"\n[colori]\nfondo = \"#fafafa\"\n"), 0o644)
	carta, _ := Carica(dir, "carta")
	if n, _ := PerSchema(dir, carta, Scuro); n != "next" {
		t.Fatalf("ripiego scuro: %q", n)
	}
}

func TestPrimarioSecondarioNelTema(t *testing.T) {
	dir := t.TempDir()
	os.WriteFile(filepath.Join(dir, "verde.toml"), []byte(`nome = "verde"
titolo = "Verde"
[colori]
primario = "#39ff88"
secondario = "#ffb000"
pannello = "#102010"
`), 0o644)
	tm, err := Carica(dir, "verde")
	if err != nil {
		t.Fatal(err)
	}
	c := tm.Colori
	if c.Accento != "#39ff88" || c.Test != "#39ff88" || c.Critico != "#ffb000" || c.Produzione != "#ffb000" {
		t.Fatalf("primario e secondario non applicati: %+v", c)
	}
	if c.Pannello != "#102010" {
		t.Fatalf("il colore scritto nel tema deve vincere: %s", c.Pannello)
	}
	// ricavati dal primario sul fondo di Next: verdastri, non i ciano di Next
	if c.LineaInattiva == "#1f3242" || c.Testo == "#d8f6ff" {
		t.Fatalf("colori non ricavati: %+v", c)
	}
	if c.Manutenzione != "#ffb020" {
		t.Fatalf("manutenzione non dipende dai colori principali: %s", c.Manutenzione)
	}
	// un tema senza primario resta com'è
	n, _ := Carica(dir, "next")
	if n.Colori.Accento != "#19f0ff" || n.Colori.Pannello != "#0f2a36" || n.Colori.Primario != "" {
		t.Fatalf("next cambiato: %+v", n.Colori)
	}
}

func TestPersonalizza(t *testing.T) {
	dir := t.TempDir()
	for _, nome := range []string{"next", "chiaro"} {
		tm, _ := Carica(dir, nome)
		prima := tm.Colori
		Personalizza(&tm, "#ff5a1f", "")
		c := tm.Colori
		if c.Accento != "#ff5a1f" || c.Primario != "#ff5a1f" || c.Critico != prima.Critico {
			t.Fatalf("%s: %+v", nome, c)
		}
		if c.Pannello == prima.Pannello || c.Fondo != prima.Fondo {
			t.Fatalf("%s: pannello da ricalcolare, fondo da lasciare: %+v", nome, c)
		}
		// lo schema non cambia: il testo resta leggibile sul fondo
		if (Luminanza(c.Testo) > Luminanza(c.Fondo)) != (nome == "next") {
			t.Fatalf("%s: testo %s su fondo %s", nome, c.Testo, c.Fondo)
		}
	}
	tm, _ := Carica(dir, "next")
	prima := tm.Colori
	Personalizza(&tm, "rosso", "#12345")
	if tm.Colori != prima {
		t.Fatal("colori non validi applicati")
	}
}

func TestSalvaEElimina(t *testing.T) {
	dir := t.TempDir()
	tm, _ := Carica(dir, "next")
	Personalizza(&tm, "#39ff88", "#ffb000")
	if err := Salva(dir, "next", "Next", tm); err == nil {
		t.Fatal("un tema di serie non si sovrascrive")
	}
	if err := Salva(dir, NomeDa("Verde Notte è!"), "Verde Notte è!", tm); err != nil {
		t.Fatal(err)
	}
	s, err := Carica(dir, "verde-notte-e")
	if err != nil {
		t.Fatal(err)
	}
	if !s.Utente || s.Titolo != "Verde Notte è!" || s.Colori.Accento != "#39ff88" || s.Colori.Critico != "#ffb000" || s.Colori.Pannello != tm.Colori.Pannello {
		t.Fatalf("tema salvato diverso: %+v", s)
	}
	if s.Schema != Scuro || s.Forme.Smusso != tm.Forme.Smusso {
		t.Fatalf("schema o forme persi: %+v", s)
	}
	if n, _ := Carica(dir, "next"); n.Utente {
		t.Fatal("next non è dell'utente")
	}
	if err := Elimina(dir, "verde-notte-e"); err != nil {
		t.Fatal(err)
	}
	if _, err := Carica(dir, "verde-notte-e"); err == nil {
		t.Fatal("tema non eliminato")
	}
	if Elimina(dir, "next") == nil {
		t.Fatal("eliminato un tema di serie")
	}
	if NomeDa("  ") != "" || NomeDa("Ciano/Magenta 2") != "ciano-magenta-2" {
		t.Fatalf("NomeDa: %q", NomeDa("Ciano/Magenta 2"))
	}
}

func TestSovrascrivi(t *testing.T) {
	tm, _ := Carica(t.TempDir(), "next")
	Personalizza(&tm, "#39ff88", "")
	Sovrascrivi(&tm, map[string]string{"pannello": "#102030", "testo": "#FFEEDD", "ignoto": "#000000", "critico": "rosso"})
	c := tm.Colori
	if c.Pannello != "#102030" || c.Testo != "#ffeedd" || c.Accento != "#39ff88" || c.Critico != "#ff2bd6" {
		t.Fatalf("%+v", c)
	}
	// un fondo chiaro cambia lo schema
	Sovrascrivi(&tm, map[string]string{"fondo": "#f0f0f0"})
	if tm.Schema != Chiaro {
		t.Fatalf("schema: %s", tm.Schema)
	}
}
