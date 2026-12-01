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
