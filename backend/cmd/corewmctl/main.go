// corewmctl — Core:WM
// Guido Cauli <guido.cauli@gmail.com>
//
// Strumento a riga di comando di Core:WM: fornisce alla shell host, documenti
// recenti, risorse, scenari e temi in JSON, e accetta comandi dagli script.
//
// Licenza GPL-3.0
package main

import (
	"context"
	"corewm/internal/accessibilita"
	"corewm/internal/proxy"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"syscall"
	"text/tabwriter"
	"time"

	"corewm/internal/instances"
	"corewm/internal/switchuser"

	"corewm/internal/appearance"
	"corewm/internal/bridge"
	"corewm/internal/clip"
	"corewm/internal/comp"
	"corewm/internal/config"
	"corewm/internal/desktop"
	"corewm/internal/fm"
	"corewm/internal/fonts"
	"corewm/internal/hosts"
	"corewm/internal/i18n"
	"corewm/internal/portal"
	"corewm/internal/recent"
	"corewm/internal/scenarios"
	"corewm/internal/search"
	"corewm/internal/seraph"
	"corewm/internal/sources"
	"corewm/internal/stats"
	"corewm/internal/themes"
)

// (make pacchetti-test ci mette la versione di prova)
var version = "2026.12.20"

const credits = "Guido Cauli <guido.cauli@gmail.com>"

func usage() {
	fmt.Fprintf(os.Stderr, "corewmctl %s — Core:WM\n%s\n\n", version, credits)
	fmt.Fprintln(os.Stderr, i18n.T("cli.usage", strings.Join(hosts.ValidFields, ", "), strings.Join(config.EditableKeys, ", "), config.Dir()))
}

// impostaLingua sceglie la lingua: corewm.toml, poi LANG, poi inglese.
func setLanguage() {
	g, _ := config.Load()
	code := g.Language
	if code == "" {
		code = i18n.FromEnv()
	}
	i18n.Set(code, config.Path("lang"))
}

var jsonOut bool

func main() {
	// avviato da ssh come SSH_ASKPASS per un montaggio SFTP con chiave
	// protetta (Core:File): stampa la passphrase e basta
	if os.Getenv(fm.AskpassVar) == "1" {
		domanda := ""
		if len(os.Args) > 1 {
			domanda = os.Args[1]
		}
		fmt.Println(fm.RispostaAskpass(domanda))
		return
	}
	// l'identità di finestra dell'app che ci ha avviati non passa ai programmi
	// che lanciamo noi
	_ = os.Unsetenv("QS_APP_ID")
	setLanguage()
	args := os.Args[1:]
	// clip ha le sue opzioni (-h, -V…): non passano da quelle comuni
	if len(args) > 0 && args[0] == "clip" {
		me, err := os.Executable()
		if err != nil {
			me = os.Args[0]
		}
		os.Exit(clip.Main(args[1:], version, me, "clip"))
	}
	var rest []string
	for _, a := range args {
		switch a {
		case "--json", "-j":
			jsonOut = true
		case "-h", "--help", "help":
			usage()
			return
		case "--version", "-V":
			rest = append(rest, "version")
		default:
			rest = append(rest, a)
		}
	}
	if len(rest) == 0 {
		usage()
		os.Exit(2)
	}
	// anche audio --follow e fm-serve, oltre a quelli che lo fanno da sé
	if processoLegato(rest) {
		bindToParent()
	}
	if err := run(rest[0], rest[1:]); err != nil {
		var c *conflictErr
		if errors.As(err, &c) {
			// l'app è aperta in un'altra sessione: la shell chiede cosa fare
			if jsonOut {
				_ = printJSON(map[string]any{"conflict": c.c})
			} else {
				there := c.c.Processes[0].Session
				i18n.Fprintf(os.Stderr, "corewmctl: %s is already open on %s: --takeover closes it on %s and opens it on %s", c.c.Program, there, there, c.c.Here)
				if c.c.Separable {
					i18n.Fprintf(os.Stderr, ", --separate opens it on %s with a separate profile", c.c.Here)
				}
				fmt.Fprintln(os.Stderr)
			}
			os.Exit(3)
		}
		fmt.Fprintln(os.Stderr, "corewmctl:", err)
		os.Exit(1)
	}
}

// processoLegato: i comandi che restano accesi per la shell o per Core:File
// (--follow, --watch, fm-serve, notify-sources).
func processoLegato(rest []string) bool {
	switch rest[0] {
	case "fm-serve", "notify-sources", "notif-store":
		return true
	case "monarch":
		if len(rest) > 1 && (rest[1] == "du-serve" || rest[1] == "logs-serve") {
			return true
		}
	}
	for _, a := range rest[1:] {
		switch a {
		case "--follow", "--segui", "--watch":
			return true
		}
	}
	return false
}

func printJSON(v any) error {
	enc := json.NewEncoder(os.Stdout)
	if !jsonOut {
		enc.SetIndent("", "  ")
	}
	return enc.Encode(v)
}

func atLeast(args []string, n int, shape string) error {
	if len(args) < n {
		return i18n.E("cli.form", i18n.Msg(shape))
	}
	return nil
}

// schemaDa accetta light/dark oltre a chiaro/scuro.
func schemeFrom(s string) string {
	switch s {
	case "light":
		return "light"
	case "dark":
		return "dark"
	}
	return s
}

