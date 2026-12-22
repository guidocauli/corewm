// Core:view — Guido Cauli <guido.cauli@gmail.com>
//
// Il testo dei PDF con le posizioni delle parole (pdftotext -bbox-layout,
// o mutool draw -F stext): per selezionare, copiare e cercare. Le posizioni
// sono frazioni della pagina (0…1), così valgono a ogni ingrandimento.

package vista

import (
	"bytes"
	"context"
	"encoding/json"
	"encoding/xml"
	"io"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"time"
	"unicode"
)

// Parola: rettangolo (frazioni della pagina), testo e cosa viene dopo
// (0 spazio, 1 fine riga, 2 fine blocco).
type Parola struct {
	X0   float64 `json:"x0"`
	Y0   float64 `json:"y0"`
	X1   float64 `json:"x1"`
	Y1   float64 `json:"y1"`
	T    string  `json:"t"`
	Fine int     `json:"e,omitempty"`
}

// leggiBbox legge l'XHTML di pdftotext -bbox-layout: una lista di parole
// per pagina.
func leggiBbox(r io.Reader) ([][]Parola, error) {
	d := xml.NewDecoder(r)
	d.Strict = false
	d.AutoClose = xml.HTMLAutoClose
	d.Entity = xml.HTMLEntity
	var pagine [][]Parola
	var l, a float64 = 1, 1
	var cur []Parola
	inPagina := false
	attr := func(e xml.StartElement, k string) float64 {
		for _, x := range e.Attr {
			if x.Name.Local == k {
				v, _ := strconv.ParseFloat(x.Value, 64)
				return v
			}
		}
		return 0
	}
	for {
		t, err := d.Token()
		if err == io.EOF {
			break
		}
		if err != nil {
			return pagine, err
		}
		switch e := t.(type) {
		case xml.StartElement:
			switch e.Name.Local {
			case "page":
				inPagina = true
				cur = []Parola{}
				l, a = attr(e, "width"), attr(e, "height")
				if l <= 0 {
					l = 1
				}
				if a <= 0 {
					a = 1
				}
			case "word":
				var s string
				if err := d.DecodeElement(&s, &e); err != nil {
					return pagine, err
				}
				cur = append(cur, Parola{X0: attr(e, "xMin") / l, Y0: attr(e, "yMin") / a, X1: attr(e, "xMax") / l, Y1: attr(e, "yMax") / a, T: componiTesto(s)})
			}
		case xml.EndElement:
			switch e.Name.Local {
			case "line":
				if n := len(cur); n > 0 && cur[n-1].Fine == 0 {
					cur[n-1].Fine = 1
				}
			case "block":
				if n := len(cur); n > 0 {
					cur[n-1].Fine = 2
				}
			case "page":
				if inPagina {
					pagine = append(pagine, cur)
				}
				inPagina = false
			}
		}
	}
	return pagine, nil
}

// estrai: il testo di tutte le pagine (da e a, da 1; 0 = tutte)
func estrai(file string, da, a int) ([][]Parola, error) {
	ctx, stop := context.WithTimeout(context.Background(), 5*time.Minute)
	defer stop()
	args := []string{"-bbox-layout"}
	if da > 0 {
		args = append(args, "-f", strconv.Itoa(da), "-l", strconv.Itoa(a))
	}
	if !presente("pdftotext") {
		return nil, ErrManca
	}
	out, err := esegui(ctx, "pdftotext", append(args, file, "-")...)
	if err != nil {
		return nil, err
	}
	return leggiBbox(bytes.NewReader(out))
}

// TestoPagina: le parole di una pagina (da 1).
func TestoPagina(file string, pagina int) ([]Parola, error) {
	dir, err := Cartella(file)
	if err != nil {
		return nil, err
	}
	// se c'è già tutto il documento, da lì
	if tutte, err := leggiCache(filepath.Join(dir, "testo.json")); err == nil {
		if pagina >= 1 && pagina <= len(tutte) {
			return tutte[pagina-1], nil
		}
		return []Parola{}, nil
	}
	p := filepath.Join(dir, "t"+strconv.Itoa(pagina)+".json")
	if v, err := leggiCache(p); err == nil && len(v) == 1 {
		return v[0], nil
	}
	v, err := estrai(file, pagina, pagina)
	if err != nil {
		return nil, err
	}
	if len(v) == 0 {
		v = [][]Parola{{}}
	}
	scriviCache(p, v[:1])
	return v[0], nil
}

// TestoTutto: le parole di tutte le pagine.
func TestoTutto(file string) ([][]Parola, error) {
	dir, err := Cartella(file)
	if err != nil {
		return nil, err
	}
	p := filepath.Join(dir, "testo.json")
	if v, err := leggiCache(p); err == nil {
		return v, nil
	}
	v, err := estrai(file, 0, 0)
	if err != nil {
		return nil, err
	}
	scriviCache(p, v)
	return v, nil
}

