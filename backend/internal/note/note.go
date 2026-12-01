// Package note — Guido Cauli <guido.cauli@gmail.com>
//
// Note di Core:WM: un file per nota (.md o .txt) in una cartella (di serie
// Documenti/Note dell'utente). Il titolo è la prima riga non vuota (senza i
// # del Markdown), la data quella di modifica del file.
package note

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
)

// Nota è una voce dell'elenco.
type Nota struct {
	Percorso   string `json:"percorso"`
	File       string `json:"file"`
	Titolo     string `json:"titolo"`
	Estratto   string `json:"estratto"`
	Modificata string `json:"modificata"` // RFC 3339
	Markdown   bool   `json:"markdown"`
	Byte       int64  `json:"byte"`
}

// Cartella: quella scelta, o Documenti/Note (xdg-user-dir), o ~/Note.
func Cartella(scelta string) string {
	if scelta != "" {
		if strings.HasPrefix(scelta, "~/") {
			h, _ := os.UserHomeDir()
			return filepath.Join(h, scelta[2:])
		}
		return scelta
	}
	h, _ := os.UserHomeDir()
	if o, err := exec.Command("xdg-user-dir", "DOCUMENTS").Output(); err == nil {
		d := strings.TrimSpace(string(o))
		if d != "" && d != h {
			return filepath.Join(d, "Note")
		}
	}
	return filepath.Join(h, "Note")
}

// titoloDi legge le prime righe: titolo e un estratto.
func titoloDi(path string) (string, string) {
	f, err := os.Open(path)
	if err != nil {
		return "", ""
	}
	defer f.Close()
	sc := bufio.NewScanner(f)
	sc.Buffer(make([]byte, 64*1024), 1024*1024)
	titolo := ""
	var resto []string
	letti := 0
	for sc.Scan() && letti < 40 {
		letti++
		r := strings.TrimSpace(sc.Text())
		if r == "" {
			continue
		}
		if titolo == "" {
			titolo = strings.TrimSpace(strings.TrimLeft(r, "#"))
			continue
		}
		resto = append(resto, r)
		if len(strings.Join(resto, " ")) > 160 {
			break
		}
	}
	e := strings.Join(resto, " ")
	if utf8.RuneCountInString(e) > 140 {
		e = string([]rune(e)[:140]) + "…"
	}
	return titolo, e
}

// Elenco restituisce le note dalla più recente.
func Elenco(dir string) ([]Nota, error) {
	voci, err := os.ReadDir(dir)
	if errors.Is(err, os.ErrNotExist) {
		return []Nota{}, nil
	}
	if err != nil {
		return nil, err
	}
	out := []Nota{}
	for _, v := range voci {
		est := strings.ToLower(filepath.Ext(v.Name()))
		if v.IsDir() || (est != ".md" && est != ".txt" && est != ".markdown") || strings.HasPrefix(v.Name(), ".") {
			continue
		}
		info, err := v.Info()
		if err != nil {
			continue
		}
		p := filepath.Join(dir, v.Name())
		t, e := titoloDi(p)
		if t == "" {
			t = strings.TrimSuffix(v.Name(), filepath.Ext(v.Name()))
		}
		out = append(out, Nota{Percorso: p, File: v.Name(), Titolo: t, Estratto: e,
			Modificata: info.ModTime().Format(time.RFC3339), Markdown: est != ".txt", Byte: info.Size()})
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Modificata > out[j].Modificata })
	return out, nil
}

// Nuova crea una nota vuota (titolo come prima riga) e ne restituisce il percorso.
func Nuova(dir, titolo, formato string) (string, error) {
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return "", err
	}
	est := ".md"
	if formato == "txt" {
		est = ".txt"
	}
	base := time.Now().Format("2006-01-02-150405")
	if s := slug(titolo); s != "" {
		base += "-" + s
	}
	p := filepath.Join(dir, base+est)
	for i := 2; ; i++ {
		if _, err := os.Stat(p); errors.Is(err, os.ErrNotExist) {
			break
		}
		p = filepath.Join(dir, fmt.Sprintf("%s-%d%s", base, i, est))
	}
	testo := ""
	if titolo != "" {
		if est == ".md" {
			testo = "# " + titolo + "\n\n"
		} else {
			testo = titolo + "\n\n"
		}
	}
	return p, os.WriteFile(p, []byte(testo), 0o644)
}

func slug(s string) string {
	var b strings.Builder
	trattino := false
	for _, r := range strings.ToLower(s) {
		switch {
		case r >= 'a' && r <= 'z', r >= '0' && r <= '9':
			b.WriteRune(r)
			trattino = false
		case strings.ContainsRune("àáâä", r):
			b.WriteRune('a')
			trattino = false
		case strings.ContainsRune("èéêë", r):
			b.WriteRune('e')
			trattino = false
		case strings.ContainsRune("ìíîï", r):
			b.WriteRune('i')
			trattino = false
		case strings.ContainsRune("òóôö", r):
			b.WriteRune('o')
			trattino = false
		case strings.ContainsRune("ùúûü", r):
			b.WriteRune('u')
			trattino = false
		default:
			if !trattino && b.Len() > 0 {
				b.WriteByte('-')
				trattino = true
			}
		}
		if b.Len() >= 40 {
			break
		}
	}
	return strings.Trim(b.String(), "-")
}

// dentro controlla che il file stia nella cartella delle note.
func dentro(dir, p string) error {
	a, err := filepath.Abs(p)
	if err != nil {
		return err
	}
	d, _ := filepath.Abs(dir)
	if filepath.Dir(a) != d {
		return fmt.Errorf("%s non è nella cartella delle note", p)
	}
	return nil
}

// Elimina sposta la nota nel cestino (gio trash) o in .cestino nella cartella.
func Elimina(dir, p string) error {
	if err := dentro(dir, p); err != nil {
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
func Migra(vecchia, dir string) {
	b, err := os.ReadFile(vecchia)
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
		os.Rename(vecchia, vecchia+".migrata")
	}
}