func run(cmd string, args []string) error {
	dir := config.Dir()
	// file con i nomi delle versioni precedenti (temi, tema, lingua, scenari)
	config.Migrate()
	switch cmd {
	case "version":
		if jsonOut {
			return printJSON(map[string]string{"program": "corewmctl", "version": version, "credits": credits})
		}
		fmt.Printf("corewmctl %s — Core:WM\n%s\n%s\n", version, credits, i18n.T("cli.license"))
		return nil

	case "config":
		g, err := config.Load()
		if err != nil {
			return err
		}
		// config --ion: anche le scorciatoie degli scenari (le legge ION;
		// la shell vede solo quelle di corewm.toml)
		if len(args) > 0 && args[0] == "--ion" {
			scenarioShortcuts(&g)
			// Mod+Invio: con i terminali sganciabili il terminale lo apre
			// corewmctl terminal (dentro una sessione ptscry)
			if ptyMode(g) != "off" {
				if ctl, err := os.Executable(); err == nil {
					g.Terminal = "'" + strings.ReplaceAll(ctl, "'", `'\''`) + "' terminal"
				}
			}
		}
		return printJSON(g)

	case "hosts":
		inv, err := hosts.Load(dir)
		if err != nil {
			return err
		}
		items := inv.List()
		if jsonOut {
			return printJSON(items)
		}
		w := tabwriter.NewWriter(os.Stdout, 0, 2, 2, ' ', 0)
		fmt.Fprintln(w, i18n.T("cli.hosts_header"))
		for _, h := range items {
			fmt.Fprintf(w, "%s\t%s\t%s\t%s\t%s\t%s\n", h.Name, h.Address, h.State, h.Kind, h.Group, h.Purpose)
		}
		return w.Flush()

	case "host":
		if err := atLeast(args, 1, "host NAME"); err != nil {
			return err
		}
		inv, err := hosts.Load(dir)
		if err != nil {
			return err
		}
		return printJSON(inv.Resolve(args[0]))

	case "host-set":
		if err := atLeast(args, 2, "host-set NAME FIELD [VALUE]"); err != nil {
			return err
		}
		inv, err := hosts.Load(dir)
		if err != nil {
			return err
		}
		if strings.Contains(args[1], "=") {
			// forma: host-set NOME campo=valore [campo=valore...]
			for _, pair := range args[1:] {
				k, v, _ := strings.Cut(pair, "=")
				if err := inv.Set(args[0], k, v); err != nil {
					return err
				}
			}
		} else if err := inv.Set(args[0], args[1], strings.Join(args[2:], " ")); err != nil {
			return err
		}
		inv2, err := hosts.Load(dir)
		if err != nil {
			return err
		}
		return printJSON(inv2.Resolve(args[0]))

	case "host-del":
		if err := atLeast(args, 1, "host-del NAME"); err != nil {
			return err
		}
		inv, err := hosts.Load(dir)
		if err != nil {
			return err
		}
		// --all: anche da hosts.toml (il testo dell'host, copia in hosts.toml.bak)
		if len(args) > 1 && args[1] == "--all" {
			if err := inv.DeleteEverywhere(args[0]); err != nil {
				return err
			}
			return printJSON(map[string]any{"deleted": args[0]})
		}
		localOnly := len(args) > 1 && (args[1] == "--local" || args[1] == "--locale")
		if err := inv.Delete(args[0], localOnly); err != nil {
			if errors.Is(err, hosts.ErrMain) {
				return i18n.E("hosts.defined_in_main", args[0])
			}
			return err
		}
		return printJSON(map[string]any{"deleted": args[0]})

	case "config-get":
		// il valore di una chiave, senza JSON (per gli script): icons, file.view…
		if err := atLeast(args, 1, "config-get KEY"); err != nil {
			return err
		}
		g, err := config.Load()
		if err != nil {
			return err
		}
		b, _ := json.Marshal(g)
		var m map[string]any
		_ = json.Unmarshal(b, &m)
		var v any = m
		for _, k := range strings.Split(args[0], ".") {
			t, ok := v.(map[string]any)
			if !ok {
				v = nil
				break
			}
			v = t[k]
		}
		switch x := v.(type) {
		case nil:
		case string:
			fmt.Println(x)
		default:
			b, _ := json.Marshal(x)
			fmt.Println(string(b))
		}
		return nil

	case "config-set":
		if err := atLeast(args, 1, "config-set KEY [VALUE]"); err != nil {
			return err
		}
		err := config.Set(args[0], strings.Join(args[1:], " "),
			i18n.T("cli.local_config_1"), i18n.T("cli.local_config_2"))
		if errors.Is(err, config.ErrKey) {
			return i18n.E("cli.unknown_key", args[0], strings.Join(config.EditableKeys, ", "))
		}
		if err != nil {
			return err
		}
		g, err := config.Load()
		if err != nil {
			return err
		}
		// colori del tema: ION rilegge il tema quando il file "tema" cambia
		themeColors := args[0] == "primary_color" || args[0] == "secondary_color" || strings.HasPrefix(args[0], "theme_colors.")
		if themeColors {
			_ = themes.SetActive(dir, config.Path("themes"), themes.Active(dir, g.Theme))
		}
		if strings.HasPrefix(args[0], "fonts.") {
			if err := fontsChanged(dir, g); err != nil {
				return err
			}
		}
		if args[0] == "adwaita" || args[0] == "icons" || themeColors {
			if t, err := loadTheme(g, themes.Active(dir, g.Theme)); err == nil {
				harmonize(t)
			}
		}
		// dalla riga di comando la shell non sa del cambio: la si avvisa (lei
		// usa --json e rilegge la configurazione dalla risposta)
		if !jsonOut {
			notifyShell("config", "reload")
		}
		return printJSON(g)

	case "appearance":
		// porta schema e colori del tema attivo alle app (portale, GTK, libadwaita)
		g, _ := config.Load()
		t, err := loadTheme(g, themes.Active(dir, g.Theme))
		if err != nil {
			return err
		}
		return printJSON(harmonize(t))

	case "multi":
		return cmdMulti(dir, args)
	case "hosts-status":
		return cmdHostStatus(dir, args)
	case "tunnel":
		return cmdTunnel(dir, args)
	case "snippet":
		return cmdSnippet(dir, args)
	case "terminal":
		return cmdTerm(args)
	case "envs", "env-set", "env-rename", "env-del":
		return cmdEnv(cmd, args)
	case "rexdesk":
		return cmdRexDesk(args)
	case "pty":
		return cmdPty(args)
	case "session-save", "session-restore":
		return cmdSession(cmd, args)
	case "record":
		return cmdRecord(args)
	case "qr":
		return cmdQR(args)

	case "ssh", "ssh-failed", "sftp", "ssh-copy-id", "ping", "ssh-keys", "ssh-key-new", "ssh-key-add", "ssh-agent", "ssh-agent-env", "ssh-import":
		return cmdSSH(dir, cmd, args)

	case "recent":
		// recent [N] [--app ID]: con --app solo i documenti aperti con quell'app
		n, app := 20, ""
		for i := 0; i < len(args); i++ {
			if args[i] == "--app" && i+1 < len(args) {
				app = args[i+1]
				i++
				continue
			}
			v, err := strconv.Atoi(args[i])
			if err != nil || v < 1 {
				return i18n.E("cli.invalid_number", args[i])
			}
			n = v
		}
		if app == "" {
			docs, err := recent.Read(recent.File(), n)
			if err != nil {
				return err
			}
			return printJSON(docs)
		}
		docs, err := recent.Read(recent.File(), 0)
		if err != nil {
			return err
		}
		nomi := []string{strings.ToLower(strings.TrimSuffix(app, ".desktop"))}
		if v, err := desktop.Find(app); err == nil {
			nomi = append(nomi, strings.ToLower(v.Name), recent.ExecProgram(v.Exec))
		}
		docs = recent.ForApp(docs, nomi...)
		if len(docs) > n {
			docs = docs[:n]
		}
		return printJSON(docs)

	case "stats":
		r, err := stats.Read("/", 300*time.Millisecond)
		if err != nil {
			return err
		}
		return printJSON(r)

	case "open":
		// core-open: apre file e URL con l'app predefinita, guardando se è
		// già aperta su un'altra console (vedi apri.go)
		if err := atLeast(args, 1, "open FILE|URL [--takeover|--separate]"); err != nil {
			return err
		}
		return openWith(args)

	case "term":
		if err := atLeast(args, 1, "term COMMAND..."); err != nil {
			return err
		}
		g, err := config.Load()
		if err != nil {
			return err
		}
		// "htop -d 10" passato come un solo argomento: si divide in parole
		argv := args
		if len(args) == 1 {
			argv = strings.Fields(args[0])
		}
		if len(argv) == 0 {
			return i18n.E("cli.form", i18n.Msg("term COMMAND..."))
		}
		c := config.TerminalWith(g.Terminal, argv[0], argv...)
		return detached(c[0], c[1:]...)

	case "scratch":
		// mostra il terminale rapido se esiste, altrimenti lo apre
		if err := requireION(); err != nil {
			return err
		}
		var r struct {
			Exists bool `json:"exists"`
		}
		if err := comp.Ask(map[string]any{"cmd": "scratch"}, &r); err == nil && r.Exists {
			return nil
		}
		g, err := config.Load()
		if err != nil {
			return err
		}
		c := config.AppIDWith(g.Terminal, "corewm-scratch")
		return detached(c[0], c[1:]...)

	case "window-focus":
		// window-focus --app APP: porta davanti la finestra di un'app
		if err := requireION(); err != nil {
			return err
		}
		app := flagValue(args, "--app", "")
		if app == "" {
			return atLeast(nil, 1, "window-focus --app APP")
		}
		return comp.Command("focus", map[string]any{"app": app})

	case "seraph-info":
		// per il greeter: utenti, sessioni, ultima scelta, configurazione
		info, err := seraph.Load()
		if err != nil {
			return err
		}
		return printJSON(info)

	case "seraph-greetd":
		// ponte fra il greeter e greetd: righe JSON su stdin e stdout
		return seraph.Bridge("", os.Stdin, os.Stdout)

	case "seraph-remember":
		// seraph-remember USER SESSION: l'ultima scelta del greeter
		if err := atLeast(args, 2, "seraph-remember USER SESSION"); err != nil {
			return err
		}
		return seraph.Remember(args[0], args[1])

	case "shell-ready":
		// la shell ha finito di disegnarsi: ION fa partire la dissolvenza
		// d'avvio (senza ION non c'è niente da fare)
		if !comp.Active() {
			return nil
		}
		return comp.Command("shell-ready", map[string]any{})

	case "activation-allow":
		// activation-allow --app APP: la prossima richiesta di attivazione di
		// quell'app (entro 5 s) ha il fuoco, anche in un altro spazio
		if err := requireION(); err != nil {
			return err
		}
		app := flagValue(args, "--app", "")
		if app == "" {
			return atLeast(nil, 1, "activation-allow --app APP")
		}
		return comp.Command("activation-allow", map[string]any{"app": app})

	case "focus":
		if err := requireION(); err != nil {
			return err
		}
		name := ""
		l, err := comp.Windows()
		if err != nil {
			return err
		}
		for _, f := range l {
			if f.Activate {
				name = hosts.FromTitle(f.Title)
			}
		}
		if name == "" {
			return printJSON(map[string]any{})
		}
		inv, err := hosts.Load(dir)
		if err != nil {
			return err
		}
		return printJSON(inv.Resolve(name))

	case "notify-sources":
		bindToParent()
		// fonti di notifiche di [notifiche]: una riga JSON per notifica, finché
		// la shell non lo ferma (se la shell cade, la prima scrittura sulla
		// pipe chiusa lo termina)
		g, err := config.Load()
		if err != nil {
			return err
		}
		ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGTERM, syscall.SIGINT)
		defer stop()
		l := g.Sources()
		if len(l) == 0 {
			<-ctx.Done()
			return nil
		}
		sources.Start(ctx, l, sources.NewOutput(os.Stdout))
		return nil

	case "defaults", "default-get", "default-set", "app-custom", "app-custom-remove":
		return cmdDefaults(cmd, args)

	case "fm-serve":
		return fmServe(dir)

	case "notes", "note-new", "note-del":
		return cmdNotes(cmd, args)

	case "outputs", "output-set", "output-apply", "output-primary", "output-new", "output-arrange":
		return cmdMonitor(cmd, args)

	case "task-rect":
		// dalla barra: dov'è il tasto di una finestra che compare (app uscita x y l a)
		if len(args) != 6 {
			return i18n.Errorf("task-rect: app, output, x, y, width, height required")
		}
		var n [4]float64
		for k := range n {
			v, err := strconv.ParseFloat(args[2+k], 64)
			if err != nil {
				return i18n.Errorf("task-rect: %q is not a number", args[2+k])
			}
			n[k] = v
		}
		return comp.Command("task-rect", map[string]any{"app": args[0], "output": args[1],
			"x": n[0], "y": n[1], "w": n[2], "h": n[3]})

	case "dbus-bridge":
		return dbusBridge(args)

	case "choose":
		return choose(args)

	case "net":
		if len(args) > 0 && (args[0] == "proxy" || args[0] == "proxy-set") {
			return cmdProxy(args)
		}
		return cmdNet(args)

	case "bt":
		return cmdBt(args)

	case "edit":
		return cmdEdit(dir, args)

	case "view":
		return cmdView(args)

	case "system":
		return cmdSystem(args)
	case "pkg":
		return cmdPkg(args)
	case "print":
		return cmdPrint(args)
	case "keys":
		return cmdKeys(args)
	case "backup":
		return cmdBackup(args)
	case "a11y":
		return cmdA11y(args)
	case "pass":
		return cmdPass(args)
	case "scan":
		return cmdScan(args)

	case "find-files":
		return cmdFindFiles(args)

	case "places":
		// i luoghi del selettore di file (home, cartelle, segnalibri, dischi)
		p := portal.Places("")
		if jsonOut {
			return json.NewEncoder(os.Stdout).Encode(p)
		}
		for _, x := range p {
			fmt.Printf("%s\t%s\n", x.Name, x.Path)
		}
		return nil

	case "portal":
		// portal [--idle SEC]: senza richieste per SEC secondi esce (0: mai)
		idle := 300
		if len(args) == 2 && args[0] == "--idle" {
			if n, err := strconv.Atoi(args[1]); err == nil && n >= 0 {
				idle = n
			}
		}
		return portal.Serve(time.Duration(idle) * time.Second)

	case "window":
		// window AZIONE ID: close, float, minimize, restore, maximize,
		// fullscreen, group, focus su una finestra (id da "windows")
		if err := atLeast(args, 2, "window close|float|minimize|restore|maximize|fullscreen|group|focus ID"); err != nil {
			return err
		}
		switch args[0] {
		case "close", "float", "minimize", "restore", "maximize", "fullscreen", "group", "focus":
		default:
			return i18n.Errorf("window: unknown action %q", args[0])
		}
		id, err := strconv.Atoi(args[1])
		if err != nil || id < 1 {
			return i18n.E("cli.invalid_number", args[1])
		}
		if err := requireION(); err != nil {
			return err
		}
		return comp.Command(args[0], map[string]any{"id": id})

	case "shell-call":
		// chiama la shell di questa sessione (qs ipc call …), anche quando
		// su altre console girano altre sessioni Core:WM
		if err := atLeast(args, 2, "shell-call TARGET FUNCTION [ARGUMENTS…]"); err != nil {
			return err
		}
		c := exec.Command("qs", comp.ShellArgs(args...)...)
		c.Stdout, c.Stderr = os.Stdout, os.Stderr
		return c.Run()

	case "switch-user":
		// torna alla schermata di accesso (LightDM, SDDM, GDM); --check dice solo se si può
		if len(args) > 0 && args[0] == "--check" {
			st := switchuser.Detect()
			if jsonOut {
				return printJSON(st)
			}
			if st.Possible {
				i18n.Printf("switch user: yes (%s, %s)\n", st.Handler, st.Mode)
			} else {
				i18n.Printf("switch user: no — %s\n", st.Reason)
			}
			return nil
		}
		// la sessione che resta aperta dev'essere bloccata: con ION si aspetta
		// il blocco (lo chiede la shell, o --lock qui); --no-lock lo salta
		// se il login manager non lo permette non si blocca nulla
		if st := switchuser.Detect(); !st.Possible {
			return errors.New(st.Reason)
		}
		lock, skip := false, false
		for _, a := range args {
			lock = lock || a == "--lock"
			skip = skip || a == "--no-lock"
		}
		if !skip && !comp.Active() {
			// senza ION non si può sapere se la sessione è bloccata
			return i18n.Errorf("corewm-ion is not responding: the session lock cannot be verified (--no-lock switches user anyway)")
		}
		if !skip {
			if lock {
				g, _ := config.Load()
				if g.Lock == "" || g.Lock == "corewm" {
					// blocco integrato: la schermata della shell
					_ = exec.Command("qs", comp.ShellArgs("lock", "lock")...).Start()
				} else {
					_ = exec.Command("sh", "-c", g.Lock).Start()
				}
			}
			locked := false
			for i := 0; i < 40 && !locked; i++ {
				var st struct {
					Locked bool `json:"locked"`
				}
				if comp.Ask(map[string]any{"cmd": "lock"}, &st) == nil && st.Locked {
					locked = true
					break
				}
				time.Sleep(150 * time.Millisecond)
			}
			if !locked {
				return i18n.Errorf("the session did not lock: user switch cancelled")
			}
		}
		return switchuser.Change()

	case "reload":
		// dopo un aggiornamento: ION rilegge tema, configurazione e monitor e
		// riavvia la shell con i file nuovi
		if err := requireION(); err != nil {
			return err
		}
		var r struct {
			IONUpdated bool   `json:"ion_updated"`
			Version    string `json:"version"`
		}
		if err := comp.Ask(map[string]any{"cmd": "reload"}, &r); err != nil {
			return err
		}
		msg := i18n.Msg("Core:WM reloaded: configuration, theme, monitors and shell.")
		if r.IONUpdated {
			msg = i18n.Sprintf("Core:WM reloaded. corewm-ion has been updated: the new version starts when you log out and back in (%s in use).", r.Version)
		}
		if jsonOut {
			return printJSON(map[string]any{"ion_updated": r.IONUpdated, "version": r.Version, "message": msg})
		}
		fmt.Println(msg)
		// --notify: lo dice anche con una notifica, quando la shell è ripartita
		for _, a := range args {
			if a == "--notify" {
				time.Sleep(3 * time.Second)
				if n, err := exec.LookPath("notify-send"); err == nil {
					_ = exec.Command(n, "-a", "Core:WM", "Core:WM", msg).Run()
				}
			}
		}
		return nil

	case "action":
		// un'azione di ION, come dalle scorciatoie (fuoco-destra, massimizza…)
		if err := atLeast(args, 1, "action NAME"); err != nil {
			return err
		}
		ok := false
		for _, a := range config.ShortcutActions {
			ok = ok || a == args[0]
		}
		if !ok {
			return i18n.Errorf("action: unknown action %q (%s)", args[0], strings.Join(config.ShortcutActions, ", "))
		}
		if err := requireION(); err != nil {
			return err
		}
		return comp.Command("action", map[string]any{"name": args[0]})

	case "nest":
		// nido degli spazi di lavoro (come Super+Shift+Tab)
		if err := requireION(); err != nil {
			return err
		}
		return comp.Command("nest", nil)

	case "expose":
		// vista delle finestre dello spazio (come Super+Tab)
		if err := requireION(); err != nil {
			return err
		}
		return comp.Command("expose", nil)

	case "thumbnail":
		return cmdThumbnail(args)
	case "apps-refresh":
		return cmdAppsRefresh(args)
	case "app-icons":
		return cmdAppIcons(args)
	case "brightness":
		return cmdBrightness(args)
	case "airplane", "bluetooth":
		return cmdRadio(cmd, args)
	case "output-mode":
		return cmdOutputMode(args)
	case "shot":
		return cmdShot(args)

	case "dpms":
		// riposo dei monitor: off, on, toggle, status (tutti o uno)
		if err := requireION(); err != nil {
			return err
		}
		mode, output := "status", ""
		if len(args) > 0 {
			mode = args[0]
		}
		if len(args) > 1 {
			output = args[1]
		}
		var r struct {
			On map[string]bool `json:"on"`
		}
		if err := comp.Ask(map[string]any{"cmd": "dpms", "mode": mode, "output": output}, &r); err != nil {
			return err
		}
		if jsonOut {
			return printJSON(r.On)
		}
		names := make([]string, 0, len(r.On))
		for n := range r.On {
			names = append(names, n)
		}
		sort.Strings(names)
		for _, n := range names {
			state := "on"
			if !r.On[n] {
				state = "off"
			}
			fmt.Printf("%s\t%s\n", n, state)
		}
		return nil

	case "power":
		if err := requireION(); err != nil {
			return err
		}
		var r map[string]any
		if err := comp.Ask(map[string]any{"cmd": "power"}, &r); err != nil {
			return err
		}
		delete(r, "ok")
		return printJSON(r)

	case "audio":
		return cmdAudio(args)

	case "search":
		// file (documenti recenti, plocate/locate, la home) e comandi nel PATH
		n, q := 40, []string{}
		for i := 0; i < len(args); i++ {
			if args[i] == "--limit" && i+1 < len(args) {
				if v, err := strconv.Atoi(args[i+1]); err == nil && v > 0 {
					n = v
				}
				i++
				continue
			}
			q = append(q, args[i])
		}
		return printJSON(search.Search(context.Background(), strings.Join(q, " "), n))

	case "search-preview":
		if err := atLeast(args, 1, "search-preview PATH"); err != nil {
			return err
		}
		p, err := search.PreviewOf(args[0])
		if err != nil {
			return err
		}
		return printJSON(p)

	case "battery-notify":
		// usato da ION: avviso di batteria bassa o critica, con i testi tradotti
		if err := atLeast(args, 2, "battery-notify low|critical PERCENT"); err != nil {
			return err
		}
		return batteryNotify(args[0], args[1])

	case "exit":
		if err := requireION(); err != nil {
			return err
		}
		return comp.Command("exit", nil)

	case "windows":
		// finestre di ION con app_id, titolo e misure minime e massime: serve
		// a scrivere le regole "fluttuanti" di corewm.toml
		if err := requireION(); err != nil {
			return err
		}
		var r struct {
			Windows json.RawMessage `json:"windows"`
		}
		if err := comp.Ask(map[string]any{"cmd": "windows"}, &r); err != nil {
			return err
		}
		var v any
		if err := json.Unmarshal(r.Windows, &v); err != nil {
			return err
		}
		return printJSON(v)

	case "workspaces":
		// spazi di lavoro di ION; con --segui una riga a ogni cambio
		follow := len(args) > 0 && (args[0] == "--follow" || args[0] == "--segui")
		if follow {
			bindToParent()
		}
		lastOne := ""
		printOut := func(l any) {
			b, _ := json.Marshal(l)
			if string(b) != lastOne {
				lastOne = string(b)
				os.Stdout.Write(append(b, '\n'))
			}
		}
		if err := requireION(); err != nil {
			return err
		}
		if follow {
			return comp.Follow(func(st comp.State) { printOut(st.Workspaces) })
		}
		l, err := comp.Workspaces()
		if err != nil {
			return err
		}
		printOut(l)
		return nil

	case "state":
		// spazi di lavoro e layout di tastiera (per la barra); --follow una
		// riga a ogni cambio
		if err := requireION(); err != nil {
			return err
		}
		lastOne := ""
		printOut := func(st comp.State) {
			if st.Workspaces == nil {
				st.Workspaces = []comp.Space{}
			}
			// per la barra: quello che le finestre non dicono da sé (niente
			// titoli né misure, che cambiano spesso)
			tasks := []map[string]any{}
			for _, w := range st.Windows {
				tasks = append(tasks, map[string]any{"id": w.ID, "pid": w.PID, "app": w.App, "title": w.Title,
					"workspace": w.Space, "monitor": w.Monitor, "urgent": w.Urgent, "captured": w.Captured,
					"hung": w.Hung, "minimized": w.Minimized, "used": w.Used})
			}
			b, _ := json.Marshal(map[string]any{"workspaces": st.Workspaces, "keyboard": st.Keyboard, "tasks": tasks, "pointer": st.Pointer})
			if string(b) != lastOne {
				lastOne = string(b)
				os.Stdout.Write(append(b, '\n'))
			}
		}
		if len(args) > 0 && (args[0] == "--follow" || args[0] == "--segui") {
			return comp.Follow(printOut)
		}
		var r struct {
			Keyboard *comp.Keyboard `json:"keyboard"`
		}
		if err := comp.Ask(map[string]any{"cmd": "keyboard-layout"}, &r); err != nil {
			return err
		}
		l, err := comp.Workspaces()
		if err != nil {
			return err
		}
		printOut(comp.State{Workspaces: l, Keyboard: r.Keyboard})
		return nil

	case "keyboard-layout":
		// keyboard-layout [next | prev | N]: senza argomenti l'elenco
		if err := requireION(); err != nil {
			return err
		}
		req := map[string]any{"cmd": "keyboard-layout"}
		if len(args) > 0 {
			req["layout"] = args[0]
		}
		var r struct {
			Keyboard comp.Keyboard `json:"keyboard"`
		}
		if err := comp.Ask(req, &r); err != nil {
			return err
		}
		if jsonOut {
			return printJSON(r.Keyboard)
		}
		for i, l := range r.Keyboard.Layouts {
			mark := " "
			if i == r.Keyboard.Active {
				mark = "*"
			}
			fmt.Printf("%s %d  %-6s %-10s %s\n", mark, i, l.Code, l.Variant, l.Name)
		}
		return nil

	case "go", "move":
		if err := atLeast(args, 1, cmd+" N"); err != nil {
			return err
		}
		n, err := strconv.Atoi(args[0])
		if err != nil || n < 1 || n > 99 {
			return i18n.E("cli.invalid_number", args[0])
		}
		if err := requireION(); err != nil {
			return err
		}
		fields := map[string]any{"number": n}
		// move N --stay [--id ID | --app APP --title TITOLO]: manda una finestra e resta
		for i := 1; i < len(args); i++ {
			switch args[i] {
			case "--stay", "--resta":
				fields["stay"] = true
			case "--app", "--title":
				if i+1 < len(args) {
					fields[strings.TrimPrefix(args[i], "--")] = args[i+1]
					i++
				}
			case "--id":
				if i+1 < len(args) {
					id, err := strconv.Atoi(args[i+1])
					if err != nil || id < 1 {
						return i18n.E("cli.invalid_number", args[i+1])
					}
					fields["id"] = id
					i++
				}
			}
		}
		return comp.Command(cmd, fields)

	case "environment":
		// ambiente di uno o più host, per le barre del titolo di corewm-ion
		inv, err := hosts.Load(dir)
		if err != nil {
			return err
		}
		l := []Environment{}
		for _, n := range args {
			l = append(l, environmentOf(dir, inv, n))
		}
		return printJSON(l)

	case "lang-set":
		if err := atLeast(args, 1, "lang-set CODE"); err != nil {
			return err
		}
		if !i18n.Exists(args[0]) {
			return i18n.E("cli.language_not_found", args[0])
		}
		if err := os.MkdirAll(dir, 0o755); err != nil {
			return err
		}
		if err := os.WriteFile(config.Path("language"), []byte(args[0]+"\n"), 0o644); err != nil {
			return err
		}
		i18n.Set(args[0], config.Path("lang"))
		return printJSON(map[string]any{"active": i18n.Activate()})

	case "launch":
		// lancia un'app dal suo .desktop (Exec con i codici di campo, Terminal,
		// Path, TryExec, azioni):  launch ID [--action AZIONE] [FILE|URL...]
		if err := atLeast(args, 1, "launch ID [--action ACTION] [FILE|URL...]"); err != nil {
			return err
		}
		id, action, file := args[0], "", []string{}
		mode := ""
		for i := 1; i < len(args); i++ {
			if args[i] == "--action" && i+1 < len(args) {
				action = args[i+1]
				i++
				continue
			}
			// app aperta in un'altra sessione: --takeover la chiude là,
			// --separate la apre qui con un profilo a parte, --anyway la
			// lancia com'è (senza controllo)
			if args[i] == "--takeover" || args[i] == "--separate" || args[i] == "--anyway" {
				mode = args[i]
				continue
			}
			file = append(file, args[i])
		}
		return launchMode(id, action, file, mode)

	case "launch-log":
		return cmdLaunchLog(args)

	case "mounts":
		return cmdMounts(args)

	case "volumes":
		return cmdVolumes(args)

	case "wallpaper":
		return cmdWallpaper(dir, args)

	case "terminal-info":
		return cmdTerminalInfo("/proc", args)

	case "proc":
		return cmdProc(args)

	case "launcher-entries":
		return cmdLauncherEntries(args)

	case "autostart":
		// avvio automatico XDG (~/.config/autostart, /etc/xdg/autostart);
		// con --list solo l'elenco. Lo esegue ION all'inizio della sessione.
		entries := desktop.Autostart()
		if len(args) > 0 && args[0] == "--list" {
			return printJSON(entries)
		}
		// prima delle app: trovano già schema e colori del tema
		g, _ := config.Load()
		if t, err := loadTheme(g, themes.Active(dir, g.Theme)); err == nil {
			harmonize(t)
		}
		_ = fonts.ApplyApps(g)
		for _, v := range entries {
			if err := launchEntry(v, "", nil, nil); err != nil {
				fmt.Fprintln(os.Stderr, "corewmctl: autostart:", err)
			}
		}
		// poi gli scenari da aprire all'inizio della sessione
		if comp.Socket() != "" {
			return cmdScenarios(dir, "scenario-autostart", nil)
		}
		return nil

	case "monarch":
		return cmdMonarch(dir, args)

	case "fonts":
		return cmdFonts(dir, args)

	case "scenarios", "scenario", "scenario-switch", "scenario-stop", "scenario-put", "scenario-autostart", "scenario-output":
		return cmdScenarios(dir, cmd, args)

	case "scenario-del":
		// solo quelli salvati da Core:WM; quelli di scenari.toml si tolgono a mano
		if err := atLeast(args, 1, "scenario-del NAME"); err != nil {
			return err
		}
		name := strings.Join(args, " ")
		if err := scenarios.Delete(config.Path("scenarios.local.toml"), name); err != nil {
			if errors.Is(err, scenarios.ErrNotLocal) {
				return i18n.E("cli.scenario_not_local", name)
			}
			return err
		}
		l, err := scenarios.LoadAll(config.Path("scenarios.toml"), config.Path("scenarios.local.toml"))
		if err != nil {
			return err
		}
		return printJSON(l)

	case "scenario-save":
		if err := atLeast(args, 1, "scenario-save NAME [DESCRIPTION]"); err != nil {
			return err
		}
		if err := requireION(); err != nil {
			return err
		}
		s, err := scenarioFromWindows(args[0], strings.Join(args[1:], " "))
		if err != nil {
			return err
		}
		if len(s.Steps) == 0 {
			return i18n.Errorf("no windows to save")
		}
		if err := scenarios.Save(config.Path("scenarios.local.toml"), s); err != nil {
			return err
		}
		if jsonOut {
			return printJSON(s)
		}
		i18n.Printf("scenario %q: %d windows\n", s.Name, len(s.Steps))
		return nil

	case "langs":
		names := map[string]string{}
		for _, c := range i18n.Available() {
			names[c] = i18n.Name(c)
		}
		return printJSON(map[string]any{"active": i18n.Activate(), "available": i18n.Available(), "names": names})

	case "texts":
		code := i18n.Activate()
		if len(args) > 0 {
			if !i18n.Exists(args[0]) {
				return i18n.E("cli.language_not_found", args[0])
			}
			code = args[0]
		}
		return printJSON(map[string]any{"language": code, "texts": i18n.All(code)})

	case "themes":
		return printJSON(themes.Names(config.Path("themes")))

	case "themes-all":
		out := []themes.Theme{}
		for _, n := range themes.Names(config.Path("themes")) {
			if t, err := themes.Load(config.Path("themes"), n); err == nil {
				out = append(out, t)
			}
		}
		return printJSON(out)

	case "theme":
		g, _ := config.Load()
		name := themes.Active(dir, g.Theme)
		if len(args) > 0 {
			name = args[0]
		}
		t, err := loadTheme(g, name)
		if err != nil {
			return err
		}
		if t.Grid = fonts.FindGrid(); t.Grid != nil {
			t.Grid.Scale = commonScale()
		}
		return printJSON(t)

	case "apps":
		// le app da mostrare secondo la specifica Desktop Entry: niente
		// Hidden o NoDisplay, OnlyShowIn/NotShowIn per XDG_CURRENT_DESKTOP,
		// TryExec installato; la prima cartella di XDG_DATA_DIRS vince
		out := []map[string]any{}
		for _, v := range desktop.All() {
			if v.NoDisplay || !v.Visible() || !v.Installed() {
				continue
			}
			out = append(out, map[string]any{"id": v.ID, "name": v.Name, "categories": v.Categories})
		}
		return printJSON(out)

	case "theme-save":
		// salva il tema attivo, con i colori scelti, come tema dell'utente e
		// lo rende attivo: colore_primario e colore_secondario tornano vuoti
		if err := atLeast(args, 1, "theme-save TITLE [NAME]"); err != nil {
			return err
		}
		g, _ := config.Load()
		t, err := loadTheme(g, themes.Active(dir, g.Theme))
		if err != nil {
			return err
		}
		name := themes.NameFrom(args[0])
		if len(args) > 1 {
			name = args[1]
		}
		if err := themes.Save(config.Path("themes"), name, args[0], t); err != nil {
			return err
		}
		_ = config.Set("primary_color", "")
		_ = config.Set("secondary_color", "")
		for k := range g.ThemeColors {
			_ = config.Set("colori_tema."+k, "")
		}
		if err := themes.SetActive(dir, config.Path("themes"), name); err != nil {
			return err
		}
		g, _ = config.Load()
		t, err = loadTheme(g, name)
		if err != nil {
			return err
		}
		harmonize(t)
		return printJSON(t)

	case "theme-del":
		if err := atLeast(args, 1, "theme-del NAME"); err != nil {
			return err
		}
		g, _ := config.Load()
		isActive := themes.Active(dir, g.Theme)
		if err := themes.Delete(config.Path("themes"), args[0]); err != nil {
			return err
		}
		// era quello attivo: si torna a Next (o al tema di serie con lo stesso nome)
		if isActive == args[0] {
			name := args[0]
			if _, err := themes.Load(config.Path("themes"), name); err != nil {
				name = "next"
			}
			_ = themes.SetActive(dir, config.Path("themes"), name)
			if t, err := loadTheme(g, name); err == nil {
				harmonize(t)
			}
		}
		return printJSON(themes.Names(config.Path("themes")))

	case "notif-store", "notif-settings", "notif-history", "notif-apps", "notif-rule", "notif-rule-del", "notif-set", "dnd", "notif-sound":
		return cmdNotif(cmd, args)

	case "theme-raw", "theme-put", "theme-export", "theme-import":
		return cmdThemeEdit(dir, cmd, args)

	case "theme-set":
		if err := atLeast(args, 1, "theme-set NAME"); err != nil {
			return err
		}
		if err := themes.SetActive(dir, config.Path("themes"), args[0]); err != nil {
			return err
		}
		g, _ := config.Load()
		t, err := loadTheme(g, args[0])
		if err != nil {
			return err
		}
		// le app seguono lo schema del tema (portale, GTK)
		harmonize(t)
		return printJSON(t)

	case "scheme":
		g, _ := config.Load()
		t, err := loadTheme(g, themes.Active(dir, g.Theme))
		if err != nil {
			return err
		}
		if len(args) > 0 {
			name, err := themes.ForScheme(config.Path("themes"), t, schemeFrom(args[0]))
			if err != nil {
				return err
			}
			if err := themes.SetActive(dir, config.Path("themes"), name); err != nil {
				return err
			}
			if t, err = loadTheme(g, name); err != nil {
				return err
			}
			harmonize(t)
		}
		return printJSON(map[string]string{"theme": t.Name, "scheme": t.Scheme, "twin": t.Twin, "system": appearance.System()})
	}
	usage()
	return i18n.E("cli.unknown", cmd)
}

