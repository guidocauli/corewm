// note.go — corewmctl — Guido Cauli <guido.cauli@gmail.com>

package main

import (
	"errors"
	"strings"

	"corewm/internal/config"
	"corewm/internal/notes"
)

func cmdNotes(cmd string, args []string) error {
	g, err := config.Load()
	if err != nil {
		return err
	}
	dir := notes.Folder(g.NotesDir)
	switch cmd {
	case "notes":
		notes.Migrate(config.Path("note.md"), dir)
		l, err := notes.List(dir)
		if err != nil {
			return err
		}
		return printJSON(map[string]any{"cartella": dir, "note": l})
	case "note-new":
		format := "md"
		if len(args) > 0 && (args[0] == "--txt" || args[0] == "--md") {
			format = strings.TrimPrefix(args[0], "--")
			args = args[1:]
		}
		p, err := notes.New(dir, strings.TrimSpace(strings.Join(args, " ")), format)
		if err != nil {
			return err
		}
		return printJSON(map[string]string{"percorso": p})
	case "note-del":
		if len(args) != 1 {
			return errors.New("note-del PERCORSO")
		}
		if err := notes.Delete(dir, args[0]); err != nil {
			return err
		}
		return printJSON(map[string]bool{"ok": true})
	}
	return nil
}
