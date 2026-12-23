// corewmctl — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// I file di Core:Edit (internal/testo), in locale o su un host via ssh:
//
//	corewmctl edit read [--host HOST] FILE
//	corewmctl edit write [--host HOST] [--if-hash H] [--eol lf|crlf] [--encoding utf-8|latin1] FILE < TESTO
//	corewmctl edit hash FILE
//	corewmctl edit stat FILE         ultima modifica e misura (per i cambi da fuori)
//	corewmctl edit find|search|diff|list  (edit_cerca.go)
//
// Sempre JSON su stdout, anche gli errori: {"error": …, "code": …}, con code
// fra changed, permission, missing, binary, too-large, other (e uscita 1).
package main

import (
	"errors"
	"io"
	"os"
	"strconv"
	"strings"

	"corewm/internal/config"
	"corewm/internal/hosts"
	"corewm/internal/i18n"
	"corewm/internal/ssh"
	"corewm/internal/testo"
)

const editForm = "edit read|write|hash|stat [--host HOST] [--if-hash H] [--eol lf|crlf] [--encoding utf-8|latin1] FILE | edit find|search|diff < JSON | edit list [--host HOST] [--hidden] [DIR]"

func cmdEdit(dir string, args []string) error {
	if len(args) > 0 {
		switch args[0] {
		case "find":
			return editFind()
		case "diff":
			return editDiff()
		case "search":
			return editSearch()
		case "list":
			return editList(dir, args[1:])
		}
	}
	if len(args) < 2 {
		return i18n.Errorf("usage: corewmctl %s", editForm)
	}
	azione, args := args[0], args[1:]
	host, prima, fine, codif, file := "", "", "lf", "utf-8", ""
	for i := 0; i < len(args); i++ {
		v := func() string {
			if i+1 < len(args) {
				i++
				return args[i]
			}
			return ""
		}
		switch args[i] {
		case "--host":
			host = v()
		case "--if-hash":
			prima = v()
		case "--eol":
			fine = v()
		case "--encoding":
			codif = v()
		default:
			file = args[i]
		}
	}
	if file == "" {
		return i18n.Errorf("usage: corewmctl %s", editForm)
	}
	if fine != "lf" && fine != "crlf" {
		return i18n.Errorf("--eol: lf or crlf")
	}
	if codif != "utf-8" && codif != "latin1" {
		return i18n.Errorf("--encoding: utf-8 or latin1")
	}
	// un host che comincia con «-» sarebbe un'opzione di ssh
	if strings.HasPrefix(host, "-") {
		return editErr(i18n.Errorf("invalid host: %s", host))
	}
	var base []string
	if host != "" {
		inv, err := hosts.Load(dir)
		if err != nil {
			return editErr(err)
		}
		g, _ := config.Load()
		base = ssh.Args(inv.Resolve(host), g.SSH)
	}
	switch azione {
	case "read":
		var f testo.File
		var err error
		if host != "" {
			f, err = testo.LeggiRemoto(base, file)
		} else {
			f, err = testo.Leggi(file)
		}
		if err != nil {
			return editErr(err)
		}
		return printJSON(f)
	case "write":
		in, err := io.ReadAll(io.LimitReader(os.Stdin, testo.Limite*2+1))
		if err != nil {
			return editErr(err)
		}
		// letto fino al limite: ciò che manca non deve sparire dal file
		if len(in) > testo.Limite*2 {
			return editErr(testo.ErrTroppo)
		}
		dati, err := testo.Codifica(string(in), fine, codif)
		if err != nil {
			return editErr(err)
		}
		if len(dati) > testo.Limite*2 {
			return editErr(testo.ErrTroppo)
		}
		var h string
		if host != "" {
			h, err = testo.ScriviRemoto(base, file, dati, prima)
		} else {
			h, err = testo.Scrivi(file, dati, prima)
		}
		if err != nil {
			return editErr(err)
		}
		out := map[string]any{"hash": h}
		if host == "" {
			if st, err := testo.StatoLocale(file); err == nil {
				out["mtime"] = strconv.FormatInt(st.Ora, 10)
			}
		}
		return printJSON(out)
	case "stat":
		if host != "" {
			return i18n.Errorf("edit stat: local files only")
		}
		st, err := testo.StatoLocale(file)
		if err != nil {
			return editErr(err)
		}
		return printJSON(st)
	case "hash":
		if host != "" {
			return i18n.Errorf("edit hash: local files only")
		}
		h, err := testo.ImprontaLocale(file)
		if err != nil {
			return editErr(err)
		}
		return printJSON(map[string]string{"hash": h})
	}
	return i18n.Errorf("usage: corewmctl %s", editForm)
}

// editErr: l'errore in JSON (tradotto) e l'uscita 1
func editErr(err error) error {
	code := "other"
	switch {
	case errors.Is(err, testo.ErrCambiato):
		code = "changed"
	case errors.Is(err, testo.ErrPermesso):
		code = "permission"
	case errors.Is(err, testo.ErrManca):
		code = "missing"
	case errors.Is(err, testo.ErrNonTesto):
		code = "binary"
	case errors.Is(err, testo.ErrTroppo):
		code = "too-large"
	}
	msg := err.Error()
	if code != "other" {
		msg = i18n.Sprintf(msg)
	}
	printJSON(map[string]string{"error": msg, "code": code})
	os.Exit(1)
	return nil
}