// lancia trova la voce .desktop per ID e la avvia.
func launch(id, action string, file []string) error { return launchMode(id, action, file, "--anyway") }

// conflittoErr: l'app è aperta in un'altra sessione dello stesso utente.
type conflictErr struct{ c *instances.Conflict }

func (e *conflictErr) Error() string {
	return i18n.Sprintf("%s is already open on %s", e.c.Program, e.c.Processes[0].Session)
}

// lanciaModo lancia un'app guardando prima se è aperta in un'altra sessione
// (un'altra console): modo "" chiede (errore conflittoErr), "--takeover" la
// chiude là, "--separate" la apre con un profilo a parte, "--anyway" non guarda.
func launchMode(id, action string, file []string, mode string) error {
	v, err := desktop.Find(id)
	if err != nil {
		return err
	}
	if mode == "--anyway" {
		return launchEntry(v, action, file, nil)
	}
	g, _ := config.Load()
	cmds, err := desktop.Commands(v, action, file, func(title string, argv ...string) []string {
		return config.TerminalWith(g.Terminal, title, argv...)
	})
	if err != nil || len(cmds) == 0 || v.Terminal {
		return launchEntry(v, action, file, nil)
	}
	name, flatpak := instances.Program(cmds[0])
	c := instances.Find(name)
	if c == nil {
		return launchEntry(v, action, file, nil)
	}
	if flatpak {
		c.Separable = false
	}
	if mode == "" {
		// scelta ricordata in [istanze] (app = chiudi | separato)
		// la chiave è l'id dell'app senza .desktop (come lo salva la shell)
		choice := g.Instances[strings.TrimSuffix(v.ID, ".desktop")]
		if choice == "" {
			choice = g.Instances[v.ID]
		}
		switch choice {
		case "close":
			mode = "--takeover"
		case "separate":
			if c.Separable {
				mode = "--separate"
			}
		}
	}
	switch mode {
	case "--takeover":
		if err := instances.Close(c, 15*time.Second); err != nil {
			return err
		}
		return launchEntry(v, action, file, nil)
	case "--separate":
		extra, err := instances.ProfileArgs(name)
		if err != nil || !c.Separable {
			return i18n.Errorf("%s does not support a separate profile", name)
		}
		return launchEntry(v, action, file, extra)
	}
	return &conflictErr{c}
}

