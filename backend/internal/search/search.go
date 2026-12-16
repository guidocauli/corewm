// Package search cerca file e comandi per la ricerca di Core:WM (Mod+Spazio):
// documenti recenti, l'indice di plocate/locate quando c'è, altrimenti una
// visita a tempo della home; il contenuto e i tag dell'indice dei documenti
// (corewm-index, se c'è); i programmi nel PATH. Anteprima dei file.
//
// Core:WM — Guido Cauli <guido.cauli@gmail.com>
// Licenza GPL-3.0
package search

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"io/fs"
	"mime"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"
	"unicode/utf8"

	"corewm/internal/recent"
)

// File è un file o una cartella trovati.
type File struct {
	Path     string    `json:"path"`
	Name     string    `json:"name"`
	Dir      string    `json:"dir"`
	IsDir    bool      `json:"is_dir"`
	Size     int64     `json:"size"`
	Modified time.Time `json:"modified"`
	Recent   bool      `json:"recent,omitempty"`
	Snippet  string    `json:"snippet,omitempty"` // dall'indice dei documenti
	Tags     []string  `json:"tags,omitempty"`
	score    int
}

// Result: file e comandi per una ricerca.
type Result struct {
	Query    string   `json:"query"`
	Source   string   `json:"source"` // locate, walk
	Files    []File   `json:"files"`
	Commands []string `json:"commands"`
	Events   []Evento `json:"events"` // Core:Cal (corewm-cal), se c'è
}

// Evento: un evento o un'attività di Core:Cal trovati dalla ricerca
type Evento struct {
	Calendar     string `json:"calendar"`
	UID          string `json:"uid"`
	Type         string `json:"type"`
	Summary      string `json:"summary"`
	Location     string `json:"location,omitempty"`
	Start        string `json:"start,omitempty"`
	End          string `json:"end,omitempty"`
	AllDay       bool   `json:"all_day,omitempty"`
	Due          string `json:"due,omitempty"`
	Completed    string `json:"completed,omitempty"`
	CalendarName string `json:"calendar_name,omitempty"`
	Color        string `json:"color,omitempty"`
}

// cartelle che non si visitano (pesanti o senza documenti)
var saltate = map[string]bool{"node_modules": true, "__pycache__": true, "target": true, "vendor": true, "venv": true,
	"site-packages": true, "Trash": true, "snap": true}

func parole(q string) []string {
	return strings.Fields(strings.ToLower(q))
}

// punteggio di un nome: tutte le parole devono esserci (nel nome o nel percorso)
func punteggio(path string, w []string) int {
	nome := strings.ToLower(filepath.Base(path))
	tutto := strings.ToLower(path)
	s := 0
	switch q := strings.Join(w, " "); {
	case nome == q:
		s += 100
	case strings.TrimSuffix(nome, filepath.Ext(nome)) == q:
		s += 85
	}
	for _, p := range w {
		switch {
		case strings.HasPrefix(nome, p):
			s += 60
		case strings.Contains(nome, p):
			// a inizio di parola vale di più
			if j := strings.Index(nome, p); j > 0 && strings.ContainsRune(" ._-", rune(nome[j-1])) {
				s += 45
			} else {
				s += 30
			}
		case strings.Contains(tutto, p):
			s += 8
		default:
			return 0
		}
	}
	// i percorsi corti prima
	s -= strings.Count(path, "/")
	return s
}

func nascosto(path, home string) bool {
	rel := strings.TrimPrefix(path, home)
	return strings.Contains(rel, "/.")
}

