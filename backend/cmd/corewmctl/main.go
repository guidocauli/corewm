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
	"corewm/internal/instances"
	"corewm/internal/switchuser"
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

	"corewm/internal/appearance"
	"corewm/internal/bridge"
	"corewm/internal/comp"
	"corewm/internal/config"
	"corewm/internal/desktop"
	"corewm/internal/hosts"
	"corewm/internal/i18n"
	"corewm/internal/recent"
	"corewm/internal/scenarios"
	"corewm/internal/sources"
	"corewm/internal/stats"
	"corewm/internal/themes"
)

const version = "0.10.0"

const credits = "Guido Cauli <guido.cauli@gmail.com>"

func usage() {
	fmt.Fprintf(os.Stderr, "corewmctl %s — Core:WM\n%s\n\n", version, credits)
	fmt.Fprintln(os.Stderr, i18n.T("cli.uso", strings.Join(hosts.ValidFields, ", "), strings.Join(config.EditableKeys, ", "), config.Dir()))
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
	setLanguage()
	args := os.Args[1:]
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
	if err := run(rest[0], rest[1:]); err != nil {
		var c *conflictErr
		if errors.As(err, &c) {
			// l'app è aperta in un'altra sessione: la shell chiede cosa fare
			if jsonOut {
				_ = printJSON(map[string]any{"conflitto": c.c})
			} else {
				there := c.c.Processes[0].Session
				fmt.Fprintf(os.Stderr, "corewmctl: %s è già aperto su %s: --takeover lo chiude su %s e lo apre su %s", c.c.Program, there, there, c.c.Here)
				if c.c.Separable {
					fmt.Fprintf(os.Stderr, ", --separate lo apre su %s con un profilo a parte", c.c.Here)
				}
				fmt.Fprintln(os.Stderr)
			}
			os.Exit(3)
		}
		fmt.Fprintln(os.Stderr, "corewmctl:", err)
		os.Exit(1)
	}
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
		return i18n.E("cli.forma", shape)
	}
	return nil
}

// aliasItaliani: i nomi dei comandi fino alla 0.6, ancora accettati.
var italianAliases = map[string]string{
	"aspetto": "appearance",
	"apri":    "open", "esci": "exit", "finestre": "windows", "spazi": "workspaces",
	"vai": "go", "sposta": "move", "ambiente": "environment", "lingua-set": "lang-set",
	"scenari": "scenarios", "lingue": "langs", "testi": "texts", "temi": "themes",
	"temi-tutti": "themes-all", "note": "notes", "fonti-notifiche": "notify-sources", "nido": "nest", "cambia-utente": "switch-user", "predefinite": "defaults", "predefinita": "default-get", "predefinita-set": "default-set", "nota-nuova": "note-new", "nota-elimina": "note-del", "ponte-dbus": "dbus-bridge", "tema": "theme", "tema-set": "theme-set", "tema-salva": "theme-save", "scenario-elimina": "scenario-del", "tema-elimina": "theme-del", "schema": "scheme",
}

// schemaDa accetta light/dark oltre a chiaro/scuro.
func schemeFrom(s string) string {
	switch s {
	case "light":
		return "chiaro"
	case "dark":
		return "scuro"
	}
	return s
}

