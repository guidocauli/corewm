// corewm-cal — Core:Cal, calendario, attività e promemoria di Core:WM
// Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Archivio locale offline-first (vdir: un .ics per elemento, compatibile con
// khal, todoman e vdirsyncer), sincronia con CalDAV, Google, Microsoft 365
// e abbonamenti .ics, import ed export (ics, todo.txt, CSV, Markdown, Org).
// Lo usano l'app Core:Cal (corewm-calendar), la barra e la ricerca di
// Core:WM; "serve" manda i promemoria e sincronizza.

package main

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"
	"time"

	"corewm/internal/cal"
	"corewm/internal/config"
	"corewm/internal/i18n"
	"corewm/internal/testo"
)

var versione = "dev"

var jsonOut bool

var lingua string

func printJSON(v any) error {
	enc := json.NewEncoder(os.Stdout)
	if !jsonOut {
		enc.SetIndent("", "  ")
	}
	return enc.Encode(v)
}

func intestazione() string {
	return "corewm-cal " + versione + " — Core:Cal — Guido Cauli <guido.cauli@gmail.com>"
}

func main() {
	g, _ := config.Load()
	code := g.Language
	if code == "" {
		code = i18n.FromEnv()
	}
	i18n.Set(code, config.Path("lang"))
	lingua = i18n.Activate()
	cal.Versione = versione

	var rest []string
	for _, a := range os.Args[1:] {
		switch a {
		case "--json", "-j":
			jsonOut = true
		case "-h", "--help", "help":
			fmt.Println(intestazione())
			fmt.Print(i18n.T("cli.cal_usage"))
			return
		case "-V", "--version":
			rest = append(rest, "version")
		default:
			rest = append(rest, a)
		}
	}
	if len(rest) == 0 {
		fmt.Println(intestazione())
		fmt.Print(i18n.T("cli.cal_usage"))
		os.Exit(2)
	}
	if err := run(rest[0], rest[1:]); err != nil {
		fmt.Fprintln(os.Stderr, "corewm-cal: "+err.Error())
		os.Exit(1)
	}
}

// opzioni --nome valore e --interruttore; il resto in ordine
type opzioni struct {
	val map[string][]string
	pos []string
}

func leggiOpzioni(args []string, interruttori ...string) opzioni {
	o := opzioni{val: map[string][]string{}}
	si := map[string]bool{}
	for _, x := range interruttori {
		si[x] = true
	}
	for i := 0; i < len(args); i++ {
		a := args[i]
		if strings.HasPrefix(a, "--") && len(a) > 2 {
			k, v, ok := strings.Cut(a[2:], "=")
			if ok {
				o.val[k] = append(o.val[k], v)
			} else if si[k] || i+1 >= len(args) {
				o.val[k] = append(o.val[k], "true")
			} else {
				o.val[k] = append(o.val[k], args[i+1])
				i++
			}
			continue
		}
		o.pos = append(o.pos, a)
	}
	return o
}

func (o opzioni) s(k string) string {
	if l := o.val[k]; len(l) > 0 {
		return l[len(l)-1]
	}
	return ""
}

func (o opzioni) b(k string) bool { return o.s(k) == "true" }

// calendari: --calendar ID (anche più volte o separati da virgola)
func (o opzioni) calendari() []string {
	var l []string
	for _, v := range o.val["calendar"] {
		for _, x := range strings.Split(v, ",") {
			if x = strings.TrimSpace(x); x != "" {
				l = append(l, x)
			}
		}
	}
	return l
}

