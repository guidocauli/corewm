// multi.go — corewmctl — Guido Cauli <guido.cauli@gmail.com>
//
// multi BERSAGLI -- COMANDO: lo stesso comando su più host in parallelo.

package main

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"syscall"
	"time"

	"corewm/internal/compat"
	"corewm/internal/i18n"

	"corewm/internal/comp"
	"corewm/internal/config"
	"corewm/internal/desktop"
	"corewm/internal/hosts"
	"corewm/internal/multi"
	"corewm/internal/scenarios"
	"corewm/internal/ssh"
	"corewm/internal/status"
	"corewm/internal/tunnel"
)

func cmdMulti(dir string, args []string) error {
	parallel, limit := 8, 60*time.Second
	var rest []string
	for i := 0; i < len(args); i++ {
		a := args[i]
		switch {
		case a == "--":
			rest = append(rest, args[i:]...)
			i = len(args)
		case a == "--parallel" && i+1 < len(args):
			n, err := strconv.Atoi(args[i+1])
			if err != nil || n < 1 || n > 64 {
				return i18n.Errorf("--parallel from 1 to 64")
			}
			parallel = n
			i++
		case a == "--timeout" && i+1 < len(args):
			n, err := strconv.Atoi(args[i+1])
			if err != nil || n < 1 || n > 3600 {
				return i18n.Errorf("--timeout from 1 to 3600 seconds")
			}
			limit = time.Duration(n) * time.Second
			i++
		default:
			rest = append(rest, a)
		}
	}
	// BERSAGLI [--] COMANDO...
	if len(rest) < 2 {
		return i18n.Errorf("multi TARGETS -- COMMAND")
	}
	choice := rest[0]
	words := rest[1:]
	if len(words) > 0 && words[0] == "--" {
		words = words[1:]
	}
	command := strings.TrimSpace(strings.Join(words, " "))
	if command == "" {
		return i18n.Errorf("multi TARGETS -- COMMAND: command missing")
	}
	g, err := config.Load()
	if err != nil {
		return err
	}
	inv, err := hosts.Load(dir)
	if err != nil {
		return err
	}
	items := multi.Targets(inv, choice)
	if len(items) == 0 {
		return i18n.Errorf("no host for %q", choice)
	}
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt)
	defer stop()

	enc := json.NewEncoder(os.Stdout)
	if jsonOut {
		// prima riga: gli host scelti, così la shell li mostra subito
		enc.Encode(map[string]any{"host": names(items), "command": command})
	}
	wide := 0
	for _, h := range items {
		wide = max(wide, len(h.Name))
	}
	failed := 0
	multi.Run(ctx, items, g.SSH, command, parallel, limit, func(e multi.Event) {
		if e.End && e.Code != 0 {
			failed++
		}
		if jsonOut {
			enc.Encode(e)
			return
		}
		pre := fmt.Sprintf("%-*s │ ", wide, e.Host)
		switch {
		case e.End && e.Code == 0:
			fmt.Printf("%s✓ (%d ms)\n", pre, e.Duration)
		case e.End:
			i18n.Printf("%s✗ code %d (%d ms)\n", pre, e.Code, e.Duration)
		case e.Error:
			fmt.Fprintf(os.Stdout, "%s! %s\n", pre, e.Row)
		default:
			fmt.Printf("%s%s\n", pre, e.Row)
		}
	})
	if !jsonOut {
		i18n.Printf("%d hosts, %d with errors\n", len(items), failed)
	}
	if failed > 0 {
		os.Exit(1)
	}
	return nil
}

func names(l []hosts.Host) []string {
	out := make([]string, len(l))
	for i, h := range l {
		out[i] = h.Name
	}
	return out
}

