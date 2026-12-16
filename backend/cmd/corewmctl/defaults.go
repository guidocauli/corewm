// predefinite.go — corewmctl — Guido Cauli <guido.cauli@gmail.com>
//
// App predefinite per tipo di file: defaults (tutte le categorie),
// default-get TIPO [--all], default-set CATEGORIA|TIPO [APP],
// app-custom TIPO COMANDO [--name N] [--terminal] [--default],
// app-custom-remove ID.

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
	// solo default-get: descrizione, tipi padre, altre app (--all)
	Comment string     `json:"comment,omitempty"`
	Parents []string   `json:"parents,omitempty"`
	Others  []mime.App `json:"others,omitempty"`
}

// describeType: un tipo solo, con la compatibilità xdg completa (dichiarate,
// aggiunte, jolly, tipi padre) e, con all, le altre app installate.
func describeType(kind string, all bool) defaultEntry {
	allOf := desktop.All()
	kind = mime.Canonical(kind)
	v := defaultEntry{ID: kind, Types: []string{kind}, Candidate: mime.Compatible(allOf, kind),
		Comment: mime.Comment(kind, i18n.Activate()), Parents: mime.Parents(kind)}
	v.Current = strings.TrimSuffix(mime.Default(kind), ".desktop")
	if v.Current != "" {
		if d, err := desktop.Find(v.Current); err == nil {
			v.Name = d.Name
		}
	}
	if v.Candidate == nil {
		v.Candidate = []mime.App{}
	}
	if all {
		v.Others = mime.Others(allOf, v.Candidate)
	}
	return v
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
		all := len(args) == 2 && args[1] == "--all"
		if (len(args) != 1 && !all) || !strings.Contains(args[0], "/") {
			return i18n.Errorf("default-get TYPE/MIME [--all] (e.g. application/pdf)")
		}
		return printJSON(describeType(args[0], all))
	case "app-custom":
		return cmdAppCustom(args)
	case "app-custom-remove":
		if len(args) != 1 {
			return i18n.Errorf("app-custom-remove ID")
		}
		return mime.RemoveCustom(args[0])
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
		var entry *desktop.Entry
		if len(args) > 1 {
			app = strings.TrimSuffix(args[1], ".desktop")
			e, err := desktop.Find(app)
			if err != nil {
				return err
			}
			entry = e
		}
		if err := mime.Set(kinds, app); err != nil {
			return err
		}
		// un'app scelta per un tipo che non dichiara: anche tra le associate,
		// così xdg-mime e GIO la considerano
		if entry != nil {
			for _, k := range kinds {
				if !mime.Declares(entry, k) {
					if err := mime.Associate(k, app); err != nil {
						return err
					}
				}
			}
		}
		return printJSON(describeDefault(desktop.All(), args[0], kinds))
	}
	return nil
}

// app-custom TIPO COMANDO [--name N] [--terminal] [--default]
func cmdAppCustom(args []string) error {
	kind, command, name := "", "", ""
	terminal, def := false, false
	for i := 0; i < len(args); i++ {
		switch a := args[i]; a {
		case "--terminal":
			terminal = true
		case "--default":
			def = true
		case "--name":
			if i+1 >= len(args) {
				return i18n.Errorf("app-custom TYPE/MIME COMMAND [--name NAME] [--terminal] [--default]")
			}
			i++
			name = args[i]
		default:
			switch {
			case kind == "":
				kind = a
			case command == "":
				command = a
			default:
				return i18n.Errorf("app-custom TYPE/MIME COMMAND [--name NAME] [--terminal] [--default]")
			}
		}
	}
	if !strings.Contains(kind, "/") || strings.TrimSpace(command) == "" {
		return i18n.Errorf("app-custom TYPE/MIME COMMAND [--name NAME] [--terminal] [--default]")
	}
	kind = mime.Canonical(kind)
	id, err := mime.NewCustom(kind, name, command, terminal)
	if err != nil {
		return err
	}
	if def {
		if err := mime.Set([]string{kind}, id); err != nil {
			return err
		}
	}
	out := describeType(kind, false)
	return printJSON(map[string]any{"app": id, "type": out})
}
