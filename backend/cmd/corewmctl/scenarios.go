// scenarios.go — corewmctl, Guido Cauli <guido.cauli@gmail.com>
//
// Scenari: esecuzione con host e attese, finestre ricordate (stop,
// switch), salvataggio dall'editor di Monarch, avvio al login e
// all'attacco di un monitor. Licenza GPL-3.0

package main

import (
	"encoding/json"
	"fmt"
	"net"
	"net/url"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"time"

	"corewm/internal/comp"
	"corewm/internal/config"
	"corewm/internal/hosts"
	"corewm/internal/i18n"
	"corewm/internal/scenarios"
)

func scenarioFiles() (string, string) {
	return config.Path("scenarios.toml"), config.Path("scenarios.local.toml")
}

func loadScenarios() ([]scenarios.Scenario, error) {
	a, b := scenarioFiles()
	return scenarios.LoadAll(a, b)
}

// ionSession: distingue le sessioni di ION (gli id delle finestre
// ripartono da 1): il socket e quando è stato creato.
func ionSession() string {
	s := comp.Socket()
	if st, err := os.Stat(s); err == nil {
		return s + "@" + strconv.FormatInt(st.ModTime().UnixNano(), 10)
	}
	return s
}

func openWindows() ([]scenarios.Win, error) {
	l, err := comp.Windows()
	out := make([]scenarios.Win, 0, len(l))
	for _, w := range l {
		out = append(out, scenarios.Win{ID: w.ID, App: w.App})
	}
	return out, err
}

// selectHosts: "nome", "group:NOME", "env:AMBIENTE" (anche più, con la virgola)
func selectHosts(dir string) func(string) ([]scenarios.Target, error) {
	return func(sel string) ([]scenarios.Target, error) {
		inv, err := hosts.Load(dir)
		if err != nil {
			return nil, err
		}
		var out []scenarios.Target
		add := func(h hosts.Host) {
			out = append(out, scenarios.Target{Name: h.Name, Address: h.Address, Protocol: h.Protocol, URL: h.URL, Port: h.Port})
		}
		for _, part := range strings.Split(sel, ",") {
			part = strings.TrimSpace(part)
			switch {
			case part == "":
			case strings.HasPrefix(part, "group:"):
				g := strings.TrimPrefix(part, "group:")
				for _, h := range inv.List() {
					if strings.EqualFold(h.Group, g) {
						add(h)
					}
				}
			case strings.HasPrefix(part, "env:"):
				e := strings.TrimPrefix(part, "env:")
				for _, h := range inv.List() {
					if strings.EqualFold(h.Environment, e) || strings.EqualFold(h.State, e) {
						add(h)
					}
				}
			default:
				add(inv.Resolve(part))
			}
		}
		return out, nil
	}
}

// reachable: la porta del servizio risponde (22 per SSH, quella dell'URL)
func reachable(t scenarios.Target, timeout time.Duration) bool {
	host, port := t.Address, t.Port
	if host == "" {
		host = t.Name
	}
	if t.URL != "" {
		if u, err := url.Parse(t.URL); err == nil && u.Hostname() != "" {
			host = u.Hostname()
			if p, err := strconv.Atoi(u.Port()); err == nil {
				port = p
			} else if port == 0 {
				port = map[string]int{"http": 80, "https": 443, "ftp": 21, "rdp": 3389, "vnc": 5900}[u.Scheme]
			}
		}
	}
	if i := strings.LastIndex(host, "@"); i >= 0 {
		host = host[i+1:]
	}
	if port == 0 {
		port = 22
	}
	c, err := net.DialTimeout("tcp", net.JoinHostPort(host, strconv.Itoa(port)), timeout)
	if err != nil {
		return false
	}
	c.Close()
	return true
}

// terminalApp: l'app_id del terminale di Core:WM ("foot -e" → foot)
func terminalApp(g config.General) string {
	f := strings.Fields(g.Terminal)
	if len(f) == 0 {
		return "foot"
	}
	return filepath.Base(f[0])
}

func scenarioEnv(dir string) scenarios.Env {
	g, _ := config.Load()
	ctl, err := os.Executable()
	if err != nil {
		ctl = "corewmctl"
	}
	return scenarios.Env{
		Command:   comp.Command,
		Windows:   openWindows,
		Hosts:     selectHosts(dir),
		Reachable: reachable,
		Ctl:       ctl,
		Terminal:  terminalApp(g),
		Pause:     350 * time.Millisecond,
		Warn:      func(s string) { fmt.Fprintln(os.Stderr, "corewmctl: scenario:", s) },
	}
}

// runScenario apre lo scenario e ne ricorda le finestre.
func runScenario(dir string, s scenarios.Scenario) error {
	wins, err := scenarios.RunWith(s, scenarioEnv(dir))
	if err != nil {
		return err
	}
	m := scenarios.LoadRunning(scenarios.StatePath(), ionSession())
	r := m[s.Name]
	if r.Session == "" {
		r = scenarios.Running{Session: ionSession(), Started: time.Now()}
	}
	r.Windows = append(scenarios.Alive(r, mustWindows()), wins...)
	m[s.Name] = r
	return scenarios.SaveRunning(scenarios.StatePath(), m)
}

func mustWindows() []scenarios.Win {
	l, _ := openWindows()
	return l
}

