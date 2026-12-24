// Package vista — Core:view — Guido Cauli <guido.cauli@gmail.com>
//
// Il motore di Core:view, il visualizzatore di Core:WM: le pagine dei PDF
// disegnate con poppler (pdftoppm, o mutool se manca), il testo con le sue
// posizioni (pdftotext -bbox-layout) per cercare e selezionare, l'indice e
// i collegamenti (qpdf --json), i dati EXIF delle foto e la conversione dei
// formati che Qt non legge (HEIC, AVIF, RAW).
// Tutto ciò che si calcola resta in ~/.cache/corewm/view/<impronta del
// file>: si rifà solo se il file cambia; le cartelle non viste da una
// settimana si buttano.
package vista

import (
	"bufio"
	"bytes"
	"context"
	"crypto/sha1"
	"encoding/hex"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"time"

	"corewm/internal/i18n"
)

// ErrManca: serve un programma che non c'è.
var ErrManca = errors.New("missing tool")

var pulizia sync.Once

// Cartella: la cartella della cache per un file (creata), che cambia se il
// file cambia.
func Cartella(file string) (string, error) {
	st, err := os.Stat(file)
	if err != nil {
		return "", err
	}
	abs, _ := filepath.Abs(file)
	h := sha1.Sum([]byte(fmt.Sprintf("%s|%d|%d", abs, st.Size(), st.ModTime().UnixNano())))
	base := baseCache()
	pulizia.Do(func() { pulisci(base) })
	dir := filepath.Join(base, hex.EncodeToString(h[:10]))
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return "", err
	}
	now := time.Now()
	_ = os.Chtimes(dir, now, now)
	return dir, nil
}

func baseCache() string {
	d := os.Getenv("XDG_CACHE_HOME")
	if d == "" {
		h, _ := os.UserHomeDir()
		d = filepath.Join(h, ".cache")
	}
	return filepath.Join(d, "corewm", "view")
}

func pulisci(base string) {
	v, err := os.ReadDir(base)
	if err != nil {
		return
	}
	limite := time.Now().Add(-7 * 24 * time.Hour)
	for _, e := range v {
		if i, err := e.Info(); err == nil && e.IsDir() && i.ModTime().Before(limite) {
			_ = os.RemoveAll(filepath.Join(base, e.Name()))
		}
	}
}

func esegui(ctx context.Context, nome string, args ...string) ([]byte, error) {
	c := exec.CommandContext(ctx, nome, args...)
	var er bytes.Buffer
	c.Stderr = &er
	out, err := c.Output()
	if err != nil {
		msg := strings.TrimSpace(strings.SplitN(er.String(), "\n", 2)[0])
		if msg == "" {
			msg = err.Error()
		}
		return out, fmt.Errorf("%s: %s", nome, msg)
	}
	return out, nil
}

func presente(nome string) bool { _, err := exec.LookPath(nome); return err == nil }

// --- informazioni ----------------------------------------------------------------

// Pagina: misura in punti (già ruotata) e rotazione.
type Pagina struct {
	L   float64 `json:"w"`
	A   float64 `json:"h"`
	Rot int     `json:"rot"`
}

// Info di un PDF.
type Info struct {
	Pagine    []Pagina          `json:"pages"`
	Meta      map[string]string `json:"meta"`
	Cifrato   bool              `json:"encrypted"`
	Indice    bool              `json:"outline"`
	Versione  string            `json:"version"`
	Programma string            `json:"engine"`
}

var (
	reMisura = regexp.MustCompile(`^Page\s+(\d+)\s+size:\s+([\d.]+)\s+x\s+([\d.]+)`)
	reRot    = regexp.MustCompile(`^Page\s+(\d+)\s+rot:\s+(\d+)`)
	rePagine = regexp.MustCompile(`(?m)^Pages:\s+(\d+)`)
)

