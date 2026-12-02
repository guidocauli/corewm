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
	"corewm/internal/cambio"
	"corewm/internal/istanze"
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

	"corewm/internal/aspetto"
	"corewm/internal/comp"
	"corewm/internal/config"
	"corewm/internal/desktop"
	"corewm/internal/fonti"
	"corewm/internal/hosts"
	"corewm/internal/i18n"
	"corewm/internal/ponte"
	"corewm/internal/recent"
	"corewm/internal/scenari"
	"corewm/internal/stats"
	"corewm/internal/temi"
)

const versione = "0.10.0"

const crediti = "Guido Cauli <guido.cauli@gmail.com>"

func uso() {
	fmt.Fprintf(os.Stderr, "corewmctl %s — Core:WM\n%s\n\n", versione, crediti)
	fmt.Fprintln(os.Stderr, i18n.T("cli.uso", strings.Join(hosts.CampiValidi, ", "), strings.Join(config.ChiaviModificabili, ", "), config.Dir()))
}

// impostaLingua sceglie la lingua: corewm.toml, poi LANG, poi inglese.
func impostaLingua() {
	g, _ := config.Carica()
	codice := g.Lingua
	if codice == "" {
		codice = i18n.DaAmbiente()
	}
	i18n.Imposta(codice, config.Path("lang"))
}

var jsonOut bool

func main() {
	impostaLingua()
	args := os.Args[1:]
	var resto []string
	for _, a := range args {
		switch a {
		case "--json", "-j":
			jsonOut = true
		case "-h", "--help", "help":
			uso()
			return
		case "--version", "-V":
			resto = append(resto, "version")
		default:
			resto = append(resto, a)
		}
	}
	if len(resto) == 0 {
		uso()
		os.Exit(2)
	}
	if err := esegui(resto[0], resto[1:]); err != nil {
		var c *conflittoErr
		if errors.As(err, &c) {
			// l'app è aperta in un'altra sessione: la shell chiede cosa fare
			if jsonOut {
				_ = stampaJSON(map[string]any{"conflitto": c.c})
			} else {
				là := c.c.Processi[0].Sessione
				fmt.Fprintf(os.Stderr, "corewmctl: %s è già aperto su %s: --takeover lo chiude su %s e lo apre su %s", c.c.Programma, là, là, c.c.Qui)
				if c.c.Separabile {
					fmt.Fprintf(os.Stderr, ", --separate lo apre su %s con un profilo a parte", c.c.Qui)
				}
				fmt.Fprintln(os.Stderr)
			}
			os.Exit(3)
		}
		fmt.Fprintln(os.Stderr, "corewmctl:", err)
		os.Exit(1)
	}
}

func stampaJSON(v any) error {
	enc := json.NewEncoder(os.Stdout)
	if !jsonOut {
		enc.SetIndent("", "  ")
	}
	return enc.Encode(v)
}

func almeno(args []string, n int, forma string) error {
	if len(args) < n {
		return i18n.E("cli.forma", forma)
	}
	return nil
}

// aliasItaliani: i nomi dei comandi fino alla 0.6, ancora accettati.
var aliasItaliani = map[string]string{
	"aspetto": "appearance",
	"apri":    "open", "esci": "exit", "finestre": "windows", "spazi": "workspaces",
	"vai": "go", "sposta": "move", "ambiente": "environment", "lingua-set": "lang-set",
	"scenari": "scenarios", "lingue": "langs", "testi": "texts", "temi": "themes",
	"temi-tutti": "themes-all", "note": "notes", "fonti-notifiche": "notify-sources", "nido": "nest", "cambia-utente": "switch-user", "predefinite": "defaults", "predefinita": "default-get", "predefinita-set": "default-set", "nota-nuova": "note-new", "nota-elimina": "note-del", "ponte-dbus": "dbus-bridge", "tema": "theme", "tema-set": "theme-set", "tema-salva": "theme-save", "scenario-elimina": "scenario-del", "tema-elimina": "theme-del", "schema": "scheme",
}

// schemaDa accetta light/dark oltre a chiaro/scuro.
func schemaDa(s string) string {
	switch s {
	case "light":
		return "chiaro"
	case "dark":
		return "scuro"
	}
	return s
}