// Search cerca file (nella home) e comandi; limit per i file.
func Search(ctx context.Context, q string, limit int) Result {
	r := Result{Query: q, Files: []File{}, Commands: []string{}, Events: []Evento{}}
	w := parole(q)
	if len(w) == 0 {
		return r
	}
	home, _ := os.UserHomeDir()
	visti := map[string]*File{}
	aggiungi := func(p string, recente bool) {
		if f, ok := visti[p]; ok {
			if recente && !f.Recent {
				f.Recent = true
				f.score += 30
			}
			return
		}
		s := punteggio(p, w)
		if s <= 0 {
			return
		}
		fi, err := os.Stat(p)
		if err != nil {
			return
		}
		f := &File{Path: p, Name: filepath.Base(p), Dir: filepath.Dir(p), IsDir: fi.IsDir(), Size: fi.Size(), Modified: fi.ModTime(), Recent: recente, score: s}
		if recente {
			f.score += 30
		}
		if f.IsDir {
			f.score -= 5
		}
		visti[p] = f
	}
	// documenti recenti
	if docs, err := recent.Read(recent.File(), 300); err == nil {
		for _, d := range docs {
			aggiungi(d.Path, true)
		}
	}
	// indice di plocate/locate, altrimenti una visita a tempo
	// l'indice può essere vecchio di un giorno: una visita breve trova i file nuovi
	r.Source = "walk"
	tempo := 600 * time.Millisecond
	if trovati, ok := locate(ctx, w, home, 400); ok {
		r.Source = "locate+walk"
		tempo = 350 * time.Millisecond
		for _, p := range trovati {
			aggiungi(p, false)
		}
	}
	// l'indice dei documenti in parallelo con la visita (al più 1,2 s)
	indice := make(chan []indexHit, 1)
	go func() { indice <- cercaIndice(ctx, q, 20) }()
	eventi := make(chan []Evento, 1)
	go func() { eventi <- cercaCalendario(ctx, q, 20) }()
	if !soloIndice(q) {
		walk(ctx, home, w, tempo, func(p string) { aggiungi(p, false) })
	}
	for i, h := range <-indice {
		f, ok := visti[h.Path]
		if !ok {
			fi, err := os.Stat(h.Path)
			if err != nil {
				continue
			}
			f = &File{Path: h.Path, Name: filepath.Base(h.Path), Dir: filepath.Dir(h.Path), Size: fi.Size(), Modified: fi.ModTime(), score: 40 - i}
			visti[h.Path] = f
		} else {
			f.score += 40
		}
		f.Snippet, f.Tags = h.Snippet, h.Tags
	}
	for _, f := range visti {
		r.Files = append(r.Files, *f)
	}
	sort.Slice(r.Files, func(i, j int) bool {
		a, b := r.Files[i], r.Files[j]
		if a.score != b.score {
			return a.score > b.score
		}
		return a.Modified.After(b.Modified)
	})
	if limit > 0 && len(r.Files) > limit {
		r.Files = r.Files[:limit]
	}
	r.Commands = Commands(w[0], 15)
	if l := <-eventi; l != nil {
		r.Events = l
	}
	return r
}

// risultato dell'indice dei documenti
type indexHit struct {
	Path    string   `json:"path"`
	Snippet string   `json:"snippet"`
	Tags    []string `json:"tags"`
}

// soloIndice: una ricerca con filtri dell'indice (#tag, tag:, type:, in:)
func soloIndice(q string) bool {
	for _, w := range strings.Fields(q) {
		if (strings.HasPrefix(w, "#") && len(w) > 1) || strings.HasPrefix(w, "tag:") || strings.HasPrefix(w, "type:") || strings.HasPrefix(w, "in:") {
			return true
		}
	}
	return false
}

// programma accanto a corewmctl, nel PATH o dalla variabile d'ambiente
func programma(variabile, nome string) string {
	if bin := os.Getenv(variabile); bin != "" {
		return bin
	}
	if exe, err := os.Executable(); err == nil {
		if p := filepath.Join(filepath.Dir(exe), nome); fileExists(p) {
			return p
		}
	}
	if p, err := exec.LookPath(nome); err == nil {
		return p
	}
	return ""
}

// cercaCalendario chiede a corewm-cal (se c'è) eventi e attività.
func cercaCalendario(ctx context.Context, q string, max int) []Evento {
	// i filtri dell'indice (#tag, type:…) non riguardano il calendario
	if soloIndice(q) {
		return nil
	}
	bin := programma("COREWM_CAL", "corewm-cal")
	if bin == "" {
		return nil
	}
	ctx, stop := context.WithTimeout(ctx, 800*time.Millisecond)
	defer stop()
	out, err := exec.CommandContext(ctx, bin, "--json", "search", q, "--limit", strconv.Itoa(max)).Output()
	if err != nil {
		return nil
	}
	var l []Evento
	if json.Unmarshal(out, &l) != nil {
		return nil
	}
	return l
}

