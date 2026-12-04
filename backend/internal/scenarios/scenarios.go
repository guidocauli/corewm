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
package scenarios

import (
	"errors"
	"io/fs"
	"os"
	"strconv"
	"strings"
	"time"

	"corewm/internal/compat"
	"corewm/internal/i18n"

	"github.com/BurntSushi/toml"
)

// Passo è un'azione: passa a uno spazio di lavoro e/o lancia un comando.
type Step struct {
	Workspace string `toml:"workspace" json:"workspace"`
	Exec      string `toml:"exec" json:"exec"`
	// Layout: campo dei vecchi scenari per Sway, accettato e ignorato.
	Layout string `toml:"layout,omitempty" json:"layout,omitempty"`
	// App e Posto: la prossima finestra di App si apre con le regole di
	// Posto ("monitor=DP-1, fluttuante, larghezza=0.5, massimizzata").
	App       string `toml:"app,omitempty" json:"app,omitempty"`
	Placement string `toml:"placement,omitempty" json:"placement,omitempty"`
	// Host: un host dell'inventario, "group:NOME" o "env:AMBIENTE": una
	// finestra per host (SSH nel terminale, gli altri protocolli con il loro
	// URL); Exec allora non serve.
	Host string `toml:"host,omitempty" json:"host,omitempty"`
	// Wait: "window" aspetta la finestra del passo, "host" che gli host del
	// passo rispondano (prima di aprirli), "seconds" una pausa; Seconds è la
	// pausa o il tempo massimo di attesa (0 = quello di serie).
	Wait    string  `toml:"wait,omitempty" json:"wait,omitempty"`
	Seconds float64 `toml:"seconds,omitempty" json:"seconds,omitempty"`
}

// Scenario è un insieme ordinato di passi.
type Scenario struct {
	Name        string `toml:"name" json:"name"`
	Description string `toml:"description" json:"description"`
	Steps       []Step `toml:"step" json:"steps"`
	// Autostart: si apre all'inizio della sessione; Shortcut: una
	// combinazione ("Mod+Alt+1") che lo apre; Output: si apre quando si
	// collega quel monitor (nome di ION, "DP-1").
	Autostart bool   `toml:"autostart,omitempty" json:"autostart"`
	Shortcut  string `toml:"shortcut,omitempty" json:"shortcut"`
	Output    string `toml:"output,omitempty" json:"output"`
	// Locale: salvato da Core:WM (scenari.local.toml): si può eliminare.
	Local bool `toml:"-" json:"local"`
}

type file struct {
	Scenarios []Scenario `toml:"scenario"`
}

// Carica legge gli scenari da path. File mancante = nessuno scenario.
func Load(path string) ([]Scenario, error) {
	var f file
	if _, err := compat.DecodeFile(path, Schema, &f); err != nil {
		if errors.Is(err, fs.ErrNotExist) {
			return []Scenario{}, nil
		}
		return nil, err
	}
	if f.Scenarios == nil {
		f.Scenarios = []Scenario{}
	}
	return f.Scenarios, nil
}

// CaricaTutti: gli scenari di scenari.toml (scritti a mano) e poi quelli di
// scenari.local.toml (salvati da Core:WM), che vincono a parità di nome.
func LoadAll(mainOne, locale string) ([]Scenario, error) {
	l, err := Load(mainOne)
	if err != nil {
		return nil, err
	}
	loc, err := Load(locale)
	if err != nil {
		return nil, err
	}
	for _, s := range loc {
		s.Local = true
		foundIt := false
		for i := range l {
			if strings.EqualFold(l[i].Name, s.Name) {
				l[i] = s
				foundIt = true
			}
		}
		if !foundIt {
			l = append(l, s)
		}
	}
	return l, nil
}

// Trova cerca uno scenario per nome (senza distinzione maiuscole).
func Find(listing []Scenario, name string) (Scenario, bool) {
	for _, s := range listing {
		if strings.EqualFold(s.Name, name) {
			return s, true
		}
	}
	return Scenario{}, false
}

// Azione è un passo pronto per corewm-ion: spazio di lavoro (0 = quello
// corrente) e comando da lanciare (vuoto = nessuno).
type Action struct {
	Space     int
	Command   string
	App       string
	Placement string
}

