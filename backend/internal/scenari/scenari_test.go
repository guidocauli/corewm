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
	if len(az) != 2 || az[0] != (Azione{Spazio: 2, Comando: "foot -e ssh pve-01"}) || az[1] != (Azione{Comando: "foot -e ssh pve-02"}) {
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
	if strings.Join(fatti, "|") != "go map[number:2]|exec map[command:foot -e ssh pve-01]|exec map[command:foot -e ssh pve-02]" {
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

func TestDaFinestreESalva(t *testing.T) {
	f := []Finestra{
		{App: "foot", Titolo: "root@pve-01: ~", Spazio: 2, Monitor: "DP-1"},
		{App: "firefox", Titolo: "Proxmox", Spazio: 3, Monitor: "HDMI-A-1", Massimizzata: true},
		{App: "pavucontrol", Spazio: 1, Fluttuante: true},
		{App: "nascosta", Spazio: 1, Min: true},
		{App: "ignota", Spazio: 1},
	}
	s := DaFinestre("Lavoro", "salvato", f, func(x Finestra) string {
		switch x.App {
		case "foot":
			return "corewmctl ssh pve-01"
		case "ignota":
			return ""
		}
		return "corewmctl launch " + x.App
	})
	if len(s.Passi) != 3 {
		t.Fatalf("passi: %+v", s.Passi)
	}
	if s.Passi[1].Posto != "monitor=HDMI-A-1, massimizzata" || s.Passi[1].Workspace != "3" {
		t.Errorf("passo 2: %+v", s.Passi[1])
	}
	path := t.TempDir() + "/scenari.toml"
	if err := Salva(path, s); err != nil {
		t.Fatal(err)
	}
	s.Descrizione = "di nuovo"
	if err := Salva(path, s); err != nil {
		t.Fatal(err)
	}
	l, err := Carica(path)
	if err != nil || len(l) != 1 || l[0].Descrizione != "di nuovo" || len(l[0].Passi) != 3 {
		t.Fatalf("riletto: %+v %v", l, err)
	}
	var fatti []string
	Esegui(l[0], 0, func(cmd string, campi map[string]any) error {
		fatti = append(fatti, fmt.Sprint(cmd, " ", campi))
		return nil
	})
	if len(fatti) != 9 || !strings.Contains(fatti[1], "place map[app:foot rule:spazio=2, monitor=DP-1]") {
		t.Errorf("comandi: %q", fatti)
	}
}

func TestCaricaTutti(t *testing.T) {
	d := t.TempDir()
	os.WriteFile(d+"/a.toml", []byte("# a mano\n[[scenario]]\nnome = \"Uno\"\ndescrizione = \"vecchio\"\n[[scenario]]\nnome = \"Due\"\n"), 0o644)
	Salva(d+"/b.toml", Scenario{Nome: "uno", Descrizione: "salvato"})
	Salva(d+"/b.toml", Scenario{Nome: "Tre"})
	l, err := CaricaTutti(d+"/a.toml", d+"/b.toml")
	if err != nil || len(l) != 3 || l[0].Descrizione != "salvato" || l[2].Nome != "Tre" {
		t.Fatalf("%+v %v", l, err)
	}
	b, _ := os.ReadFile(d + "/a.toml")
	if !strings.Contains(string(b), "# a mano") {
		t.Error("scenari.toml toccato")
	}
}

func TestEliminaLocale(t *testing.T) {
	dir := t.TempDir()
	loc := filepath.Join(dir, "scenari.local.toml")
	pri := filepath.Join(dir, "scenari.toml")
	os.WriteFile(pri, []byte("[[scenario]]\nnome = \"mano\"\n"), 0o644)
	if err := Salva(loc, Scenario{Nome: "uno"}); err != nil {
		t.Fatal(err)
	}
	_ = Salva(loc, Scenario{Nome: "due"})
	l, _ := CaricaTutti(pri, loc)
	if len(l) != 3 || l[0].Locale || !l[1].Locale {
		t.Fatalf("%+v", l)
	}
	if err := Elimina(loc, "UNO"); err != nil {
		t.Fatal(err)
	}
	if err := Elimina(loc, "mano"); err != ErrNonLocale {
		t.Fatalf("scenario scritto a mano: %v", err)
	}
	l, _ = CaricaTutti(pri, loc)
	if len(l) != 2 || l[1].Nome != "due" {
		t.Fatalf("%+v", l)
	}
}
