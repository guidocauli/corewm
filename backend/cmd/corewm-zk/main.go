// corewm-zk — Core:Zettel, le note Zettelkasten di Core:WM
// Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Il motore dell'app Core:Zettel (corewm-zettel): una cartella di note
// Markdown compatibile con zettelnote e Obsidian ([[collegamenti]], #tag,
// frontmatter con title, tags, aliases). "serve" è il processo che l'app
// tiene aperto; gli altri comandi servono dal terminale e negli script.

package main

import (
	"encoding/json"
	"fmt"
	"io"
	"os"
	"strconv"
	"strings"

	"corewm/internal/config"
	"corewm/internal/i18n"
	"corewm/internal/zk"
)

var versione = "dev"

var (
	jsonOut bool
	lingua  string
	dir     string
)

func intestazione() string {
	return "corewm-zk " + versione + " — Core:Zettel — Guido Cauli <guido.cauli@gmail.com>"
}

func printJSON(v any) error {
	enc := json.NewEncoder(os.Stdout)
	enc.SetEscapeHTML(false)
	if !jsonOut {
		enc.SetIndent("", "  ")
	}
	return enc.Encode(v)
}

func main() {
	g, _ := config.Load()
	code := g.Language
	if code == "" {
		code = i18n.FromEnv()
	}
	i18n.Set(code, config.Path("lang"))
	lingua = i18n.Activate()

	var rest []string
	args := os.Args[1:]
	for i := 0; i < len(args); i++ {
		a := args[i]
		switch {
		case a == "--json" || a == "-j":
			jsonOut = true
		case a == "-h" || a == "--help" || a == "help":
			fmt.Println(intestazione())
			fmt.Print(i18n.T("cli.zk_usage"))
			return
		case a == "-V" || a == "--version" || a == "version":
			fmt.Println(intestazione())
			return
		case a == "--dir" && i+1 < len(args):
			dir = args[i+1]
			i++
		case strings.HasPrefix(a, "--dir="):
			dir = a[len("--dir="):]
		default:
			rest = append(rest, a)
		}
	}
	if len(rest) == 0 {
		fmt.Println(intestazione())
		fmt.Print(i18n.T("cli.zk_usage"))
		os.Exit(2)
	}
	if err := run(rest[0], rest[1:]); err != nil {
		fmt.Fprintln(os.Stderr, "corewm-zk: "+err.Error())
		os.Exit(1)
	}
}

func vault() (*zk.Vault, error) {
	v, err := zk.Apri(zk.Cartella(dir))
	if err != nil {
		return nil, err
	}
	v.StileNomi = zk.LeggiImpostazioni().Nomi
	return v, nil
}

// trova: una nota per ID, nome, titolo o alias
func trova(v *zk.Vault, q string) (string, error) {
	q = strings.TrimSuffix(q, ".md")
	if v.Nota(q) != nil {
		return q, nil
	}
	if id := v.Risolvi("", q); id != "" {
		return id, nil
	}
	return "", i18n.Errorf("note not found: %s", q)
}

func opzione(args []string, nome string) (string, []string) {
	var resto []string
	val := ""
	for i := 0; i < len(args); i++ {
		if args[i] == "--"+nome && i+1 < len(args) {
			val = args[i+1]
			i++
			continue
		}
		if v, ok := strings.CutPrefix(args[i], "--"+nome+"="); ok {
			val = v
			continue
		}
		resto = append(resto, args[i])
	}
	return val, resto
}