// hosts-status [--watch S]: se gli host rispondono (ssh, poi ping). Con
// --watch ripete ogni S secondi e scrive un JSON per riga con tutti gli stati.
func cmdHostStatus(dir string, args []string) error {
	every := 0
	for i := 0; i < len(args); i++ {
		if args[i] == "--watch" && i+1 < len(args) {
			n, err := strconv.Atoi(args[i+1])
			if err != nil || n < 15 || n > 3600 {
				return i18n.Errorf("--watch from 15 to 3600 seconds")
			}
			every = n
			i++
		}
	}
	g, err := config.Load()
	if err != nil {
		return err
	}
	defaultPort, _ := strconv.Atoi(g.SSH["port"])
	round := func() ([]status.State, error) {
		inv, err := hosts.Load(dir)
		if err != nil {
			return nil, err
		}
		var items []hosts.Host
		for _, h := range inv.List() {
			if h.Known {
				items = append(items, h)
			}
		}
		return status.Default.All(context.Background(), items, defaultPort), nil
	}
	if every == 0 {
		r, err := round()
		if err != nil {
			return err
		}
		if jsonOut {
			return printJSON(r)
		}
		for _, s := range r {
			fmt.Printf("%-20s %-13s %d ms\n", s.Host, s.State, s.Ms)
		}
		return nil
	}
	bindToParent()
	enc := json.NewEncoder(os.Stdout)
	for {
		r, err := round()
		if err == nil {
			if enc.Encode(r) != nil {
				return nil // la shell ha chiuso
			}
		}
		time.Sleep(time.Duration(every) * time.Second)
	}
}

// tunnel [list] | up NOME | down NOME | toggle NOME: i tunnel di [tunnel].
func cmdTunnel(dir string, args []string) error {
	g, err := config.Load()
	if err != nil {
		return err
	}
	if len(args) == 0 || args[0] == "list" {
		l := tunnel.List(g.Tunnel)
		if jsonOut {
			if l == nil {
				l = []tunnel.Tunnel{}
			}
			return printJSON(l)
		}
		for _, t := range l {
			state := "off"
			if t.Active {
				state = i18n.Sprintf("active (pid %d)", t.Pid)
			}
			fmt.Printf("%-16s %-12s %s %-24s %s\n", t.Name, t.Host, t.Kind, t.Spec, state)
		}
		return nil
	}
	if len(args) < 2 {
		return i18n.Errorf("tunnel up|down|toggle NAME")
	}
	v, ok := g.Tunnel[args[1]]
	if !ok {
		return i18n.Errorf("tunnel %q is not in [tunnel]", args[1])
	}
	t, err := tunnel.Read(args[1], v)
	if err != nil {
		return err
	}
	isActive := false
	for _, x := range tunnel.List(g.Tunnel) {
		if x.Name == t.Name {
			isActive = x.Active
		}
	}
	action := args[0]
	if action == "toggle" {
		action = "up"
		if isActive {
			action = "down"
		}
	}
	switch action {
	case "up":
		inv, err := hosts.Load(dir)
		if err != nil {
			return err
		}
		return tunnel.Open(t, inv.Resolve(t.Host), g.SSH)
	case "down":
		return tunnel.Close(t.Name)
	}
	return i18n.Errorf("tunnel up|down|toggle NAME")
}

