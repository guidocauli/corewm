// Core:WM — Guido Cauli <guido.cauli@gmail.com>

package search

import (
	"context"
	"os"
	"path/filepath"
	"testing"
)

func TestSearch(t *testing.T) {
	home := t.TempDir()
	t.Setenv("HOME", home)
	t.Setenv("XDG_DATA_HOME", filepath.Join(home, ".local", "share"))
	t.Setenv("PATH", filepath.Join(home, "bin"))
	for _, d := range []string{"Documenti/Progetti", "node_modules/x", ".nascosta", "bin"} {
		os.MkdirAll(filepath.Join(home, d), 0o755)
	}
	scrivi := func(p, c string) { os.WriteFile(filepath.Join(home, p), []byte(c), 0o644) }
	scrivi("Documenti/relazione-finale.odt", "x")
	scrivi("Documenti/Progetti/relazione.txt", "riga uno\nriga due\n")
	scrivi("node_modules/x/relazione.js", "x")
	scrivi(".nascosta/relazione.txt", "x")
	scrivi("bin/relazionatore", "#!/bin/sh\n")
	os.Chmod(filepath.Join(home, "bin/relazionatore"), 0o755)

	r := Search(context.Background(), "relazione", 10)
	if len(r.Files) != 2 {
		t.Fatalf("%s: %+v", r.Source, r.Files)
	}
	// il nome esatto (senza estensione) prima
	if r.Files[0].Name != "relazione.txt" {
		t.Errorf("ordine: %+v", r.Files)
	}
	if r := Search(context.Background(), "relazione finale", 10); len(r.Files) != 1 || r.Files[0].Name != "relazione-finale.odt" {
		t.Errorf("due parole: %+v", r.Files)
	}
	if r := Search(context.Background(), "progetti relazione", 10); len(r.Files) != 1 {
		t.Errorf("parola nel percorso: %+v", r.Files)
	}
	if c := Commands("relaz", 5); len(c) != 1 || c[0] != "relazionatore" {
		t.Errorf("comandi: %v", c)
	}
	p, err := PreviewOf(filepath.Join(home, "Documenti/Progetti/relazione.txt"))
	if err != nil || p.Text == "" || p.Mime != "text/plain" {
		t.Errorf("anteprima: %+v %v", p, err)
	}
	p, _ = PreviewOf(filepath.Join(home, "Documenti"))
	if !p.IsDir || p.Count != 2 {
		t.Errorf("cartella: %+v", p)
	}
}
