// corewm-proj — Core:Project, progetti e attività di Core:WM
// Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Il motore dell'app Core:Project (corewm-project): progetti, attività e
// sotto-attività (WBS), dipendenze, ore, viste personali, scambio JSON/CSV
// e scadenze in Core:Cal. "serve" è il processo che l'app tiene aperto; gli
// altri comandi servono dal terminale e negli script.

package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"os"
	"strconv"
	"strings"

	"corewm/internal/config"
	"corewm/internal/i18n"
	"corewm/internal/proj"
	"corewm/internal/testo"
)

var versione = "dev"

var jsonOut bool

func intestazione() string {
	return "corewm-proj " + versione + " — Core:Project — Guido Cauli <guido.cauli@gmail.com>"
}

func printJSON(v any) error {
	enc := json.NewEncoder(os.Stdout)
	enc.SetEscapeHTML(false)
	if !jsonOut {
		enc.SetIndent("", "  ")
	}
	return enc.Encode(v)
}

func uso(codice int) {
	fmt.Println(intestazione())
	fmt.Print(i18n.T("cli.proj_usage"))
	os.Exit(codice)
}

func errore(err error) {
	fmt.Fprintln(os.Stderr, "corewm-proj:", err)
	os.Exit(1)
}

func main() {
	g, _ := config.Load()
	code := g.Language
	if code == "" {
		code = i18n.FromEnv()
	}
	i18n.Set(code, config.Path("lang"))
	i18n.Activate()

	var rest []string
	opz := map[string]string{}
	flag := map[string]bool{}
	args := os.Args[1:]
	conValore := map[string]bool{"--db": true, "--project": true, "--due": true, "--start": true, "--parent": true,
		"--priority": true, "--tags": true, "--day": true, "--note": true, "--kind": true, "--repeat": true, "--estimate": true,
		"--status": true, "--title": true, "--notes": true, "--tag": true, "--color": true, "--description": true, "--name": true, "-o": true}
	for i := 0; i < len(args); i++ {
		a := args[i]
		switch {
		case a == "--json" || a == "-j":
			jsonOut = true
		case a == "-h" || a == "--help" || a == "help":
			uso(0)
		case a == "-V" || a == "--version" || a == "version":
			fmt.Println(intestazione())
			return
		case a == "--all" || a == "--closed":
			flag[a] = true
		case strings.HasPrefix(a, "--") && strings.Contains(a, "="):
			k, v, _ := strings.Cut(a, "=")
			opz[k] = v
		case conValore[a] && i+1 < len(args):
			opz[a] = args[i+1]
			i++
		default:
			rest = append(rest, a)
		}
	}
	if len(rest) == 0 {
		uso(2)
	}
	ar, err := proj.Apri(opz["--db"])
	if err != nil {
		errore(err)
	}
	defer ar.Chiudi()
	if err := comando(ar, rest[0], rest[1:], opz, flag); err != nil {
		ar.Chiudi()
		errore(err)
	}
}

func progettoDi(ar *proj.Archivio, rif string) (string, error) {
	if rif == "" || rif == "-" || rif == "inbox" {
		return "", nil
	}
	p, err := ar.TrovaProgetto(rif)
	return p.ID, err
}

func corto(id string) string {
	if len(id) > 8 {
		return id[:8]
	}
	return id
}

func stampaAttivita(l []proj.Attivita, conProgetto bool) {
	for _, t := range l {
		segno := map[string]string{"todo": "[ ]", "doing": "[~]", "waiting": "[…]", "done": "[x]", "cancelled": "[-]"}[t.Stato]
		riga := corto(t.ID) + " " + segno + " "
		if t.WBS != "" && !conProgetto {
			riga += strings.Repeat("  ", t.Livello) + t.WBS + " "
		}
		riga += t.Titolo
		if t.Priorita > 0 {
			riga += " " + strings.Repeat("!", t.Priorita)
		}
		if t.Scadenza != "" {
			riga += "  → " + t.Scadenza
		}
		if conProgetto && t.NomeProgetto != "" {
			riga += "  [" + t.NomeProgetto + "]"
		}
		if len(t.Tag) > 0 {
			riga += "  #" + strings.Join(t.Tag, " #")
		}
		if t.Ritardo {
			riga += "  ⚠"
		}
		fmt.Println(riga)
	}
}