// snippet [list] | run NOME [HOST]: i comandi di [snippet]; run li esegue
// in un terminale, sull'host (ssh -t) se c'è, e il terminale resta aperto.
func cmdSnippet(dir string, args []string) error {
	g, err := config.Load()
	if err != nil {
		return err
	}
	if len(args) == 0 || args[0] == "list" {
		type entry struct {
			Name    string `json:"name"`
			Command string `json:"command"`
		}
		l := []entry{}
		for n, c := range g.Snippet {
			l = append(l, entry{n, c})
		}
		sort.Slice(l, func(i, j int) bool { return l[i].Name < l[j].Name })
		if jsonOut {
			return printJSON(l)
		}
		for _, v := range l {
			fmt.Printf("%-20s %s\n", v.Name, v.Command)
		}
		return nil
	}
	if args[0] != "run" || len(args) < 2 {
		return i18n.Errorf("snippet [list] | run NAME [HOST]")
	}
	cmd, ok := g.Snippet[args[1]]
	if !ok {
		return i18n.Errorf("snippet %q is not in [snippet]", args[1])
	}
	if len(args) >= 3 && args[2] != "" {
		inv, err := hosts.Load(dir)
		if err != nil {
			return err
		}
		h := inv.Resolve(args[2])
		argv := ssh.Args(h, g.SSH)
		dest := argv[len(argv)-1]
		argv = append(argv[:len(argv)-1:len(argv)-1], "-t", dest, cmd+`; exec "${SHELL:-sh}" -l`)
		title := h.Name
		if u := h.User; u != "" {
			title = u + "@" + h.Name
		} else if u := g.SSH["user"]; u != "" {
			title = u + "@" + h.Name
		}
		t := config.TerminalWith(g.Terminal, title, argv...)
		return detached(t[0], t[1:]...)
	}
	t := config.TerminalWith(g.Terminal, args[1], "sh", "-c", cmd+`; exec "${SHELL:-sh}"`)
	return detached(t[0], t[1:]...)
}

// scenarioDaFinestre: lo stato attuale (finestre, spazi, monitor) come
// scenario. Le sessioni ssh si riaprono con "corewmctl ssh HOST", le app
// dalla loro voce .desktop; le finestre della shell si saltano.
func scenarioFromWindows(name, description string) (scenarios.Scenario, error) {
	l, err := comp.Windows()
	if err != nil {
		return scenarios.Scenario{}, err
	}
	var f []scenarios.Window
	for _, x := range l {
		if strings.HasPrefix(x.Title, "Core:WM — ") || x.App == "org.quickshell" || x.App == "" {
			continue
		}
		f = append(f, scenarios.Window{App: x.App, Title: x.Title, Monitor: x.Monitor, Space: x.Space,
			Floating: x.Floating, Maximized: x.Maximized, Min: x.Minimized})
	}
	return scenarios.FromWindows(name, description, f, reopenCommand), nil
}

func reopenCommand(f scenarios.Window) string {
	if h := hosts.FromTitle(f.Title); h != "" {
		return "corewmctl ssh " + h
	}
	if v, err := desktop.Find(f.App); err == nil && v != nil {
		return "corewmctl launch " + strings.TrimSuffix(v.ID, ".desktop")
	}
	if p, err := exec.LookPath(f.App); err == nil {
		return p
	}
	return ""
}

// fileSessione: dove si ricordano le finestre della sessione.
func sessionFile() string {
	d := os.Getenv("XDG_STATE_HOME")
	if d == "" {
		h, _ := os.UserHomeDir()
		d = filepath.Join(h, ".local", "state")
	}
	compat.Rename(filepath.Join(d, "corewm"), map[string]string{"sessione.toml": "session.toml"})
	return filepath.Join(d, "corewm", "session.toml")
}

// nextLoginFile: la scelta per il prossimo login fatta uscendo ("restore" o
// "skip"); vale una volta e precede [servizi] sessione.
func nextLoginFile() string { return filepath.Join(filepath.Dir(sessionFile()), "session-next") }

// restoreDecision: si riaprono le finestre? La scelta del prossimo login (che
// si consuma), poi [servizi] sessione; --force sempre.
func restoreDecision(service string, force bool) bool {
	b, err := os.ReadFile(nextLoginFile())
	if err == nil {
		os.Remove(nextLoginFile())
	}
	if force {
		return true
	}
	switch strings.TrimSpace(string(b)) {
	case "restore":
		return true
	case "skip":
		return false
	}
	return service == "restore"
}