// stopScenario chiude le finestre ancora aperte dello scenario.
func stopScenario(name string) (int, error) {
	m := scenarios.LoadRunning(scenarios.StatePath(), ionSession())
	var key string
	for k := range m {
		if strings.EqualFold(k, name) {
			key = k
		}
	}
	if key == "" {
		return 0, nil
	}
	alive := scenarios.Alive(m[key], mustWindows())
	for _, w := range alive {
		if err := comp.Command("close", map[string]any{"id": w.ID}); err != nil {
			return 0, err
		}
	}
	delete(m, key)
	return len(alive), scenarios.SaveRunning(scenarios.StatePath(), m)
}

// runningCounts: per scenario, quante sue finestre sono ancora aperte.
func runningCounts() map[string]int {
	out := map[string]int{}
	if comp.Socket() == "" {
		return out
	}
	open, err := openWindows()
	if err != nil {
		return out
	}
	for k, r := range scenarios.LoadRunning(scenarios.StatePath(), ionSession()) {
		if n := len(scenarios.Alive(r, open)); n > 0 {
			out[strings.ToLower(k)] = n
		}
	}
	return out
}

// scenarioShortcuts: le combinazioni degli scenari per [shortcuts] di ION
// (quelle scritte a mano in corewm.toml vincono).
func scenarioShortcuts(g *config.General) {
	l, err := loadScenarios()
	if err != nil {
		return
	}
	ctl, err := os.Executable()
	if err != nil {
		ctl = "corewmctl"
	}
	for _, s := range l {
		k := strings.TrimSpace(s.Shortcut)
		if k == "" {
			continue
		}
		if g.Shortcuts == nil {
			g.Shortcuts = map[string]string{}
		}
		taken := false
		for have := range g.Shortcuts {
			taken = taken || strings.EqualFold(have, k)
		}
		if !taken {
			g.Shortcuts[k] = shQuote(ctl) + " scenario " + shQuote(s.Name)
		}
	}
}

func shQuote(s string) string { return "'" + strings.ReplaceAll(s, "'", `'\''`) + "'" }

// cmdScenari: i comandi degli scenari.
func cmdScenarios(dir, cmd string, args []string) error {
	switch cmd {
	case "scenarios":
		l, err := loadScenarios()
		if err != nil {
			return err
		}
		// con le finestre ancora aperte di ognuno (0 = non in esecuzione)
		counts := runningCounts()
		type row struct {
			scenarios.Scenario
			Running int `json:"running"`
		}
		out := make([]row, 0, len(l))
		for _, s := range l {
			out = append(out, row{s, counts[strings.ToLower(s.Name)]})
		}
		return printJSON(out)

	case "scenario", "scenario-switch":
		if err := atLeast(args, 1, cmd+" NAME"); err != nil {
			return err
		}
		l, err := loadScenarios()
		if err != nil {
			return err
		}
		name := strings.Join(args, " ")
		s, ok := scenarios.Find(l, name)
		if !ok {
			return i18n.E("cli.scenario_not_found", name)
		}
		if err := requireION(); err != nil {
			return err
		}
		if cmd == "scenario-switch" {
			// prima si chiudono gli altri scenari aperti
			for k := range scenarios.LoadRunning(scenarios.StatePath(), ionSession()) {
				if !strings.EqualFold(k, s.Name) {
					if _, err := stopScenario(k); err != nil {
						return err
					}
				}
			}
		}
		return runScenario(dir, s)

	case "scenario-stop":
		if err := atLeast(args, 1, "scenario-stop NAME"); err != nil {
			return err
		}
		if err := requireION(); err != nil {
			return err
		}
		n, err := stopScenario(strings.Join(args, " "))
		if err != nil {
			return err
		}
		if jsonOut {
			return printJSON(map[string]int{"closed": n})
		}
		i18n.Printf("%d windows closed\n", n)
		return nil

	case "scenario-put":
		// scenario-put JSON [VECCHIO_NOME]: lo scenario dall'editor, in
		// scenarios.local.toml (rinominato: il vecchio si toglie)
		if err := atLeast(args, 1, "scenario-put JSON [OLD_NAME]"); err != nil {
			return err
		}
		var s scenarios.Scenario
		if err := json.Unmarshal([]byte(args[0]), &s); err != nil {
			return i18n.Errorf("invalid scenario: %v", err)
		}
		s.Name = strings.TrimSpace(s.Name)
		if s.Name == "" {
			return i18n.Errorf("the scenario needs a name")
		}
		if _, err := scenarios.Actions(s); err != nil {
			return err
		}
		for i := range s.Steps {
			switch s.Steps[i].Wait {
			case "", "window", "host", "seconds":
			default:
				return i18n.Errorf("step %d: unknown wait %q", i+1, s.Steps[i].Wait)
			}
		}
		_, local := scenarioFiles()
		if len(args) > 1 && !strings.EqualFold(args[1], s.Name) {
			_ = scenarios.Delete(local, args[1])
		}
		if err := scenarios.Save(local, s); err != nil {
			return err
		}
		l, err := loadScenarios()
		if err != nil {
			return err
		}
		return printJSON(l)

	case "scenario-autostart", "scenario-output":
		// all'inizio della sessione / quando si collega il monitor NOME
		l, err := loadScenarios()
		if err != nil {
			return err
		}
		if err := requireION(); err != nil {
			return err
		}
		output := strings.Join(args, " ")
		if cmd == "scenario-output" && output == "" {
			return atLeast(args, 1, "scenario-output MONITOR")
		}
		for _, s := range l {
			if (cmd == "scenario-autostart" && s.Autostart) ||
				(cmd == "scenario-output" && s.Output != "" && strings.EqualFold(s.Output, output)) {
				if err := runScenario(dir, s); err != nil {
					fmt.Fprintln(os.Stderr, "corewmctl: scenario", s.Name+":", err)
				}
			}
		}
		return nil
	}
	return nil
}
