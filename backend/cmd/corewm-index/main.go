// corewm-index — Core:Index, l'indice dei documenti di Core:WM
// Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Indicizza il testo dei documenti nelle cartelle scelte (SQLite FTS5),
// estrae tipo MIME, tag, argomenti e parole, e tiene i tag dell'utente.
// Lo usano Core:File (proprietà, tag, ricerca per contenuto) e la ricerca
// di Core:WM; da solo è la riga di comando qui sotto.

package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"
	"time"

	"corewm/internal/config"
	"corewm/internal/i18n"
	"corewm/internal/index"
)

var versione = "dev"

var jsonOut bool

func printJSON(v any) error {
	enc := json.NewEncoder(os.Stdout)
	if !jsonOut {
		enc.SetIndent("", "  ")
	}
	return enc.Encode(v)
}

func usage() {
	fmt.Println("corewm-index " + versione + " — Core:Index — Guido Cauli <guido.cauli@gmail.com>")
	fmt.Print(i18n.T("cli.index_usage"))
}

func main() {
	g, _ := config.Load()
	code := g.Language
	if code == "" {
		code = i18n.FromEnv()
	}
	i18n.Set(code, config.Path("lang"))

	var rest []string
	for _, a := range os.Args[1:] {
		switch a {
		case "--json", "-j":
			jsonOut = true
		case "-h", "--help", "help":
			usage()
			return
		case "-V", "--version":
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
		fmt.Fprintln(os.Stderr, "corewm-index: "+err.Error())
		os.Exit(1)
	}
}

func apri() (*index.DB, error) { return index.Apri(index.FileIndice()) }

// percorsi assoluti
func assoluto(p string) string {
	p = index.Espandi(p)
	if r, err := filepath.EvalSymlinks(p); err == nil {
		return r
	}
	return p
}

// opzione --limit N (o --max N)
func limite(args []string, def int) ([]string, int) {
	var out []string
	for i := 0; i < len(args); i++ {
		if (args[i] == "--limit" || args[i] == "--max") && i+1 < len(args) {
			if v, err := strconv.Atoi(args[i+1]); err == nil && v > 0 {
				def = v
			}
			i++
			continue
		}
		out = append(out, args[i])
	}
	return out, def
}

// il servizio è in esecuzione se tiene il blocco dell'indice
func servizioAttivo() bool {
	b, ok, err := index.Blocca(index.FileIndice())
	if err != nil {
		return false
	}
	if ok {
		b.Libera()
		return false
	}
	return true
}

func run(cmd string, args []string) error {
	switch cmd {
	case "version":
		fmt.Println("corewm-index " + versione + " — Core:Index — Guido Cauli <guido.cauli@gmail.com>")
		return nil

	case "status":
		db, err := apri()
		if err != nil {
			return err
		}
		defer db.Chiudi()
		s, err := db.Stato()
		if err != nil {
			return err
		}
		s.Servizio = servizioAttivo()
		if jsonOut {
			return printJSON(s)
		}
		i18n.Printf("Index: %s (%.1f MB)\n", s.File, float64(s.Byte)/(1<<20))
		i18n.Printf("Documents: %d (%d with text, %d words), user tags: %d\n", s.Documenti, s.ConTesto, s.Parole, s.TagUtente)
		for f, n := range s.Formati {
			fmt.Printf("  %-10s %d\n", f, n)
		}
		i18n.Printf("Folders: %s\n", strings.Join(s.Cartelle, ", "))
		if !s.Ultimo.IsZero() {
			i18n.Printf("Last update: %s\n", s.Ultimo.Format("2006-01-02 15:04"))
		}
		if s.Servizio {
			i18n.Println("Service: running")
		} else {
			i18n.Println("Service: not running (corewm-index service install)")
		}
		return nil

	case "update":
		full := len(args) > 0 && args[0] == "--full"
		b, ok, err := index.Blocca(index.FileIndice())
		if err != nil {
			return err
		}
		if !ok {
			if full {
				return index.ErrOccupato
			}
			// il servizio tiene già l'indice aggiornato
			if jsonOut {
				return printJSON(map[string]any{"service": true})
			}
			i18n.Println("The service keeps the index up to date.")
			return nil
		}
		defer b.Libera()
		index.PrioritaBassa()
		db, err := apri()
		if err != nil {
			return err
		}
		defer db.Chiudi()
		if full {
			if err := db.Svuota(); err != nil {
				return err
			}
		}
		ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
		defer stop()
		ultimo := time.Time{}
		e, err := db.Scansiona(ctx, index.Carica(), func(a index.Avanzamento) {
			if jsonOut || time.Since(ultimo) < 500*time.Millisecond {
				return
			}
			ultimo = time.Now()
			if a.Totale > 0 {
				fmt.Fprintf(os.Stderr, "\r%s %d/%d   ", a.Fase, a.Fatti, a.Totale)
			} else {
				fmt.Fprintf(os.Stderr, "\r%s %d   ", a.Fase, a.Fatti)
			}
		})
		if !jsonOut {
			fmt.Fprint(os.Stderr, "\r\033[K")
		}
		if err != nil {
			return err
		}
		if jsonOut {
			return printJSON(e)
		}
		i18n.Printf("%d files, %d indexed, %d removed, %d moved, %d errors (%.1f s)\n", e.Visti, e.Nuovi, e.Tolti, e.Spostati, e.Errori, e.DurataSec)
		return nil

	case "serve":
		db, err := apri()
		if err != nil {
			return err
		}
		defer db.Chiudi()
		ctx, stop := signal.NotifyContext(context.Background(), syscall.SIGINT, syscall.SIGTERM)
		defer stop()
		return db.Servizio(ctx, nil)

	case "search":
		args, n := limite(args, 50)
		if len(args) == 0 {
			return i18n.Errorf("search QUERY… [--limit N] (tag:TAG #TAG type:pdf in:DIR)")
		}
		db, err := apri()
		if err != nil {
			return err
		}
		defer db.Chiudi()
		r, err := db.Cerca(index.Interpreta(strings.Join(args, " "), n))
		if err != nil {
			return err
		}
		if jsonOut {
			return printJSON(r)
		}
		for _, x := range r {
			fmt.Println(x.Path)
			if len(x.Tag) > 0 {
				fmt.Println("    #" + strings.Join(x.Tag, " #"))
			}
			if x.Estratto != "" {
				fmt.Println("    " + strings.NewReplacer("\x02", "\033[1m", "\x03", "\033[0m").Replace(x.Estratto))
			}
		}
		return nil

	case "info":
		if len(args) != 1 {
			return i18n.Errorf("info PATH")
		}
		p := assoluto(args[0])
		if _, err := os.Stat(p); err != nil {
			return i18n.Errorf("%s: file not found", p)
		}
		db, err := apri()
		if err != nil {
			return err
		}
		defer db.Chiudi()
		in, err := db.Info(p)
		if err != nil {
			return err
		}
		in.Dentro = index.Carica().Contiene(p)
		if jsonOut {
			return printJSON(in)
		}
		if !in.Indicizzato {
			if in.Dentro {
				i18n.Println("Not indexed yet.")
			} else {
				i18n.Println("Not in an indexed folder.")
			}
		} else {
			d := in.Doc
			fmt.Printf("%s\n  %s · %s", d.Path, d.Mime, d.Formato)
			if d.Lingua != "" {
				fmt.Printf(" · %s", d.Lingua)
			}
			i18n.Printf(" · %d words\n", d.Parole)
			if d.Titolo != "" {
				fmt.Println("  " + d.Titolo)
			}
		}
		var tag, arg, utente, tolti []string
		for _, t := range in.Tag {
			switch {
			case t.Tolto:
				tolti = append(tolti, t.Tag)
			case t.Kind == "user":
				utente = append(utente, t.Tag)
			case t.Kind == "topic":
				arg = append(arg, t.Tag)
			default:
				tag = append(tag, t.Tag)
			}
		}
		stampa := func(et string, l []string) {
			if len(l) > 0 {
				fmt.Printf("  %-12s %s\n", i18n.Sprintf(et), strings.Join(l, ", "))
			}
		}
		stampa("Tags:", tag)
		stampa("Topics:", arg)
		stampa("User tags:", utente)
		stampa("Hidden tags:", tolti)
		var w []string
		for _, c := range in.Parole {
			w = append(w, fmt.Sprintf("%s (%d)", c.Forma, c.N))
		}
		stampa("Words:", w)
		return nil

	case "tags":
		args, n := limite(args, 200)
		db, err := apri()
		if err != nil {
			return err
		}
		defer db.Chiudi()
		pre := ""
		if len(args) > 0 {
			pre = args[0]
		}
		l, err := db.Tags(pre, n)
		if err != nil {
			return err
		}
		if jsonOut {
			return printJSON(l)
		}
		for _, t := range l {
			mark := ""
			if t.Kind == "user" {
				mark = " *"
			}
			fmt.Printf("%5d  %s%s\n", t.N, t.Tag, mark)
		}
		return nil

	case "tag-add", "tag-remove", "tag-restore":
		if len(args) < 2 {
			return i18n.Errorf("%s TAG[,TAG…] PATH…", cmd)
		}
		var tags []string
		for _, t := range strings.Split(args[0], ",") {
			if t = strings.TrimSpace(t); t != "" {
				tags = append(tags, t)
			}
		}
		db, err := apri()
		if err != nil {
			return err
		}
		defer db.Chiudi()
		for _, p := range args[1:] {
			p = assoluto(p)
			var err error
			switch cmd {
			case "tag-add":
				err = db.CambiaTag(p, tags, nil)
			case "tag-remove":
				err = db.CambiaTag(p, nil, tags)
			default:
				for _, t := range tags {
					if err = db.RipristinaTag(p, t); err != nil {
						break
					}
				}
			}
			if err != nil {
				return err
			}
		}
		if jsonOut && len(args) == 2 {
			in, _ := db.Info(assoluto(args[1]))
			return printJSON(in)
		}
		return nil

	case "folders":
		s := index.Carica()
		if jsonOut {
			return printJSON(s)
		}
		for _, c := range s.Cartelle {
			fmt.Println(c)
		}
		return nil

	case "folder-add", "folder-remove":
		if len(args) != 1 {
			return i18n.Errorf("%s DIR", cmd)
		}
		var err error
		if cmd == "folder-add" {
			err = index.AggiungiCartella(args[0])
		} else {
			err = index.TogliCartella(args[0])
		}
		if err != nil {
			return err
		}
		if jsonOut {
			return printJSON(index.Carica())
		}
		return nil

	case "service":
		if len(args) != 1 {
			return i18n.Errorf("service install|remove|status")
		}
		return servizio(args[0])
	}
	return i18n.Errorf("unknown command: %s", cmd)
}

// ---------------------------------------------------------------- systemd

const unita = "corewm-index.service"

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
	if _, err := exec.LookPath("systemctl"); err != nil && azione != "status" {
		return i18n.Errorf("systemctl not found: start «corewm-index serve» with the session instead")
	}
	switch azione {
	case "install":
		exe, err := os.Executable()
		if err != nil {
			return err
		}
		if r, err := filepath.EvalSymlinks(exe); err == nil {
			exe = r
		}
		testo := "# Core:Index — Guido Cauli <guido.cauli@gmail.com>\n" +
			"[Unit]\nDescription=Core:Index document indexer\nAfter=graphical-session.target\n\n" +
			"[Service]\nType=simple\nExecStart=" + exe + " serve\nNice=15\nIOSchedulingClass=idle\nCPUSchedulingPolicy=batch\n" +
			"Restart=on-failure\nRestartSec=30\n\n[Install]\nWantedBy=default.target\n"
		if err := os.MkdirAll(filepath.Dir(fileUnita()), 0o755); err != nil {
			return err
		}
		if err := os.WriteFile(fileUnita(), []byte(testo), 0o644); err != nil {
			return err
		}
		// se systemd non lo accetta (nessuna sessione utente) l'unità non resta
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
		return systemctl("daemon-reload")
	case "status":
		_, inst := os.Stat(fileUnita())
		r := map[string]bool{"installed": inst == nil, "running": servizioAttivo()}
		if jsonOut {
			return printJSON(r)
		}
		i18n.Printf("installed: %v, running: %v\n", r["installed"], r["running"])
		return nil
	}
	return i18n.Errorf("service install|remove|status")
}
