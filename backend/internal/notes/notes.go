// Package note — Guido Cauli <guido.cauli@gmail.com>
//
// Note di Core:WM: un file per nota (.md o .txt) in una cartella (di serie
// Documenti/Note dell'utente). Il titolo è la prima riga non vuota (senza i
// # del Markdown), la data quella di modifica del file.
package notes

import (
	"bufio"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strings"
	"time"
	"unicode/utf8"

	"corewm/internal/i18n"
)

// Nota è una voce dell'elenco.
type Note struct {
	Path     string `json:"path"`
	File     string `json:"file"`
	Title    string `json:"title"`
	Excerpt  string `json:"excerpt"`
	Modified string `json:"modified"` // RFC 3339
	Markdown bool   `json:"markdown"`
	Byte     int64  `json:"byte"`
}

// Cartella: quella scelta, o Documenti/Note (xdg-user-dir), o ~/Note.
func Folder(choice string) string {
	if choice != "" {
		if strings.HasPrefix(choice, "~/") {
			h, _ := os.UserHomeDir()
			return filepath.Join(h, choice[2:])
		}
		return choice
	}
	h, _ := os.UserHomeDir()
	if o, err := exec.Command("xdg-user-dir", "DOCUMENTS").Output(); err == nil {
		d := strings.TrimSpace(string(o))
		if d != "" && d != h {
			return localDir(d, "Notes", "Note")
		}
	}
	return localDir(h, "Notes", "Note")
}

// localDir: la cartella col nome nella lingua dell'interfaccia (msgid inglese),
// o quella col nome italiano delle versioni precedenti se c'è già solo quella.
func localDir(base, msgid, old string) string {
	d := filepath.Join(base, i18n.Msg(msgid))
	if _, err := os.Stat(d); err != nil {
		if fi, err := os.Stat(filepath.Join(base, old)); err == nil && fi.IsDir() {
			return filepath.Join(base, old)
		}
	}
	return d
}

// LocalDir: come localDir, per le altre cartelle di dati.
func LocalDir(base, msgid, old string) string { return localDir(base, msgid, old) }

// titoloDi legge le prime righe: titolo e un estratto.
func titleOf(path string) (string, string) {
	f, err := os.Open(path)
	if err != nil {
		return "", ""
	}
	defer f.Close()
	sc := bufio.NewScanner(f)
	sc.Buffer(make([]byte, 64*1024), 1024*1024)
	title := ""
	var rest []string
	readItems := 0
	for sc.Scan() && readItems < 40 {
		readItems++
		r := strings.TrimSpace(sc.Text())
		if r == "" {
			continue
		}
		if title == "" {
			title = strings.TrimSpace(strings.TrimLeft(r, "#"))
			continue
		}
		rest = append(rest, r)
		if len(strings.Join(rest, " ")) > 160 {
			break
		}
	}
	e := strings.Join(rest, " ")
	if utf8.RuneCountInString(e) > 140 {
		e = string([]rune(e)[:140]) + "…"
	}
	return title, e
}

// Elenco restituisce le note dalla più recente.
func List(dir string) ([]Note, error) {
	entries, err := os.ReadDir(dir)
	if errors.Is(err, os.ErrNotExist) {
		return []Note{}, nil
	}
	if err != nil {
		return nil, err
	}
	out := []Note{}
	for _, v := range entries {
		est := strings.ToLower(filepath.Ext(v.Name()))
		if v.IsDir() || (est != ".md" && est != ".txt" && est != ".markdown") || strings.HasPrefix(v.Name(), ".") {
			continue
		}
		info, err := v.Info()
		if err != nil {
			continue
		}
		p := filepath.Join(dir, v.Name())
		t, e := titleOf(p)
		if t == "" {
			t = strings.TrimSuffix(v.Name(), filepath.Ext(v.Name()))
		}
		out = append(out, Note{Path: p, File: v.Name(), Title: t, Excerpt: e,
			Modified: info.ModTime().Format(time.RFC3339), Markdown: est != ".txt", Byte: info.Size()})
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Modified > out[j].Modified })
	return out, nil
}

// Nuova crea una nota vuota (titolo come prima riga) e ne restituisce il percorso.
func New(dir, title, format string) (string, error) {
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return "", err
	}
	est := ".md"
	if format == "txt" {
		est = ".txt"
	}
	base := time.Now().Format("2006-01-02-150405")
	if s := slug(title); s != "" {
		base += "-" + s
	}
	p := filepath.Join(dir, base+est)
	for i := 2; ; i++ {
		if _, err := os.Stat(p); errors.Is(err, os.ErrNotExist) {
			break
		}
		p = filepath.Join(dir, fmt.Sprintf("%s-%d%s", base, i, est))
	}
	text := ""
	if title != "" {
		if est == ".md" {
			text = "# " + title + "\n\n"
		} else {
			text = title + "\n\n"
		}
	}
	return p, os.WriteFile(p, []byte(text), 0o644)
}

func slug(s string) string {
	var b strings.Builder
	dash := false
	for _, r := range strings.ToLower(s) {
		switch {
		case r >= 'a' && r <= 'z', r >= '0' && r <= '9':
			b.WriteRune(r)
			dash = false
		case strings.ContainsRune("àáâä", r):
			b.WriteRune('a')
			dash = false
		case strings.ContainsRune("èéêë", r):
			b.WriteRune('e')
			dash = false
		case strings.ContainsRune("ìíîï", r):
			b.WriteRune('i')
			dash = false
		case strings.ContainsRune("òóôö", r):
			b.WriteRune('o')
			dash = false
		case strings.ContainsRune("ùúûü", r):
			b.WriteRune('u')
			dash = false
		default:
			if !dash && b.Len() > 0 {
				b.WriteByte('-')
				dash = true
			}
		}
		if b.Len() >= 40 {
			break
		}
	}
	return strings.Trim(b.String(), "-")
}

// dentro controlla che il file stia nella cartella delle note.
func inside(dir, p string) error {
	a, err := filepath.Abs(p)
	if err != nil {
		return err
	}
	d, _ := filepath.Abs(dir)
	if filepath.Dir(a) != d {
		return i18n.Errorf("%s is not in the notes folder", p)
	}
	return nil
}

// Elimina sposta la nota nel cestino (gio trash) o in .cestino nella cartella.
func Delete(dir, p string) error {
	if err := inside(dir, p); err != nil {
		return err
	}
	if exec.Command("gio", "trash", p).Run() == nil {
		return nil
	}
	c := filepath.Join(dir, ".cestino")
	if err := os.MkdirAll(c, 0o755); err != nil {
		return err
	}
	return os.Rename(p, filepath.Join(c, filepath.Base(p)))
}

// Migra porta la vecchia nota unica (~/.config/corewm/note.md) nella cartella.
func Migrate(old, dir string) {
	b, err := os.ReadFile(old)
	if err != nil || strings.TrimSpace(string(b)) == "" {
		return
	}
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return
	}
	p := filepath.Join(dir, "note-incidente.md")
	if _, err := os.Stat(p); err == nil {
		return
	}
	if os.WriteFile(p, b, 0o644) == nil {
		os.Rename(old, old+".migrata")
	}
}