// quando: oggi, domani, 2026-01-02, "2026-01-02 10:00", RFC 3339, +3d, -1w
func quando(s string, fineGiorno bool) (time.Time, bool, error) {
	loc := cal.Locale()
	s = strings.TrimSpace(s)
	oggi := time.Now().In(loc)
	mezzanotte := time.Date(oggi.Year(), oggi.Month(), oggi.Day(), 0, 0, 0, 0, loc)
	switch strings.ToLower(s) {
	case "", "today", "oggi":
		return mezzanotte, true, nil
	case "tomorrow", "domani":
		return mezzanotte.AddDate(0, 0, 1), true, nil
	case "yesterday", "ieri":
		return mezzanotte.AddDate(0, 0, -1), true, nil
	case "now", "ora", "adesso":
		return oggi, false, nil
	}
	if len(s) >= 2 && (s[0] == '+' || s[0] == '-') {
		n, err := strconv.Atoi(s[1 : len(s)-1])
		if err == nil {
			if s[0] == '-' {
				n = -n
			}
			switch s[len(s)-1] {
			case 'd', 'g':
				return mezzanotte.AddDate(0, 0, n), true, nil
			case 'w', 's':
				return mezzanotte.AddDate(0, 0, 7*n), true, nil
			case 'm':
				return mezzanotte.AddDate(0, n, 0), true, nil
			}
		}
	}
	if t, err := time.Parse(time.RFC3339, s); err == nil {
		return t.In(loc), false, nil
	}
	for _, f := range []string{"2006-01-02 15:04", "2006-01-02T15:04", "2006-01-02T15:04:05", "02/01/2006 15:04"} {
		if t, err := time.ParseInLocation(f, s, loc); err == nil {
			return t, false, nil
		}
	}
	for _, f := range []string{"2006-01-02", "02/01/2006", "2/1/2006"} {
		if t, err := time.ParseInLocation(f, s, loc); err == nil {
			return t, true, nil
		}
	}
	return time.Time{}, false, i18n.Errorf("%s: unknown date (YYYY-MM-DD [HH:MM], today, tomorrow, +3d)", s)
}

func stampaElementi(l []cal.Elemento) {
	for _, e := range l {
		quando := ""
		switch {
		case e.Tipo == "todo":
			c := "[ ]"
			if e.Fatto != nil || e.Stato == "COMPLETED" {
				c = "[x]"
			}
			quando = c
			if e.Scadenza != nil {
				quando += " " + e.Scadenza.Format("2006-01-02")
				if !e.ScadGiorno {
					quando += e.Scadenza.Format(" 15:04")
				}
			}
		case e.Giorno:
			quando = e.Inizio.Format("2006-01-02") + " " + i18n.T("ui.cal_tutto_il_giorno")
		case e.Inizio != nil:
			quando = e.Inizio.Format("2006-01-02 15:04")
			if e.Fine != nil {
				quando += "–" + e.Fine.Format("15:04")
			}
		}
		riga := fmt.Sprintf("%-28s %s", quando, e.Titolo)
		if e.Luogo != "" {
			riga += " · " + e.Luogo
		}
		fmt.Printf("%s  (%s)\n", riga, e.NomeCal)
	}
}