func esegui(cmd string, args []string) error {
	if en, ok := aliasItaliani[cmd]; ok {
		cmd = en
	}
	dir := config.Dir()
	switch cmd {
	case "version":
		if jsonOut {
			return stampaJSON(map[string]string{"programma": "corewmctl", "versione": versione, "crediti": crediti})
		}
		fmt.Printf("corewmctl %s — Core:WM\n%s\n%s\n", versione, crediti, i18n.T("cli.licenza"))
		return nil

	case "config":
		g, err := config.Carica()
		if err != nil {
			return err
		}
		return stampaJSON(g)

	case "hosts":
		inv, err := hosts.Carica(dir)
		if err != nil {
			return err
		}
		elenco := inv.Elenco()
		if jsonOut {
			return stampaJSON(elenco)
		}
		w := tabwriter.NewWriter(os.Stdout, 0, 2, 2, ' ', 0)
		fmt.Fprintln(w, i18n.T("cli.intestazione_hosts"))
		for _, h := range elenco {
			fmt.Fprintf(w, "%s\t%s\t%s\t%s\t%s\t%s\n", h.Nome, h.Indirizzo, h.Stato, h.Tipo, h.Gruppo, h.Scopo)
		}
		return w.Flush()

	case "host":
		if err := almeno(args, 1, "host NOME"); err != nil {
			return err
		}
		inv, err := hosts.Carica(dir)
		if err != nil {
			return err
		}
		return stampaJSON(inv.Risolvi(args[0]))

	case "host-set":
		if err := almeno(args, 2, "host-set NOME CAMPO [VALORE]"); err != nil {
			return err
		}
		inv, err := hosts.Carica(dir)
		if err != nil {
			return err
		}
		if strings.Contains(args[1], "=") {
			// forma: host-set NOME campo=valore [campo=valore...]
			for _, coppia := range args[1:] {
				k, v, _ := strings.Cut(coppia, "=")
				if err := inv.Imposta(args[0], k, v); err != nil {
					return err
				}
			}
		} else if err := inv.Imposta(args[0], args[1], strings.Join(args[2:], " ")); err != nil {
			return err
		}
		inv2, err := hosts.Carica(dir)
		if err != nil {
			return err
		}
		return stampaJSON(inv2.Risolvi(args[0]))

	case "host-del":
		if err := almeno(args, 1, "host-del NOME"); err != nil {
			return err
		}
		inv, err := hosts.Carica(dir)
		if err != nil {
			return err
		}
		soloLocale := len(args) > 1 && (args[1] == "--local" || args[1] == "--locale")
		if err := inv.Elimina(args[0], soloLocale); err != nil {
			if errors.Is(err, hosts.ErrPrincipale) {
				return i18n.E("hosts.definito_principale", args[0])
			}
			return err
		}
		return stampaJSON(map[string]any{"eliminato": args[0]})

	case "config-get":
		// il valore di una chiave, senza JSON (per gli script): icone, file.vista…
		if err := almeno(args, 1, "config-get CHIAVE"); err != nil {
			return err
		}
		g, err := config.Carica()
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
		if err := almeno(args, 1, "config-set CHIAVE [VALORE]"); err != nil {
			return err
		}
		err := config.Imposta(args[0], strings.Join(args[1:], " "),
			i18n.T("cli.config_locale_1"), i18n.T("cli.config_locale_2"))
		if errors.Is(err, config.ErrChiave) {
			return i18n.E("cli.chiave_sconosciuta", args[0], strings.Join(config.ChiaviModificabili, ", "))
		}
		if err != nil {
			return err
		}
		g, err := config.Carica()
		if err != nil {
			return err
		}
		// colori del tema: ION rilegge il tema quando il file "tema" cambia
		coloriTema := args[0] == "colore_primario" || args[0] == "colore_secondario" || strings.HasPrefix(args[0], "colori_tema.")
		if coloriTema {
			_ = temi.ImpostaAttivo(dir, config.Path("temi"), temi.Attivo(dir, g.Tema))
		}
		if args[0] == "adwaita" || args[0] == "icone" || coloriTema {
			if t, err := caricaTema(g, temi.Attivo(dir, g.Tema)); err == nil {
				armonizza(t)
			}
		}
		return stampaJSON(g)

	case "appearance":
		// porta schema e colori del tema attivo alle app (portale, GTK, libadwaita)
		g, _ := config.Carica()
		t, err := caricaTema(g, temi.Attivo(dir, g.Tema))
		if err != nil {
			return err
		}
		return stampaJSON(armonizza(t))

	case "multi":
		return comandoMulti(dir, args)
	case "hosts-status":
		return comandoStatoHost(dir, args)
	case "tunnel":
		return comandoTunnel(dir, args)
	case "snippet":
		return comandoSnippet(dir, args)
	case "session-save", "session-restore":
		return comandoSessione(cmd, args)
	case "record":
		return comandoRegistra(args)
	case "qr":
		return comandoQR(args)

	case "ssh", "ssh-failed", "sftp", "ssh-copy-id", "ping", "ssh-keys", "ssh-key-new", "ssh-key-add", "ssh-agent", "ssh-agent-env", "ssh-import":
		return comandoSSH(dir, cmd, args)

	case "recent":
		n := 20
		if len(args) > 0 {
			v, err := strconv.Atoi(args[0])
			if err != nil || v < 1 {
				return i18n.E("cli.numero_non_valido", args[0])
			}
			n = v
		}
		docs, err := recent.Leggi(recent.File(), n)
		if err != nil {
			return err
		}
		return stampaJSON(docs)

	case "stats":
		r, err := stats.Leggi("/", 300*time.Millisecond)
		if err != nil {
			return err
		}
		return stampaJSON(r)

	case "open":
		// core-open: apre file e URL con l'app predefinita, guardando se è
		// già aperta su un'altra console (vedi apri.go)
		if err := almeno(args, 1, "open FILE|URL [--takeover|--separate]"); err != nil {
			return err
		}
		return apriCon(args)

	case "term":
		if err := almeno(args, 1, "term COMANDO..."); err != nil {
			return err
		}
		g, err := config.Carica()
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
		c := config.TerminaleCon(g.Terminale, argv[0], argv...)
		return staccato(c[0], c[1:]...)

	case "scratch":
		// mostra il terminale rapido se esiste, altrimenti lo apre
		if err := richiediION(); err != nil {
			return err
		}
		var r struct {
			Esiste bool `json:"esiste"`
		}
		if err := comp.Chiedi(map[string]any{"cmd": "scratch"}, &r); err == nil && r.Esiste {
			return nil
		}
		g, err := config.Carica()
		if err != nil {
			return err
		}
		c := config.AppIDCon(g.Terminale, "corewm-scratch")
		return staccato(c[0], c[1:]...)

	case "focus":
		if err := richiediION(); err != nil {
			return err
		}
		nome := ""
		l, err := comp.Finestre()
		if err != nil {
			return err
		}
		for _, f := range l {
			if f.Attiva {
				nome = hosts.DaTitolo(f.Titolo)
			}
		}
		if nome == "" {
			return stampaJSON(map[string]any{})
		}
		inv, err := hosts.Carica(dir)
		if err != nil {
			return err
		}
		return stampaJSON(inv.Risolvi(nome))

	case "notify-sources":
		legaAlGenitore()
		// fonti di notifiche di [notifiche]: una riga JSON per notifica, finché
		// la shell non lo ferma (se la shell cade, la prima scrittura sulla
		// pipe chiusa lo termina)
		g, err := config.Carica()
		if err != nil {
			return err
		}
		ctx, ferma := signal.NotifyContext(context.Background(), syscall.SIGTERM, syscall.SIGINT)
		defer ferma()
		l := g.Fonti()
		if len(l) == 0 {
			<-ctx.Done()
			return nil
		}
		fonti.Avvia(ctx, l, fonti.NuovaUscita(os.Stdout))
		return nil

	case "defaults", "default-get", "default-set":
		return comandoPredefinite(cmd, args)

	case "fm-serve":
		return fmServi(dir)

	case "notes", "note-new", "note-del":
		return comandoNote(cmd, args)

	case "outputs", "output-set", "output-apply", "output-primary", "output-new", "output-arrange":
		return comandoMonitor(cmd, args)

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
		return comp.Comando("task-rect", map[string]any{"app": args[0], "output": args[1],
			"x": n[0], "y": n[1], "w": n[2], "h": n[3]})

	case "dbus-bridge":
		return ponteDBus(args)

	case "window":
		// window AZIONE ID: close, float, minimize, restore, maximize,
		// fullscreen, group, focus su una finestra (id da "windows")
		if err := almeno(args, 2, "window close|float|minimize|restore|maximize|fullscreen|group|focus ID"); err != nil {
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
		if err := richiediION(); err != nil {
			return err
		}
		return comp.Comando(args[0], map[string]any{"id": id})

	case "shell-call":
		// chiama la shell di questa sessione (qs ipc call …), anche quando
		// su altre console girano altre sessioni Core:WM
		if err := almeno(args, 2, "shell-call BERSAGLIO FUNZIONE [ARGOMENTI…]"); err != nil {
			return err
		}
		c := exec.Command("qs", comp.ArgomentiShell(args...)...)
		c.Stdout, c.Stderr = os.Stdout, os.Stderr
		return c.Run()

	case "switch-user":
		// torna alla schermata di accesso (LightDM, SDDM, GDM); --check dice solo se si può
		if len(args) > 0 && args[0] == "--check" {
			st := cambio.Rileva()
			if jsonOut {
				return stampaJSON(st)
			}
			if st.Possibile {
				fmt.Printf("cambio utente: sì (%s, %s)\n", st.Gestore, st.Modo)
			} else {
				fmt.Printf("cambio utente: no — %s\n", st.Motivo)
			}
			return nil
		}
		// la sessione che resta aperta dev'essere bloccata: con ION si aspetta
		// il blocco (lo chiede la shell, o --lock qui); --no-lock lo salta
		// se il login manager non lo permette non si blocca nulla
		if st := cambio.Rileva(); !st.Possibile {
			return errors.New(st.Motivo)
		}
		blocca, salta := false, false
		for _, a := range args {
			blocca = blocca || a == "--lock"
			salta = salta || a == "--no-lock"
		}
		if !salta && !comp.Attivo() {
			// senza ION non si può sapere se la sessione è bloccata
			return errors.New("corewm-ion non risponde: non posso verificare il blocco della sessione (--no-lock per cambiare utente lo stesso)")
		}
		if !salta {
			if blocca {
				g, _ := config.Carica()
				if g.Blocco != "" {
					_ = exec.Command("sh", "-c", g.Blocco).Start()
				}
			}
			bloccata := false
			for i := 0; i < 40 && !bloccata; i++ {
				var st struct {
					Bloccato bool `json:"bloccato"`
				}
				if comp.Chiedi(map[string]any{"cmd": "lock"}, &st) == nil && st.Bloccato {
					bloccata = true
					break
				}
				time.Sleep(150 * time.Millisecond)
			}
			if !bloccata {
				return errors.New("la sessione non si è bloccata: cambio utente annullato")
			}
		}
		return cambio.Cambia()

	case "reload":
		// dopo un aggiornamento: ION rilegge tema, configurazione e monitor e
		// riavvia la shell con i file nuovi
		if err := richiediION(); err != nil {
			return err
		}
		var r struct {
			IONAggiornato bool   `json:"ion_aggiornato"`
			Versione      string `json:"versione"`
		}
		if err := comp.Chiedi(map[string]any{"cmd": "reload"}, &r); err != nil {
			return err
		}
		msg := "Core:WM ricaricato: configurazione, tema, monitor e shell."
		if r.IONAggiornato {
			msg = "Core:WM ricaricato. corewm-ion è stato aggiornato: la versione nuova parte quando esci e rientri (in uso la " + r.Versione + ")."
		}
		if jsonOut {
			return stampaJSON(map[string]any{"ion_aggiornato": r.IONAggiornato, "versione": r.Versione, "messaggio": msg})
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
		if err := almeno(args, 1, "action NOME"); err != nil {
			return err
		}
		ok := false
		for _, a := range config.AzioniScorciatoie {
			ok = ok || a == args[0]
		}
		if !ok {
			return fmt.Errorf("action: azione sconosciuta %q (%s)", args[0], strings.Join(config.AzioniScorciatoie, ", "))
		}
		if err := richiediION(); err != nil {
			return err
		}
		return comp.Comando("action", map[string]any{"name": args[0]})

	case "nest":
		// nido degli spazi di lavoro (come Super+Shift+Tab)
		if err := richiediION(); err != nil {
			return err
		}
		return comp.Comando("nest", nil)

	case "expose":
		// vista delle finestre dello spazio (come Super+Tab)
		if err := richiediION(); err != nil {
			return err
		}
		return comp.Comando("expose", nil)

	case "dpms":
		// riposo dei monitor: off, on, toggle, status (tutti o uno)
		if err := richiediION(); err != nil {
			return err
		}
		modo, uscita := "status", ""
		if len(args) > 0 {
			modo = args[0]
		}
		if len(args) > 1 {
			uscita = args[1]
		}
		var r struct {
			Acceso map[string]bool `json:"acceso"`
		}
		if err := comp.Chiedi(map[string]any{"cmd": "dpms", "mode": modo, "output": uscita}, &r); err != nil {
			return err
		}
		if jsonOut {
			return stampaJSON(r.Acceso)
		}
		nomi := make([]string, 0, len(r.Acceso))
		for n := range r.Acceso {
			nomi = append(nomi, n)
		}
		sort.Strings(nomi)
		for _, n := range nomi {
			stato := "on"
			if !r.Acceso[n] {
				stato = "off"
			}
			fmt.Printf("%s\t%s\n", n, stato)
		}
		return nil

	case "power":
		if err := richiediION(); err != nil {
			return err
		}
		var r map[string]any
		if err := comp.Chiedi(map[string]any{"cmd": "power"}, &r); err != nil {
			return err
		}
		delete(r, "ok")
		return stampaJSON(r)

	case "battery-notify":
		// usato da ION: avviso di batteria bassa o critica, con i testi tradotti
		if err := almeno(args, 2, "battery-notify low|critical PERCENTO"); err != nil {
			return err
		}
		return avvisoBatteria(args[0], args[1])

	case "exit":
		if err := richiediION(); err != nil {
			return err
		}
		return comp.Comando("exit", nil)

	case "windows":
		// finestre di ION con app_id, titolo e misure minime e massime: serve
		// a scrivere le regole "fluttuanti" di corewm.toml
		if err := richiediION(); err != nil {
			return err
		}
		var r struct {
			Finestre json.RawMessage `json:"finestre"`
		}
		if err := comp.Chiedi(map[string]any{"cmd": "windows"}, &r); err != nil {
			return err
		}
		var v any
		if err := json.Unmarshal(r.Finestre, &v); err != nil {
			return err
		}
		return stampaJSON(v)

	case "workspaces":
		// spazi di lavoro di ION; con --segui una riga a ogni cambio
		segui := len(args) > 0 && (args[0] == "--follow" || args[0] == "--segui")
		if segui {
			legaAlGenitore()
		}
		ultimo := ""
		stampa := func(l any) {
			b, _ := json.Marshal(l)
			if string(b) != ultimo {
				ultimo = string(b)
				os.Stdout.Write(append(b, '\n'))
			}
		}
		if err := richiediION(); err != nil {
			return err
		}
		if segui {
			return comp.Segui(func(st comp.Stato) { stampa(st.Spazi) })
		}
		l, err := comp.Spazi()
		if err != nil {
			return err
		}
		stampa(l)
		return nil

	case "go", "move":
		if err := almeno(args, 1, cmd+" N"); err != nil {
			return err
		}
		n, err := strconv.Atoi(args[0])
		if err != nil || n < 1 || n > 99 {
			return i18n.E("cli.numero_non_valido", args[0])
		}
		if err := richiediION(); err != nil {
			return err
		}
		campi := map[string]any{"number": n}
		// move N --stay [--id ID | --app APP --title TITOLO]: manda una finestra e resta
		for i := 1; i < len(args); i++ {
			switch args[i] {
			case "--stay", "--resta":
				campi["stay"] = true
			case "--app", "--title":
				if i+1 < len(args) {
					campi[strings.TrimPrefix(args[i], "--")] = args[i+1]
					i++
				}
			case "--id":
				if i+1 < len(args) {
					id, err := strconv.Atoi(args[i+1])
					if err != nil || id < 1 {
						return i18n.E("cli.numero_non_valido", args[i+1])
					}
					campi["id"] = id
					i++
				}
			}
		}
		return comp.Comando(cmd, campi)

	case "environment":
		// ambiente di uno o più host, per le barre del titolo di corewm-ion
		inv, err := hosts.Carica(dir)
		if err != nil {
			return err
		}
		l := []Ambiente{}
		for _, n := range args {
			l = append(l, ambienteDi(dir, inv, n))
		}
		return stampaJSON(l)

	case "lang-set":
		if err := almeno(args, 1, "lingua-set CODICE"); err != nil {
			return err
		}
		if !i18n.Esiste(args[0]) {
			return i18n.E("cli.lingua_non_trovata", args[0])
		}
		if err := os.MkdirAll(dir, 0o755); err != nil {
			return err
		}
		if err := os.WriteFile(config.Path("lingua"), []byte(args[0]+"\n"), 0o644); err != nil {
			return err
		}
		i18n.Imposta(args[0], config.Path("lang"))
		return stampaJSON(map[string]any{"attiva": i18n.Attiva()})

	case "launch":
		// lancia un'app dal suo .desktop (Exec con i codici di campo, Terminal,
		// Path, TryExec, azioni):  launch ID [--action AZIONE] [FILE|URL...]
		if err := almeno(args, 1, "launch ID [--action AZIONE] [FILE|URL...]"); err != nil {
			return err
		}
		id, azione, file := args[0], "", []string{}
		modo := ""
		for i := 1; i < len(args); i++ {
			if args[i] == "--action" && i+1 < len(args) {
				azione = args[i+1]
				i++
				continue
			}
			// app aperta in un'altra sessione: --takeover la chiude là,
			// --separate la apre qui con un profilo a parte, --anyway la
			// lancia com'è (senza controllo)
			if args[i] == "--takeover" || args[i] == "--separate" || args[i] == "--anyway" {
				modo = args[i]
				continue
			}
			file = append(file, args[i])
		}
		return lanciaModo(id, azione, file, modo)

	case "autostart":
		// avvio automatico XDG (~/.config/autostart, /etc/xdg/autostart);
		// con --list solo l'elenco. Lo esegue ION all'inizio della sessione.
		voci := desktop.Autostart()
		if len(args) > 0 && args[0] == "--list" {
			return stampaJSON(voci)
		}
		// prima delle app: trovano già schema e colori del tema
		g, _ := config.Carica()
		if t, err := caricaTema(g, temi.Attivo(dir, g.Tema)); err == nil {
			armonizza(t)
		}
		for _, v := range voci {
			if err := lanciaVoce(v, "", nil, nil); err != nil {
				fmt.Fprintln(os.Stderr, "corewmctl: autostart:", err)
			}
		}
		return nil

	case "scenarios":
		l, err := scenari.CaricaTutti(config.Path("scenari.toml"), config.Path("scenari.local.toml"))
		if err != nil {
			return err
		}
		return stampaJSON(l)

	case "scenario":
		if err := almeno(args, 1, "scenario NOME"); err != nil {
			return err
		}
		l, err := scenari.CaricaTutti(config.Path("scenari.toml"), config.Path("scenari.local.toml"))
		if err != nil {
			return err
		}
		s, ok := scenari.Trova(l, strings.Join(args, " "))
		if !ok {
			return i18n.E("cli.scenario_non_trovato", strings.Join(args, " "))
		}
		if err := richiediION(); err != nil {
			return err
		}
		return scenari.Esegui(s, 350*time.Millisecond, comp.Comando)

	case "scenario-del":
		// solo quelli salvati da Core:WM; quelli di scenari.toml si tolgono a mano
		if err := almeno(args, 1, "scenario-del NOME"); err != nil {
			return err
		}
		nome := strings.Join(args, " ")
		if err := scenari.Elimina(config.Path("scenari.local.toml"), nome); err != nil {
			if errors.Is(err, scenari.ErrNonLocale) {
				return i18n.E("cli.scenario_non_locale", nome)
			}
			return err
		}
		l, err := scenari.CaricaTutti(config.Path("scenari.toml"), config.Path("scenari.local.toml"))
		if err != nil {
			return err
		}
		return stampaJSON(l)

	case "scenario-save":
		if err := almeno(args, 1, "scenario-save NOME [DESCRIZIONE]"); err != nil {
			return err
		}
		if err := richiediION(); err != nil {
			return err
		}
		s, err := scenarioDaFinestre(args[0], strings.Join(args[1:], " "))
		if err != nil {
			return err
		}
		if len(s.Passi) == 0 {
			return errors.New("nessuna finestra da salvare")
		}
		if err := scenari.Salva(config.Path("scenari.local.toml"), s); err != nil {
			return err
		}
		if jsonOut {
			return stampaJSON(s)
		}
		fmt.Printf("scenario %q: %d finestre\n", s.Nome, len(s.Passi))
		return nil

	case "langs":
		nomi := map[string]string{}
		for _, c := range i18n.Disponibili() {
			nomi[c] = i18n.Nome(c)
		}
		return stampaJSON(map[string]any{"attiva": i18n.Attiva(), "disponibili": i18n.Disponibili(), "nomi": nomi})

	case "texts":
		codice := i18n.Attiva()
		if len(args) > 0 {
			if !i18n.Esiste(args[0]) {
				return i18n.E("cli.lingua_non_trovata", args[0])
			}
			codice = args[0]
		}
		return stampaJSON(map[string]any{"lingua": codice, "testi": i18n.Tutti(codice)})

	case "themes":
		return stampaJSON(temi.Nomi(config.Path("temi")))

	case "themes-all":
		out := []temi.Tema{}
		for _, n := range temi.Nomi(config.Path("temi")) {
			if t, err := temi.Carica(config.Path("temi"), n); err == nil {
				out = append(out, t)
			}
		}
		return stampaJSON(out)

	case "theme":
		g, _ := config.Carica()
		nome := temi.Attivo(dir, g.Tema)
		if len(args) > 0 {
			nome = args[0]
		}
		t, err := caricaTema(g, nome)
		if err != nil {
			return err
		}
		return stampaJSON(t)

	case "apps":
		// le app da mostrare secondo la specifica Desktop Entry: niente
		// Hidden o NoDisplay, OnlyShowIn/NotShowIn per XDG_CURRENT_DESKTOP,
		// TryExec installato; la prima cartella di XDG_DATA_DIRS vince
		out := []map[string]any{}
		for _, v := range desktop.Tutte() {
			if v.NonMostrare || !v.Visibile() || !v.Installata() {
				continue
			}
			out = append(out, map[string]any{"id": v.ID, "nome": v.Nome, "categorie": v.Categorie})
		}
		return stampaJSON(out)

	case "theme-save":
		// salva il tema attivo, con i colori scelti, come tema dell'utente e
		// lo rende attivo: colore_primario e colore_secondario tornano vuoti
		if err := almeno(args, 1, "theme-save TITOLO [NOME]"); err != nil {
			return err
		}
		g, _ := config.Carica()
		t, err := caricaTema(g, temi.Attivo(dir, g.Tema))
		if err != nil {
			return err
		}
		nome := temi.NomeDa(args[0])
		if len(args) > 1 {
			nome = args[1]
		}
		if err := temi.Salva(config.Path("temi"), nome, args[0], t); err != nil {
			return err
		}
		_ = config.Imposta("colore_primario", "")
		_ = config.Imposta("colore_secondario", "")
		for k := range g.ColoriTema {
			_ = config.Imposta("colori_tema."+k, "")
		}
		if err := temi.ImpostaAttivo(dir, config.Path("temi"), nome); err != nil {
			return err
		}
		g, _ = config.Carica()
		t, err = caricaTema(g, nome)
		if err != nil {
			return err
		}
		armonizza(t)
		return stampaJSON(t)

	case "theme-del":
		if err := almeno(args, 1, "theme-del NOME"); err != nil {
			return err
		}
		g, _ := config.Carica()
		attivo := temi.Attivo(dir, g.Tema)
		if err := temi.Elimina(config.Path("temi"), args[0]); err != nil {
			return err
		}
		// era quello attivo: si torna a Next (o al tema di serie con lo stesso nome)
		if attivo == args[0] {
			nome := args[0]
			if _, err := temi.Carica(config.Path("temi"), nome); err != nil {
				nome = "next"
			}
			_ = temi.ImpostaAttivo(dir, config.Path("temi"), nome)
			if t, err := caricaTema(g, nome); err == nil {
				armonizza(t)
			}
		}
		return stampaJSON(temi.Nomi(config.Path("temi")))

	case "theme-set":
		if err := almeno(args, 1, "tema-set NOME"); err != nil {
			return err
		}
		if err := temi.ImpostaAttivo(dir, config.Path("temi"), args[0]); err != nil {
			return err
		}
		g, _ := config.Carica()
		t, err := caricaTema(g, args[0])
		if err != nil {
			return err
		}
		// le app seguono lo schema del tema (portale, GTK)
		armonizza(t)
		return stampaJSON(t)

	case "scheme":
		g, _ := config.Carica()
		t, err := caricaTema(g, temi.Attivo(dir, g.Tema))
		if err != nil {
			return err
		}
		if len(args) > 0 {
			nome, err := temi.PerSchema(config.Path("temi"), t, schemaDa(args[0]))
			if err != nil {
				return err
			}
			if err := temi.ImpostaAttivo(dir, config.Path("temi"), nome); err != nil {
				return err
			}
			if t, err = caricaTema(g, nome); err != nil {
				return err
			}
			armonizza(t)
		}
		return stampaJSON(map[string]string{"tema": t.Nome, "schema": t.Schema, "gemello": t.Gemello, "sistema": aspetto.Sistema()})
	}
	uso()
	return i18n.E("cli.sconosciuto", cmd)
}

// lancia trova la voce .desktop per ID e la avvia.
func lancia(id, azione string, file []string) error { return lanciaModo(id, azione, file, "--anyway") }

// conflittoErr: l'app è aperta in un'altra sessione dello stesso utente.
type conflittoErr struct{ c *istanze.Conflitto }

func (e *conflittoErr) Error() string {
	return e.c.Programma + " è già aperto in " + e.c.Processi[0].Sessione
}

// lanciaModo lancia un'app guardando prima se è aperta in un'altra sessione
// (un'altra console): modo "" chiede (errore conflittoErr), "--takeover" la
// chiude là, "--separate" la apre con un profilo a parte, "--anyway" non guarda.
func lanciaModo(id, azione string, file []string, modo string) error {
	v, err := desktop.Trova(id)
	if err != nil {
		return err
	}
	if modo == "--anyway" {
		return lanciaVoce(v, azione, file, nil)
	}
	g, _ := config.Carica()
	cmds, err := desktop.Comandi(v, azione, file, func(titolo string, argv ...string) []string {
		return config.TerminaleCon(g.Terminale, titolo, argv...)
	})
	if err != nil || len(cmds) == 0 || v.Terminale {
		return lanciaVoce(v, azione, file, nil)
	}
	nome, flatpak := istanze.Programma(cmds[0])
	c := istanze.Cerca(nome)
	if c == nil {
		return lanciaVoce(v, azione, file, nil)
	}
	if flatpak {
		c.Separabile = false
	}
	if modo == "" {
		// scelta ricordata in [istanze] (app = chiudi | separato)
		// la chiave è l'id dell'app senza .desktop (come lo salva la shell)
		scelta := g.Istanze[strings.TrimSuffix(v.ID, ".desktop")]
		if scelta == "" {
			scelta = g.Istanze[v.ID]
		}
		switch scelta {
		case "chiudi":
			modo = "--takeover"
		case "separato":
			if c.Separabile {
				modo = "--separate"
			}
		}
	}
	switch modo {
	case "--takeover":
		if err := istanze.Chiudi(c, 15*time.Second); err != nil {
			return err
		}
		return lanciaVoce(v, azione, file, nil)
	case "--separate":
		extra, err := istanze.ArgomentiProfilo(nome)
		if err != nil || !c.Separabile {
			return fmt.Errorf("%s non permette un profilo separato", nome)
		}
		return lanciaVoce(v, azione, file, extra)
	}
	return &conflittoErr{c}
}

// extra: argomenti aggiunti dopo il programma (profilo separato).
func lanciaVoce(v *desktop.Voce, azione string, file []string, extra []string) error {
	if !v.Installata() {
		return fmt.Errorf("%s: %s non è installato", v.ID, v.TryExec)
	}
	g, _ := config.Carica()
	term := func(titolo string, argv ...string) []string {
		return config.TerminaleCon(g.Terminale, titolo, argv...)
	}
	cmds, err := desktop.Comandi(v, azione, file, term)
	if err != nil {
		return err
	}
	for _, c := range cmds {
		if len(extra) > 0 {
			c = istanze.Inserisci(c, extra)
		}
		if err := staccatoIn(v.Percorso, c[0], c[1:]...); err != nil {
			return err
		}
	}
	return nil
}

// staccato avvia un programma in una sessione propria, senza aspettarlo.
func staccato(nome string, args ...string) error { return staccatoIn("", nome, args...) }

// staccatoIn avvia un programma in una cartella (Path delle voci .desktop),
// in una sessione propria, senza aspettarlo.
func staccatoIn(dir, nome string, args ...string) error {
	path, err := exec.LookPath(nome)
	if err != nil {
		return i18n.E("cli.non_trovato_path", filepath.Base(nome))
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
func caricaTema(g config.Generale, nome string) (temi.Tema, error) {
	t, err := temi.Carica(config.Path("temi"), nome)
	if err == nil {
		temi.Personalizza(&t, g.ColorePrimario, g.ColoreSecondario)
		temi.Sovrascrivi(&t, g.ColoriTema)
	}
	return t, err
}

func armonizza(t temi.Tema) []string {
	fatti, err := aspetto.Applica(t.Schema)
	if err != nil {
		fmt.Fprintln(os.Stderr, "corewmctl:", err)
	}
	g, _ := config.Carica()
	c := t.Colori
	p := aspetto.Palette{
		Fondo: c.Fondo, Superficie: c.Superficie, Pannello: c.Pannello, Linea: c.LineaInattiva,
		Testo: c.Testo, TestoTenue: c.TestoTenue, Accento: c.Accento, Critico: c.Critico,
	}
	altri, err := aspetto.Adwaita(p, g.Adwaita)
	if err != nil {
		fmt.Fprintln(os.Stderr, "corewmctl: adwaita:", err)
	}
	icone, err := aspetto.TemaIcone(g.Icone)
	if err != nil {
		fmt.Fprintln(os.Stderr, "corewmctl: icone:", err)
	}
	altri = append(altri, icone...)
	if fatti == nil {
		fatti = []string{}
	}
	return append(fatti, altri...)
}

type Ambiente struct {
	Host      string `json:"host"`
	Stato     string `json:"stato"`
	Tipo      string `json:"tipo"`
	Colore    string `json:"colore"`
	Fondo     string `json:"fondo"`
	Etichetta string `json:"etichetta"`
}

func ambienteDi(dir string, inv *hosts.Inventario, nome string) Ambiente {
	h := inv.Risolvi(nome)
	g, _ := config.Carica()
	t, _ := caricaTema(g, temi.Attivo(dir, g.Tema))
	a := Ambiente{Host: nome, Stato: h.Stato, Tipo: h.Tipo, Colore: h.Colore, Fondo: t.Colori.Fondo}
	if a.Colore == "" {
		switch h.Stato {
		case "produzione":
			a.Colore = t.Colori.Produzione
		case "test":
			a.Colore = t.Colori.Test
		case "manutenzione":
			a.Colore = t.Colori.Manutenzione
		}
	}
	if a.Colore == "" {
		return a
	}
	testo := h.Stato
	if k := "ui.legenda_" + h.Stato; i18n.T(k) != k {
		testo = i18n.T(k)
	}
	if testo == "" {
		testo = h.Nome
	}
	if h.Tipo != "" {
		testo += " · " + h.Tipo
	}
	a.Etichetta = strings.ToUpper(testo)
	return a
}

// richiediION: i comandi sulle finestre parlano con corewm-ion (COREWM_SOCK).
func richiediION() error {
	if comp.Attivo() {
		return nil
	}
	return i18n.E("cli.ion_assente")
}

// ponteDBus serve sul bus della console (DBUS_SESSION_BUS_ADDRESS) i nomi che devono
// restare uno solo per utente, come i portachiavi, inoltrandoli al bus dell'utente
// (COREWM_BUS_UTENTE, se no $XDG_RUNTIME_DIR/bus). Resta attivo finché serve.
func ponteDBus(nomi []string) error {
	tty := os.Getenv("DBUS_SESSION_BUS_ADDRESS")
	ute := os.Getenv("COREWM_BUS_UTENTE")
	if ute == "" && os.Getenv("XDG_RUNTIME_DIR") != "" {
		ute = "unix:path=" + filepath.Join(os.Getenv("XDG_RUNTIME_DIR"), "bus")
	}
	if tty == "" || ute == "" {
		return errors.New("dbus-bridge: servono DBUS_SESSION_BUS_ADDRESS e il bus dell'utente")
	}
	if len(nomi) == 0 {
		nomi = strings.Fields(os.Getenv("COREWM_PONTE"))
	}
	if len(nomi) == 0 {
		nomi = ponte.Predefiniti
	}
	fatti := make(chan string, len(nomi))
	attivi := 0
	for _, n := range nomi {
		p, err := ponte.Prepara(n, tty, ute)
		if err != nil {
			if !errors.Is(err, ponte.ErrAssente) {
				fmt.Fprintf(os.Stderr, "corewmctl dbus-bridge: %s: %v\n", n, err)
			}
			continue
		}
		fmt.Fprintf(os.Stderr, "corewmctl dbus-bridge: %s inoltrato dal bus dell'utente\n", n)
		attivi++
		go func() { fatti <- fmt.Sprintf("%s: %v", n, p.Servi()) }()
	}
	for ; attivi > 0; attivi-- {
		fmt.Fprintf(os.Stderr, "corewmctl dbus-bridge: %s\n", <-fatti)
	}
	return nil
}
