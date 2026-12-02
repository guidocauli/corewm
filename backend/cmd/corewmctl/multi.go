// multi.go — corewmctl — Guido Cauli <guido.cauli@gmail.com>
//
// multi BERSAGLI -- COMANDO: lo stesso comando su più host in parallelo.

package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"os/signal"
	"strconv"
	"strings"
	"time"

	"corewm/internal/config"
	"corewm/internal/hosts"
	"corewm/internal/multi"
)

func comandoMulti(dir string, args []string) error {
	parallelo, limite := 8, 60*time.Second
	var resto []string
	for i := 0; i < len(args); i++ {
		a := args[i]
		switch {
		case a == "--":
			resto = append(resto, args[i:]...)
			i = len(args)
		case a == "--parallel" && i+1 < len(args):
			n, err := strconv.Atoi(args[i+1])
			if err != nil || n < 1 || n > 64 {
				return errors.New("--parallel da 1 a 64")
			}
			parallelo = n
			i++
		case a == "--timeout" && i+1 < len(args):
			n, err := strconv.Atoi(args[i+1])
			if err != nil || n < 1 || n > 3600 {
				return errors.New("--timeout da 1 a 3600 secondi")
			}
			limite = time.Duration(n) * time.Second
			i++
		default:
			resto = append(resto, a)
		}
	}
	// BERSAGLI [--] COMANDO...
	if len(resto) < 2 {
		return errors.New("multi BERSAGLI -- COMANDO")
	}
	scelta := resto[0]
	parole := resto[1:]
	if len(parole) > 0 && parole[0] == "--" {
		parole = parole[1:]
	}
	comando := strings.TrimSpace(strings.Join(parole, " "))
	if comando == "" {
		return errors.New("multi BERSAGLI -- COMANDO: manca il comando")
	}
	g, err := config.Carica()
	if err != nil {
		return err
	}
	inv, err := hosts.Carica(dir)
	if err != nil {
		return err
	}
	elenco := multi.Bersagli(inv, scelta)
	if len(elenco) == 0 {
		return fmt.Errorf("nessun host per %q", scelta)
	}
	ctx, ferma := signal.NotifyContext(context.Background(), os.Interrupt)
	defer ferma()

	enc := json.NewEncoder(os.Stdout)
	if jsonOut {
		// prima riga: gli host scelti, così la shell li mostra subito
		enc.Encode(map[string]any{"host": nomi(elenco), "comando": comando})
	}
	largo := 0
	for _, h := range elenco {
		largo = max(largo, len(h.Nome))
	}
	falliti := 0
	multi.Esegui(ctx, elenco, g.SSH, comando, parallelo, limite, func(e multi.Evento) {
		if e.Fine && e.Codice != 0 {
			falliti++
		}
		if jsonOut {
			enc.Encode(e)
			return
		}
		pre := fmt.Sprintf("%-*s │ ", largo, e.Host)
		switch {
		case e.Fine && e.Codice == 0:
			fmt.Printf("%s✓ (%d ms)\n", pre, e.Durata)
		case e.Fine:
			fmt.Printf("%s✗ codice %d (%d ms)\n", pre, e.Codice, e.Durata)
		case e.Errore:
			fmt.Fprintf(os.Stdout, "%s! %s\n", pre, e.Riga)
		default:
			fmt.Printf("%s%s\n", pre, e.Riga)
		}
	})
	if !jsonOut {
		fmt.Printf("%d host, %d con errori\n", len(elenco), falliti)
	}
	if falliti > 0 {
		os.Exit(1)
	}
	return nil
}

func nomi(l []hosts.Host) []string {
	out := make([]string, len(l))
	for i, h := range l {
		out[i] = h.Nome
	}
	return out
}
