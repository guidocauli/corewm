// Core:view — Guido Cauli <guido.cauli@gmail.com>
//
// Indice (segnalibri) e collegamenti dei PDF, letti dal JSON di qpdf: le
// destinazioni (riferimenti, array, nomi nell'albero /Dests) diventano
// numero di pagina e posizione verticale (frazione della pagina).

package vista

import (
	"context"
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"time"
)

// Voce dell'indice.
type Voce struct {
	Titolo string  `json:"title"`
	Pagina int     `json:"page"` // da 1; 0 se non si sa
	Y      float64 `json:"y"`    // frazione dall'alto; -1 se non si sa
	Figli  []Voce  `json:"kids,omitempty"`
}

// Collegamento in una pagina: rettangolo (frazioni) e dove porta.
type Collegamento struct {
	Pagina int        `json:"page"`
	Rett   [4]float64 `json:"rect"`
	URI    string     `json:"uri,omitempty"`
	Verso  int        `json:"to,omitempty"` // pagina di destinazione
	Y      float64    `json:"y"`
}

// Struttura: indice e collegamenti.
type Struttura struct {
	Indice []Voce         `json:"outline"`
	Link   []Collegamento `json:"links"`
}

type qpdfJSON struct {
	Pagine []struct {
		Oggetto string   `json:"object"`
		Annot   []string `json:"annotations"`
	} `json:"pages"`
	Indice []qVoce           `json:"outlines"`
	Qpdf   []json.RawMessage `json:"qpdf"`
}

type qVoce struct {
	Titolo string  `json:"title"`
	Dest   any     `json:"dest"`
	Pos    *int    `json:"destpageposfrom1"`
	Figli  []qVoce `json:"kids"`
}

type lettore struct {
	doc    *documento // per le rotazioni delle pagine
	ogg    map[string]any
	pagina map[string]int     // "3 0 R" → numero da 1
	misura map[int][4]float64 // MediaBox
}

// LeggiStruttura: indice e collegamenti (vuoti se manca qpdf).
func LeggiStruttura(file string) (Struttura, error) {
	s := Struttura{Indice: []Voce{}, Link: []Collegamento{}}
	dir, err := Cartella(file)
	if err != nil {
		return s, err
	}
	cache := filepath.Join(dir, "struttura.json")
	if b, err := os.ReadFile(cache); err == nil && json.Unmarshal(b, &s) == nil {
		return s, nil
	}
	if !presente("qpdf") {
		return s, nil
	}
	ctx, stop := context.WithTimeout(context.Background(), 60*time.Second)
	defer stop()
	out, err := esegui(ctx, "qpdf", "--json=2", "--json-stream-data=none", "--json-key=pages", "--json-key=outlines", "--json-key=qpdf", file)
	if err != nil && len(out) == 0 {
		// un PDF cifrato o rotto: niente indice, non è un errore della vista
		return s, nil
	}
	var q qpdfJSON
	if err := json.Unmarshal(out, &q); err != nil {
		return s, nil
	}
	l := &lettore{ogg: map[string]any{}, pagina: map[string]int{}, misura: map[int][4]float64{}}
	if len(q.Qpdf) > 1 {
		var oggetti map[string]struct {
			Valore any `json:"value"`
		}
		if json.Unmarshal(q.Qpdf[1], &oggetti) == nil {
			for k, v := range oggetti {
				l.ogg[strings.TrimPrefix(k, "obj:")] = v.Valore
			}
		}
	}
	l.doc = &documento{l: l}
	for i, p := range q.Pagine {
		l.pagina[p.Oggetto] = i + 1
		l.misura[i+1] = l.mediabox(l.ogg[p.Oggetto])
		l.doc.pagine = append(l.doc.pagine, p.Oggetto)
	}
	s.Indice = l.voci(q.Indice)
	for i, p := range q.Pagine {
		annot := p.Annot
		if len(annot) == 0 {
			// qpdf 11: le annotazioni stanno nel dizionario della pagina
			if a, ok := l.risolvi(l.dict(p.Oggetto)["/Annots"]).([]any); ok {
				for _, x := range a {
					if r, ok := x.(string); ok {
						annot = append(annot, r)
					}
				}
			}
		}
		for _, a := range annot {
			if c, ok := l.collegamento(i+1, a); ok {
				s.Link = append(s.Link, c)
			}
		}
	}
	scriviCache(cache, s)
	return s, nil
}

// Indice: solo l'indice (per sapere se c'è).
func Indice(file string) []Voce {
	s, _ := LeggiStruttura(file)
	return s.Indice
}

func (l *lettore) risolvi(v any) any {
	for i := 0; i < 8; i++ {
		s, ok := v.(string)
		if !ok || !strings.HasSuffix(s, " R") {
			return v
		}
		v = l.ogg[s]
	}
	return v
}

func (l *lettore) dict(v any) map[string]any {
	d, _ := l.risolvi(v).(map[string]any)
	return d
}

func num(v any) (float64, bool) {
	f, ok := v.(float64)
	return f, ok
}

func (l *lettore) mediabox(pag any) [4]float64 {
	d := l.dict(pag)
	for d != nil {
		if a, ok := l.risolvi(d["/MediaBox"]).([]any); ok && len(a) == 4 {
			var r [4]float64
			for i := range r {
				r[i], _ = num(l.risolvi(a[i]))
			}
			return r
		}
		d = l.dict(d["/Parent"])
	}
	return [4]float64{0, 0, 612, 792}
}

