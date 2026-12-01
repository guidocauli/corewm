// Package scenari: spazi di lavoro già disposti, aperti con un comando.
//
// Formato di scenari.toml:
//
//	[[scenario]]
//	nome = "Incidente cluster"
//	descrizione = "Terminali sui nodi, log e dashboard"
//
//	[[scenario.passo]]
//	workspace = "2"
//	exec = "foot -T root@pve-01 -e ssh root@pve-01"
//
// Core:WM — Guido Cauli <guido.cauli@gmail.com>
// Licenza GPL-3.0
package scenari

import (
	"corewm/internal/i18n"
	"errors"
	"fmt"
	"io/fs"
	"os/exec"
	"strings"
	"time"

	"github.com/BurntSushi/toml"
)

// Passo è un'azione: passa a uno spazio di lavoro e/o lancia un comando.
type Passo struct {
	Workspace string `toml:"workspace" json:"workspace"`
	Exec      string `toml:"exec" json:"exec"`
	// Layout opzionale per sway prima del lancio: splith, splitv, tabbed, stacking.
	Layout string `toml:"layout" json:"layout"`
}

// Scenario è un insieme ordinato di passi.
type Scenario struct {
	Nome        string  `toml:"nome" json:"nome"`
	Descrizione string  `toml:"descrizione" json:"descrizione"`
	Passi       []Passo `toml:"passo" json:"passi"`
}

type file struct {
	Scenari []Scenario `toml:"scenario"`
}

// Carica legge gli scenari da path. File mancante = nessuno scenario.
func Carica(path string) ([]Scenario, error) {
	var f file
	if _, err := toml.DecodeFile(path, &f); err != nil {
		if errors.Is(err, fs.ErrNotExist) {
			return []Scenario{}, nil
		}
		return nil, err
	}
	if f.Scenari == nil {
		f.Scenari = []Scenario{}
	}
	return f.Scenari, nil
}

// Trova cerca uno scenario per nome (senza distinzione maiuscole).
func Trova(lista []Scenario, nome string) (Scenario, bool) {
	for _, s := range lista {
		if strings.EqualFold(s.Nome, nome) {
			return s, true
		}
	}
	return Scenario{}, false
}

var layoutValidi = map[string]bool{"splith": true, "splitv": true, "tabbed": true, "stacking": true}

// Comandi traduce uno scenario in comandi swaymsg, uno per passo.
func Comandi(s Scenario) ([]string, error) {
	var out []string
	for i, p := range s.Passi {
		var parti []string
		if p.Workspace != "" {
			if strings.ContainsAny(p.Workspace, ";,\"") {
				return nil, i18n.E("scenari.workspace_non_valido", i+1)
			}
			parti = append(parti, "workspace "+p.Workspace)
		}
		if p.Layout != "" {
			if !layoutValidi[p.Layout] {
				return nil, i18n.E("scenari.layout_non_valido", i+1, p.Layout)
			}
			parti = append(parti, "layout "+p.Layout)
		}
		if p.Exec != "" {
			if strings.Contains(p.Exec, ";") {
				return nil, i18n.E("scenari.exec_punto_virgola", i+1)
			}
			parti = append(parti, "exec "+p.Exec)
		}
		if len(parti) > 0 {
			out = append(out, strings.Join(parti, "; "))
		}
	}
	return out, nil
}

// Esegui manda i comandi a sway uno dopo l'altro, con una breve pausa
// perché ogni finestra si apra nello spazio giusto.
func Esegui(s Scenario, pausa time.Duration) error {
	cmds, err := Comandi(s)
	if err != nil {
		return err
	}
	for _, c := range cmds {
		if out, err := exec.Command("swaymsg", c).CombinedOutput(); err != nil {
			return fmt.Errorf("swaymsg %q: %v: %s", c, err, strings.TrimSpace(string(out)))
		}
		time.Sleep(pausa)
	}
	return nil
}
