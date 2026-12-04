// run.go — Core:WM, Guido Cauli <guido.cauli@gmail.com>
//
// Esecuzione degli scenari con host dell'inventario, attese e il ricordo
// delle finestre aperte, che «Termina» chiude e «Passa a» sostituisce.
// Licenza GPL-3.0

package scenarios

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"time"

	"corewm/internal/i18n"
)

// Win: una finestra di ION (id e app_id).
type Win struct {
	ID  uint64 `json:"id"`
	App string `json:"app"`
}

// Target: un host dell'inventario come serve a uno scenario.
type Target struct {
	Name, Address, Protocol, URL string
	Port                         int
}

// Env: quello che serve per eseguire uno scenario (sostituibile nei test).
type Env struct {
	// Command manda un comando a ION (comp.Command).
	Command func(cmd string, fields map[string]any) error
	// Windows: le finestre aperte (nil: non si ricordano né si aspettano).
	Windows func() ([]Win, error)
	// Hosts risolve "nome", "group:NOME" o "env:AMBIENTE".
	Hosts func(sel string) ([]Target, error)
	// Reachable dice se l'host risponde (porta TCP) entro il tempo dato.
	Reachable func(t Target, timeout time.Duration) bool
	// Ctl: il comando corewmctl; Terminal: l'app_id del terminale (per il
	// posto delle finestre SSH).
	Ctl, Terminal string
	// Pause dopo ogni finestra lanciata; Sleep (time.Sleep di serie).
	Pause time.Duration
	Sleep func(time.Duration)
	// Warn riceve gli avvisi (host che non risponde, finestra mai comparsa).
	Warn func(string)
}

// tempi di serie delle attese
const (
	waitWindow = 10 * time.Second
	waitHost   = 30 * time.Second
	waitEnd    = 4 * time.Second
)

func (e *Env) sleep(d time.Duration) {
	if e.Sleep != nil {
		e.Sleep(d)
	} else {
		time.Sleep(d)
	}
}

func (e *Env) warn(f string, a ...any) {
	if e.Warn != nil {
		e.Warn(fmt.Sprintf(f, a...))
	}
}

func (e *Env) ids() map[uint64]bool {
	m := map[uint64]bool{}
	if e.Windows == nil {
		return m
	}
	l, _ := e.Windows()
	for _, w := range l {
		m[w.ID] = true
	}
	return m
}

// nuove: le finestre non presenti in prima (dell'app, se data)
func (e *Env) nuove(prima map[uint64]bool, app string) []Win {
	if e.Windows == nil {
		return nil
	}
	l, _ := e.Windows()
	var out []Win
	for _, w := range l {
		if !prima[w.ID] && (app == "" || strings.EqualFold(w.App, app)) {
			out = append(out, w)
		}
	}
	return out
}

func durata(s float64, serie time.Duration) time.Duration {
	if s > 0 {
		return time.Duration(s * float64(time.Second))
	}
	return serie
}

// lancio: un comando con il posto della sua finestra
type lancio struct{ command, app string }

// hostCommand: il comando che apre un host (SSH nel terminale, il resto
// con il suo URL) e l'app della finestra per il posto.
func (e *Env) hostCommand(t Target) lancio {
	ctl := e.Ctl
	if ctl == "" {
		ctl = "corewmctl"
	}
	switch {
	case t.Protocol == "" || t.Protocol == "ssh":
		return lancio{quote(ctl) + " ssh " + quote(t.Name), e.Terminal}
	case t.Protocol == "sftp" && !strings.Contains(t.Address, "://"):
		return lancio{quote(ctl) + " sftp " + quote(t.Name), "corewm-file"}
	case t.URL != "":
		return lancio{quote(ctl) + " open " + quote(t.URL), ""}
	}
	return lancio{}
}

// quote: un argomento per sh
func quote(s string) string {
	if s != "" && strings.IndexFunc(s, func(r rune) bool {
		return !(r == '-' || r == '_' || r == '.' || r == '/' || r == ':' || r == '@' || r == '=' ||
			(r >= '0' && r <= '9') || (r >= 'a' && r <= 'z') || (r >= 'A' && r <= 'Z'))
	}) < 0 {
		return s
	}
	return "'" + strings.ReplaceAll(s, "'", `'\''`) + "'"
}