// extra: argomenti aggiunti dopo il programma (profilo separato).
func launchEntry(v *desktop.Entry, action string, file []string, extra []string) error {
	if !v.Installed() {
		return i18n.Errorf("%s: %s is not installed", v.ID, v.TryExec)
	}
	g, _ := config.Load()
	term := func(title string, argv ...string) []string {
		return config.TerminalWith(g.Terminal, title, argv...)
	}
	cmds, err := desktop.Commands(v, action, file, term)
	if err != nil {
		return err
	}
	pids := []int{}
	tag := journalTag(v.ID)
	for _, c := range cmds {
		if len(extra) > 0 {
			c = instances.Insert(c, extra)
		}
		// l'uscita dell'app nel journal (systemd-cat fa exec: stesso pid),
		// per dire perché un'app non si è aperta (launch-log)
		if tag != "" {
			c = append([]string{"systemd-cat", "-t", tag, "--stderr-priority=warning", "--"}, c...)
		}
		pid, err := startDetached(v.Path, c[0], c[1:]...)
		if err != nil {
			return err
		}
		pids = append(pids, pid)
	}
	if jsonOut {
		return printJSON(map[string]any{"launched": v.ID, "pids": pids, "since": time.Now().Unix(), "log": tag})
	}
	return nil
}

