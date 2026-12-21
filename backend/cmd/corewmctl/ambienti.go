// corewmctl — Guido Cauli <guido.cauli@gmail.com>
//
// Ambienti degli host (hosts.Env): elenco, creazione e modifica, nuovo
// nome, eliminazione (con gli host da spostare).
//
//   envs                                 gli ambienti, con quanti host li usano
//   env-set NOME [campo=valore...]       crea o modifica: label, color, confirm, highlight
//   env-rename VECCHIO NUOVO             nuovo nome (anche negli host)
//   env-del NOME [--move ALTRO|--none]   elimina; gli host passano ad ALTRO o a nessuno

package main

import (
	"strings"

	"corewm/internal/config"
	"corewm/internal/hosts"
	"corewm/internal/i18n"
)

func cmdEnv(cmd string, args []string) error {
	dir := config.Dir()
	inv, err := hosts.Load(dir)
	if err != nil {
		return err
	}
	switch cmd {
	case "envs":
		return printJSON(inv.Environments())
	case "env-set":
		if err := atLeast(args, 1, "env-set NAME [FIELD=VALUE...]"); err != nil {
			return err
		}
		if len(args) == 1 {
			if err := inv.SetEnv(args[0], "", ""); err != nil {
				return err
			}
		}
		for _, pair := range args[1:] {
			k, v, ok := strings.Cut(pair, "=")
			if !ok {
				return i18n.Errorf("env-set NAME FIELD=VALUE...")
			}
			if err := inv.SetEnv(args[0], k, v); err != nil {
				return err
			}
		}
	case "env-rename":
		if err := atLeast(args, 2, "env-rename OLD NEW"); err != nil {
			return err
		}
		if err := inv.RenameEnv(args[0], args[1]); err != nil {
			return err
		}
	case "env-del":
		if err := atLeast(args, 1, "env-del NAME [--move OTHER|--none]"); err != nil {
			return err
		}
		move, force := "", false
		for i := 1; i < len(args); i++ {
			switch args[i] {
			case "--none":
				force = true
			case "--move":
				if i+1 >= len(args) {
					return i18n.Errorf("env-del NAME [--move OTHER|--none]")
				}
				move, force = args[i+1], true
				i++
			default:
				return i18n.Errorf("unknown option: %s", args[i])
			}
		}
		if err := inv.DeleteEnv(args[0], move, force); err != nil {
			return err
		}
	}
	inv2, err := hosts.Load(dir)
	if err != nil {
		return err
	}
	return printJSON(inv2.Environments())
}