// InfoPDF: pagine (misure e rotazioni) e metadati.
func InfoPDF(file string) (Info, error) {
	ctx, stop := context.WithTimeout(context.Background(), 30*time.Second)
	defer stop()
	inf := Info{Meta: map[string]string{}}
	if presente("pdfinfo") {
		inf.Programma = "poppler"
		out, err := esegui(ctx, "pdfinfo", "-isodates", file)
		if err != nil {
			return inf, err
		}
		n := 0
		if m := rePagine.FindSubmatch(out); m != nil {
			n, _ = strconv.Atoi(string(m[1]))
		}
		leggiMeta(out, &inf)
		inf.Pagine = make([]Pagina, n)
		if n > 0 {
			out, err = esegui(ctx, "pdfinfo", "-f", "1", "-l", strconv.Itoa(n), file)
			if err != nil {
				return inf, err
			}
			s := bufio.NewScanner(bytes.NewReader(out))
			s.Buffer(make([]byte, 1<<16), 1<<20)
			for s.Scan() {
				r := s.Text()
				if m := reMisura.FindStringSubmatch(r); m != nil {
					i, _ := strconv.Atoi(m[1])
					if i >= 1 && i <= n {
						inf.Pagine[i-1].L, _ = strconv.ParseFloat(m[2], 64)
						inf.Pagine[i-1].A, _ = strconv.ParseFloat(m[3], 64)
					}
				} else if m := reRot.FindStringSubmatch(r); m != nil {
					i, _ := strconv.Atoi(m[1])
					if i >= 1 && i <= n {
						inf.Pagine[i-1].Rot, _ = strconv.Atoi(m[2])
					}
				}
			}
			for i := range inf.Pagine {
				p := &inf.Pagine[i]
				if p.Rot%180 == 90 {
					p.L, p.A = p.A, p.L
				}
				if p.L <= 0 || p.A <= 0 {
					p.L, p.A = 612, 792
				}
			}
		}
	} else if presente("mutool") {
		inf.Programma = "mupdf"
		out, err := esegui(ctx, "mutool", "info", file)
		if err != nil {
			return inf, err
		}
		n := 0
		if m := rePagine.FindSubmatch(out); m != nil {
			n, _ = strconv.Atoi(string(m[1]))
		}
		// mutool non dà le misure in modo semplice: A4 finché non si
		// disegna la pagina (la finestra si corregge con l'immagine)
		inf.Pagine = make([]Pagina, n)
		for i := range inf.Pagine {
			inf.Pagine[i] = Pagina{L: 595, A: 842}
		}
	} else {
		return inf, i18n.Errorf("PDF files require poppler (pdftoppm, pdfinfo, pdftotext) or mutool")
	}
	inf.Indice = len(Indice(file)) > 0
	return inf, nil
}

func leggiMeta(out []byte, inf *Info) {
	s := bufio.NewScanner(bytes.NewReader(out))
	for s.Scan() {
		r := s.Text()
		i := strings.Index(r, ":")
		if i < 0 {
			continue
		}
		k, v := strings.TrimSpace(r[:i]), strings.TrimSpace(r[i+1:])
		switch k {
		case "Title", "Subject", "Keywords", "Author", "Creator", "Producer", "CreationDate", "ModDate", "Page size", "File size", "Tagged", "Form", "JavaScript", "Optimized":
			if k == "CreationDate" || k == "ModDate" {
				v = dataLocale(v)
			}
			if v != "" {
				inf.Meta[k] = v
			}
		case "Encrypted":
			inf.Cifrato = strings.HasPrefix(v, "yes")
			if inf.Cifrato {
				inf.Meta[k] = v
			}
		case "PDF version":
			inf.Versione = v
		}
	}
}

// dataLocale: da ISO 8601 (pdfinfo -isodates) all'ora di qui, come le altre
// date dell'ispettore; ciò che non si capisce resta com'è
func dataLocale(v string) string {
	for _, f := range []string{time.RFC3339, "2006-01-02T15:04:05Z07"} {
		if t, err := time.Parse(f, v); err == nil {
			return t.Local().Format("2006-01-02 15:04")
		}
	}
	return v
}

// --- pagine disegnate --------------------------------------------------------------

// la larghezza chiesta si arrotonda a passi (la cache si riusa mentre si
// ingrandisce poco a poco); al massimo 6000 px
func passo(l int) int {
	if l < 64 {
		l = 64
	}
	if l > 6000 {
		l = 6000
	}
	p := 128
	if l > 1024 {
		p = 256
	}
	return (l + p - 1) / p * p
}

var inCorso sync.Map // un disegno per file e pagina alla volta

// DisegnaPagina disegna la pagina (da 1) larga circa larghezza pixel e
// restituisce il PNG.
func DisegnaPagina(file string, pagina, larghezza int) (string, error) {
	dir, err := Cartella(file)
	if err != nil {
		return "", err
	}
	l := passo(larghezza)
	png := filepath.Join(dir, fmt.Sprintf("p%d-%d.png", pagina, l))
	if _, err := os.Stat(png); err == nil {
		return png, nil
	}
	m, _ := inCorso.LoadOrStore(png, &sync.Mutex{})
	mu := m.(*sync.Mutex)
	mu.Lock()
	defer mu.Unlock()
	if _, err := os.Stat(png); err == nil {
		return png, nil
	}
	ctx, stop := context.WithTimeout(context.Background(), 60*time.Second)
	defer stop()
	n := strconv.Itoa(pagina)
	tmp := png + ".tmp"
	switch {
	case presente("pdftoppm"):
		if _, err := esegui(ctx, "pdftoppm", "-png", "-f", n, "-l", n, "-singlefile", "-aa", "yes", "-aaVector", "yes",
			"-scale-to-x", strconv.Itoa(l), "-scale-to-y", "-1", file, tmp); err != nil {
			return "", err
		}
		tmp += ".png"
	case presente("mutool"):
		if _, err := esegui(ctx, "mutool", "draw", "-q", "-w", strconv.Itoa(l), "-o", tmp+".png", file, n); err != nil {
			return "", err
		}
		tmp += ".png"
	default:
		return "", i18n.Errorf("PDF files require poppler (pdftoppm, pdfinfo, pdftotext) or mutool")
	}
	if err := os.Rename(tmp, png); err != nil {
		return "", err
	}
	return png, nil
}

func oraMeno(ore int) time.Time { return time.Now().Add(-time.Duration(ore) * time.Hour) }