// cercaIndice chiede a corewm-index (se c'è) contenuto e tag.
func cercaIndice(ctx context.Context, q string, max int) []indexHit {
	bin := programma("COREWM_INDEX", "corewm-index")
	if bin == "" {
		return nil
	}
	ctx, stop := context.WithTimeout(ctx, 1200*time.Millisecond)
	defer stop()
	out, err := exec.CommandContext(ctx, bin, "--json", "search", q, "--limit", strconv.Itoa(max)).Output()
	if err != nil {
		return nil
	}
	var l []indexHit
	if json.Unmarshal(out, &l) != nil {
		return nil
	}
	return l
}

func fileExists(p string) bool { st, err := os.Stat(p); return err == nil && !st.IsDir() }

// locate: l'indice di plocate o mlocate (solo la home, senza file nascosti).
func locate(ctx context.Context, w []string, home string, max int) ([]string, bool) {
	var bin string
	for _, b := range []string{"plocate", "locate"} {
		if p, err := exec.LookPath(b); err == nil {
			bin = p
			break
		}
	}
	if bin == "" || home == "" {
		return nil, false
	}
	// la parola più lunga va a locate, le altre si controllano dopo
	lunga := w[0]
	for _, p := range w {
		if len(p) > len(lunga) {
			lunga = p
		}
	}
	c, cancel := context.WithTimeout(ctx, 2*time.Second)
	defer cancel()
	out, err := exec.CommandContext(c, bin, "-i", "-l", "5000", "--", lunga).Output()
	// 1 = nessun risultato (va bene); altri errori: indice assente o illeggibile
	if err != nil {
		if ee, ok := err.(*exec.ExitError); !ok || ee.ExitCode() != 1 {
			return nil, false
		}
	}
	var l []string
	sc := bufio.NewScanner(bytes.NewReader(out))
	for sc.Scan() {
		p := sc.Text()
		if !strings.HasPrefix(p, home+"/") || nascosto(p, home) {
			continue
		}
		l = append(l, p)
		if len(l) >= max*4 {
			break
		}
	}
	return l, true
}

// walk visita la home (senza cartelle nascoste e pesanti) fino al tempo dato:
// in ampiezza, un livello alla volta, con le cartelle di ogni livello lette
// in parallelo (una goroutine per core, al massimo 8).
func walk(ctx context.Context, home string, w []string, tempo time.Duration, trovato func(string)) {
	if home == "" {
		return
	}
	fine := time.Now().Add(tempo)
	scaduto := func() bool { return time.Now().After(fine) || ctx.Err() != nil }
	lavoratori := max(1, min(runtime.NumCPU(), 8))
	var mu sync.Mutex // protegge prossimo e trovato
	livello := []string{home}
	for len(livello) > 0 && !scaduto() {
		var prossimo []string
		cartelle := make(chan string)
		var wg sync.WaitGroup
		for range lavoratori {
			wg.Add(1)
			go func() {
				defer wg.Done()
				for dir := range cartelle {
					if scaduto() {
						continue
					}
					voci, err := os.ReadDir(dir)
					if err != nil {
						continue
					}
					var sotto, presi []string
					for _, v := range voci {
						nome := v.Name()
						if strings.HasPrefix(nome, ".") {
							continue
						}
						p := filepath.Join(dir, nome)
						if v.IsDir() && !saltate[nome] && strings.Count(strings.TrimPrefix(p, home), "/") < 8 {
							sotto = append(sotto, p)
						}
						if punteggio(p, w) > 0 {
							presi = append(presi, p)
						}
					}
					mu.Lock()
					prossimo = append(prossimo, sotto...)
					for _, p := range presi {
						trovato(p)
					}
					mu.Unlock()
				}
			}()
		}
		for _, d := range livello {
			cartelle <- d
		}
		close(cartelle)
		wg.Wait()
		// stesso ordine a ogni ricerca (le goroutine finiscono in ordine sparso)
		sort.Strings(prossimo)
		livello = prossimo
	}
}