// journalTag: l'identificativo nel journal dell'uscita di un'app ("" se
// systemd-cat o il journal mancano: l'uscita va persa come prima)
func journalTag(id string) string {
	if _, err := exec.LookPath("systemd-cat"); err != nil {
		return ""
	}
	if _, err := os.Stat("/run/systemd/journal/stdout"); err != nil {
		return ""
	}
	t := []rune{}
	for _, r := range strings.TrimSuffix(id, ".desktop") {
		if r < 128 && (r == '.' || r == '-' || r == '_' || r >= '0' && r <= '9' || r >= 'a' && r <= 'z' || r >= 'A' && r <= 'Z') {
			t = append(t, r)
		} else {
			t = append(t, '_')
		}
	}
	if len(t) > 60 {
		t = t[:60]
	}
	return "corewm-app-" + string(t)
}

// cmdLaunchLog: le ultime righe scritte da un'app avviata da Core:WM (dal
// journal dell'utente, o da quello di sistema con le righe dell'utente)
//
//	launch-log TAG [SINCE]   SINCE in secondi Unix
func cmdLaunchLog(args []string) error {
	if err := atLeast(args, 1, "launch-log TAG [SINCE]"); err != nil {
		return err
	}
	tag := args[0]
	if !strings.HasPrefix(tag, "corewm-app-") {
		return i18n.Errorf("launch-log: not a Core:WM tag: %s", tag)
	}
	base := []string{"-t", tag, "-o", "cat", "-n", "8", "--no-pager", "-q"}
	if len(args) > 1 {
		if n, err := strconv.ParseInt(args[1], 10, 64); err == nil && n > 0 {
			base = append(base, "--since=@"+strconv.FormatInt(n, 10))
		}
	}
	righe := []string{}
	for _, extra := range [][]string{{"--user"}, {"_UID=" + strconv.Itoa(os.Getuid())}} {
		out, err := exec.Command("journalctl", append(extra, base...)...).Output()
		if err != nil {
			continue
		}
		for _, l := range strings.Split(strings.TrimSpace(string(out)), "\n") {
			if strings.TrimSpace(l) != "" {
				righe = append(righe, l)
			}
		}
		if len(righe) > 0 {
			break
		}
	}
	if jsonOut {
		return printJSON(map[string]any{"lines": righe})
	}
	for _, l := range righe {
		fmt.Println(l)
	}
	return nil
}