// destinazione → pagina e y (frazione dall'alto, -1 se non c'è)
func (l *lettore) dest(v any, profondita int) (int, float64) {
	if profondita > 6 {
		return 0, -1
	}
	v = l.risolvi(v)
	switch x := v.(type) {
	case []any:
		if len(x) == 0 {
			return 0, -1
		}
		p := 0
		if r, ok := x[0].(string); ok {
			p = l.pagina[r]
		} else if n, ok := num(x[0]); ok {
			p = int(n) + 1 // destinazioni remote: numero da 0
		}
		y := -1.0
		if len(x) >= 4 && x[1] == "/XYZ" {
			if t, ok := num(x[3]); ok {
				y = l.frazioneY(p, t)
			}
		} else if len(x) >= 3 && (x[1] == "/FitH" || x[1] == "/FitBH") {
			if t, ok := num(x[2]); ok {
				y = l.frazioneY(p, t)
			}
		}
		return p, y
	case map[string]any:
		if d, ok := x["/D"]; ok {
			return l.dest(d, profondita+1)
		}
	case string:
		// destinazione per nome
		if nome, ok := testoPDF(x); ok {
			if d := l.perNome(nome); d != nil {
				return l.dest(d, profondita+1)
			}
		}
	}
	return 0, -1
}

func (l *lettore) frazioneY(p int, t float64) float64 {
	if l.doc != nil && p >= 1 && p <= len(l.doc.pagine) && l.doc.rotazione(p) != 0 {
		return -1
	}
	m, ok := l.misura[p]
	if !ok || m[3] <= m[1] {
		return -1
	}
	y := (m[3] - t) / (m[3] - m[1])
	if y < 0 {
		y = 0
	}
	if y > 1 {
		y = 1
	}
	return y
}

// testoPDF: "u:testo" e "/Nome" di qpdf
func testoPDF(s string) (string, bool) {
	switch {
	case strings.HasPrefix(s, "u:"):
		return s[2:], true
	case strings.HasPrefix(s, "/"):
		return s[1:], true
	case strings.HasPrefix(s, "b:"):
		return s[2:], true
	}
	return "", false
}

func (l *lettore) catalogo() map[string]any {
	if t := l.dict(l.ogg["trailer"]); t != nil {
		return l.dict(t["/Root"])
	}
	return nil
}

func (l *lettore) perNome(nome string) any {
	cat := l.catalogo()
	if cat == nil {
		return nil
	}
	// PDF 1.1: /Dests nel catalogo
	if d := l.dict(cat["/Dests"]); d != nil {
		if v, ok := d["/"+nome]; ok {
			return v
		}
	}
	// albero dei nomi /Names /Dests
	if n := l.dict(cat["/Names"]); n != nil {
		return l.cercaAlbero(l.dict(n["/Dests"]), nome, 0)
	}
	return nil
}

func (l *lettore) cercaAlbero(nodo map[string]any, nome string, prof int) any {
	if nodo == nil || prof > 20 {
		return nil
	}
	if a, ok := l.risolvi(nodo["/Names"]).([]any); ok {
		for i := 0; i+1 < len(a); i += 2 {
			if s, ok := a[i].(string); ok {
				if t, _ := testoPDF(s); t == nome {
					return a[i+1]
				}
			}
		}
	}
	if k, ok := l.risolvi(nodo["/Kids"]).([]any); ok {
		for _, f := range k {
			d := l.dict(f)
			// i limiti dicono se cercare in questo ramo
			if lim, ok := l.risolvi(d["/Limits"]).([]any); ok && len(lim) == 2 {
				a, _ := lim[0].(string)
				b, _ := lim[1].(string)
				ta, _ := testoPDF(a)
				tb, _ := testoPDF(b)
				if nome < ta || nome > tb {
					continue
				}
			}
			if v := l.cercaAlbero(d, nome, prof+1); v != nil {
				return v
			}
		}
	}
	return nil
}

func (l *lettore) voci(q []qVoce) []Voce {
	out := []Voce{}
	for _, v := range q {
		w := Voce{Titolo: v.Titolo, Y: -1}
		if v.Pos != nil && *v.Pos > 0 {
			w.Pagina = *v.Pos
		}
		if p, y := l.dest(v.Dest, 0); p > 0 {
			w.Pagina, w.Y = p, y
		}
		w.Figli = l.voci(v.Figli)
		out = append(out, w)
	}
	return out
}

func (l *lettore) collegamento(p int, ref string) (Collegamento, bool) {
	a := l.dict(ref)
	if a == nil || a["/Subtype"] != "/Link" {
		return Collegamento{}, false
	}
	r, ok := l.risolvi(a["/Rect"]).([]any)
	if !ok || len(r) != 4 {
		return Collegamento{}, false
	}
	var v [4]float64
	for i := range v {
		v[i], _ = num(l.risolvi(r[i]))
	}
	if m := l.misura[p]; m[2] <= m[0] || m[3] <= m[1] {
		return Collegamento{}, false
	}
	// come si vede la pagina (anche ruotata)
	c := Collegamento{Pagina: p, Y: -1, Rett: l.doc.rettInVista(p, r)}
	if az := l.dict(a["/A"]); az != nil {
		switch az["/S"] {
		case "/URI":
			if s, ok := l.risolvi(az["/URI"]).(string); ok {
				c.URI, _ = testoPDF(s)
			}
		case "/GoTo":
			c.Verso, c.Y = l.dest(az["/D"], 0)
		}
	} else if d, ok := a["/Dest"]; ok {
		c.Verso, c.Y = l.dest(d, 0)
	}
	if c.URI == "" && c.Verso == 0 {
		return Collegamento{}, false
	}
	// solo indirizzi web e di posta (niente file:// né javascript:)
	if c.URI != "" {
		u := strings.ToLower(c.URI)
		if !strings.HasPrefix(u, "http://") && !strings.HasPrefix(u, "https://") && !strings.HasPrefix(u, "mailto:") {
			return Collegamento{}, false
		}
	}
	return c, true
}