// session-save [--restore|--no-restore] | session-restore [--force]: le
// finestre della sessione si ricordano (la shell lo fa ogni tanto e
// all'uscita) e si riaprono al login se [servizi] sessione = "ripristina";
// --restore e --no-restore lo decidono per il prossimo login (la scelta del
// dialogo di fine sessione), --force riapre comunque.
func cmdSession(cmd string, args []string) error {
	if err := requireION(); err != nil {
		return err
	}
	switch cmd {
	case "session-save":
		next := ""
		for _, a := range args {
			switch a {
			case "--restore":
				next = "restore"
			case "--no-restore":
				next = "skip"
			default:
				return i18n.Errorf("unknown option: %s", a)
			}
		}
		if next != "" {
			if err := os.MkdirAll(filepath.Dir(sessionFile()), 0o700); err != nil {
				return err
			}
			if err := os.WriteFile(nextLoginFile(), []byte(next+"\n"), 0o600); err != nil {
				return err
			}
		}
		s, err := scenarioFromWindows("session", time.Now().Format(time.RFC3339))
		if err != nil {
			return err
		}
		if len(s.Steps) == 0 {
			return nil // niente da ricordare: si tiene la sessione precedente
		}
		if err := os.MkdirAll(filepath.Dir(sessionFile()), 0o700); err != nil {
			return err
		}
		os.Remove(sessionFile())
		return scenarios.Save(sessionFile(), s)
	case "session-restore":
		g, err := config.Load()
		if err != nil {
			return err
		}
		force := len(args) > 0 && args[0] == "--force"
		if !restoreDecision(g.Services["session"], force) {
			return nil
		}
		l, err := scenarios.Load(sessionFile())
		if err != nil || len(l) == 0 {
			return err
		}
		// le app già aperte (avvio automatico) non si raddoppiano; le sessioni
		// ssh sì, una per finestra salvata
		opened := map[string]int{}
		if f, err := comp.Windows(); err == nil {
			for _, x := range f {
				opened[x.App]++
			}
		}
		for _, p := range l[0].Steps {
			if p.App != "" && opened[p.App] > 0 && !strings.HasPrefix(p.Exec, "corewmctl ssh ") && !terminals[strings.ToLower(p.App)] {
				opened[p.App]--
				continue
			}
			rule := p.Placement
			if p.Workspace != "" {
				rule = strings.TrimPrefix(strings.Join([]string{"workspace=" + p.Workspace, rule}, ", "), ", ")
				rule = strings.TrimSuffix(rule, ", ")
			}
			if p.App != "" && rule != "" {
				comp.Command("place", map[string]any{"app": p.App, "rule": rule, "timeout": 30})
			}
			if err := comp.Command("exec", map[string]any{"command": p.Exec}); err != nil {
				return err
			}
			time.Sleep(400 * time.Millisecond)
		}
	}
	return nil
}

// terminali: di questi se ne aprono quanti erano (non si raddoppiano le app
// a finestra unica, aperte magari dall'avvio automatico).
var terminals = map[string]bool{
	"foot": true, "footclient": true, "kitty": true, "alacritty": true, "org.wezfurlong.wezterm": true,
	"xterm": true, "org.kde.konsole": true, "konsole": true, "org.gnome.terminal": true, "gnome-terminal-server": true,
	"org.gnome.ptyxis": true, "com.mitchellh.ghostty": true, "ghostty": true, "xfce4-terminal": true, "terminator": true,
}

// legaAlGenitore: i comandi che restano accesi per la shell (fonti delle
// notifiche, stato degli host, spazi) finiscono quando finisce lei, anche se
// cade o viene riavviata senza chiuderli (niente processi orfani).
func bindToParent() {
	genitore := os.Getppid()
	syscall.Syscall(syscall.SYS_PRCTL, syscall.PR_SET_PDEATHSIG, uintptr(syscall.SIGTERM), 0)
	// il genitore potrebbe essere già morto tra l'avvio e qui (adottati da
	// init o da un subreaper come systemd --user: cambia il ppid)
	if os.Getppid() != genitore || genitore == 1 {
		os.Exit(0)
	}
}
