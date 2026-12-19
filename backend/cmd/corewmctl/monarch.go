// monarch.go — corewmctl, Guido Cauli <guido.cauli@gmail.com>
//
// corewmctl monarch: lo stato della macchina per Monarch (sys, processi),
// segnali e priorità, servizi systemd e il loro log. Licenza GPL-3.0

package main

import (
	"context"
	"encoding/json"
	"os"
	"strconv"
	"time"

	"corewm/internal/i18n"
	"corewm/internal/monarch"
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

func cmdMonarch(args []string) error {
	if err := atLeast(args, 1, "monarch sys|signal|renice|services|service|journal|du-serve"); err != nil {
		return err
	}
	ctx := context.Background()
	rest := args[1:]
	switch args[0] {
	case "du-serve":
		return duServe()

	case "sys":
		// sys [--follow] [--interval S] [--procs]: una riga JSON per lettura
		r := monarch.NewReader("")
		procs := hasFlag(rest, "--procs")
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
		return monarch.Signal(pid, rest[1], hasFlag(rest, "--root"))

	case "renice":
		if err := atLeast(rest, 2, "monarch renice PID NICE [--root]"); err != nil {
			return err
		}
		pid, err1 := strconv.Atoi(rest[0])
		n, err2 := strconv.Atoi(rest[1])
		if err1 != nil || err2 != nil {
			return i18n.E("cli.invalid_number", rest[0]+" "+rest[1])
		}
		return monarch.Renice(pid, n, hasFlag(rest, "--root"))

	case "services":
		l, err := monarch.Services(ctx, hasFlag(rest, "--user"))
		if err != nil {
			return err
		}
		return printJSON(l)

	case "service":
		if err := atLeast(rest, 2, "monarch service ACTION NAME [--user]"); err != nil {
			return err
		}
		return monarch.ServiceDo(ctx, rest[0], rest[1], hasFlag(rest, "--user"))

	case "journal":
		if err := atLeast(rest, 1, "monarch journal NAME [--user] [--lines N]"); err != nil {
			return err
		}
		n, _ := strconv.Atoi(flagValue(rest, "--lines", "300"))
		t, err := monarch.Journal(ctx, rest[0], hasFlag(rest, "--user"), n)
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
