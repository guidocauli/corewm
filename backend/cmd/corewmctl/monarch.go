// monarch.go — corewmctl, Guido Cauli <guido.cauli@gmail.com>
//
// corewmctl monarch: lo stato della macchina per Monarch (sys, processi),
// segnali e priorità, servizi systemd e il loro log. Licenza GPL-3.0

package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"strconv"
	"strings"
	"time"

	"corewm/internal/i18n"
	"corewm/internal/monarch"
	"corewm/internal/remoto"
)

func hasFlag(args []string, f string) bool {
	for _, a := range args {
		if a == f {
			return true
		}
	}
	return false
}

func flagValue(args []string, f string, def string) string {
	for i, a := range args {
		if a == f && i+1 < len(args) {
			return args[i+1]
		}
	}
	return def
}

// hostMonarch: l'host di --host e la password di sudo (--password-stdin), e
// gli argomenti senza di loro, dovunque fossero. Un --host senza nome è un
// errore: il comando non deve finire su questa macchina.
func hostMonarch(dir string, args []string) (*remoto.Host, string, []string, error) {
	nome, pw := "", ""
	var resto []string
	for i := 0; i < len(args); i++ {
		n, uguale := strings.CutPrefix(args[i], "--host=")
		switch {
		case args[i] == "--host" || uguale:
			if !uguale && i+1 < len(args) {
				i++
				n = args[i]
			}
			if n == "" || !uguale && strings.HasPrefix(n, "-") {
				return nil, "", nil, i18n.Errorf("--host needs a host name")
			}
			nome = n
		case args[i] == "--password-stdin":
			b, err := io.ReadAll(io.LimitReader(os.Stdin, 4096))
			if err != nil {
				return nil, "", nil, err
			}
			pw = strings.TrimRight(string(b), "\r\n")
		default:
			resto = append(resto, args[i])
		}
	}
	h, err := remoto.Apri(dir, nome)
	return h, pw, resto, err
}

// conSudo: gli errori della password hanno un codice loro (la finestra la
// chiede): 77 serve, 78 sbagliata
func conSudo(err error) error {
	code := 0
	switch {
	case errors.Is(err, remoto.ErrServePassword):
		code = 77
	case errors.Is(err, remoto.ErrPassword):
		code = 78
	default:
		return err
	}
	fmt.Fprintln(os.Stderr, "corewmctl: "+i18n.Msg(err.Error()))
	os.Exit(code)
	return nil
}

func cmdMonarch(dir string, args []string) error {
	if err := atLeast(args, 1, "monarch sys|signal|renice|services|service|journal|du-serve|logs-serve [--host HOST]"); err != nil {
		return err
	}
	ctx := context.Background()
	switch args[0] {
	case "du-serve":
		return duServe()
	case "logs-serve":
		return logsServe(dir)
	}
	h, pw, rest, err := hostMonarch(dir, args[1:])
	if err != nil {
		return err
	}
	switch args[0] {

	case "sys":
		// sys [--follow] [--interval S] [--procs] [--host HOST]: una riga JSON
		// per lettura
		procs := hasFlag(rest, "--procs")
		if h.Remoto() {
			iv, _ := strconv.ParseFloat(flagValue(rest, "--interval", "3"), 64)
			follow, n := hasFlag(rest, "--follow"), 0
			if !follow {
				iv = 1
			}
			enc := json.NewEncoder(os.Stdout)
			fine := errors.New("fine")
			err := monarch.SysRemoto(ctx, h, iv, procs, func(s monarch.Snapshot) error {
				// da sola la prima lettura non ha i valori al secondo
				if n++; !follow {
					if n < 2 {
						return nil
					}
					if err := printJSON(s); err != nil {
						return err
					}
					return fine
				}
				if enc.Encode(s) != nil {
					return fine // la pipe si è chiusa
				}
				return nil
			})
			if errors.Is(err, fine) {
				return nil
			}
			return err
		}
		r := monarch.NewReader("")
		if !hasFlag(rest, "--follow") {
			r.Read(ctx, false)
			time.Sleep(500 * time.Millisecond)
			return printJSON(r.Read(ctx, procs))
		}
		iv, _ := strconv.ParseFloat(flagValue(rest, "--interval", "1"), 64)
		if iv < 0.25 {
			iv = 1
		}
		enc := json.NewEncoder(os.Stdout)
		r.Read(ctx, false)
		for {
			time.Sleep(time.Duration(iv * float64(time.Second)))
			if err := enc.Encode(r.Read(ctx, procs)); err != nil {
				return nil // la pipe si è chiusa
			}
		}

	case "signal":
		// signal PID SEGNALE [--root]
		if err := atLeast(rest, 2, "monarch signal PID SIGNAL [--root]"); err != nil {
			return err
		}
		pid, err := strconv.Atoi(rest[0])
		if err != nil {
			return i18n.E("cli.invalid_number", rest[0])
		}
		return conSudo(monarch.Signal(ctx, h, pw, pid, rest[1], hasFlag(rest, "--root")))

	case "renice":
		if err := atLeast(rest, 2, "monarch renice PID NICE [--root]"); err != nil {
			return err
		}
		pid, err1 := strconv.Atoi(rest[0])
		n, err2 := strconv.Atoi(rest[1])
		if err1 != nil || err2 != nil {
			return i18n.E("cli.invalid_number", rest[0]+" "+rest[1])
		}
		return conSudo(monarch.Renice(ctx, h, pw, pid, n, hasFlag(rest, "--root")))

	case "services":
		l, err := monarch.Services(ctx, h, hasFlag(rest, "--user"))
		if err != nil {
			return err
		}
		return printJSON(l)

	case "service":
		if err := atLeast(rest, 2, "monarch service ACTION NAME [--user]"); err != nil {
			return err
		}
		return conSudo(monarch.ServiceDo(ctx, h, pw, rest[0], rest[1], hasFlag(rest, "--user")))

	case "journal":
		if err := atLeast(rest, 1, "monarch journal NAME [--user] [--lines N]"); err != nil {
			return err
		}
		n, _ := strconv.Atoi(flagValue(rest, "--lines", "300"))
		t, err := monarch.Journal(ctx, h, rest[0], hasFlag(rest, "--user"), n)
		if err != nil {
			return err
		}
		if jsonOut {
			return printJSON(map[string]string{"text": t})
		}
		os.Stdout.WriteString(t)
		return nil
	}
	return i18n.Errorf("unknown monarch command: %s", args[0])
}
