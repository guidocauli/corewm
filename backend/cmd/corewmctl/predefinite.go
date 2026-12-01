// predefinite.go — corewmctl — Guido Cauli <guido.cauli@gmail.com>
//
// App predefinite per tipo di file: defaults (tutte le categorie),
// default-get TIPO, default-set CATEGORIA|TIPO [APP].

package main

import (
	"errors"
	"strings"

	"corewm/internal/desktop"
	"corewm/internal/mime"
)

type voceDefault struct {
	ID        string     `json:"id"`
	Tipi      []string   `json:"tipi"`
	Attuale   string     `json:"attuale"`
	Nome      string     `json:"nome"`
	Candidate []mime.App `json:"candidate"`
}

func descriviDefault(tutte []*desktop.Voce, id string, tipi []string) voceDefault {
	v := voceDefault{ID: id, Tipi: tipi, Candidate: mime.Candidate(tutte, tipi)}
	// la scelta della categoria è quella del primo tipo
	v.Attuale = strings.TrimSuffix(mime.Predefinita(tipi[0]), ".desktop")
	for _, c := range v.Candidate {
		if c.ID == v.Attuale+".desktop" || c.ID == v.Attuale {
			v.Nome = c.Nome
		}
	}
	if v.Nome == "" && v.Attuale != "" {
		if d, err := desktop.Trova(v.Attuale); err == nil {
			v.Nome = d.Nome
		}
	}
	if v.Candidate == nil {
		v.Candidate = []mime.App{}
	}
	return v
}

func comandoPredefinite(cmd string, args []string) error {
	switch cmd {
	case "defaults":
		tutte := desktop.Tutte()
		out := []voceDefault{}
		for _, c := range mime.Categorie {
			out = append(out, descriviDefault(tutte, c.ID, c.Tipi))
		}
		return stampaJSON(out)
	case "default-get":
		if len(args) != 1 || !strings.Contains(args[0], "/") {
			return errors.New("default-get TIPO/MIME (es. application/pdf)")
		}
		return stampaJSON(descriviDefault(desktop.Tutte(), args[0], []string{args[0]}))
	case "default-set":
		if len(args) < 1 {
			return errors.New("default-set CATEGORIA|TIPO/MIME [APP]")
		}
		tipi := []string{}
		for _, c := range mime.Categorie {
			if c.ID == args[0] {
				tipi = c.Tipi
			}
		}
		if len(tipi) == 0 {
			if !strings.Contains(args[0], "/") {
				return errors.New("default-set: categoria sconosciuta o tipo MIME non valido")
			}
			tipi = []string{args[0]}
		}
		app := ""
		if len(args) > 1 {
			app = strings.TrimSuffix(args[1], ".desktop")
			if _, err := desktop.Trova(app); err != nil {
				return err
			}
		}
		if err := mime.Imposta(tipi, app); err != nil {
			return err
		}
		return stampaJSON(descriviDefault(desktop.Tutte(), args[0], tipi))
	}
	return nil
}
