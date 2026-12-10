// corewmctl — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
//	corewmctl thumbnail [--size LxA] ID|APP/TITOLO...
//
// Miniature delle finestre (anteprime dei task della shell): ION le disegna
// fuori schermo al prossimo fotogramma, anche per le finestre di altri spazi
// o ridotte, e le scrive in PNG in $XDG_RUNTIME_DIR/corewm/miniature/. Una
// finestra si indica con l'id di `windows` o con app e titolo separati da
// una tabulazione (come li vede la shell); per ognuna si stampano file, titolo,
// spazio e monitor. Si aspetta (al più 800 ms) che i file siano pronti.
package main

import (
	"errors"
	"fmt"
	"os"
	"strconv"
	"strings"
	"time"

	"corewm/internal/comp"
	"corewm/internal/i18n"
)

type thumbResult struct {
	ID        uint64 `json:"id"`
	Title     string `json:"title"`
	App       string `json:"app"`
	Workspace int    `json:"workspace"`
	Monitor   string `json:"monitor,omitempty"`
	Minimized bool   `json:"minimized"`
	Active    bool   `json:"active"`
	File      string `json:"file"`
}

// trovaFinestra: per id o per "app\ttitolo"; tra più finestre uguali la prima
// non ancora presa
func findWindow(l []comp.Window, q string, taken map[uint64]bool) *comp.Window {
	if id, err := strconv.ParseUint(q, 10, 64); err == nil {
		for i := range l {
			if l[i].ID == id {
				return &l[i]
			}
		}
		return nil
	}
	app, title, _ := strings.Cut(q, "\t")
	for i := range l {
		if l[i].App == app && l[i].Title == title && !taken[l[i].ID] {
			return &l[i]
		}
	}
	return nil
}

func cmdThumbnail(args []string) error {
	if err := requireION(); err != nil {
		return err
	}
	w, h := 440, 280
	var qs []string
	for i := 0; i < len(args); i++ {
		if args[i] == "--size" && i+1 < len(args) {
			i++
			a, b, ok := strings.Cut(args[i], "x")
			x, e1 := strconv.Atoi(a)
			y, e2 := strconv.Atoi(b)
			if !ok || e1 != nil || e2 != nil || x < 16 || y < 16 {
				return i18n.Errorf("invalid size: %s (e.g. 440x280)", args[i])
			}
			w, h = x, y
			continue
		}
		qs = append(qs, args[i])
	}
	if len(qs) == 0 {
		return errors.New("thumbnail [--size WxH] ID|APP<TAB>TITLE...")
	}
	l, err := comp.Windows()
	if err != nil {
		return err
	}
	inizio := time.Now()
	taken := map[uint64]bool{}
	out := []thumbResult{}
	for _, q := range qs {
		f := findWindow(l, q, taken)
		if f == nil {
			continue
		}
		taken[f.ID] = true
		var r struct {
			OK    bool   `json:"ok"`
			File  string `json:"file"`
			Error string `json:"error"`
		}
		if err := comp.Ask(map[string]any{"cmd": "thumbnail", "id": f.ID, "width": w, "height": h}, &r); err != nil {
			return err
		}
		if !r.OK {
			continue
		}
		out = append(out, thumbResult{ID: f.ID, Title: f.Title, App: f.App, Workspace: f.Space, Monitor: f.Monitor,
			Minimized: f.Minimized, Active: f.Activate, File: r.File})
	}
	// pronte quando il file è più nuovo della richiesta
	scadenza := inizio.Add(800 * time.Millisecond)
	for _, t := range out {
		for time.Now().Before(scadenza) {
			if s, err := os.Stat(t.File); err == nil && !s.ModTime().Before(inizio.Add(-50*time.Millisecond)) {
				break
			}
			time.Sleep(15 * time.Millisecond)
		}
	}
	if jsonOut {
		return printJSON(out)
	}
	for _, t := range out {
		fmt.Printf("%d\t%d\t%s\t%s\n", t.ID, t.Workspace, t.File, t.Title)
	}
	return nil
}
