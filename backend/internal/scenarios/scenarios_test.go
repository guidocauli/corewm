package scenarios

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestCommands(t *testing.T) {
	d := t.TempDir()
	p := filepath.Join(d, "scenarios.toml")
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
	l, err := Load(p)
	if err != nil {
		t.Fatal(err)
	}
	s, ok := Find(l, "incidente CLUSTER")
	if !ok {
		t.Fatal("scenario non trovato")
	}
	az, err := Actions(s)
	if err != nil {
		t.Fatal(err)
	}
	if len(az) != 2 || az[0] != (Action{Space: 2, Command: "foot -e ssh pve-01"}) || az[1] != (Action{Command: "foot -e ssh pve-02"}) {
		t.Fatalf("azioni errate: %+v", az)
	}
	var done []string
	fake := func(cmd string, fields map[string]any) error {
		done = append(done, fmt.Sprint(cmd, " ", fields))
		return nil
	}
	if err := Run(s, 0, fake); err != nil {
		t.Fatal(err)
	}
	if strings.Join(done, "|") != "go map[number:2]|exec map[command:foot -e ssh pve-01]|exec map[command:foot -e ssh pve-02]" {
		t.Fatalf("comandi al compositore: %q", done)
	}
	s.Steps[0].Workspace = "due"
	if _, err := Actions(s); err == nil {
		t.Fatal("spazio non numerico accettato")
	}
	if l, err := Load(filepath.Join(d, "manca.toml")); err != nil || len(l) != 0 {
		t.Fatal("file mancante non gestito")
	}
}

func TestFromWindowsAndSave(t *testing.T) {
	f := []Window{
		{App: "foot", Title: "root@pve-01: ~", Space: 2, Monitor: "DP-1"},
		{App: "firefox", Title: "Proxmox", Space: 3, Monitor: "HDMI-A-1", Maximized: true},
		{App: "pavucontrol", Space: 1, Floating: true},
		{App: "hidden", Space: 1, Min: true},
		{App: "unknown", Space: 1},
	}
	s := FromWindows("Lavoro", "salvato", f, func(x Window) string {
		switch x.App {
		case "foot":
			return "corewmctl ssh pve-01"
		case "unknown":
			return ""
		}
		return "corewmctl launch " + x.App
	})
	if len(s.Steps) != 3 {
		t.Fatalf("passi: %+v", s.Steps)
	}
	if s.Steps[1].Placement != "monitor=HDMI-A-1, maximized" || s.Steps[1].Workspace != "3" {
		t.Errorf("passo 2: %+v", s.Steps[1])
	}
	path := t.TempDir() + "/scenari.toml"
	if err := Save(path, s); err != nil {
		t.Fatal(err)
	}
	s.Description = "di nuovo"
	if err := Save(path, s); err != nil {
		t.Fatal(err)
	}
	l, err := Load(path)
	if err != nil || len(l) != 1 || l[0].Description != "di nuovo" || len(l[0].Steps) != 3 {
		t.Fatalf("riletto: %+v %v", l, err)
	}
	var done []string
	Run(l[0], 0, func(cmd string, fields map[string]any) error {
		done = append(done, fmt.Sprint(cmd, " ", fields))
		return nil
	})
	if len(done) != 9 || !strings.Contains(done[1], "place map[app:foot rule:workspace=2, monitor=DP-1]") {
		t.Errorf("comandi: %q", done)
	}
}

func TestLoadAll(t *testing.T) {
	d := t.TempDir()
	os.WriteFile(d+"/a.toml", []byte("# a mano\n[[scenario]]\nnome = \"Uno\"\ndescrizione = \"vecchio\"\n[[scenario]]\nnome = \"Due\"\n"), 0o644)
	Save(d+"/b.toml", Scenario{Name: "uno", Description: "salvato"})
	Save(d+"/b.toml", Scenario{Name: "Tre"})
	l, err := LoadAll(d+"/a.toml", d+"/b.toml")
	if err != nil || len(l) != 3 || l[0].Description != "salvato" || l[2].Name != "Tre" {
		t.Fatalf("%+v %v", l, err)
	}
	b, _ := os.ReadFile(d + "/a.toml")
	if !strings.Contains(string(b), "# a mano") {
		t.Error("scenari.toml toccato")
	}
}

func TestDeleteLocal(t *testing.T) {
	dir := t.TempDir()
	loc := filepath.Join(dir, "scenarios.local.toml")
	pri := filepath.Join(dir, "scenarios.toml")
	os.WriteFile(pri, []byte("[[scenario]]\nnome = \"mano\"\n"), 0o644)
	if err := Save(loc, Scenario{Name: "uno"}); err != nil {
		t.Fatal(err)
	}
	_ = Save(loc, Scenario{Name: "due"})
	l, _ := LoadAll(pri, loc)
	if len(l) != 3 || l[0].Local || !l[1].Local {
		t.Fatalf("%+v", l)
	}
	if err := Delete(loc, "UNO"); err != nil {
		t.Fatal(err)
	}
	if err := Delete(loc, "mano"); err != ErrNotLocal {
		t.Fatalf("scenario scritto a mano: %v", err)
	}
	l, _ = LoadAll(pri, loc)
	if len(l) != 2 || l[1].Name != "due" {
		t.Fatalf("%+v", l)
	}
}
