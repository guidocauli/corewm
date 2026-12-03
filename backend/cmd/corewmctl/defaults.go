// predefinite.go — corewmctl — Guido Cauli <guido.cauli@gmail.com>
//
// App predefinite per tipo di file: defaults (tutte le categorie),
// default-get TIPO, default-set CATEGORIA|TIPO [APP].

package main

import (
	"strings"

	"corewm/internal/desktop"
	"corewm/internal/i18n"
	"corewm/internal/mime"
)

type defaultEntry struct {
	ID        string     `json:"id"`
	Types     []string   `json:"types"`
	Current   string     `json:"current"`
	Name      string     `json:"name"`
	Candidate []mime.App `json:"candidate"`
}

func describeDefault(allOf []*desktop.Entry, id string, kinds []string) defaultEntry {
	v := defaultEntry{ID: id, Types: kinds, Candidate: mime.Candidate(allOf, kinds)}
	// la scelta della categoria è quella del primo tipo
	v.Current = strings.TrimSuffix(mime.Default(kinds[0]), ".desktop")
	for _, c := range v.Candidate {
		if c.ID == v.Current+".desktop" || c.ID == v.Current {
			v.Name = c.Name
		}
	}
	if v.Name == "" && v.Current != "" {
		if d, err := desktop.Find(v.Current); err == nil {
			v.Name = d.Name
		}
	}
	if v.Candidate == nil {
		v.Candidate = []mime.App{}
	}
	return v
}

func cmdDefaults(cmd string, args []string) error {
	switch cmd {
	case "defaults":
		allOf := desktop.All()
		out := []defaultEntry{}
		for _, c := range mime.Categories {
			out = append(out, describeDefault(allOf, c.ID, c.Types))
		}
		return printJSON(out)
	case "default-get":
		if len(args) != 1 || !strings.Contains(args[0], "/") {
			return i18n.Errorf("default-get TYPE/MIME (e.g. application/pdf)")
		}
		return printJSON(describeDefault(desktop.All(), args[0], []string{args[0]}))
	case "default-set":
		if len(args) < 1 {
			return i18n.Errorf("default-set CATEGORY|TYPE/MIME [APP]")
		}
		kinds := []string{}
		for _, c := range mime.Categories {
			if c.ID == args[0] {
				kinds = c.Types
			}
		}
		if len(kinds) == 0 {
			if !strings.Contains(args[0], "/") {
				return i18n.Errorf("default-set: unknown category or invalid MIME type")
			}
			kinds = []string{args[0]}
		}
		app := ""
		if len(args) > 1 {
			app = strings.TrimSuffix(args[1], ".desktop")
			if _, err := desktop.Find(app); err != nil {
				return err
			}
		}
		if err := mime.Set(kinds, app); err != nil {
			return err
		}
		return printJSON(describeDefault(desktop.All(), args[0], kinds))
	}
	return nil
}