// staccato avvia un programma in una sessione propria, senza aspettarlo.
func detached(name string, args ...string) error { return detachedIn("", name, args...) }

// staccatoIn avvia un programma in una cartella (Path delle voci .desktop),
// in una sessione propria, senza aspettarlo.
func detachedIn(dir, name string, args ...string) error {
	_, err := startDetached(dir, name, args...)
	return err
}

// startDetached: come detachedIn, con il pid del processo avviato
func startDetached(dir, name string, args ...string) (int, error) {
	path, err := exec.LookPath(name)
	if err != nil {
		return 0, i18n.E("cli.not_in_path", filepath.Base(name))
	}
	// un terminale: con il carattere scelto in Impostazioni → Aspetto
	if g, err := config.Load(); err == nil {
		args = fonts.Command(append([]string{name}, args...), g.FontsByZone()["terminal"])[1:]
	}
	c := exec.Command(path, args...)
	if dir != "" {
		if st, err := os.Stat(dir); err == nil && st.IsDir() {
			c.Dir = dir
		}
	}
	c.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	// il proxy di sistema scelto in Impostazioni → Rete, anche se la
	// sessione è partita prima
	c.Env = accessibilita.Ambiente(proxy.Ambiente(os.Environ()))
	c.Stdin, c.Stdout, c.Stderr = nil, nil, nil
	if err := c.Start(); err != nil {
		return 0, err
	}
	pid := c.Process.Pid
	return pid, c.Process.Release()
}