// Commands: i programmi nel PATH che cominciano con prefisso.
func Commands(prefisso string, max int) []string {
	prefisso = strings.ToLower(prefisso)
	visti := map[string]bool{}
	var l []string
	for _, d := range filepath.SplitList(os.Getenv("PATH")) {
		voci, err := os.ReadDir(d)
		if err != nil {
			continue
		}
		for _, v := range voci {
			n := v.Name()
			if visti[n] || !strings.HasPrefix(strings.ToLower(n), prefisso) || v.IsDir() {
				continue
			}
			info, err := v.Info()
			if err != nil {
				continue
			}
			// i collegamenti si seguono
			if info.Mode()&fs.ModeSymlink != 0 {
				if info, err = os.Stat(filepath.Join(d, n)); err != nil {
					continue
				}
			}
			if info.Mode().IsRegular() && info.Mode()&0o111 != 0 {
				visti[n] = true
				l = append(l, n)
			}
		}
	}
	sort.Slice(l, func(i, j int) bool {
		if len(l[i]) != len(l[j]) {
			return len(l[i]) < len(l[j])
		}
		return l[i] < l[j]
	})
	if len(l) > max {
		l = l[:max]
	}
	return l
}

// Preview è l'anteprima di un file.
type Preview struct {
	Path     string    `json:"path"`
	Name     string    `json:"name"`
	IsDir    bool      `json:"is_dir"`
	Size     int64     `json:"size"`
	Modified time.Time `json:"modified"`
	Mime     string    `json:"mime"`
	Image    bool      `json:"image,omitempty"`
	Text     string    `json:"text,omitempty"`
	Entries  []string  `json:"entries,omitempty"`
	Count    int       `json:"count,omitempty"`
}

// PreviewOf: metadati, le prime righe di un testo, le voci di una cartella.
func PreviewOf(p string) (Preview, error) {
	fi, err := os.Stat(p)
	if err != nil {
		return Preview{}, err
	}
	pr := Preview{Path: p, Name: filepath.Base(p), IsDir: fi.IsDir(), Size: fi.Size(), Modified: fi.ModTime()}
	if fi.IsDir() {
		pr.Mime = "inode/directory"
		voci, err := os.ReadDir(p)
		if err == nil {
			for _, v := range voci {
				if strings.HasPrefix(v.Name(), ".") {
					continue
				}
				pr.Count++
				if len(pr.Entries) < 24 {
					n := v.Name()
					if v.IsDir() {
						n += "/"
					}
					pr.Entries = append(pr.Entries, n)
				}
			}
		}
		return pr, nil
	}
	f, err := os.Open(p)
	if err != nil {
		return pr, nil
	}
	defer f.Close()
	buf := make([]byte, 16*1024)
	n, _ := f.Read(buf)
	buf = buf[:n]
	pr.Mime = mime.TypeByExtension(strings.ToLower(filepath.Ext(p)))
	if pr.Mime == "" {
		pr.Mime = http.DetectContentType(buf)
	}
	if i := strings.IndexByte(pr.Mime, ';'); i > 0 {
		pr.Mime = pr.Mime[:i]
	}
	switch {
	case strings.HasPrefix(pr.Mime, "image/"):
		pr.Image = true
	case testo(buf):
		righe := strings.Split(string(buf), "\n")
		if len(righe) > 40 {
			righe = righe[:40]
		}
		t := strings.Join(righe, "\n")
		// l'ultima riga può essere tagliata a metà di un carattere
		for len(t) > 0 && !utf8.ValidString(t) {
			t = t[:len(t)-1]
		}
		pr.Text = t
	}
	return pr, nil
}

func testo(b []byte) bool {
	if len(b) == 0 {
		return false
	}
	if bytes.IndexByte(b, 0) >= 0 {
		return false
	}
	// tolleranza per l'ultimo carattere tagliato
	v := b
	for i := 0; i < 4 && len(v) > 0 && !utf8.Valid(v); i++ {
		v = v[:len(v)-1]
	}
	return utf8.Valid(v)
}
