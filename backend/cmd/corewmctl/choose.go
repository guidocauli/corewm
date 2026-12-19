// corewmctl choose — Core:WM — Guido Cauli <guido.cauli@gmail.com>
//
// Il selettore di file comune per gli script: i percorsi scelti, uno per
// riga (con --json un array); annullare esce con codice 1 senza scrivere.
package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"os/signal"
	"strings"
	"syscall"

	"corewm/internal/i18n"
	"corewm/internal/portal"
)

func choose(args []string) error {
	r := portal.Request{Mode: portal.ModeOpen}
	valore := func(i *int) (string, error) {
		if *i+1 >= len(args) {
			return "", i18n.Errorf("choose: %s needs a value", args[*i])
		}
		*i++
		return args[*i], nil
	}
	for i := 0; i < len(args); i++ {
		var err error
		switch a := args[i]; a {
		case "--folder", "-d":
			r.Mode = portal.ModeFolder
		case "--save", "-s":
			r.Mode = portal.ModeSave
			r.Name, err = valore(&i)
		case "--multiple", "-m":
			r.Multiple = true
		case "--title", "-t":
			r.Title, err = valore(&i)
		case "--dir", "-C":
			r.Folder, err = valore(&i)
		case "--filter", "-f":
			// "Immagini:*.png,*.jpg" (senza nome: i modelli fanno da nome)
			var v string
			if v, err = valore(&i); err == nil {
				nome, modelli, ok := strings.Cut(v, ":")
				if !ok {
					nome, modelli = v, v
				}
				var f portal.Filter
				f.Name = nome
				for _, m := range strings.Split(modelli, ",") {
					if m = strings.TrimSpace(m); m != "" {
						f.Patterns = append(f.Patterns, m)
					}
				}
				r.Filters = append(r.Filters, f)
			}
		default:
			return i18n.Errorf("choose: unknown option %s", a)
		}
		if err != nil {
			return err
		}
	}
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	p, err := portal.Choose(ctx, r)
	if errors.Is(err, portal.ErrCancelled) {
		os.Exit(1)
	}
	if err != nil {
		return err
	}
	if jsonOut {
		return json.NewEncoder(os.Stdout).Encode(p)
	}
	for _, x := range p {
		fmt.Println(x)
	}
	return nil
}
