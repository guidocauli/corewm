package scenari

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestComandi(t *testing.T) {
	d := t.TempDir()
	p := filepath.Join(d, "scenari.toml")
	os.WriteFile(p, []byte(`
[[scenario]]
nome = "Incidente cluster"

[[scenario.passo]]
workspace = "2"
layout = "tabbed"
exec = "foot -e ssh pve-01"

[[scenario.passo]]
exec = "foot -e ssh pve-02"
`), 0o644)
	l, err := Carica(p)
	if err != nil {
		t.Fatal(err)
	}
	s, ok := Trova(l, "incidente CLUSTER")
	if !ok {
		t.Fatal("scenario non trovato")
	}
	az, err := Azioni(s)
	if err != nil {
		t.Fatal(err)
	}
	if len(az) != 2 || az[0] != (Azione{2, "foot -e ssh pve-01"}) || az[1] != (Azione{0, "foot -e ssh pve-02"}) {
		t.Fatalf("azioni errate: %+v", az)
	}
	var fatti []string
	finto := func(cmd string, campi map[string]any) error {
		fatti = append(fatti, fmt.Sprint(cmd, " ", campi))
		return nil
	}
	if err := Esegui(s, 0, finto); err != nil {
		t.Fatal(err)
	}
	if strings.Join(fatti, "|") != "vai map[numero:2]|esegui map[comando:foot -e ssh pve-01]|esegui map[comando:foot -e ssh pve-02]" {
		t.Fatalf("comandi al compositore: %q", fatti)
	}
	s.Passi[0].Workspace = "due"
	if _, err := Azioni(s); err == nil {
		t.Fatal("spazio non numerico accettato")
	}
	if l, err := Carica(filepath.Join(d, "manca.toml")); err != nil || len(l) != 0 {
		t.Fatal("file mancante non gestito")
	}
}
