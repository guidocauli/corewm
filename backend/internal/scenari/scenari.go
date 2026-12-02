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
	"os"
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
	Layout string `toml:"layout,omitempty" json:"layout,omitempty"`
	// App e Posto: la prossima finestra di App si apre con le regole di
	// Posto ("monitor=DP-1, fluttuante, larghezza=0.5, massimizzata").
	App   string `toml:"app,omitempty" json:"app,omitempty"`
	Posto string `toml:"posto,omitempty" json:"posto,omitempty"`
}

// Scenario è un insieme ordinato di passi.
type Scenario struct {
	Nome        string  `toml:"nome" json:"nome"`
	Descrizione string  `toml:"descrizione" json:"descrizione"`
	Passi       []Passo `toml:"passo" json:"passi"`
	// Locale: salvato da Core:WM (scenari.local.toml): si può eliminare.
	Locale bool `toml:"-" json:"locale"`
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

// CaricaTutti: gli scenari di scenari.toml (scritti a mano) e poi quelli di
// scenari.local.toml (salvati da Core:WM), che vincono a parità di nome.
func CaricaTutti(principale, locale string) ([]Scenario, error) {
	l, err := Carica(principale)
	if err != nil {
		return nil, err
	}
	loc, err := Carica(locale)
	if err != nil {
		return nil, err
	}
	for _, s := range loc {
		s.Locale = true
		trovato := false
		for i := range l {
			if strings.EqualFold(l[i].Nome, s.Nome) {
				l[i] = s
				trovato = true
			}
		}
		if !trovato {
			l = append(l, s)
		}
	}
	return l, nil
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
	App     string
	Posto   string
}

// Azioni controlla lo scenario e lo traduce in azioni, una per passo.
// Il campo layout dei vecchi scenari per Sway è accettato e ignorato: ION
// dispone le tessere sempre allo stesso modo.
func Azioni(s Scenario) ([]Azione, error) {
	var out []Azione
	for i, p := range s.Passi {
		a := Azione{Comando: strings.TrimSpace(p.Exec), App: strings.TrimSpace(p.App), Posto: strings.TrimSpace(p.Posto)}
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
			if err := comando("go", map[string]any{"number": a.Spazio}); err != nil {
				return err
			}
		}
		if a.Comando != "" {
			// il posto (monitor, fluttuante…) per la finestra che sta per aprirsi
			if a.App != "" && a.Posto != "" {
				regola := a.Posto
				if a.Spazio != 0 {
					regola = "spazio=" + strconv.Itoa(a.Spazio) + ", " + regola
				}
				if err := comando("place", map[string]any{"app": a.App, "rule": regola}); err != nil {
					return err
				}
			}
			if err := comando("exec", map[string]any{"command": a.Comando}); err != nil {
				return err
			}
			time.Sleep(pausa)
		}
	}
	return nil
}

// Finestra: quello che serve di una finestra aperta per rifarla.
type Finestra struct {
	App, Titolo, Monitor          string
	Spazio                        int
	Fluttuante, Massimizzata, Min bool
}

// DaFinestre fa uno scenario dalle finestre aperte: per ogni finestra il
// suo spazio, il comando per riaprirla (dato da comando, "" = si salta) e il
// posto (monitor, fluttuante, massimizzata).
func DaFinestre(nome, descrizione string, finestre []Finestra, comando func(Finestra) string) Scenario {
	s := Scenario{Nome: nome, Descrizione: descrizione}
	for _, f := range finestre {
		if f.Min {
			continue
		}
		exec := comando(f)
		if exec == "" {
			continue
		}
		var posto []string
		if f.Monitor != "" {
			posto = append(posto, "monitor="+f.Monitor)
		}
		if f.Fluttuante {
			posto = append(posto, "fluttuante")
		}
		if f.Massimizzata {
			posto = append(posto, "massimizzata")
		}
		p := Passo{Exec: exec, App: f.App, Posto: strings.Join(posto, ", ")}
		if f.Spazio > 0 {
			p.Workspace = strconv.Itoa(f.Spazio)
		}
		s.Passi = append(s.Passi, p)
	}
	return s
}

// Salva aggiunge (o sostituisce, per nome) uno scenario in path.
func Salva(path string, s Scenario) error {
	var f file
	if _, err := toml.DecodeFile(path, &f); err != nil && !errors.Is(err, fs.ErrNotExist) {
		return err
	}
	sostituito := false
	for i := range f.Scenari {
		if strings.EqualFold(f.Scenari[i].Nome, s.Nome) {
			f.Scenari[i] = s
			sostituito = true
		}
	}
	if !sostituito {
		f.Scenari = append(f.Scenari, s)
	}
	var b strings.Builder
	b.WriteString("# Scenari di Core:WM: spazi di lavoro già disposti (corewmctl scenario NOME).\n")
	if err := toml.NewEncoder(&b).Encode(f); err != nil {
		return err
	}
	tmp := path + ".nuovo"
	if err := os.WriteFile(tmp, []byte(b.String()), 0o644); err != nil {
		return err
	}
	return os.Rename(tmp, path)
}

// ErrNonLocale: lo scenario è scritto a mano in scenari.toml (o non esiste
// tra quelli salvati da Core:WM): Core:WM non lo tocca.
var ErrNonLocale = errors.New("non locale")

// Elimina toglie uno scenario salvato da Core:WM (file locale).
func Elimina(path, nome string) error {
	var f file
	if _, err := toml.DecodeFile(path, &f); err != nil {
		if errors.Is(err, fs.ErrNotExist) {
			return ErrNonLocale
		}
		return err
	}
	resto := f.Scenari[:0]
	for _, s := range f.Scenari {
		if !strings.EqualFold(s.Nome, nome) {
			resto = append(resto, s)
		}
	}
	if len(resto) == len(f.Scenari) {
		return ErrNonLocale
	}
	f.Scenari = resto
	var b strings.Builder
	b.WriteString("# Scenari di Core:WM: spazi di lavoro già disposti (corewmctl scenario NOME).\n")
	if err := toml.NewEncoder(&b).Encode(f); err != nil {
		return err
	}
	tmp := path + ".nuovo"
	if err := os.WriteFile(tmp, []byte(b.String()), 0o644); err != nil {
		return err
	}
	return os.Rename(tmp, path)
}