// Ambiente è l'aspetto dell'ambiente di un host: colore del contorno ed
// etichetta per la barra del titolo. Colore vuoto: nessun ambiente.
// armonizza porta il tema alle app: schema chiaro/scuro (portale, GTK) e,
// se adwaita è attivo in corewm.toml, i colori per GTK3/GTK4/libadwaita.
// Gli errori si segnalano ma non fermano il comando.
// caricaTema: il tema con i colori primario e secondario dell'utente.
func loadTheme(g config.General, name string) (themes.Theme, error) {
	t, err := themes.Load(config.Path("themes"), name)
	if err == nil {
		themes.Customize(&t, g.PrimaryColor, g.SecondaryColor)
		themes.Override(&t, g.ThemeColors)
		t.Zones = g.FontsByZone()
	}
	return t, err
}

func harmonize(t themes.Theme) []string {
	done, err := appearance.Apply(t.Scheme)
	if err != nil {
		fmt.Fprintln(os.Stderr, "corewmctl:", err)
	}
	g, _ := config.Load()
	c := t.Colors
	p := appearance.Palette{
		Background: c.Background, Surface: c.Surface, Panel: c.Panel, Line: c.InactiveLine,
		Text: c.Text, DimText: c.DimText, Accent: c.Accent, Critical: c.Critical,
	}
	others, err := appearance.Adwaita(p, g.Adwaita)
	if err != nil {
		fmt.Fprintln(os.Stderr, "corewmctl: adwaita:", err)
	}
	icons, err := appearance.IconTheme(g.Icons)
	if err != nil {
		i18n.Fprintln(os.Stderr, "corewmctl: icons:", err)
	}
	others = append(others, icons...)
	if done == nil {
		done = []string{}
	}
	notifyShellTheme()
	return append(done, others...)
}

