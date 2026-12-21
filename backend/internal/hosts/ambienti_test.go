// Core:WM — Guido Cauli <guido.cauli@gmail.com>
package hosts

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

const fileAmbienti = `[environment.lab]
label = "Laboratorio"
color = "#00ff88"

[host.pve-01]
address = "10.0.0.1"
environment = "produzione"

[host.lab-01]
environment = "lab"

[host.dev-01]
environment = "dev"
`

func TestAmbienti(t *testing.T) {
	d := t.TempDir()
	os.WriteFile(filepath.Join(d, "hosts.toml"), []byte(fileAmbienti), 0o644)
	inv, err := Load(d)
	if err != nil {
		t.Fatal(err)
	}
	l := inv.Environments()
	nomi := []string{}
	for _, e := range l {
		nomi = append(nomi, e.Name)
	}
	// di serie prima, poi in ordine; "produzione" tradotto in production
	if strings.Join(nomi, " ") != "production test dev lab" {
		t.Fatalf("%v", nomi)
	}
	if l[0].Hosts != 1 || !l[0].Builtin || l[2].Declared || !l[3].Declared || l[3].Origin != "primary" {
		t.Fatalf("%+v", l)
	}
	h := inv.Resolve("lab-01")
	if h.EnvColor != "#00ff88" || h.EnvLabel != "Laboratorio" || !h.EnvHighlight || h.EnvConfirm {
		t.Fatalf("%+v", h)
	}
	// conferma per la produzione, ambiente nuovo, colore non valido
	if err := inv.SetEnv("production", "confirm", "on"); err != nil {
		t.Fatal(err)
	}
	if err := inv.SetEnv("staging", "color", "rosso"); err == nil {
		t.Fatal("colore non valido accettato")
	}
	if err := inv.SetEnv("no spazi", "", ""); err == nil {
		t.Fatal("nome non valido accettato")
	}
	inv, _ = Load(d)
	if !inv.Resolve("pve-01").EnvConfirm {
		t.Fatal("conferma")
	}
	// rinomina: dev è solo usato in hosts.toml → modifica locale
	if err := inv.RenameEnv("dev", "sviluppo"); err != nil {
		t.Fatal(err)
	}
	inv, _ = Load(d)
	if inv.Resolve("dev-01").Environment != "sviluppo" {
		t.Fatal("rinomina")
	}
	if err := inv.RenameEnv("lab", "x"); err == nil {
		t.Fatal("lab è in hosts.toml: non si rinomina da qui")
	}
	if err := inv.RenameEnv("production", "prod"); err == nil {
		t.Fatal("production si rinomina")
	}
	if err := inv.RenameEnv("sviluppo", "test"); err == nil {
		t.Fatal("rinomina su un ambiente che esiste")
	}
	// elimina: con host senza destinazione no; con --move sì; con --none
	inv.SetEnv("sviluppo", "label", "Dev")
	inv, _ = Load(d)
	if err := inv.DeleteEnv("sviluppo", "", false); err == nil {
		t.Fatal("eliminato con host che lo usano")
	}
	if err := inv.DeleteEnv("sviluppo", "test", true); err != nil {
		t.Fatal(err)
	}
	inv, _ = Load(d)
	if inv.Resolve("dev-01").Environment != "test" {
		t.Fatal("spostamento")
	}
	for _, e := range inv.Environments() {
		if e.Name == "sviluppo" {
			t.Fatal("sviluppo ancora negli ambienti")
		}
	}
	inv.SetEnv("vuoto", "", "")
	inv, _ = Load(d)
	if err := inv.DeleteEnv("vuoto", "", false); err != nil {
		t.Fatal(err)
	}
	if err := inv.DeleteEnv("test", "", true); err == nil {
		t.Fatal("test eliminato")
	}
	// spostare a nessuno un host di hosts.toml: valore vuoto esplicito
	inv, _ = Load(d)
	inv.SetEnv("lab2", "", "")
	inv.Set("lab-01", "environment", "lab2")
	inv, _ = Load(d)
	if err := inv.DeleteEnv("lab2", "", true); err != nil {
		t.Fatal(err)
	}
	inv, _ = Load(d)
	if e := inv.Resolve("lab-01").Environment; e != "" {
		t.Fatalf("lab-01: %q", e)
	}
}