// RunWith esegue lo scenario e restituisce le finestre che ha aperto.
func RunWith(s Scenario, e Env) ([]Win, error) {
	inizio := e.ids()
	lanciate := 0
	for i, p := range s.Steps {
		space := 0
		if w := strings.TrimSpace(p.Workspace); w != "" {
			n, err := strconv.Atoi(w)
			if err != nil || n < 1 || n > 99 {
				return nil, i18n.E("scenarios.invalid_workspace", i+1)
			}
			space = n
			if err := e.Command("go", map[string]any{"number": n}); err != nil {
				return nil, err
			}
		}
		wait := strings.TrimSpace(p.Wait)
		var lanci []lancio
		if sel := strings.TrimSpace(p.Host); sel != "" {
			if e.Hosts == nil {
				return nil, i18n.Errorf("step %d: no host inventory", i+1)
			}
			targets, err := e.Hosts(sel)
			if err != nil {
				return nil, err
			}
			if len(targets) == 0 {
				e.warn("step %d: no host for %q", i+1, sel)
			}
			if wait == "host" && e.Reachable != nil {
				fine := time.Now().Add(durata(p.Seconds, waitHost))
				for _, t := range targets {
					for !e.Reachable(t, 2*time.Second) {
						if time.Now().After(fine) {
							e.warn("%s: no answer", t.Name)
							break
						}
						e.sleep(time.Second)
					}
				}
			}
			for _, t := range targets {
				l := e.hostCommand(t)
				if p.App != "" {
					l.app = p.App
				}
				if l.command != "" {
					lanci = append(lanci, l)
				}
			}
		} else if c := strings.TrimSpace(p.Exec); c != "" {
			lanci = append(lanci, lancio{c, strings.TrimSpace(p.App)})
		}
		if wait == "seconds" {
			e.sleep(durata(p.Seconds, time.Second))
		}
		for _, l := range lanci {
			prima := e.ids()
			// il posto (monitor, fluttuante…) per la finestra che sta per aprirsi
			if rule := strings.TrimSpace(p.Placement); l.app != "" && (rule != "" || space != 0) {
				if space != 0 {
					rule = strings.TrimSuffix("workspace="+strconv.Itoa(space)+", "+rule, ", ")
				}
				if err := e.Command("place", map[string]any{"app": l.app, "rule": rule}); err != nil {
					return nil, err
				}
			}
			if err := e.Command("exec", map[string]any{"command": l.command}); err != nil {
				return nil, err
			}
			lanciate++
			if wait == "window" && e.Windows != nil {
				fine := time.Now().Add(durata(p.Seconds, waitWindow))
				for len(e.nuove(prima, l.app)) == 0 {
					if time.Now().After(fine) {
						e.warn("step %d: no window from %s", i+1, l.command)
						break
					}
					e.sleep(150 * time.Millisecond)
				}
			} else if e.Pause > 0 {
				e.sleep(e.Pause)
			}
		}
	}
	// le finestre dello scenario: quelle comparse da quando è partito
	if e.Windows == nil {
		return nil, nil
	}
	fine := time.Now().Add(waitEnd)
	nuove := e.nuove(inizio, "")
	for len(nuove) < lanciate && time.Now().Before(fine) {
		e.sleep(200 * time.Millisecond)
		nuove = e.nuove(inizio, "")
	}
	return nuove, nil
}

// ------------------------------------------------- scenari in esecuzione

// Running: le finestre aperte da uno scenario in questa sessione di ION
// (Session distingue le sessioni: gli id ripartono da capo).
type Running struct {
	Session string    `json:"session"`
	Started time.Time `json:"started"`
	Windows []Win     `json:"windows"`
}

// StatePath: il file degli scenari in esecuzione.
func StatePath() string {
	d := os.Getenv("XDG_STATE_HOME")
	if d == "" {
		h, _ := os.UserHomeDir()
		d = filepath.Join(h, ".local", "state")
	}
	return filepath.Join(d, "corewm", "scenarios-running.json")
}

// LoadRunning: gli scenari in esecuzione nella sessione data (gli altri
// sono di sessioni finite e si ignorano).
func LoadRunning(path, session string) map[string]Running {
	out := map[string]Running{}
	b, err := os.ReadFile(path)
	if err != nil {
		return out
	}
	var all map[string]Running
	if json.Unmarshal(b, &all) != nil {
		return out
	}
	for k, r := range all {
		if r.Session == session {
			out[k] = r
		}
	}
	return out
}

// SaveRunning scrive gli scenari in esecuzione (solo quelli della sessione).
func SaveRunning(path string, m map[string]Running) error {
	if err := os.MkdirAll(filepath.Dir(path), 0o700); err != nil {
		return err
	}
	b, _ := json.MarshalIndent(m, "", "  ")
	tmp := path + ".nuovo"
	if err := os.WriteFile(tmp, b, 0o600); err != nil {
		return err
	}
	return os.Rename(tmp, path)
}

// Alive: le finestre ancora aperte di uno scenario (stesso id e stessa app).
func Alive(r Running, open []Win) []Win {
	byID := map[uint64]string{}
	for _, w := range open {
		byID[w.ID] = w.App
	}
	var out []Win
	for _, w := range r.Windows {
		if app, ok := byID[w.ID]; ok && strings.EqualFold(app, w.App) {
			out = append(out, w)
		}
	}
	return out
}

// ErrNotRunning: lo scenario non ha finestre aperte in questa sessione.
var ErrNotRunning = errors.New("not running")