func run(cmd string, args []string) error {
	switch cmd {
	case "version":
		fmt.Println(intestazione())
		return nil

	case "texts":
		// i testi dell'interfaccia (l'app li prende da qui: non serve corewmctl)
		return printJSON(map[string]any{"language": lingua, "texts": i18n.All(lingua)})

	case "calendars":
		cs, err := cal.Calendari()
		if err != nil {
			return err
		}
		// --ensure: alla prima apertura dell'app un calendario locale c'è sempre
		if len(cs) == 0 && len(args) > 0 && args[0] == "--ensure" {
			if _, err := calendarioDefault(""); err != nil {
				return err
			}
			if cs, err = cal.Calendari(); err != nil {
				return err
			}
		}
		type voce struct {
			cal.Calendario
			Ultima   time.Time `json:"last_sync,omitzero"`
			Errore   string    `json:"error,omitempty"`
			InAttesa int       `json:"pending,omitempty"`
		}
		out := []voce{}
		for _, c := range cs {
			v := voce{Calendario: c}
			if c.Account != "" {
				s := c.LeggiSync()
				v.Ultima, v.Errore, v.InAttesa = s.Ultima, s.Errore, len(s.Cambiati)+len(s.Cancellati)
			}
			out = append(out, v)
		}
		if jsonOut {
			return printJSON(out)
		}
		for _, v := range out {
			ro := ""
			if v.SolaLettura {
				ro = " (" + i18n.T("ui.cal_sola_lettura") + ")"
			}
			fmt.Printf("%-24s %s %s%s\n", v.ID, v.Colore, v.Nome, ro)
		}
		return nil

	case "calendar-add":
		o := leggiOpzioni(args)
		if len(o.pos) != 1 {
			return i18n.Errorf("calendar-add NAME [--color #RRGGBB]")
		}
		c := cal.Calendario{ID: cal.IDLibero(o.pos[0]), Nome: o.pos[0], Colore: firstNonEmpty(o.s("color"), cal.ColoreLibero())}
		if err := cal.SalvaCalendario(c); err != nil {
			return err
		}
		return printJSON(c)

	case "calendar-set":
		o := leggiOpzioni(args)
		if len(o.pos) != 1 {
			return i18n.Errorf("calendar-set ID [--name N] [--color C] [--hidden true|false]")
		}
		c, err := cal.LeggiCalendario(o.pos[0])
		if err != nil {
			return err
		}
		if v := o.s("name"); v != "" && c.Account == "" {
			c.Nome = v
		}
		if v := o.s("color"); v != "" {
			c.Colore, c.ColoreScelto = v, true
		}
		if v := o.s("hidden"); v != "" {
			c.Nascosto = v == "true"
		}
		if err := cal.SalvaCalendario(c); err != nil {
			return err
		}
		return printJSON(c)

	case "calendar-remove":
		if len(args) != 1 {
			return i18n.Errorf("calendar-remove ID")
		}
		c, err := cal.LeggiCalendario(args[0])
		if err != nil {
			return err
		}
		if c.Account != "" {
			return i18n.Errorf("%s: belongs to an account (remove the account)", c.Nome)
		}
		return cal.EliminaCalendario(args[0])

	case "events":
		o := leggiOpzioni(args)
		da, _, err := quando(firstNonEmpty(get(o.pos, 0), "today"), false)
		if err != nil {
			return err
		}
		a := da.AddDate(0, 0, 7)
		if s := get(o.pos, 1); s != "" {
			if a, _, err = quando(s, true); err != nil {
				return err
			}
		}
		l, err := cal.Eventi(da, a, o.calendari())
		if err != nil {
			return err
		}
		if jsonOut {
			return printJSON(l)
		}
		stampaElementi(l)
		return nil

	case "todos":
		o := leggiOpzioni(args, "all")
		l, err := cal.Attivita(o.b("all"), o.calendari())
		if err != nil {
			return err
		}
		if jsonOut {
			return printJSON(l)
		}
		stampaElementi(l)
		return nil

	case "agenda":
		// la barra: eventi di oggi e dei prossimi giorni, attività scadute o in scadenza
		giorni := 3
		if len(args) > 0 {
			if n, err := strconv.Atoi(args[0]); err == nil && n > 0 {
				giorni = n
			}
		}
		oggi, _, _ := quando("today", false)
		ev, err := cal.Eventi(oggi, oggi.AddDate(0, 0, giorni), nil)
		if err != nil {
			return err
		}
		at, _ := cal.Attivita(false, nil)
		var scad []cal.Elemento
		for _, t := range at {
			if t.Scadenza != nil && t.Scadenza.Before(oggi.AddDate(0, 0, giorni)) {
				scad = append(scad, t)
			}
		}
		if scad == nil {
			scad = []cal.Elemento{}
		}
		var evSolo []cal.Elemento
		for _, e := range ev {
			if e.Tipo == "event" {
				evSolo = append(evSolo, e)
			}
		}
		if evSolo == nil {
			evSolo = []cal.Elemento{}
		}
		r := map[string]any{"events": evSolo, "todos": scad, "service": cal.ServizioAttivo()}
		if jsonOut {
			return printJSON(r)
		}
		stampaElementi(evSolo)
		stampaElementi(scad)
		return nil

	case "get":
		if len(args) != 2 {
			return i18n.Errorf("get CALENDAR UID")
		}
		e, err := cal.Leggi(args[0], args[1])
		if err != nil {
			return err
		}
		return printJSON(e)

	case "save":
		// JSON dell'elemento come argomento o "-" (stdin)
		o := leggiOpzioni(args)
		if len(o.pos) != 1 {
			return i18n.Errorf("save JSON|- [--scope this|all] [--from CALENDAR]")
		}
		var b []byte
		if o.pos[0] == "-" {
			b, _ = io.ReadAll(os.Stdin)
		} else {
			b = []byte(o.pos[0])
		}
		var e cal.Elemento
		if err := json.Unmarshal(b, &e); err != nil {
			return err
		}
		r, err := cal.Salva(e, firstNonEmpty(o.s("scope"), "all"), o.s("from"))
		if err != nil {
			return err
		}
		chiediSync()
		return printJSON(r)

	case "add", "todo":
		// aggiunta veloce: corewm-cal add "Riunione" --start "2026-01-02 10:00" [--end …] [--location …]
		o := leggiOpzioni(args, "all-day")
		if len(o.pos) < 1 {
			return i18n.Errorf("%s TITLE [--start DATE] [--end DATE] [--due DATE] [--calendar ID] [--location L] [--alarm MINUTES]", cmd)
		}
		e := cal.Elemento{Titolo: strings.Join(o.pos, " "), Luogo: o.s("location"), Note: o.s("description"), Tipo: "event"}
		if cmd == "todo" {
			e.Tipo = "todo"
		}
		if c := o.calendari(); len(c) > 0 {
			e.Calendario = c[0]
		} else {
			cid, err := calendarioDefault(e.Tipo)
			if err != nil {
				return err
			}
			e.Calendario = cid
		}
		if s := o.s("start"); s != "" || e.Tipo == "event" {
			t, g, err := quando(s, false)
			if err != nil {
				return err
			}
			e.Inizio, e.Giorno = &t, g || o.b("all-day")
			f := t.Add(time.Hour)
			if g || o.b("all-day") {
				f = t.AddDate(0, 0, 1)
			}
			if s := o.s("end"); s != "" {
				ff, gf, err := quando(s, true)
				if err != nil {
					return err
				}
				if gf && e.Giorno {
					ff = ff.AddDate(0, 0, 1)
				}
				f = ff
			}
			e.Fine = &f
		}
		if s := o.s("due"); s != "" {
			t, g, err := quando(s, true)
			if err != nil {
				return err
			}
			e.Scadenza, e.ScadGiorno = &t, g
		}
		if s := o.s("alarm"); s != "" {
			n, _ := strconv.Atoi(s)
			e.Promemoria = []cal.Promemoria{{Minuti: n}}
		}
		if s := o.s("rrule"); s != "" {
			e.Ricorrenza = s
		}
		r, err := cal.Salva(e, "all", "")
		if err != nil {
			return err
		}
		chiediSync()
		return printJSON(r)

	case "delete":
		o := leggiOpzioni(args)
		if len(o.pos) != 2 {
			return i18n.Errorf("delete CALENDAR UID [--occurrence RFC3339 --scope this]")
		}
		if err := cal.Elimina(o.pos[0], o.pos[1], o.s("occurrence"), o.s("scope")); err != nil {
			return err
		}
		chiediSync()
		return nil

	case "complete":
		o := leggiOpzioni(args, "undo")
		if len(o.pos) != 2 {
			return i18n.Errorf("complete CALENDAR UID [--undo]")
		}
		r, err := cal.Completa(o.pos[0], o.pos[1], !o.b("undo"))
		if err != nil {
			return err
		}
		chiediSync()
		return printJSON(r)

	case "search":
		o := leggiOpzioni(args)
		n := 50
		if v, err := strconv.Atoi(o.s("limit")); err == nil && v > 0 {
			n = v
		}
		l, err := cal.Cerca(strings.Join(o.pos, " "), n)
		if err != nil {
			return err
		}
		if jsonOut {
			return printJSON(l)
		}
		stampaElementi(l)
		return nil

	case "reminders":
		o := leggiOpzioni(args)
		da, _, _ := quando(firstNonEmpty(o.s("from"), "now"), false)
		a := da.Add(24 * time.Hour)
		if s := o.s("to"); s != "" {
			a, _, _ = quando(s, true)
		}
		l, err := cal.Avvisi(da, a)
		if err != nil {
			return err
		}
		if l == nil {
			l = []cal.Avviso{}
		}
		return printJSON(l)

	case "import":
		o := leggiOpzioni(args)
		if len(o.pos) != 1 {
			return i18n.Errorf("import FILE [--calendar ID] [--format ics|todotxt|csv|markdown|org]")
		}
		cid := ""
		if c := o.calendari(); len(c) > 0 {
			cid = c[0]
		} else {
			var err error
			if cid, err = calendarioDefault(""); err != nil {
				return err
			}
		}
		e, err := cal.Importa(cid, o.pos[0], o.s("format"))
		if err != nil {
			return err
		}
		chiediSync()
		if jsonOut {
			return printJSON(e)
		}
		i18n.Printf("%d added, %d updated, %d skipped\n", e.Nuovi, e.Aggiornati, e.Saltati)
		return nil

	case "export":
		for i, x := range args {
			if x == "-o" {
				args[i] = "--output"
			}
		}
		o := leggiOpzioni(args)
		f := o.s("format")
		dest := o.s("output")
		if f == "" && dest != "" {
			f = cal.FormatoDi(dest)
		}
		if f == "" {
			f = "ics"
		}
		b, err := cal.Esporta(o.calendari(), f)
		if err != nil {
			return err
		}
		if dest == "" || dest == "-" {
			_, err = os.Stdout.Write(b)
			return err
		}
		// intero o niente: un disco pieno non rovina il file che c'era
		_, err = testo.Scrivi(dest, b, "")
		return err

	case "accounts":
		l := cal.StatiAccount()
		if l == nil {
			l = []cal.StatoAccount{}
		}
		if jsonOut {
			return printJSON(l)
		}
		for _, a := range l {
			stato := i18n.T("ui.cal_mai_sincronizzato")
			if !a.Ultima.IsZero() {
				stato = a.Ultima.Format("2006-01-02 15:04")
			}
			if a.Errore != "" {
				stato += " — " + a.Errore
			}
			fmt.Printf("%-20s %-10s %s  (%s)\n", a.ID, a.Tipo, a.Nome, stato)
		}
		return nil

	case "account-guess":
		// il servizio di un indirizzo email (per l'app, mentre lo si scrive)
		if len(args) != 1 {
			return i18n.Errorf("account-guess EMAIL")
		}
		return printJSON(cal.DaEmail(context.Background(), args[0]))

	case "oauth-clients":
		// per quali servizi c'è il client di Core:Cal (accesso senza configurare niente)
		return printJSON(cal.ClientDisponibili())

	case "account-add", "account-set":
		o := leggiOpzioni(args, "password-stdin")
		a := cal.Account{}
		// --email: tipo, server e nome dall'indirizzo (gmail.com → Google…)
		if e := o.s("email"); e != "" && cmd == "account-add" {
			p := cal.DaEmail(context.Background(), e)
			if p.Tipo == "" {
				return i18n.Errorf("%s: not an email address", e)
			}
			a.Tipo, a.URL, a.Nome, a.Utente = p.Tipo, p.URL, p.Nome, p.Email
		}
		if cmd == "account-set" {
			if len(o.pos) != 1 {
				return i18n.Errorf("account-set ID [options]")
			}
			var ok bool
			if a, ok = cal.TrovaAccount(o.pos[0]); !ok {
				return i18n.Errorf("%s: account not found", o.pos[0])
			}
		}
		imposta := func(k string, p *string) {
			if v, ok := o.val[k]; ok {
				*p = v[len(v)-1]
			}
		}
		imposta("type", &a.Tipo)
		imposta("name", &a.Nome)
		imposta("url", &a.URL)
		imposta("user", &a.Utente)
		imposta("password-command", &a.ComandoPass)
		imposta("client-id", &a.ClientID)
		imposta("client-secret", &a.ClientSecret)
		imposta("tenant", &a.Tenant)
		imposta("color", &a.Colore)
		if v := o.s("refresh"); v != "" {
			a.Ogni, _ = strconv.Atoi(v)
		}
		a, err := cal.SalvaAccount(a)
		if err != nil {
			return err
		}
		if o.b("password-stdin") {
			r := bufio.NewReader(os.Stdin)
			p, _ := r.ReadString('\n')
			if err := cal.SalvaSegreto(a.ID, strings.TrimRight(p, "\r\n")); err != nil {
				return err
			}
		}
		return printJSON(a)

	case "account-remove":
		if len(args) != 1 {
			return i18n.Errorf("account-remove ID")
		}
		return cal.TogliAccount(args[0])

	case "login":
		// OAuth (Google, Microsoft): con --json una riga {url, code} appena
		// pronta (l'app la mostra), poi {"ok": true}
		o := leggiOpzioni(args, "device")
		if len(o.pos) != 1 {
			return i18n.Errorf("login ACCOUNT [--device]")
		}
		a, ok := cal.TrovaAccount(o.pos[0])
		if !ok {
			return i18n.Errorf("%s: account not found", o.pos[0])
		}
		ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
		defer stop()
		err := cal.Accedi(ctx, a, o.b("device"), func(x cal.Accesso) {
			if jsonOut {
				b, _ := json.Marshal(x)
				fmt.Println(string(b))
				return
			}
			if x.Codice != "" {
				i18n.Printf("Open %s and enter the code %s\n", x.URL, x.Codice)
			} else {
				i18n.Printf("Sign in in the browser (opened by itself): %s\n", x.URL)
			}
		})
		if err != nil {
			return err
		}
		if jsonOut {
			return printJSON(map[string]bool{"ok": true})
		}
		i18n.Println("Signed in.")
		return nil

	case "sync":
		ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
		defer stop()
		solo := get(args, 0)
		l := cal.Sincronizza(ctx, solo)
		if l == nil {
			l = []cal.EsitoSync{}
		}
		if jsonOut {
			return printJSON(l)
		}
		for _, e := range l {
			i18n.Printf("%s: %d calendars, %d downloaded, %d uploaded, %d removed, %d conflicts\n", e.Account, e.Calendari, e.Scaricati, e.Inviati, e.Tolti, e.Conflitti)
			for _, x := range e.Errori {
				fmt.Println("  ! " + x)
			}
		}
		return nil

	case "serve":
		ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
		defer stop()
		// già avviato (dalla shell o da systemd): esce senza errore, così
		// systemd non lo riavvia di continuo
		if err := cal.Servizio(ctx); errors.Is(err, cal.ErrServizioAttivo) {
			fmt.Fprintln(os.Stderr, "corewm-cal: "+i18n.Msg(err.Error()))
			return nil
		} else {
			return err
		}

	case "service":
		if len(args) != 1 {
			return i18n.Errorf("service install|remove|status")
		}
		return servizio(args[0])
	}
	return i18n.Errorf("unknown command: %s", cmd)
}

