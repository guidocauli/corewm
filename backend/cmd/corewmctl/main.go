// corewmctl — Core:WM
// Guido Cauli <guido.cauli@gmail.com>
//
// Strumento a riga di comando di Core:WM: fornisce alla shell host, documenti
// recenti, risorse, scenari e temi in JSON, e accetta comandi dagli script.
//
// Licenza GPL-3.0
package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"
	"text/tabwriter"
	"time"

	"corewm/internal/aspetto"
	"corewm/internal/comp"
	"corewm/internal/config"
	"corewm/internal/hosts"
	"corewm/internal/i18n"
	"corewm/internal/recent"
	"corewm/internal/scenari"
	"corewm/internal/stats"
	"corewm/internal/sway"
	"corewm/internal/tasti"
	"corewm/internal/temi"
)

const versione = "0.5.0"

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

func esegui(cmd string, args []string) error {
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

	case "tasti":
		// rigenera i tasti per Sway (lo fa anche make install)
		g, err := config.Carica()
		if err != nil {
			return err
		}
		scriviTasti(g)
		return stampaJSON(map[string]string{"tasto_anello": g.TastoAnello})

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
		soloLocale := len(args) > 1 && args[1] == "--locale"
		if err := inv.Elimina(args[0], soloLocale); err != nil {
			if errors.Is(err, hosts.ErrPrincipale) {
				return i18n.E("hosts.definito_principale", args[0])
			}
			return err
		}
		return stampaJSON(map[string]any{"eliminato": args[0]})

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
		if args[0] == "tasto_anello" {
			scriviTasti(g)
		}
		return stampaJSON(g)

	case "ssh":
		if err := almeno(args, 1, "ssh NOME"); err != nil {
			return err
		}
		return apriSSH(dir, args[0])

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

	case "apri":
		if err := almeno(args, 1, "apri PERCORSO"); err != nil {
			return err
		}
		return staccato("xdg-open", args[0])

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
		if comp.Attivo() {
			var r struct {
				Esiste bool `json:"esiste"`
			}
			if err := comp.Chiedi(map[string]any{"cmd": "scratch"}, &r); err == nil && r.Esiste {
				return nil
			}
		} else if sway.Comando(`[app_id="corewm-scratch"] scratchpad show`) == nil {
			return nil
		}
		g, err := config.Carica()
		if err != nil {
			return err
		}
		c := config.AppIDCon(g.Terminale, "corewm-scratch")
		return staccato(c[0], c[1:]...)

	case "focus":
		nome := ""
		if comp.Attivo() {
			l, err := comp.Finestre()
			if err != nil {
				return err
			}
			for _, f := range l {
				if f.Attiva {
					nome = sway.HostDaTitolo(f.Titolo)
				}
			}
		} else {
			albero, err := sway.Albero()
			if err != nil {
				return err
			}
			if f, ok := sway.Attiva(albero); ok {
				nome = sway.HostDaTitolo(f.Nome)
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

	case "esci":
		if comp.Attivo() {
			return comp.Comando("esci", nil)
		}
		// conferma con swaynag, nella lingua di Core:WM
		return staccato("swaynag", "-t", "warning", "-m", i18n.T("ui.esci_conferma"),
			"-B", i18n.T("ui.esci"), "swaymsg exit")

	case "finestre":
		// corewm-ion disegna da sé le barre del titolo: alla shell non serve nulla
		if comp.Attivo() {
			fmt.Println("[]")
			if len(args) > 0 && args[0] == "--segui" {
				select {}
			}
			return nil
		}
		// elenco delle finestre visibili; con --segui una riga JSON a ogni cambiamento
		scrivi := func(l []sway.Finestra) {
			if inv, err := hosts.Carica(dir); err == nil {
				for i := range l {
					if l[i].Host == "" {
						continue
					}
					h := inv.Risolvi(l[i].Host)
					l[i].Stato, l[i].Colore, l[i].Tipo = h.Stato, h.Colore, h.Tipo
				}
			}
			b, _ := json.Marshal(l)
			os.Stdout.Write(append(b, '\n'))
		}
		if len(args) > 0 && args[0] == "--segui" {
			return sway.SeguiFinestre(scrivi)
		}
		l, err := sway.Finestre()
		if err != nil {
			return err
		}
		scrivi(l)
		return nil

	case "spazi":
		// spazi di lavoro, uguali per Sway e corewm-ion; con --segui una riga a ogni cambio
		segui := len(args) > 0 && args[0] == "--segui"
		ultimo := ""
		stampa := func(l any) {
			b, _ := json.Marshal(l)
			if string(b) != ultimo {
				ultimo = string(b)
				os.Stdout.Write(append(b, '\n'))
			}
		}
		if comp.Attivo() {
			if segui {
				return comp.Segui(func(st comp.Stato) { stampa(st.Spazi) })
			}
			l, err := comp.Spazi()
			if err != nil {
				return err
			}
			stampa(l)
			return nil
		}
		if segui {
			return sway.SeguiSpazi(func(l []sway.Spazio) { stampa(l) })
		}
		l, err := sway.Spazi()
		if err != nil {
			return err
		}
		stampa(l)
		return nil

	case "vai", "sposta":
		if err := almeno(args, 1, cmd+" NUMERO"); err != nil {
			return err
		}
		n, err := strconv.Atoi(args[0])
		if err != nil || n < 1 || n > 99 {
			return i18n.E("cli.numero_non_valido", args[0])
		}
		if comp.Attivo() {
			return comp.Comando(cmd, map[string]any{"numero": n})
		}
		if cmd == "vai" {
			return sway.Comando(fmt.Sprintf("workspace number %d", n))
		}
		return sway.Comando(fmt.Sprintf("move container to workspace number %d; workspace number %d", n, n))

	case "comando":
		// comando grezzo per sway (le decorazioni della shell lo usano)
		if err := almeno(args, 1, "comando TESTO"); err != nil {
			return err
		}
		if comp.Attivo() {
			return errors.New("comando: disponibile solo con Sway")
		}
		return sway.Comando(strings.Join(args, " "))

	case "ambiente":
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

	case "segui":
		// in corewm-ion l'ambiente è nella barra del titolo disegnata dal compositore
		if comp.Attivo() {
			return nil
		}
		return segui(dir)

	case "lingua-set":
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

	case "scenari":
		l, err := scenari.Carica(config.Path("scenari.toml"))
		if err != nil {
			return err
		}
		return stampaJSON(l)

	case "scenario":
		if err := almeno(args, 1, "scenario NOME"); err != nil {
			return err
		}
		l, err := scenari.Carica(config.Path("scenari.toml"))
		if err != nil {
			return err
		}
		s, ok := scenari.Trova(l, strings.Join(args, " "))
		if !ok {
			return i18n.E("cli.scenario_non_trovato", strings.Join(args, " "))
		}
		return scenari.Esegui(s, 350*time.Millisecond)

	case "lingue":
		nomi := map[string]string{}
		for _, c := range i18n.Disponibili() {
			nomi[c] = i18n.Nome(c)
		}
		return stampaJSON(map[string]any{"attiva": i18n.Attiva(), "disponibili": i18n.Disponibili(), "nomi": nomi})

	case "testi":
		codice := i18n.Attiva()
		if len(args) > 0 {
			if !i18n.Esiste(args[0]) {
				return i18n.E("cli.lingua_non_trovata", args[0])
			}
			codice = args[0]
		}
		return stampaJSON(map[string]any{"lingua": codice, "testi": i18n.Tutti(codice)})

	case "temi":
		return stampaJSON(temi.Nomi(config.Path("temi")))

	case "temi-tutti":
		out := []temi.Tema{}
		for _, n := range temi.Nomi(config.Path("temi")) {
			if t, err := temi.Carica(config.Path("temi"), n); err == nil {
				out = append(out, t)
			}
		}
		return stampaJSON(out)

	case "tema":
		g, _ := config.Carica()
		nome := temi.Attivo(dir, g.Tema)
		if len(args) > 0 {
			nome = args[0]
		}
		t, err := temi.Carica(config.Path("temi"), nome)
		if err != nil {
			return err
		}
		return stampaJSON(t)

	case "tema-set":
		if err := almeno(args, 1, "tema-set NOME"); err != nil {
			return err
		}
		if err := temi.ImpostaAttivo(dir, config.Path("temi"), args[0]); err != nil {
			return err
		}
		t, err := temi.Carica(config.Path("temi"), args[0])
		if err != nil {
			return err
		}
		// le app seguono lo schema del tema (portale, GTK)
		if _, err := aspetto.Applica(t.Schema); err != nil {
			fmt.Fprintln(os.Stderr, "corewmctl:", err)
		}
		return stampaJSON(t)

	case "schema":
		g, _ := config.Carica()
		t, err := temi.Carica(config.Path("temi"), temi.Attivo(dir, g.Tema))
		if err != nil {
			return err
		}
		if len(args) > 0 {
			nome, err := temi.PerSchema(config.Path("temi"), t, args[0])
			if err != nil {
				return err
			}
			if err := temi.ImpostaAttivo(dir, config.Path("temi"), nome); err != nil {
				return err
			}
			if t, err = temi.Carica(config.Path("temi"), nome); err != nil {
				return err
			}
			if _, err := aspetto.Applica(t.Schema); err != nil {
				fmt.Fprintln(os.Stderr, "corewmctl:", err)
			}
		}
		return stampaJSON(map[string]string{"tema": t.Nome, "schema": t.Schema, "gemello": t.Gemello, "sistema": aspetto.Sistema()})
	}
	uso()
	return i18n.E("cli.sconosciuto", cmd)
}

// ComandoAnello è ciò che il tasto dell'anello esegue (in Sway).
const comandoAnello = "qs -c corewm ipc call anello alterna"

// scriviTasti aggiorna il file dei tasti incluso da Sway e, se Sway è in
// esecuzione, ricarica la configurazione. corewm-ion legge invece il tasto
// direttamente dalla configurazione.
func scriviTasti(g config.Generale) {
	if err := tasti.ScriviSway(config.Path("sway-tasti.conf"), g.TastoAnello, comandoAnello); err != nil {
		fmt.Fprintln(os.Stderr, "corewmctl:", err)
		return
	}
	if os.Getenv("SWAYSOCK") != "" {
		_ = exec.Command("swaymsg", "reload").Run()
	}
}

// apriSSH lancia il terminale configurato con ssh verso l'host; il titolo
// utente@host permette a Core:WM di riconoscere l'host della tessera.
func apriSSH(dir, nome string) error {
	inv, err := hosts.Carica(dir)
	if err != nil {
		return err
	}
	h := inv.Risolvi(nome)
	g, err := config.Carica()
	if err != nil {
		return err
	}
	dest := h.Indirizzo
	if h.Utente != "" {
		dest = h.Utente + "@" + dest
	}
	argv := []string{"ssh"}
	if h.Porta > 0 && h.Porta != 22 {
		argv = append(argv, "-p", strconv.Itoa(h.Porta))
	}
	argv = append(argv, dest)
	titolo := h.Nome
	if h.Utente != "" {
		titolo = h.Utente + "@" + h.Nome
	}
	cmd := config.TerminaleCon(g.Terminale, titolo, argv...)
	return staccato(cmd[0], cmd[1:]...)
}

// staccato avvia un programma in una sessione propria, senza aspettarlo.
func staccato(nome string, args ...string) error {
	path, err := exec.LookPath(nome)
	if err != nil {
		return i18n.E("cli.non_trovato_path", filepath.Base(nome))
	}
	c := exec.Command(path, args...)
	c.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	c.Stdin, c.Stdout, c.Stderr = nil, nil, nil
	if err := c.Start(); err != nil {
		return err
	}
	return c.Process.Release()
}

// Ambiente è l'aspetto dell'ambiente di un host: colore del contorno ed
// etichetta per la barra del titolo. Colore vuoto: nessun ambiente.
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
	t, _ := temi.Carica(config.Path("temi"), temi.Attivo(dir, g.Tema))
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

// segui etichetta le barre del titolo delle finestre con l'ambiente dell'host.
// Rilegge host e tema a ogni evento, così le modifiche valgono subito.
func segui(dir string) error {
	etichettate := map[int64]bool{}
	applica := func(n sway.Nodo) {
		nome := sway.HostDaTitolo(n.Nome)
		formato := ""
		if nome != "" {
			if inv, err := hosts.Carica(dir); err == nil {
				a := ambienteDi(dir, inv, nome)
				if a.Colore != "" {
					formato = sway.Etichetta(a.Colore, a.Fondo, a.Etichetta)
				}
			}
		}
		if formato == "" {
			if !etichettate[n.ID] {
				return
			}
			formato = "%title"
			delete(etichettate, n.ID)
		} else {
			etichettate[n.ID] = true
		}
		sway.Comando(fmt.Sprintf("[con_id=%d] title_format \"%s\"", n.ID, formato))
	}
	if albero, err := sway.Albero(); err == nil {
		for _, f := range sway.Foglie(albero) {
			applica(f)
		}
	}
	return sway.Segui(applica)
}
