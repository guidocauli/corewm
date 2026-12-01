package scenari

import (
	"os"
	"path/filepath"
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
	c, err := Comandi(s)
	if err != nil {
		t.Fatal(err)
	}
	if len(c) != 2 || c[0] != "workspace 2; layout tabbed; exec foot -e ssh pve-01" || c[1] != "exec foot -e ssh pve-02" {
		t.Fatalf("comandi errati: %q", c)
	}
	s.Passi[1].Exec = "foot; exit"
	if _, err := Comandi(s); err == nil {
		t.Fatal("';' in exec accettato")
	}
	if l, err := Carica(filepath.Join(d, "manca.toml")); err != nil || len(l) != 0 {
		t.Fatal("file mancante non gestito")
	}
}