func get(l []string, i int) string {
	if i < len(l) {
		return l[i]
	}
	return ""
}

func firstNonEmpty(l ...string) string {
	for _, s := range l {
		if s != "" {
			return s
		}
	}
	return ""
}

// il primo calendario scrivibile (per tipo); se non ce n'è nessuno, ne crea uno
func calendarioDefault(tipo string) (string, error) {
	cs, err := cal.Calendari()
	if err != nil {
		return "", err
	}
	comp := map[string]string{"event": "VEVENT", "todo": "VTODO"}[tipo]
	for _, c := range cs {
		if c.SolaLettura || c.Nascosto {
			continue
		}
		ok := len(c.Componenti) == 0 || comp == ""
		for _, x := range c.Componenti {
			if x == comp {
				ok = true
			}
		}
		if ok {
			return c.ID, nil
		}
	}
	c := cal.Calendario{ID: cal.IDLibero(i18n.T("ui.cal_personale")), Nome: i18n.T("ui.cal_personale"), Colore: "#19f0ff"}
	return c.ID, cal.SalvaCalendario(c)
}

// chiediSync: se c'è il servizio, sincronizza subito (al prossimo giro)
func chiediSync() {
	if len(cal.Accounts()) == 0 {
		return
	}
	os.MkdirAll(cal.Base(), 0o755)
	os.WriteFile(cal.FileSyncOra(), nil, 0o644)
}