func comando(ar *proj.Archivio, cmd string, a []string, opz map[string]string, flag map[string]bool) error {
	arg := func(i int) string {
		if i < len(a) {
			return a[i]
		}
		return ""
	}
	switch cmd {
	case "serve":
		return ar.Servi(os.Stdin, os.Stdout)

	case "db":
		fmt.Println(ar.File)
		return nil

	case "projects":
		l, err := ar.Progetti(flag["--all"])
		if err != nil {
			return err
		}
		if jsonOut {
			return printJSON(l)
		}
		for _, p := range l {
			fmt.Printf("%s %-10s %3d%%  %s  (%d/%d)\n", corto(p.ID), p.Stato, p.Avanzamento, p.Nome, p.Chiuse, p.Aperte+p.Chiuse)
		}
		return nil

	case "project-add", "project-set":
		var p proj.Progetto
		if cmd == "project-set" {
			var err error
			if p, err = ar.TrovaProgetto(arg(0)); err != nil {
				return err
			}
			if v, ok := opz["--name"]; ok {
				p.Nome = v
			}
		} else {
			p.Nome = strings.Join(a, " ")
		}
		for k, c := range map[string]*string{"--description": &p.Descrizione, "--color": &p.Colore, "--start": &p.Inizio, "--due": &p.Scadenza, "--status": &p.Stato} {
			if v, ok := opz[k]; ok {
				*c = v
			}
		}
		p, err := ar.SalvaProgetto(p)
		if err != nil {
			return err
		}
		if jsonOut {
			return printJSON(p)
		}
		fmt.Println(p.ID)
		return nil

	case "project-delete":
		p, err := ar.TrovaProgetto(arg(0))
		if err != nil {
			return err
		}
		return ar.EliminaProgetto(p.ID)

	case "tree":
		id, err := progettoDi(ar, arg(0))
		if err != nil {
			return err
		}
		l, err := ar.Albero(id, flag["--all"] || flag["--closed"])
		if err != nil {
			return err
		}
		if jsonOut {
			return printJSON(l)
		}
		stampaAttivita(l, false)
		return nil

	case "list":
		vista := arg(0)
		if vista == "" {
			vista = "all"
		}
		f := proj.Filtro{Vista: vista, Tag: opz["--tag"], Chiuse: flag["--closed"]}
		if r := opz["--project"]; r != "" {
			id, err := progettoDi(ar, r)
			if err != nil {
				return err
			}
			f.Progetto = id
		}
		l, err := ar.Vista(f)
		if err != nil {
			return err
		}
		if jsonOut {
			return printJSON(l)
		}
		stampaAttivita(l, true)
		return nil

	case "search":
		l, err := ar.Vista(proj.Filtro{Vista: "all", Query: strings.Join(a, " "), Chiuse: flag["--closed"]})
		if err != nil {
			return err
		}
		if jsonOut {
			return printJSON(l)
		}
		stampaAttivita(l, true)
		return nil

	case "add":
		id, err := progettoDi(ar, opz["--project"])
		if err != nil {
			return err
		}
		t, err := ar.Cattura(strings.Join(a, " "), id)
		if err != nil {
			return err
		}
		if p := opz["--parent"]; p != "" {
			padre, err := ar.TrovaAttivita(p)
			if err != nil {
				return err
			}
			t.Progetto, t.Padre = padre.Progetto, padre.ID
		}
		if err := opzioniAttivita(&t, opz); err != nil {
			return err
		}
		if t, err = ar.SalvaAttivita(t); err != nil {
			return err
		}
		if jsonOut {
			return printJSON(t)
		}
		fmt.Println(t.ID)
		return nil

	case "show":
		t, err := ar.TrovaAttivita(arg(0))
		if err != nil {
			return err
		}
		prima, dopo, err := ar.Dipendenze(t.ID)
		if err != nil {
			return err
		}
		ore, err := ar.OreDi(t.ID, true)
		if err != nil {
			return err
		}
		if jsonOut {
			return printJSON(map[string]any{"task": t, "before": prima, "after": dopo, "time": ore})
		}
		fmt.Printf("%s\n%s  %s  %d%%\n", t.Titolo, t.ID, t.Stato, t.AvCalcolato)
		for _, r := range [][2]string{{"project", t.NomeProgetto}, {"wbs", t.WBS}, {"start", t.Inizio}, {"due", t.Scadenza}, {"repeat", t.Ripeti}, {"tags", strings.Join(t.Tag, " ")}} {
			if r[1] != "" {
				fmt.Printf("  %-8s %s\n", r[0], r[1])
			}
		}
		if t.Stima > 0 || t.Ore > 0 {
			fmt.Printf("  %-8s %g / %g h\n", "hours", t.Ore, t.Stima)
		}
		for _, d := range prima {
			fmt.Printf("  ← %s %s %s (%s)\n", d.Tipo, corto(d.DipendeDa), d.Titolo, d.Stato)
		}
		for _, d := range dopo {
			fmt.Printf("  → %s %s %s (%s)\n", d.Tipo, corto(d.TaskID), d.Titolo, d.Stato)
		}
		if t.Note != "" {
			fmt.Println("\n" + t.Note)
		}
		return nil

	case "set", "done", "start", "reopen", "cancel":
		t, err := ar.TrovaAttivita(arg(0))
		if err != nil {
			return err
		}
		switch cmd {
		case "done":
			t.Stato = "done"
		case "start":
			t.Stato = "doing"
		case "reopen":
			t.Stato = "todo"
		case "cancel":
			t.Stato = "cancelled"
		}
		if r, ok := opz["--project"]; ok {
			id, err := progettoDi(ar, r)
			if err != nil {
				return err
			}
			if id != t.Progetto {
				t.Progetto, t.Padre = id, ""
			}
		}
		if p, ok := opz["--parent"]; ok {
			t.Padre = ""
			if p != "" && p != "-" {
				padre, err := ar.TrovaAttivita(p)
				if err != nil {
					return err
				}
				t.Padre = padre.ID
			}
		}
		if err := opzioniAttivita(&t, opz); err != nil {
			return err
		}
		t, err = ar.SalvaAttivita(t)
		if err != nil {
			return err
		}
		if jsonOut {
			return printJSON(t)
		}
		return nil

	case "delete":
		t, err := ar.TrovaAttivita(arg(0))
		if err != nil {
			return err
		}
		return ar.EliminaAttivita(t.ID)

	case "dep", "undep":
		t, err := ar.TrovaAttivita(arg(0))
		if err != nil {
			return err
		}
		da, err := ar.TrovaAttivita(arg(1))
		if err != nil {
			return err
		}
		if cmd == "undep" {
			return ar.TogliDipendenza(t.ID, da.ID)
		}
		return ar.AggiungiDipendenza(t.ID, da.ID, strings.ToUpper(opz["--kind"]), 0)

	case "time":
		t, err := ar.TrovaAttivita(arg(0))
		if err != nil {
			return err
		}
		if arg(1) == "" {
			l, err := ar.OreDi(t.ID, true)
			if err != nil {
				return err
			}
			if jsonOut {
				return printJSON(l)
			}
			tot := 0.0
			for _, o := range l {
				fmt.Printf("%s  %5.2f  %s\n", o.Giorno, o.Ore, o.Nota)
				tot += o.Ore
			}
			fmt.Printf("%-10s  %5.2f\n", "", tot)
			return nil
		}
		h, err := leggiOre(arg(1))
		if err != nil {
			return err
		}
		o, err := ar.AggiungiOre(proj.Ore{TaskID: t.ID, Ore: h, Giorno: opz["--day"], Nota: opz["--note"]})
		if err != nil {
			return err
		}
		if jsonOut {
			return printJSON(o)
		}
		return nil

	case "tags":
		m, err := ar.Tag()
		if err != nil {
			return err
		}
		if jsonOut {
			return printJSON(m)
		}
		for k, v := range m {
			fmt.Printf("%-24s %d\n", k, v)
		}
		return nil

	case "log":
		id := ""
		if arg(0) != "" {
			if t, err := ar.TrovaAttivita(arg(0)); err == nil {
				id = t.ID
			} else if p, err := ar.TrovaProgetto(arg(0)); err == nil {
				id = p.ID
			} else {
				return err
			}
		}
		l, err := ar.Registro(id, 50)
		if err != nil {
			return err
		}
		if jsonOut {
			return printJSON(l)
		}
		for _, m := range l {
			fmt.Printf("%s  %-8s %-8s %s\n", m.At[:min(19, len(m.At))], m.Entita, m.Azione, corto(m.ID))
		}
		return nil

	case "export":
		pid, err := progettoDi(ar, opz["--project"])
		if err != nil {
			return err
		}
		out := opz["-o"]
		if out == "" || out == "-" {
			if strings.EqualFold(arg(0), "csv") {
				return ar.EsportaCSV(os.Stdout, pid)
			}
			return ar.EsportaJSON(os.Stdout)
		}
		// intero o niente: un errore a metà non rovina il file che c'era
		var b bytes.Buffer
		if strings.HasSuffix(strings.ToLower(out), ".csv") || strings.EqualFold(arg(0), "csv") {
			err = ar.EsportaCSV(&b, pid)
		} else {
			err = ar.EsportaJSON(&b)
		}
		if err != nil {
			return err
		}
		_, err = testo.Scrivi(out, b.Bytes(), "")
		return err

	case "import":
		var e proj.Esito
		f, err := os.Open(arg(0))
		if err != nil {
			return err
		}
		defer f.Close()
		if strings.HasSuffix(strings.ToLower(arg(0)), ".csv") {
			e, err = ar.ImportaCSV(f)
		} else {
			e, err = ar.ImportaJSON(f)
		}
		if err != nil {
			return err
		}
		return printJSON(e)

	case "publish":
		n, err := ar.PubblicaCal()
		if err != nil {
			return err
		}
		if jsonOut {
			return printJSON(map[string]int{"tasks": n})
		}
		i18n.Printf("%d tasks in Core:Cal\n", n)
		return nil
	}
	uso(2)
	return nil
}