func run(cmd string, args []string) error {
	if en, ok := italianAliases[cmd]; ok {
		cmd = en
	}
	dir := config.Dir()
	switch cmd {
	case "version":
		if jsonOut {
			return printJSON(map[string]string{"programma": "corewmctl", "versione": version, "crediti": credits})
		}
		fmt.Printf("corewmctl %s — Core:WM\n%s\n%s\n", version, credits, i18n.T("cli.licenza"))
		return nil

	case "config":
		g, err := config.Load()
		if err != nil {
			return err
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
		fmt.Fprintln(w, i18n.T("cli.intestazione_hosts"))
		for _, h := range items {
			fmt.Fprintf(w, "%s\t%s\t%s\t%s\t%s\t%s\n", h.Name, h.Address, h.State, h.Kind, h.Group, h.Purpose)
		}
		return w.Flush()

	case "host":
		if err := atLeast(args, 1, "host NOME"); err != nil {
			return err
		}
		inv, err := hosts.Load(dir)
		if err != nil {
			return err
		}
		return printJSON(inv.Resolve(args[0]))

	case "host-set":
		if err := atLeast(args, 2, "host-set NOME CAMPO [VALORE]"); err != nil {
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
		if err := atLeast(args, 1, "host-del NOME"); err != nil {
			return err
		}
		inv, err := hosts.Load(dir)
		if err != nil {
			return err
		}
		localOnly := len(args) > 1 && (args[1] == "--local" || args[1] == "--locale")
		if err := inv.Delete(args[0], localOnly); err != nil {
			if errors.Is(err, hosts.ErrMain) {
				return i18n.E("hosts.definito_principale", args[0])
			}
			return err
		}
		return printJSON(map[string]any{"eliminato": args[0]})

	case "config-get":
		// il valore di una chiave, senza JSON (per gli script): icone, file.vista…
		if err := atLeast(args, 1, "config-get CHIAVE"); err != nil {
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
		if err := atLeast(args, 1, "config-set CHIAVE [VALORE]"); err != nil {
			return err
		}
		err := config.Set(args[0], strings.Join(args[1:], " "),
			i18n.T("cli.config_locale_1"), i18n.T("cli.config_locale_2"))
		if errors.Is(err, config.ErrKey) {
			return i18n.E("cli.chiave_sconosciuta", args[0], strings.Join(config.EditableKeys, ", "))
		}
		if err != nil {
			return err
		}
		g, err := config.Load()
		if err != nil {
			return err
		}
		// colori del tema: ION rilegge il tema quando il file "tema" cambia
		themeColors := args[0] == "colore_primario" || args[0] == "colore_secondario" || strings.HasPrefix(args[0], "colori_tema.")
		if themeColors {
			_ = themes.SetActive(dir, config.Path("temi"), themes.Active(dir, g.Theme))
		}
		if args[0] == "adwaita" || args[0] == "icone" || themeColors {
			if t, err := loadTheme(g, themes.Active(dir, g.Theme)); err == nil {
				harmonize(t)
			}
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
	case "session-save", "session-restore":
		return cmdSession(cmd, args)
	case "record":
		return cmdRecord(args)
	case "qr":
		return cmdQR(args)

	case "ssh", "ssh-failed", "sftp", "ssh-copy-id", "ping", "ssh-keys", "ssh-key-new", "ssh-key-add", "ssh-agent", "ssh-agent-env", "ssh-import":
		return cmdSSH(dir, cmd, args)

	case "recent":
		n := 20
		if len(args) > 0 {
			v, err := strconv.Atoi(args[0])
			if err != nil || v < 1 {
				return i18n.E("cli.numero_non_valido", args[0])
			}
			n = v
		}
		docs, err := recent.Read(recent.File(), n)
		if err != nil {
			return err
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
		if err := atLeast(args, 1, "term COMANDO..."); err != nil {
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
			return i18n.E("cli.forma", "term COMANDO...")
		}
		c := config.TerminalWith(g.Terminal, argv[0], argv...)
		return detached(c[0], c[1:]...)

	case "scratch":
		// mostra il terminale rapido se esiste, altrimenti lo apre
		if err := requireION(); err != nil {
			return err
		}
		var r struct {
			Exists bool `json:"esiste"`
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

	case "defaults", "default-get", "default-set":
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
			return errors.New("task-rect: servono app, uscita, x, y, larghezza, altezza")
		}
		var n [4]float64
		for k := range n {
			v, err := strconv.ParseFloat(args[2+k], 64)
			if err != nil {
				return fmt.Errorf("task-rect: %q non è un numero", args[2+k])
			}
			n[k] = v
		}
		return comp.Command("task-rect", map[string]any{"app": args[0], "output": args[1],
			"x": n[0], "y": n[1], "w": n[2], "h": n[3]})

	case "dbus-bridge":
		return dbusBridge(args)

	case "window":
		// window AZIONE ID: close, float, minimize, restore, maximize,
		// fullscreen, group, focus su una finestra (id da "windows")
		if err := atLeast(args, 2, "window close|float|minimize|restore|maximize|fullscreen|group|focus ID"); err != nil {
			return err
		}
		switch args[0] {
		case "close", "float", "minimize", "restore", "maximize", "fullscreen", "group", "focus":
		default:
			return fmt.Errorf("window: azione sconosciuta %q", args[0])
		}
		id, err := strconv.Atoi(args[1])
		if err != nil || id < 1 {
			return i18n.E("cli.numero_non_valido", args[1])
		}
		if err := requireION(); err != nil {
			return err
		}
		return comp.Command(args[0], map[string]any{"id": id})

	case "shell-call":
		// chiama la shell di questa sessione (qs ipc call …), anche quando
		// su altre console girano altre sessioni Core:WM
		if err := atLeast(args, 2, "shell-call BERSAGLIO FUNZIONE [ARGOMENTI…]"); err != nil {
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
				fmt.Printf("cambio utente: sì (%s, %s)\n", st.Handler, st.Mode)
			} else {
				fmt.Printf("cambio utente: no — %s\n", st.Reason)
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
			return errors.New("corewm-ion non risponde: non posso verificare il blocco della sessione (--no-lock per cambiare utente lo stesso)")
		}
		if !skip {
			if lock {
				g, _ := config.Load()
				if g.Lock != "" {
					_ = exec.Command("sh", "-c", g.Lock).Start()
				}
			}
			locked := false
			for i := 0; i < 40 && !locked; i++ {
				var st struct {
					Locked bool `json:"bloccato"`
				}
				if comp.Ask(map[string]any{"cmd": "lock"}, &st) == nil && st.Locked {
					locked = true
					break
				}
				time.Sleep(150 * time.Millisecond)
			}
			if !locked {
				return errors.New("la sessione non si è bloccata: cambio utente annullato")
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
			IONUpdated bool   `json:"ion_aggiornato"`
			Version    string `json:"versione"`
		}
		if err := comp.Ask(map[string]any{"cmd": "reload"}, &r); err != nil {
			return err
		}
		msg := "Core:WM ricaricato: configurazione, tema, monitor e shell."
		if r.IONUpdated {
			msg = "Core:WM ricaricato. corewm-ion è stato aggiornato: la versione nuova parte quando esci e rientri (in uso la " + r.Version + ")."
		}
		if jsonOut {
			return printJSON(map[string]any{"ion_aggiornato": r.IONUpdated, "versione": r.Version, "messaggio": msg})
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
		if err := atLeast(args, 1, "action NOME"); err != nil {
			return err
		}
		ok := false
		for _, a := range config.ShortcutActions {
			ok = ok || a == args[0]
		}
		if !ok {
			return fmt.Errorf("action: azione sconosciuta %q (%s)", args[0], strings.Join(config.ShortcutActions, ", "))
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
			On map[string]bool `json:"acceso"`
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

	case "battery-notify":
		// usato da ION: avviso di batteria bassa o critica, con i testi tradotti
		if err := atLeast(args, 2, "battery-notify low|critical PERCENTO"); err != nil {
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
			Windows json.RawMessage `json:"finestre"`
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

	case "go", "move":
		if err := atLeast(args, 1, cmd+" N"); err != nil {
			return err
		}
		n, err := strconv.Atoi(args[0])
		if err != nil || n < 1 || n > 99 {
			return i18n.E("cli.numero_non_valido", args[0])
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
						return i18n.E("cli.numero_non_valido", args[i+1])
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
		if err := atLeast(args, 1, "lingua-set CODICE"); err != nil {
			return err
		}
		if !i18n.Exists(args[0]) {
			return i18n.E("cli.lingua_non_trovata", args[0])
		}
		if err := os.MkdirAll(dir, 0o755); err != nil {
			return err
		}
		if err := os.WriteFile(config.Path("lingua"), []byte(args[0]+"\n"), 0o644); err != nil {
			return err
		}
		i18n.Set(args[0], config.Path("lang"))
		return printJSON(map[string]any{"attiva": i18n.Activate()})

	case "launch":
		// lancia un'app dal suo .desktop (Exec con i codici di campo, Terminal,
		// Path, TryExec, azioni):  launch ID [--action AZIONE] [FILE|URL...]
		if err := atLeast(args, 1, "launch ID [--action AZIONE] [FILE|URL...]"); err != nil {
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
		for _, v := range entries {
			if err := launchEntry(v, "", nil, nil); err != nil {
				fmt.Fprintln(os.Stderr, "corewmctl: autostart:", err)
			}
		}
		return nil

	case "scenarios":
		l, err := scenarios.LoadAll(config.Path("scenari.toml"), config.Path("scenari.local.toml"))
		if err != nil {
			return err
		}
		return printJSON(l)

	case "scenario":
		if err := atLeast(args, 1, "scenario NOME"); err != nil {
			return err
		}
		l, err := scenarios.LoadAll(config.Path("scenari.toml"), config.Path("scenari.local.toml"))
		if err != nil {
			return err
		}
		s, ok := scenarios.Find(l, strings.Join(args, " "))
		if !ok {
			return i18n.E("cli.scenario_non_trovato", strings.Join(args, " "))
		}
		if err := requireION(); err != nil {
			return err
		}
		return scenarios.Run(s, 350*time.Millisecond, comp.Command)

	case "scenario-del":
		// solo quelli salvati da Core:WM; quelli di scenari.toml si tolgono a mano
		if err := atLeast(args, 1, "scenario-del NOME"); err != nil {
			return err
		}
		name := strings.Join(args, " ")
		if err := scenarios.Delete(config.Path("scenari.local.toml"), name); err != nil {
			if errors.Is(err, scenarios.ErrNotLocal) {
				return i18n.E("cli.scenario_non_locale", name)
			}
			return err
		}
		l, err := scenarios.LoadAll(config.Path("scenari.toml"), config.Path("scenari.local.toml"))
		if err != nil {
			return err
		}
		return printJSON(l)

	case "scenario-save":
		if err := atLeast(args, 1, "scenario-save NOME [DESCRIZIONE]"); err != nil {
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
			return errors.New("nessuna finestra da salvare")
		}
		if err := scenarios.Save(config.Path("scenari.local.toml"), s); err != nil {
			return err
		}
		if jsonOut {
			return printJSON(s)
		}
		fmt.Printf("scenario %q: %d finestre\n", s.Name, len(s.Steps))
		return nil

	case "langs":
		names := map[string]string{}
		for _, c := range i18n.Available() {
			names[c] = i18n.Name(c)
		}
		return printJSON(map[string]any{"attiva": i18n.Activate(), "disponibili": i18n.Available(), "nomi": names})

	case "texts":
		code := i18n.Activate()
		if len(args) > 0 {
			if !i18n.Exists(args[0]) {
				return i18n.E("cli.lingua_non_trovata", args[0])
			}
			code = args[0]
		}
		return printJSON(map[string]any{"lingua": code, "testi": i18n.All(code)})

	case "themes":
		return printJSON(themes.Names(config.Path("temi")))

	case "themes-all":
		out := []themes.Theme{}
		for _, n := range themes.Names(config.Path("temi")) {
			if t, err := themes.Load(config.Path("temi"), n); err == nil {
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
			out = append(out, map[string]any{"id": v.ID, "nome": v.Name, "categorie": v.Categories})
		}
		return printJSON(out)

	case "theme-save":
		// salva il tema attivo, con i colori scelti, come tema dell'utente e
		// lo rende attivo: colore_primario e colore_secondario tornano vuoti
		if err := atLeast(args, 1, "theme-save TITOLO [NOME]"); err != nil {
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
		if err := themes.Save(config.Path("temi"), name, args[0], t); err != nil {
			return err
		}
		_ = config.Set("colore_primario", "")
		_ = config.Set("colore_secondario", "")
		for k := range g.ThemeColors {
			_ = config.Set("colori_tema."+k, "")
		}
		if err := themes.SetActive(dir, config.Path("temi"), name); err != nil {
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
		if err := atLeast(args, 1, "theme-del NOME"); err != nil {
			return err
		}
		g, _ := config.Load()
		isActive := themes.Active(dir, g.Theme)
		if err := themes.Delete(config.Path("temi"), args[0]); err != nil {
			return err
		}
		// era quello attivo: si torna a Next (o al tema di serie con lo stesso nome)
		if isActive == args[0] {
			name := args[0]
			if _, err := themes.Load(config.Path("temi"), name); err != nil {
				name = "next"
			}
			_ = themes.SetActive(dir, config.Path("temi"), name)
			if t, err := loadTheme(g, name); err == nil {
				harmonize(t)
			}
		}
		return printJSON(themes.Names(config.Path("temi")))

	case "theme-set":
		if err := atLeast(args, 1, "tema-set NOME"); err != nil {
			return err
		}
		if err := themes.SetActive(dir, config.Path("temi"), args[0]); err != nil {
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
			name, err := themes.ForScheme(config.Path("temi"), t, schemeFrom(args[0]))
			if err != nil {
				return err
			}
			if err := themes.SetActive(dir, config.Path("temi"), name); err != nil {
				return err
			}
			if t, err = loadTheme(g, name); err != nil {
				return err
			}
			harmonize(t)
		}
		return printJSON(map[string]string{"tema": t.Name, "schema": t.Scheme, "gemello": t.Twin, "sistema": appearance.System()})
	}
	usage()
	return i18n.E("cli.sconosciuto", cmd)
}

// lancia trova la voce .desktop per ID e la avvia.
func launch(id, action string, file []string) error { return launchMode(id, action, file, "--anyway") }

// conflittoErr: l'app è aperta in un'altra sessione dello stesso utente.
type conflictErr struct{ c *instances.Conflict }

func (e *conflictErr) Error() string {
	return e.c.Program + " è già aperto in " + e.c.Processes[0].Session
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
		case "chiudi":
			mode = "--takeover"
		case "separato":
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
			return fmt.Errorf("%s non permette un profilo separato", name)
		}
		return launchEntry(v, action, file, extra)
	}
	return &conflictErr{c}
}

// extra: argomenti aggiunti dopo il programma (profilo separato).
func launchEntry(v *desktop.Entry, action string, file []string, extra []string) error {
	if !v.Installed() {
		return fmt.Errorf("%s: %s non è installato", v.ID, v.TryExec)
	}
	g, _ := config.Load()
	term := func(title string, argv ...string) []string {
		return config.TerminalWith(g.Terminal, title, argv...)
	}
	cmds, err := desktop.Commands(v, action, file, term)
	if err != nil {
		return err
	}
	for _, c := range cmds {
		if len(extra) > 0 {
			c = instances.Insert(c, extra)
		}
		if err := detachedIn(v.Path, c[0], c[1:]...); err != nil {
			return err
		}
	}
	return nil
}

// staccato avvia un programma in una sessione propria, senza aspettarlo.
func detached(name string, args ...string) error { return detachedIn("", name, args...) }

// staccatoIn avvia un programma in una cartella (Path delle voci .desktop),
// in una sessione propria, senza aspettarlo.
func detachedIn(dir, name string, args ...string) error {
	path, err := exec.LookPath(name)
	if err != nil {
		return i18n.E("cli.non_trovato_path", filepath.Base(name))
	}
	c := exec.Command(path, args...)
	if dir != "" {
		if st, err := os.Stat(dir); err == nil && st.IsDir() {
			c.Dir = dir
		}
	}
	c.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	c.Stdin, c.Stdout, c.Stderr = nil, nil, nil
	if err := c.Start(); err != nil {
		return err
	}
	return c.Process.Release()
}

// Ambiente è l'aspetto dell'ambiente di un host: colore del contorno ed
// etichetta per la barra del titolo. Colore vuoto: nessun ambiente.
// armonizza porta il tema alle app: schema chiaro/scuro (portale, GTK) e,
// se adwaita è attivo in corewm.toml, i colori per GTK3/GTK4/libadwaita.
// Gli errori si segnalano ma non fermano il comando.
// caricaTema: il tema con i colori primario e secondario dell'utente.
func loadTheme(g config.General, name string) (themes.Theme, error) {
	t, err := themes.Load(config.Path("temi"), name)
	if err == nil {
		themes.Customize(&t, g.PrimaryColor, g.SecondaryColor)
		themes.Override(&t, g.ThemeColors)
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
		fmt.Fprintln(os.Stderr, "corewmctl: icone:", err)
	}
	others = append(others, icons...)
	if done == nil {
		done = []string{}
	}
	return append(done, others...)
}

type Environment struct {
	Host       string `json:"host"`
	State      string `json:"stato"`
	Kind       string `json:"tipo"`
	Color      string `json:"colore"`
	Background string `json:"fondo"`
	Label      string `json:"etichetta"`
}

func environmentOf(dir string, inv *hosts.Inventory, name string) Environment {
	h := inv.Resolve(name)
	g, _ := config.Load()
	t, _ := loadTheme(g, themes.Active(dir, g.Theme))
	a := Environment{Host: name, State: h.State, Kind: h.Kind, Color: h.Color, Background: t.Colors.Background}
	if a.Color == "" {
		switch h.State {
		case "produzione":
			a.Color = t.Colors.Production
		case "test":
			a.Color = t.Colors.Test
		case "manutenzione":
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
	return i18n.E("cli.ion_assente")
}

// ponteDBus serve sul bus della console (DBUS_SESSION_BUS_ADDRESS) i nomi che devono
// restare uno solo per utente, come i portachiavi, inoltrandoli al bus dell'utente
// (COREWM_BUS_UTENTE, se no $XDG_RUNTIME_DIR/bus). Resta attivo finché serve.
func dbusBridge(names []string) error {
	tty := os.Getenv("DBUS_SESSION_BUS_ADDRESS")
	usr := os.Getenv("COREWM_BUS_UTENTE")
	if usr == "" && os.Getenv("XDG_RUNTIME_DIR") != "" {
		usr = "unix:path=" + filepath.Join(os.Getenv("XDG_RUNTIME_DIR"), "bus")
	}
	if tty == "" || usr == "" {
		return errors.New("dbus-bridge: servono DBUS_SESSION_BUS_ADDRESS e il bus dell'utente")
	}
	if len(names) == 0 {
		names = strings.Fields(os.Getenv("COREWM_PONTE"))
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
		fmt.Fprintf(os.Stderr, "corewmctl dbus-bridge: %s inoltrato dal bus dell'utente\n", n)
		active++
		go func() { done <- fmt.Sprintf("%s: %v", n, p.Serve()) }()
	}
	for ; active > 0; active-- {
		fmt.Fprintf(os.Stderr, "corewmctl dbus-bridge: %s\n", <-done)
	}
	return nil
}
