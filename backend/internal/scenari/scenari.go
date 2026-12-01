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
	"io/fs"
	"strconv"
	"strings"
	"time"

	"github.com/BurntSushi/toml"
)

// Passo è un'azione: passa a uno spazio di lavoro e/o lancia un comando.
type Passo struct {
	Workspace string `toml:"workspace" json:"workspace"`
	Exec      string `toml:"exec" json:"exec"`
	// Layout: campo dei vecchi scenari per Sway, accettato e ignorato.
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

// Azione è un passo pronto per corewm-ion: spazio di lavoro (0 = quello
// corrente) e comando da lanciare (vuoto = nessuno).
type Azione struct {
	Spazio  int
	Comando string
}

// Azioni controlla lo scenario e lo traduce in azioni, una per passo.
// Il campo layout dei vecchi scenari per Sway è accettato e ignorato: ION
// dispone le tessere sempre allo stesso modo.
func Azioni(s Scenario) ([]Azione, error) {
	var out []Azione
	for i, p := range s.Passi {
		a := Azione{Comando: strings.TrimSpace(p.Exec)}
		if w := strings.TrimSpace(p.Workspace); w != "" {
			n, err := strconv.Atoi(w)
			if err != nil || n < 1 || n > 99 {
				return nil, i18n.E("scenari.workspace_non_valido", i+1)
			}
			a.Spazio = n
		}
		if a.Spazio != 0 || a.Comando != "" {
			out = append(out, a)
		}
	}
	return out, nil
}

// Esegui manda le azioni al compositore una dopo l'altra, con una breve
// pausa perché ogni finestra si apra nello spazio giusto. comando è
// comp.Comando (sostituibile nei test).
func Esegui(s Scenario, pausa time.Duration, comando func(string, map[string]any) error) error {
	azioni, err := Azioni(s)
	if err != nil {
		return err
	}
	for _, a := range azioni {
		if a.Spazio != 0 {
			if err := comando("vai", map[string]any{"numero": a.Spazio}); err != nil {
				return err
			}
		}
		if a.Comando != "" {
			if err := comando("esegui", map[string]any{"comando": a.Comando}); err != nil {
				return err
			}
			time.Sleep(pausa)
		}
	}
	return nil
}