func leggiOre(s string) (float64, error) {
	// 1.5, 1,5, 1:30, 90m
	s = strings.TrimSpace(strings.ReplaceAll(s, ",", "."))
	if h, m, ok := strings.Cut(s, ":"); ok {
		hh, e1 := strconv.Atoi(h)
		mm, e2 := strconv.Atoi(m)
		if e1 != nil || e2 != nil || mm < 0 || mm > 59 {
			return 0, i18n.Errorf("invalid hours: %s", s)
		}
		return float64(hh) + float64(mm)/60, nil
	}
	if v, ok := strings.CutSuffix(s, "m"); ok {
		m, err := strconv.ParseFloat(v, 64)
		if err != nil {
			return 0, i18n.Errorf("invalid hours: %s", s)
		}
		return m / 60, nil
	}
	v, err := strconv.ParseFloat(strings.TrimSuffix(s, "h"), 64)
	if err != nil {
		return 0, i18n.Errorf("invalid hours: %s", s)
	}
	return v, nil
}

func opzioniAttivita(t *proj.Attivita, opz map[string]string) error {
	for k, c := range map[string]*string{"--title": &t.Titolo, "--notes": &t.Note, "--start": &t.Inizio, "--due": &t.Scadenza, "--repeat": &t.Ripeti, "--status": &t.Stato} {
		if v, ok := opz[k]; ok {
			*c = v
		}
	}
	if v, ok := opz["--priority"]; ok {
		n, err := strconv.Atoi(v)
		if err != nil {
			return i18n.Errorf("invalid priority: %s", v)
		}
		t.Priorita = n
	}
	if v, ok := opz["--estimate"]; ok {
		h, err := leggiOre(v)
		if err != nil {
			return err
		}
		t.Stima = h
	}
	if v, ok := opz["--tags"]; ok {
		t.Tag = strings.FieldsFunc(v, func(c rune) bool { return c == ',' || c == ' ' })
	}
	return nil
}