func run(cmd string, args []string) error {
	switch cmd {
	case "serve":
		s := &zk.Server{Lingua: lingua}
		return s.Servi(zk.Cartella(dir), os.Stdin, os.Stdout)

	case "texts":
		return printJSON(map[string]any{"language": lingua, "texts": i18n.All(lingua)})

	case "dir":
		d := zk.Cartella(dir)
		if jsonOut {
			return printJSON(map[string]string{"dir": d})
		}
		fmt.Println(d)
		return nil

	case "list":
		v, err := vault()
		if err != nil {
			return err
		}
		tag, _ := opzione(args, "tag")
		el := v.Elenco()
		if tag != "" {
			f := el[:0]
			for _, x := range el {
				if zk.HaTag(x.Nota, tag) {
					f = append(f, x)
				}
			}
			el = f
		}
		if jsonOut {
			return printJSON(el)
		}
		for _, x := range el {
			fmt.Printf("%-40s  %s\n", x.ID, x.Titolo)
		}
		return nil

	case "show":
		if len(args) < 1 {
			return i18n.Errorf("usage: %s", "corewm-zk show NOTE")
		}
		v, err := vault()
		if err != nil {
			return err
		}
		id, err := trova(v, strings.Join(args, " "))
		if err != nil {
			return err
		}
		t, _, err := v.Leggi(id)
		if err != nil {
			return err
		}
		if jsonOut {
			return printJSON(map[string]any{"id": id, "text": t, "links": v.Uscenti(id), "backlinks": v.Entranti(id)})
		}
		fmt.Print(t)
		return nil

	case "path":
		if len(args) < 1 {
			return i18n.Errorf("usage: %s", "corewm-zk path NOTE")
		}
		v, err := vault()
		if err != nil {
			return err
		}
		id, err := trova(v, strings.Join(args, " "))
		if err != nil {
			return err
		}
		fmt.Println(v.Nota(id).Percorso)
		return nil

	case "new":
		cart, resto := opzione(args, "folder")
		tag, resto := opzione(resto, "tags")
		if len(resto) < 1 {
			return i18n.Errorf("usage: %s", "corewm-zk new TITLE [--folder DIR] [--tags A,B]")
		}
		v, err := vault()
		if err != nil {
			return err
		}
		testo := ""
		if st, _ := os.Stdin.Stat(); st != nil && st.Mode()&os.ModeCharDevice == 0 {
			b, _ := io.ReadAll(os.Stdin)
			testo = string(b)
		}
		id, err := v.Crea(strings.Join(resto, " "), cart, testo, tag)
		if err != nil {
			return err
		}
		if jsonOut {
			return printJSON(map[string]string{"id": id, "path": v.Nota(id).Percorso})
		}
		fmt.Println(v.Nota(id).Percorso)
		return nil

	case "rename":
		cart, resto := opzione(args, "folder")
		if len(resto) < 2 {
			return i18n.Errorf("usage: %s", "corewm-zk rename NOTE NEW-TITLE [--folder DIR]")
		}
		v, err := vault()
		if err != nil {
			return err
		}
		id, err := trova(v, resto[0])
		if err != nil {
			return err
		}
		es, err := v.Rinomina(id, strings.Join(resto[1:], " "), cart)
		if es != nil {
			if jsonOut {
				printJSON(es)
			} else {
				i18n.Printf("%s → %s (%d links updated in %d notes)\n", id, es.ID, es.Collegamenti, len(es.Aggiornate))
			}
		}
		return err

	case "delete":
		if len(args) < 1 {
			return i18n.Errorf("usage: %s", "corewm-zk delete NOTE")
		}
		v, err := vault()
		if err != nil {
			return err
		}
		id, err := trova(v, strings.Join(args, " "))
		if err != nil {
			return err
		}
		d, err := v.Elimina(id)
		if err != nil {
			return err
		}
		if jsonOut {
			return printJSON(map[string]string{"trash": d})
		}
		fmt.Println(d)
		return nil

	case "search":
		lim, resto := opzione(args, "limit")
		n, _ := strconv.Atoi(lim)
		if n <= 0 {
			n = 50
		}
		v, err := vault()
		if err != nil {
			return err
		}
		r := v.Cerca(strings.Join(resto, " "), n)
		if jsonOut {
			return printJSON(r)
		}
		for _, x := range r {
			fmt.Printf("%-40s  %s\n", x.ID, x.Titolo)
			for _, l := range x.Righe {
				fmt.Printf("    %d: %s\n", l.N, l.Testo)
			}
		}
		return nil

	case "tags":
		v, err := vault()
		if err != nil {
			return err
		}
		t := v.Tags()
		if jsonOut {
			return printJSON(t)
		}
		for _, x := range t {
			fmt.Printf("%5d  #%s\n", x.Note, x.Nome)
		}
		return nil

	case "links", "backlinks", "mentions":
		if len(args) < 1 {
			return i18n.Errorf("usage: %s", "corewm-zk "+cmd+" NOTE")
		}
		v, err := vault()
		if err != nil {
			return err
		}
		id, err := trova(v, strings.Join(args, " "))
		if err != nil {
			return err
		}
		switch cmd {
		case "links":
			l := v.Uscenti(id)
			if jsonOut {
				return printJSON(l)
			}
			for _, c := range l {
				dest := c.Risolto
				if dest == "" {
					dest = "?"
				}
				fmt.Printf("%4d  %-30s → %s\n", c.Riga, c.Bersaglio, dest)
			}
		case "backlinks":
			l := v.Entranti(id)
			if jsonOut {
				return printJSON(l)
			}
			for _, e := range l {
				fmt.Println(e.ID)
				for _, r := range e.Righe {
					fmt.Printf("    %d: %s\n", r.N, r.Testo)
				}
			}
		default:
			l := v.Menzioni(id, 0)
			if jsonOut {
				return printJSON(l)
			}
			for _, e := range l {
				fmt.Println(e.ID)
				for _, r := range e.Righe {
					fmt.Printf("    %d: %s\n", r.N, r.Testo)
				}
			}
		}
		return nil

	case "check":
		v, err := vault()
		if err != nil {
			return err
		}
		s := v.Scopri()
		if jsonOut {
			return printJSON(s)
		}
		i18n.Printf("Broken links: %d\n", len(s.Rotti))
		for _, r := range s.Rotti {
			fmt.Printf("    %s:%d  [[%s]]\n", r.ID, r.Riga, r.Bersaglio)
		}
		i18n.Printf("Orphan notes: %d\n", len(s.Orfane))
		for _, o := range s.Orfane {
			fmt.Printf("    %s\n", o.ID)
		}
		return nil

	case "graph":
		v, err := vault()
		if err != nil {
			return err
		}
		prof, resto := opzione(args, "depth")
		p, _ := strconv.Atoi(prof)
		centro := ""
		if len(resto) > 0 {
			if centro, err = trova(v, strings.Join(resto, " ")); err != nil {
				return err
			}
		}
		g := v.Grafo(centro, p, false, "")
		if jsonOut {
			return printJSON(g)
		}
		// formato DOT (Graphviz)
		fmt.Println("graph zettel {")
		for i, n := range g.Nodi {
			fmt.Printf("  n%d [label=%q];\n", i, n.Titolo)
		}
		for _, e := range g.Archi {
			fmt.Printf("  n%d -- n%d;\n", e[0], e[1])
		}
		fmt.Println("}")
		return nil
	}
	return i18n.Errorf("unknown command: %s", cmd)
}