// Azioni controlla lo scenario e lo traduce in azioni, una per passo.
// Il campo layout dei vecchi scenari per Sway è accettato e ignorato: ION
// dispone le tessere sempre allo stesso modo.
func Actions(s Scenario) ([]Action, error) {
	var out []Action
	for i, p := range s.Steps {
		a := Action{Command: strings.TrimSpace(p.Exec), App: strings.TrimSpace(p.App), Placement: strings.TrimSpace(p.Placement)}
		if w := strings.TrimSpace(p.Workspace); w != "" {
			n, err := strconv.Atoi(w)
			if err != nil || n < 1 || n > 99 {
				return nil, i18n.E("scenarios.invalid_workspace", i+1)
			}
			a.Space = n
		}
		if a.Space != 0 || a.Command != "" {
			out = append(out, a)
		}
	}
	return out, nil
}

// Esegui manda i passi al compositore uno dopo l'altra, con una breve
// pausa perché ogni finestra si apra nello spazio giusto. comando è
// comp.Comando (sostituibile nei test). Senza inventario né elenco delle
// finestre: per gli host e le attese c'è RunWith.
func Run(s Scenario, pause time.Duration, command func(string, map[string]any) error) error {
	_, err := RunWith(s, Env{Command: command, Pause: pause})
	return err
}

// Finestra: quello che serve di una finestra aperta per rifarla.
type Window struct {
	App, Title, Monitor      string
	Space                    int
	Floating, Maximized, Min bool
}

// DaFinestre fa uno scenario dalle finestre aperte: per ogni finestra il
// suo spazio, il comando per riaprirla (dato da comando, "" = si salta) e il
// posto (monitor, fluttuante, massimizzata).
func FromWindows(name, description string, windows []Window, command func(Window) string) Scenario {
	s := Scenario{Name: name, Description: description}
	for _, f := range windows {
		if f.Min {
			continue
		}
		exec := command(f)
		if exec == "" {
			continue
		}
		var spot []string
		if f.Monitor != "" {
			spot = append(spot, "monitor="+f.Monitor)
		}
		if f.Floating {
			spot = append(spot, "floating")
		}
		if f.Maximized {
			spot = append(spot, "maximized")
		}
		p := Step{Exec: exec, App: f.App, Placement: strings.Join(spot, ", ")}
		if f.Space > 0 {
			p.Workspace = strconv.Itoa(f.Space)
		}
		s.Steps = append(s.Steps, p)
	}
	return s
}

// Salva aggiunge (o sostituisce, per nome) uno scenario in path.
func Save(path string, s Scenario) error {
	var f file
	if _, err := compat.DecodeFile(path, Schema, &f); err != nil && !errors.Is(err, fs.ErrNotExist) {
		return err
	}
	replaced := false
	for i := range f.Scenarios {
		if strings.EqualFold(f.Scenarios[i].Name, s.Name) {
			f.Scenarios[i] = s
			replaced = true
		}
	}
	if !replaced {
		f.Scenarios = append(f.Scenarios, s)
	}
	var b strings.Builder
	b.WriteString("# Core:WM scenarios: prepared workspaces (corewmctl scenario NAME).\n")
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
var ErrNotLocal = i18n.Errorf("not local")

// Elimina toglie uno scenario salvato da Core:WM (file locale).
func Delete(path, name string) error {
	var f file
	if _, err := compat.DecodeFile(path, Schema, &f); err != nil {
		if errors.Is(err, fs.ErrNotExist) {
			return ErrNotLocal
		}
		return err
	}
	rest := f.Scenarios[:0]
	for _, s := range f.Scenarios {
		if !strings.EqualFold(s.Name, name) {
			rest = append(rest, s)
		}
	}
	if len(rest) == len(f.Scenarios) {
		return ErrNotLocal
	}
	f.Scenarios = rest
	var b strings.Builder
	b.WriteString("# Core:WM scenarios: prepared workspaces (corewmctl scenario NAME).\n")
	if err := toml.NewEncoder(&b).Encode(f); err != nil {
		return err
	}
	tmp := path + ".nuovo"
	if err := os.WriteFile(tmp, []byte(b.String()), 0o644); err != nil {
		return err
	}
	return os.Rename(tmp, path)
}

// Schema: scenari delle versioni precedenti (chiavi e regole in italiano).
var Schema = &compat.Schema{Children: map[string]*compat.Schema{
	"scenario": {Children: map[string]*compat.Schema{
		"step": {Children: map[string]*compat.Schema{"placement": {Fn: compat.Rule}}},
	}},
}}