// ---------------------------------------------------------------- systemd

const unita = "corewm-cal.service"

func fileUnita() string {
	d := os.Getenv("XDG_CONFIG_HOME")
	if d == "" {
		h, _ := os.UserHomeDir()
		d = filepath.Join(h, ".config")
	}
	return filepath.Join(d, "systemd", "user", unita)
}

func systemctl(args ...string) error {
	out, err := exec.Command("systemctl", append([]string{"--user"}, args...)...).CombinedOutput()
	if err != nil {
		return fmt.Errorf("systemctl --user %s: %s", strings.Join(args, " "), strings.TrimSpace(string(out)))
	}
	return nil
}

func servizio(azione string) error {
	switch azione {
	case "install":
		if _, err := exec.LookPath("systemctl"); err != nil {
			return i18n.Errorf("systemctl not found: start «corewm-cal serve» with the session instead")
		}
		exe, err := os.Executable()
		if err != nil {
			return err
		}
		if r, err := filepath.EvalSymlinks(exe); err == nil {
			exe = r
		}
		testo := "# Core:Cal\n[Unit]\nDescription=Core:Cal reminders and calendar sync\nAfter=graphical-session.target\n\n" +
			"[Service]\nType=simple\nExecStart=" + exe + " serve\nNice=10\nRestart=on-failure\nRestartSec=30\n\n[Install]\nWantedBy=default.target\n"
		if err := os.MkdirAll(filepath.Dir(fileUnita()), 0o755); err != nil {
			return err
		}
		if err := os.WriteFile(fileUnita(), []byte(testo), 0o644); err != nil {
			return err
		}
		if err := systemctl("daemon-reload"); err != nil {
			os.Remove(fileUnita())
			return err
		}
		if err := systemctl("enable", "--now", unita); err != nil {
			os.Remove(fileUnita())
			_ = systemctl("daemon-reload")
			return err
		}
		return nil
	case "remove":
		_ = systemctl("disable", "--now", unita)
		if err := os.Remove(fileUnita()); err != nil && !errors.Is(err, os.ErrNotExist) {
			return err
		}
		_ = systemctl("daemon-reload")
		return nil
	case "status":
		_, inst := os.Stat(fileUnita())
		r := map[string]bool{"installed": inst == nil, "running": cal.ServizioAttivo()}
		if jsonOut {
			return printJSON(r)
		}
		i18n.Printf("installed: %v, running: %v\n", r["installed"], r["running"])
		return nil
	}
	return i18n.Errorf("service install|remove|status")
}
