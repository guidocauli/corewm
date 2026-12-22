// corewmctl — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
//	corewmctl find-files [--root DIR] [--recursive] [--depth N] [--hidden]
//	                     [--dirs|--files] [--type GLOB]… [--limit N] RICERCA…
//
// La ricerca per nome del selettore di file (internal/trova): una riga JSON
// per risultato, appena trovato ({"path","rel","name","dir","size","mtime"}),
// e alla fine {"done":true,"count":N,"truncated":B}. Il selettore la ferma
// chiudendo il processo quando la ricerca cambia.
package main

import (
	"bufio"
	"context"
	"encoding/json"
	"os"
	"strconv"
	"strings"

	"corewm/internal/i18n"
	"corewm/internal/trova"
)

func cmdFindFiles(args []string) error {
	root, _ := os.Getwd()
	var o trova.Opzioni
	var q []string
	valore := func(i *int) string {
		if *i+1 < len(args) {
			*i++
			return args[*i]
		}
		return ""
	}
	for i := 0; i < len(args); i++ {
		switch a := args[i]; a {
		case "--root":
			root = valore(&i)
		case "--recursive", "-r":
			o.Sottoalbero = true
		case "--depth":
			o.Profondita, _ = strconv.Atoi(valore(&i))
		case "--hidden":
			o.Nascosti = true
		case "--dirs":
			o.SoloCartelle = true
		case "--files":
			o.SoloFile = true
		case "--type":
			o.Tipi = append(o.Tipi, strings.Split(valore(&i), ",")...)
		case "--limit":
			o.Limite, _ = strconv.Atoi(valore(&i))
		case "--":
			q = append(q, args[i+1:]...)
			i = len(args)
		default:
			q = append(q, a)
		}
	}
	if root == "" || len(q) == 0 {
		return i18n.Errorf("usage: %s", "find-files [--root DIR] [--recursive] [--depth N] [--hidden] [--dirs|--files] [--type GLOB]… [--limit N] QUERY…")
	}
	if strings.HasPrefix(root, "~") {
		if h, err := os.UserHomeDir(); err == nil {
			root = h + root[1:]
		}
	}
	r, err := trova.Compila(strings.Join(q, " "), o.Tipi)
	if err != nil {
		return err
	}
	out := bufio.NewWriter(os.Stdout)
	enc := json.NewEncoder(out)
	fine := func(n int, troncata bool) error {
		enc.Encode(map[string]any{"done": true, "count": n, "truncated": troncata})
		return out.Flush()
	}
	if r.Vuota() {
		return fine(0, false)
	}
	// i risultati escono a blocchi di circa 8 KB (meno scritture; il
	// selettore li aggiunge comunque a gruppi)
	n, troncata, err := trova.Cerca(context.Background(), root, r, o, func(v trova.Voce) {
		enc.Encode(v)
		if out.Buffered() > 8192 {
			out.Flush()
		}
	})
	if err != nil {
		return err
	}
	return fine(n, troncata)
}