type Environment struct {
	Host       string `json:"host"`
	State      string `json:"state"`
	Kind       string `json:"type"`
	Color      string `json:"color"`
	Background string `json:"background"`
	Label      string `json:"label"`
}

func environmentOf(dir string, inv *hosts.Inventory, name string) Environment {
	h := inv.Resolve(name)
	g, _ := config.Load()
	t, _ := loadTheme(g, themes.Active(dir, g.Theme))
	a := Environment{Host: name, State: h.State, Kind: h.Kind, Color: h.Color, Background: t.Colors.Background}
	// un ambiente senza evidenziazione non colora le barre del titolo (la
	// manutenzione e il colore dell'host sì)
	if a.Color == "" && h.State != "maintenance" && h.Environment != "" && !h.EnvHighlight {
		return a
	}
	if a.Color == "" && h.State != "maintenance" {
		a.Color = h.EnvColor
	}
	if a.Color == "" {
		switch h.State {
		case "production":
			a.Color = t.Colors.Production
		case "test":
			a.Color = t.Colors.Test
		case "maintenance":
			a.Color = t.Colors.Maintenance
		}
	}
	if a.Color == "" {
		return a
	}
	text := h.State
	if k := "ui.legenda_" + h.State; i18n.T(k) != k {
		text = i18n.T(k)
	}
	if h.State != "maintenance" && h.EnvLabel != "" {
		text = h.EnvLabel
	}
	if text == "" {
		text = h.Name
	}
	if h.Kind != "" {
		text += " · " + h.Kind
	}
	a.Label = strings.ToUpper(text)
	return a
}

// richiediION: i comandi sulle finestre parlano con corewm-ion (COREWM_SOCK).
func requireION() error {
	if comp.Active() {
		return nil
	}
	return i18n.E("cli.ion_missing")
}

// ponteDBus serve sul bus della console (DBUS_SESSION_BUS_ADDRESS) i nomi che devono
// restare uno solo per utente, come i portachiavi, inoltrandoli al bus dell'utente
// (COREWM_USER_BUS, se no $XDG_RUNTIME_DIR/bus). Resta attivo finché serve.
// envVar: la variabile col nome inglese, o quella italiana delle versioni precedenti.
func envVar(name, old string) string {
	if v, ok := os.LookupEnv(name); ok {
		return v
	}
	return os.Getenv(old)
}

func dbusBridge(names []string) error {
	tty := os.Getenv("DBUS_SESSION_BUS_ADDRESS")
	usr := envVar("COREWM_USER_BUS", "COREWM_BUS_UTENTE")
	if usr == "" && os.Getenv("XDG_RUNTIME_DIR") != "" {
		usr = "unix:path=" + filepath.Join(os.Getenv("XDG_RUNTIME_DIR"), "bus")
	}
	if tty == "" || usr == "" {
		return i18n.Errorf("dbus-bridge: DBUS_SESSION_BUS_ADDRESS and the user bus are required")
	}
	if len(names) == 0 {
		names = strings.Fields(envVar("COREWM_BRIDGE", "COREWM_PONTE"))
	}
	if len(names) == 0 {
		names = bridge.Defaults
	}
	done := make(chan string, len(names))
	active := 0
	for _, n := range names {
		p, err := bridge.Prepare(n, tty, usr)
		if err != nil {
			if !errors.Is(err, bridge.ErrMissing) {
				fmt.Fprintf(os.Stderr, "corewmctl dbus-bridge: %s: %v\n", n, err)
			}
			continue
		}
		i18n.Fprintf(os.Stderr, "corewmctl dbus-bridge: %s forwarded from the user bus\n", n)
		active++
		go func() { done <- fmt.Sprintf("%s: %v", n, p.Serve()) }()
	}
	for ; active > 0; active-- {
		fmt.Fprintf(os.Stderr, "corewmctl dbus-bridge: %s\n", <-done)
	}
	return nil
}
