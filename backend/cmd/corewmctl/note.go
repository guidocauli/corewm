// note.go — corewmctl — Guido Cauli <guido.cauli@gmail.com>

package main

import (
	"errors"
	"strings"

	"corewm/internal/config"
	"corewm/internal/note"
)

func comandoNote(cmd string, args []string) error {
	g, err := config.Carica()
	if err != nil {
		return err
	}
	dir := note.Cartella(g.NoteDir)
	switch cmd {
	case "notes":
		note.Migra(config.Path("note.md"), dir)
		l, err := note.Elenco(dir)
		if err != nil {
			return err
		}
		return stampaJSON(map[string]any{"cartella": dir, "note": l})
	case "note-new":
		formato := "md"
		if len(args) > 0 && (args[0] == "--txt" || args[0] == "--md") {
			formato = strings.TrimPrefix(args[0], "--")
			args = args[1:]
		}
		p, err := note.Nuova(dir, strings.TrimSpace(strings.Join(args, " ")), formato)
		if err != nil {
			return err
		}
		return stampaJSON(map[string]string{"percorso": p})
	case "note-del":
		if len(args) != 1 {
			return errors.New("note-del PERCORSO")
		}
		if err := note.Elimina(dir, args[0]); err != nil {
			return err
		}
		return stampaJSON(map[string]bool{"ok": true})
	}
	return nil
}