func leggiCache(p string) ([][]Parola, error) {
	b, err := os.ReadFile(p)
	if err != nil {
		return nil, err
	}
	var v [][]Parola
	return v, json.Unmarshal(b, &v)
}

func scriviCache(p string, v any) {
	b, err := json.Marshal(v)
	if err != nil {
		return
	}
	tmp := p + ".tmp"
	if os.WriteFile(tmp, b, 0o600) == nil {
		_ = os.Rename(tmp, p)
	}
}

// --- ricerca --------------------------------------------------------------------

// Risultato: una corrispondenza, con i rettangoli (uno per parola toccata,
// ristretto alla parte trovata) e un po' di testo intorno.
type Risultato struct {
	Pagina   int          `json:"page"`
	Rett     [][4]float64 `json:"rects"`
	Contesto string       `json:"context"`
}

// piega: minuscole e senza accenti (caffè = caffe), una runa per runa
func piega(r rune) rune {
	r = unicode.ToLower(r)
	if r < 128 {
		return r
	}
	if b, ok := senzaAccento[r]; ok {
		return b
	}
	return r
}

// le lettere accentate più comuni (latino) e la loro base
var senzaAccento = func() map[rune]rune {
	m := map[rune]rune{}
	for _, c := range []string{"aàáâãäåāăą", "cçćĉċč", "dď", "eèéêëēĕėęě", "gĝğġģ", "hĥ", "iìíîïĩīĭįı", "jĵ", "kķ",
		"lĺļľł", "nñńņňŉ", "oòóôõöøōŏő", "rŕŗř", "sśŝşšș", "tţťț", "uùúûüũūŭůűų", "wŵ", "yýÿŷ", "zźżž"} {
		r := []rune(c)
		for _, x := range r[1:] {
			m[x] = r[0]
		}
	}
	return m
}()

// Cerca il testo in tutto il documento (al massimo massimo risultati).
func Cerca(file, q string, massimo int) ([]Risultato, error) {
	pagine, err := TestoTutto(file)
	if err != nil {
		return nil, err
	}
	return cercaIn(pagine, q, massimo), nil
}

func cercaIn(pagine [][]Parola, q string, massimo int) []Risultato {
	ago := []rune{}
	spazio := true
	for _, r := range strings.TrimSpace(q) {
		if unicode.IsSpace(r) {
			if !spazio {
				ago = append(ago, ' ')
			}
			spazio = true
			continue
		}
		spazio = false
		if unicode.Is(unicode.Mn, r) {
			continue
		}
		ago = append(ago, piega(r))
	}
	out := []Risultato{}
	if len(ago) == 0 {
		return out
	}
	for pi, parole := range pagine {
		// il testo della pagina, con la parola e la posizione di ogni runa
		var testo []rune
		var diChi, dove []int
		for wi, w := range parole {
			for ci, r := range []rune(w.T) {
				if unicode.Is(unicode.Mn, r) {
					continue
				}
				testo = append(testo, piega(r))
				diChi = append(diChi, wi)
				dove = append(dove, ci)
			}
			testo = append(testo, ' ')
			diChi = append(diChi, -1)
			dove = append(dove, 0)
		}
		for i := 0; i+len(ago) <= len(testo); i++ {
			ok := true
			for k, r := range ago {
				if testo[i+k] != r {
					ok = false
					break
				}
			}
			if !ok {
				continue
			}
			ris := Risultato{Pagina: pi + 1}
			// un rettangolo per parola, ristretto alle lettere trovate
			for k := i; k < i+len(ago); {
				wi := diChi[k]
				if wi < 0 {
					k++
					continue
				}
				w := parole[wi]
				n := len([]rune(w.T))
				da := dove[k]
				j := k
				for j < i+len(ago) && diChi[j] == wi {
					j++
				}
				a := dove[j-1] + 1
				lw := w.X1 - w.X0
				ris.Rett = append(ris.Rett, [4]float64{w.X0 + lw*float64(da)/float64(n), w.Y0, w.X0 + lw*float64(a)/float64(n), w.Y1})
				k = j
			}
			// contesto: qualche parola prima e dopo
			w0, w1 := diChi[i], diChi[i+len(ago)-1]
			for w0 < 0 && i > 0 {
				w0 = diChi[i-1]
			}
			if w0 < 0 {
				w0 = 0
			}
			if w1 < 0 {
				w1 = w0
			}
			da, a := max(0, w0-4), min(len(parole), w1+5)
			var b strings.Builder
			for _, w := range parole[da:a] {
				if b.Len() > 0 {
					b.WriteByte(' ')
				}
				b.WriteString(w.T)
			}
			ris.Contesto = b.String()
			out = append(out, ris)
			if len(out) >= massimo {
				return out
			}
			i += len(ago) - 1
		}
	}
	return out
}
