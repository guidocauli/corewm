// Core:view — Guido Cauli <guido.cauli@gmail.com>
//
// Le modifiche ai PDF, tutte con qpdf, sempre da un file a un altro (la
// finestra lavora su una copia e salva quando si chiede):
//   - pagine: un elenco finale di pagine (file, numero, rotazione in più)
//     ricompone il documento: riordinare, eliminare, ruotare, estrarre,
//     inserire da altri PDF, unire;
//   - annotazioni: evidenziazioni, note, testo, forme, inchiostro (anche la
//     firma) aggiunte come oggetti nuovi (qpdf --update-from-json; poppler e
//     gli altri visualizzatori ne disegnano l'aspetto), o tolte;
//   - moduli: i valori dei campi, poi qpdf --generate-appearances;
//   - password: cifratura AES-256 o decifratura; la password non va mai
//     sulla riga di comando (un file di argomenti 0600, cancellato subito).
// Le posizioni arrivano come frazioni della pagina così come si vede
// (rotazione compresa) e qui diventano coordinate PDF.

package vista

import (
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"math"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"time"

	"corewm/internal/i18n"
)

// ErrPassword: la password non va.
var ErrPassword = errors.New("wrong password")

func qpdf(args ...string) error {
	if !presente("qpdf") {
		return i18n.Errorf("editing PDF files requires qpdf")
	}
	ctx, stop := context.WithTimeout(context.Background(), 5*time.Minute)
	defer stop()
	c := exec.CommandContext(ctx, "qpdf", append([]string{"--warning-exit-0"}, args...)...)
	var er bytes.Buffer
	c.Stderr = &er
	if err := c.Run(); err != nil {
		msg := strings.TrimSpace(er.String())
		if strings.Contains(strings.ToLower(msg), "invalid password") {
			return ErrPassword
		}
		if i := strings.IndexByte(msg, '\n'); i > 0 {
			msg = msg[:i]
		}
		if msg == "" {
			msg = err.Error()
		}
		return fmt.Errorf("qpdf: %s", msg)
	}
	return nil
}

// scrivi in un temporaneo accanto a out, poi rinomina
func versoFile(out string, fai func(tmp string) error) error {
	// un collegamento simbolico resta tale, e restano i permessi
	if r, err := filepath.EvalSymlinks(out); err == nil {
		out = r
	}
	tmp := out + ".tmp-" + strconv.Itoa(os.Getpid())
	if err := fai(tmp); err != nil {
		os.Remove(tmp)
		return err
	}
	if _, err := os.Stat(tmp); err != nil {
		return i18n.Errorf("qpdf did not write the file")
	}
	if st, err := os.Stat(out); err == nil {
		_ = os.Chmod(tmp, st.Mode().Perm())
	}
	return os.Rename(tmp, out)
}

// --- pagine -------------------------------------------------------------------------

// PaginaDi: una pagina del documento finale.
type PaginaDi struct {
	File   string `json:"file"`
	Pagina int    `json:"page"`
	Rot    int    `json:"rot"` // in più, multiplo di 90
}

// Componi scrive out con le pagine nell'ordine dato. base è il documento di
// cui si tengono indice, moduli e metadati.
func Componi(base, out string, pagine []PaginaDi) error {
	if len(pagine) == 0 {
		return i18n.Errorf("the document must keep at least one page")
	}
	args := []string{base, "--pages"}
	// pagine consecutive dello stesso file insieme: «f 1,2,5»
	for i := 0; i < len(pagine); {
		f := pagine[i].File
		var n []string
		for i < len(pagine) && pagine[i].File == f {
			if pagine[i].Pagina < 1 {
				return i18n.Errorf("invalid page %d", pagine[i].Pagina)
			}
			n = append(n, strconv.Itoa(pagine[i].Pagina))
			i++
		}
		args = append(args, f, strings.Join(n, ","))
	}
	args = append(args, "--")
	// rotazioni: una opzione per angolo
	perAngolo := map[int][]string{}
	for i, p := range pagine {
		r := ((p.Rot % 360) + 360) % 360
		if r%90 != 0 {
			return i18n.Errorf("invalid rotation %d", p.Rot)
		}
		if r != 0 {
			perAngolo[r] = append(perAngolo[r], strconv.Itoa(i+1))
		}
	}
	angoli := []int{}
	for r := range perAngolo {
		angoli = append(angoli, r)
	}
	sort.Ints(angoli)
	for _, r := range angoli {
		args = append(args, fmt.Sprintf("--rotate=+%d:%s", r, strings.Join(perAngolo[r], ",")))
	}
	return versoFile(out, func(tmp string) error { return qpdf(append(args, tmp)...) })
}

// --- lettura degli oggetti ----------------------------------------------------------

type documento struct {
	l       *lettore
	pagine  []string // oggetti delle pagine, in ordine
	massimo int
	campi   []campoQ
}

type campoQ struct {
	Nome    string   `json:"fullname"`
	Tipo    string   `json:"fieldtype"`
	Valore  any      `json:"value"`
	Scelte  []string `json:"choices"`
	Flag    int      `json:"fieldflags"`
	Oggetto string   `json:"object"`
	Pagina  int      `json:"pageposfrom1"`
	Check   bool     `json:"ischeckbox"`
	Radio   bool     `json:"isradiobutton"`
	Testo   bool     `json:"istext"`
	Scelta  bool     `json:"ischoice"`
	Annotaz struct {
		Oggetto string `json:"object"`
		Stato   string `json:"appearancestate"`
	} `json:"annotation"`
}

func leggiDocumento(file string) (*documento, error) {
	if !presente("qpdf") {
		return nil, i18n.Errorf("editing PDF files requires qpdf")
	}
	ctx, stop := context.WithTimeout(context.Background(), 2*time.Minute)
	defer stop()
	out, err := esegui(ctx, "qpdf", "--json=2", "--json-stream-data=none", "--json-key=pages", "--json-key=acroform", "--json-key=qpdf", file)
	if err != nil && len(out) == 0 {
		return nil, err
	}
	var q struct {
		Pagine []struct {
			Oggetto string `json:"object"`
		} `json:"pages"`
		Modulo struct {
			Campi []campoQ `json:"fields"`
		} `json:"acroform"`
		Qpdf []json.RawMessage `json:"qpdf"`
	}
	if err := json.Unmarshal(out, &q); err != nil {
		return nil, err
	}
	d := &documento{l: &lettore{ogg: map[string]any{}, pagina: map[string]int{}, misura: map[int][4]float64{}}, campi: q.Modulo.Campi}
	if len(q.Qpdf) > 1 {
		var testa struct {
			Max int `json:"maxobjectid"`
		}
		json.Unmarshal(q.Qpdf[0], &testa)
		d.massimo = testa.Max
		var oggetti map[string]struct {
			Valore any `json:"value"`
			Flusso any `json:"stream"`
		}
		if json.Unmarshal(q.Qpdf[1], &oggetti) == nil {
			for k, v := range oggetti {
				if v.Valore == nil && v.Flusso != nil {
					// i flussi: solo il dizionario
					if m, ok := v.Flusso.(map[string]any); ok {
						d.l.ogg[strings.TrimPrefix(k, "obj:")] = m["dict"]
					}
					continue
				}
				d.l.ogg[strings.TrimPrefix(k, "obj:")] = v.Valore
				if n := numOggetto(k); n > d.massimo {
					d.massimo = n
				}
			}
		}
	}
	for i, p := range q.Pagine {
		d.pagine = append(d.pagine, p.Oggetto)
		d.l.pagina[p.Oggetto] = i + 1
		d.l.misura[i+1] = d.l.mediabox(d.l.ogg[p.Oggetto])
	}
	return d, nil
}

func numOggetto(k string) int {
	k = strings.TrimPrefix(k, "obj:")
	n, _ := strconv.Atoi(strings.Fields(k + " ")[0])
	return n
}

// rotazione della pagina (/Rotate, anche ereditata)
func (d *documento) rotazione(p int) int {
	dict := d.l.dict(d.pagine[p-1])
	for dict != nil {
		if r, ok := num(d.l.risolvi(dict["/Rotate"])); ok {
			return ((int(r) % 360) + 360) % 360
		}
		dict = d.l.dict(dict["/Parent"])
	}
	return 0
}

// daVista: punto in frazioni della pagina come si vede → coordinate PDF
func (d *documento) daVista(p int, u, v float64) (float64, float64) {
	m := d.l.misura[p]
	w, h := m[2]-m[0], m[3]-m[1]
	var xo, yt float64 // dall'angolo in alto a sinistra della pagina non ruotata
	switch d.rotazione(p) {
	case 90:
		xo, yt = v*w, (1-u)*h
	case 180:
		xo, yt = (1-u)*w, (1-v)*h
	case 270:
		xo, yt = (1-v)*w, u*h
	default:
		xo, yt = u*w, v*h
	}
	return m[0] + xo, m[3] - yt
}

// inVista: l'inverso (per mostrare annotazioni e campi)
func (d *documento) inVista(p int, x, y float64) (float64, float64) {
	m := d.l.misura[p]
	w, h := m[2]-m[0], m[3]-m[1]
	if w <= 0 || h <= 0 {
		return 0, 0
	}
	xo, yt := (x-m[0])/w, (m[3]-y)/h
	switch d.rotazione(p) {
	case 90:
		return 1 - yt, xo
	case 180:
		return 1 - xo, 1 - yt
	case 270:
		return yt, 1 - xo
	}
	return xo, yt
}

func (d *documento) rettInVista(p int, r []any) [4]float64 {
	var v [4]float64
	if len(r) != 4 {
		return v
	}
	for i := range v {
		v[i], _ = num(d.l.risolvi(r[i]))
	}
	x0, y0 := d.inVista(p, v[0], v[1])
	x1, y1 := d.inVista(p, v[2], v[3])
	return [4]float64{math.Min(x0, x1), math.Min(y0, y1), math.Max(x0, x1), math.Max(y0, y1)}
}

// testo per il JSON di qpdf
func stringaPDF(s string) string { return "u:" + s }

// --- annotazioni ----------------------------------------------------------------------

// Annotazione nuova (posizioni in frazioni della pagina come si vede).
type Annotazione struct {
	Pagina  int          `json:"page"`
	Tipo    string       `json:"type"`   // highlight, underline, strike, square, circle, line, arrow, ink, text, note
	Rett    [4]float64   `json:"rect"`   // x0 y0 x1 y1
	Tratti  [][2]float64 `json:"points"` // ink: punti; con "breaks" i tratti si separano
	Stacchi []int        `json:"breaks"` // indici dove comincia un nuovo tratto
	Quad    [][4]float64 `json:"quads"`  // highlight & c.: un rettangolo per riga
	Colore  [3]float64   `json:"color"`
	Spess   float64      `json:"width"`
	Testo   string       `json:"text"`
	Corpo   float64      `json:"size"`
	Opacita float64      `json:"opacity"`
}

// Esistente: un'annotazione già nel documento (per toglierla).
type Esistente struct {
	Pagina  int        `json:"page"`
	Rett    [4]float64 `json:"rect"`
	Tipo    string     `json:"type"`
	Testo   string     `json:"text"`
	Oggetto string     `json:"object"`
}

// Annotazioni: quelle del documento che si possono togliere (non i
// collegamenti né i campi dei moduli).
func Annotazioni(file string) ([]Esistente, error) {
	d, err := leggiDocumento(file)
	if err != nil {
		return nil, err
	}
	out := []Esistente{}
	for i, po := range d.pagine {
		a, _ := d.l.risolvi(d.l.dict(po)["/Annots"]).([]any)
		for _, x := range a {
			ref, _ := x.(string)
			an := d.l.dict(x)
			if an == nil {
				continue
			}
			st, _ := an["/Subtype"].(string)
			switch st {
			case "/Link", "/Widget", "/Popup", "":
				continue
			}
			r, _ := d.l.risolvi(an["/Rect"]).([]any)
			e := Esistente{Pagina: i + 1, Rett: d.rettInVista(i+1, r), Tipo: strings.TrimPrefix(st, "/"), Oggetto: ref}
			if s, ok := d.l.risolvi(an["/Contents"]).(string); ok {
				e.Testo, _ = testoPDF(s)
			}
			out = append(out, e)
		}
	}
	return out, nil
}

// Annota aggiunge le annotazioni e scrive out.
func Annota(in, out string, nuove []Annotazione) error {
	d, err := leggiDocumento(in)
	if err != nil {
		return err
	}
	agg := map[string]any{}
	perPagina := map[int][]any{}
	prossimo := d.massimo + 1
	for _, a := range nuove {
		if a.Pagina < 1 || a.Pagina > len(d.pagine) {
			return i18n.Errorf("invalid page %d", a.Pagina)
		}
		obj, err := d.oggettoAnnotazione(a)
		if err != nil {
			return err
		}
		ref := fmt.Sprintf("%d 0 R", prossimo)
		prossimo++
		agg["obj:"+ref] = map[string]any{"value": obj}
		perPagina[a.Pagina] = append(perPagina[a.Pagina], ref)
	}
	for p, refs := range perPagina {
		po := d.pagine[p-1]
		pag := copiaDict(d.l.dict(po))
		vecchie, _ := d.l.risolvi(pag["/Annots"]).([]any)
		pag["/Annots"] = append(append([]any{}, vecchie...), refs...)
		agg["obj:"+po] = map[string]any{"value": pag}
	}
	return d.aggiorna(in, out, agg, false)
}

// Togli: elimina le annotazioni (oggetti) dalle pagine.
func Togli(in, out string, oggetti []string) error {
	d, err := leggiDocumento(in)
	if err != nil {
		return err
	}
	via := map[string]bool{}
	for _, o := range oggetti {
		via[o] = true
	}
	agg := map[string]any{}
	for _, po := range d.pagine {
		pag := d.l.dict(po)
		a, ok := d.l.risolvi(pag["/Annots"]).([]any)
		if !ok {
			continue
		}
		resto := []any{}
		tolto := false
		for _, x := range a {
			if s, _ := x.(string); via[s] {
				tolto = true
				// anche la finestrella della nota (/Popup)
				if an := d.l.dict(x); an != nil {
					if p, ok := an["/Popup"].(string); ok {
						via[p] = true
					}
				}
				continue
			}
			resto = append(resto, x)
		}
		if tolto {
			// via anche i popup rimasti nella pagina
			fin := []any{}
			for _, x := range resto {
				if s, _ := x.(string); !via[s] {
					fin = append(fin, x)
				}
			}
			nuova := copiaDict(pag)
			nuova["/Annots"] = fin
			agg["obj:"+po] = map[string]any{"value": nuova}
		}
	}
	if len(agg) == 0 {
		return i18n.Errorf("annotation not found")
	}
	return d.aggiorna(in, out, agg, false)
}

func copiaDict(m map[string]any) map[string]any {
	n := make(map[string]any, len(m))
	for k, v := range m {
		n[k] = v
	}
	return n
}

func colorePDF(c [3]float64) []any {
	return []any{arrot(c[0]), arrot(c[1]), arrot(c[2])}
}

func arrot(f float64) float64 { return math.Round(f*1000) / 1000 }

func (d *documento) oggettoAnnotazione(a Annotazione) (map[string]any, error) {
	p := a.Pagina
	punto := func(u, v float64) (float64, float64) { return d.daVista(p, u, v) }
	rett := func(r [4]float64) []any {
		x0, y0 := punto(r[0], r[1])
		x1, y1 := punto(r[2], r[3])
		return []any{arrot(math.Min(x0, x1)), arrot(math.Min(y0, y1)), arrot(math.Max(x0, x1)), arrot(math.Max(y0, y1))}
	}
	o := map[string]any{"/Type": "/Annot", "/F": 4, "/C": colorePDF(a.Colore),
		"/M": stringaPDF("D:" + time.Now().Format("20060102150405")), "/T": stringaPDF(utente())}
	if a.Opacita > 0 && a.Opacita < 1 {
		o["/CA"] = arrot(a.Opacita)
	}
	spess := a.Spess
	if spess <= 0 {
		spess = 2
	}
	if a.Testo != "" {
		o["/Contents"] = stringaPDF(a.Testo)
	}
	switch a.Tipo {
	case "highlight", "underline", "strike":
		o["/Subtype"] = map[string]string{"highlight": "/Highlight", "underline": "/Underline", "strike": "/StrikeOut"}[a.Tipo]
		quads := a.Quad
		if len(quads) == 0 {
			quads = [][4]float64{a.Rett}
		}
		var qp []any
		x0, y0, x1, y1 := math.Inf(1), math.Inf(1), math.Inf(-1), math.Inf(-1)
		for _, q := range quads {
			// QuadPoints: alto-sinistra, alto-destra, basso-sinistra, basso-destra
			for _, c := range [][2]float64{{q[0], q[1]}, {q[2], q[1]}, {q[0], q[3]}, {q[2], q[3]}} {
				x, y := punto(c[0], c[1])
				qp = append(qp, arrot(x), arrot(y))
				x0, y0, x1, y1 = math.Min(x0, x), math.Min(y0, y), math.Max(x1, x), math.Max(y1, y)
			}
		}
		o["/QuadPoints"] = qp
		o["/Rect"] = []any{arrot(x0), arrot(y0), arrot(x1), arrot(y1)}
	case "square", "circle":
		o["/Subtype"] = map[string]string{"square": "/Square", "circle": "/Circle"}[a.Tipo]
		o["/Rect"] = rett(a.Rett)
		o["/BS"] = map[string]any{"/W": arrot(spess)}
	case "line", "arrow":
		o["/Subtype"] = "/Line"
		x0, y0 := punto(a.Rett[0], a.Rett[1])
		x1, y1 := punto(a.Rett[2], a.Rett[3])
		o["/L"] = []any{arrot(x0), arrot(y0), arrot(x1), arrot(y1)}
		m := spess * 4
		o["/Rect"] = []any{arrot(math.Min(x0, x1) - m), arrot(math.Min(y0, y1) - m), arrot(math.Max(x0, x1) + m), arrot(math.Max(y0, y1) + m)}
		o["/BS"] = map[string]any{"/W": arrot(spess)}
		if a.Tipo == "arrow" {
			o["/LE"] = []any{"/None", "/OpenArrow"}
		}
	case "ink":
		o["/Subtype"] = "/Ink"
		if len(a.Tratti) == 0 {
			return nil, i18n.Errorf("empty drawing")
		}
		var lista []any
		var cur []any
		inizi := map[int]bool{}
		for _, b := range a.Stacchi {
			inizi[b] = true
		}
		x0, y0, x1, y1 := math.Inf(1), math.Inf(1), math.Inf(-1), math.Inf(-1)
		for i, q := range a.Tratti {
			if inizi[i] && len(cur) > 0 {
				lista = append(lista, cur)
				cur = nil
			}
			x, y := punto(q[0], q[1])
			cur = append(cur, arrot(x), arrot(y))
			x0, y0, x1, y1 = math.Min(x0, x), math.Min(y0, y), math.Max(x1, x), math.Max(y1, y)
		}
		lista = append(lista, cur)
		o["/InkList"] = lista
		m := spess
		o["/Rect"] = []any{arrot(x0 - m), arrot(y0 - m), arrot(x1 + m), arrot(y1 + m)}
		o["/BS"] = map[string]any{"/W": arrot(spess)}
	case "text":
		// testo sulla pagina (FreeText), senza bordo
		o["/Subtype"] = "/FreeText"
		o["/Rect"] = rett(a.Rett)
		corpo := a.Corpo
		if corpo <= 0 {
			corpo = 12
		}
		o["/DA"] = stringaPDF(fmt.Sprintf("/Helv %g Tf %g %g %g rg", arrot(corpo), arrot(a.Colore[0]), arrot(a.Colore[1]), arrot(a.Colore[2])))
		o["/BS"] = map[string]any{"/W": 0}
		delete(o, "/C")
	case "note":
		// la nota (icona che si apre)
		o["/Subtype"] = "/Text"
		x, y := punto(a.Rett[0], a.Rett[1])
		o["/Rect"] = []any{arrot(x), arrot(y - 20), arrot(x + 20), arrot(y)}
		o["/Name"] = "/Comment"
	default:
		return nil, i18n.Errorf("unknown annotation type: %s", a.Tipo)
	}
	o["/P"] = d.pagine[p-1]
	return o, nil
}

func utente() string {
	if u := os.Getenv("USER"); u != "" {
		return u
	}
	return "Core:view"
}

// aggiorna: qpdf --update-from-json (e, se chiesto, gli aspetti dei campi)
func (d *documento) aggiorna(in, out string, oggetti map[string]any, aspetti bool) error {
	dir := filepath.Dir(out)
	f, err := os.CreateTemp(dir, ".corewm-view-*.json")
	if err != nil {
		return err
	}
	defer os.Remove(f.Name())
	testa := map[string]any{"jsonversion": 2, "pushedinheritedpageresources": false, "calledgetallpages": false, "maxobjectid": d.massimo}
	if err := json.NewEncoder(f).Encode(map[string]any{"qpdf": []any{testa, oggetti}}); err != nil {
		f.Close()
		return err
	}
	f.Close()
	return versoFile(out, func(tmp string) error {
		args := []string{in, "--update-from-json=" + f.Name()}
		if aspetti {
			args = append(args, "--generate-appearances")
		}
		return qpdf(append(args, tmp)...)
	})
}

// --- moduli -----------------------------------------------------------------------------

// Campo di un modulo, per la finestra.
type Campo struct {
	Nome   string     `json:"name"`
	Tipo   string     `json:"type"` // text, check, radio, choice, button, signature
	Valore string     `json:"value"`
	Acceso string     `json:"on,omitempty"` // stato «acceso» di caselle e pulsanti radio
	Scelte []string   `json:"choices,omitempty"`
	Pagina int        `json:"page"`
	Rett   [4]float64 `json:"rect"`
	Sola   bool       `json:"readonly"`
	Multi  bool       `json:"multiline"`
	Widget string     `json:"widget"`
}

func valoreTesto(v any) string {
	if s, ok := v.(string); ok {
		t, _ := testoPDF(s)
		return t
	}
	return ""
}

// Campi: i campi dei moduli, uno per widget.
func Campi(file string) ([]Campo, error) {
	d, err := leggiDocumento(file)
	if err != nil {
		return nil, err
	}
	out := []Campo{}
	for _, c := range d.campi {
		k := Campo{Nome: c.Nome, Pagina: c.Pagina, Widget: c.Annotaz.Oggetto, Sola: c.Flag&1 != 0, Multi: c.Flag&(1<<12) != 0}
		switch {
		case c.Check:
			k.Tipo = "check"
		case c.Radio:
			k.Tipo = "radio"
		case c.Testo:
			k.Tipo = "text"
		case c.Scelta:
			k.Tipo = "choice"
			k.Scelte = c.Scelte
		case c.Tipo == "/Sig":
			k.Tipo = "signature"
		default:
			k.Tipo = "button"
		}
		k.Valore = valoreTesto(c.Valore)
		if k.Tipo == "check" || k.Tipo == "radio" {
			k.Acceso = d.statoAcceso(c.Annotaz.Oggetto)
			k.Valore = strings.TrimPrefix(c.Annotaz.Stato, "/")
		}
		if w := d.l.dict(c.Annotaz.Oggetto); w != nil && c.Pagina > 0 {
			r, _ := d.l.risolvi(w["/Rect"]).([]any)
			k.Rett = d.rettInVista(c.Pagina, r)
		}
		out = append(out, k)
	}
	return out, nil
}

// lo stato «acceso» di una casella: la chiave di /AP /N che non è /Off
func (d *documento) statoAcceso(widget string) string {
	w := d.l.dict(widget)
	if w == nil {
		return "Yes"
	}
	if ap := d.l.dict(w["/AP"]); ap != nil {
		if n := d.l.dict(ap["/N"]); n != nil {
			for k := range n {
				if k != "/Off" {
					return strings.TrimPrefix(k, "/")
				}
			}
		}
	}
	return "Yes"
}

// Compila: valori per nome del campo (testo; per caselle e radio lo stato
// acceso o "Off") e scrive out con gli aspetti rigenerati.
func Compila(in, out string, valori map[string]string) error {
	d, err := leggiDocumento(in)
	if err != nil {
		return err
	}
	agg := map[string]any{}
	cambia := func(ref string, k string, v any) {
		chiave := "obj:" + ref
		var m map[string]any
		if x, ok := agg[chiave]; ok {
			m = x.(map[string]any)["value"].(map[string]any)
		} else {
			m = copiaDict(d.l.dict(ref))
			agg[chiave] = map[string]any{"value": m}
		}
		m[k] = v
	}
	trovati := 0
	for _, c := range d.campi {
		v, ok := valori[c.Nome]
		if !ok || c.Flag&1 != 0 {
			continue
		}
		trovati++
		switch {
		case c.Check || c.Radio:
			stato := "/Off"
			if v != "" && v != "Off" {
				stato = "/" + v
			}
			// il valore va al campo (il genitore per i radio), l'aspetto al widget
			campo := c.Oggetto
			cambia(campo, "/V", stato)
			if c.Radio {
				acc := "/" + d.statoAcceso(c.Annotaz.Oggetto)
				if acc == stato {
					cambia(c.Annotaz.Oggetto, "/AS", stato)
				} else {
					cambia(c.Annotaz.Oggetto, "/AS", "/Off")
				}
			} else {
				cambia(c.Annotaz.Oggetto, "/AS", stato)
			}
		default:
			cambia(c.Oggetto, "/V", stringaPDF(v))
		}
	}
	if trovati == 0 {
		return i18n.Errorf("no form field to fill")
	}
	return d.aggiorna(in, out, agg, true)
}

// --- password ------------------------------------------------------------------------

// con un file di argomenti (qpdf @file): la password non compare fra i
// processi
func qpdfSegreto(args []string) error {
	f, err := os.CreateTemp("", "corewm-view-*.args")
	if err != nil {
		return err
	}
	defer os.Remove(f.Name())
	os.Chmod(f.Name(), 0o600)
	for _, a := range args {
		if strings.ContainsAny(a, "\n") {
			f.Close()
			return i18n.Errorf("the password cannot contain line breaks")
		}
		fmt.Fprintln(f, a)
	}
	f.Close()
	return qpdf("@" + f.Name())
}

// Cifra con AES-256: la stessa password per aprire e per i permessi.
func Cifra(in, out, password string) error {
	if password == "" {
		return i18n.Errorf("empty password")
	}
	return versoFile(out, func(tmp string) error {
		return qpdfSegreto([]string{"--encrypt", "--user-password=" + password, "--owner-password=" + password, "--bits=256", "--", in, tmp})
	})
}

// Decifra: il documento senza password.
func Decifra(in, out, password string) error {
	return versoFile(out, func(tmp string) error {
		return qpdfSegreto([]string{"--password=" + password, "--decrypt", in, tmp})
	})
}

// ServePassword: il PDF è cifrato con una password per aprirlo?
func ServePassword(file string) bool {
	if !presente("qpdf") {
		return false
	}
	ctx, stop := context.WithTimeout(context.Background(), 30*time.Second)
	defer stop()
	_, err := esegui(ctx, "qpdf", "--requires-password", file)
	// 0: serve; 2: non serve; 3: non cifrato
	return err == nil
}

// Copia: src in dst (temporaneo accanto e rinomina; i permessi di dst
// restano se c'era).
func Copia(src, dst string) error {
	b, err := os.ReadFile(src)
	if err != nil {
		return err
	}
	modo := os.FileMode(0o644)
	if st, err := os.Stat(dst); err == nil {
		modo = st.Mode().Perm()
	}
	return versoFile(dst, func(tmp string) error { return os.WriteFile(tmp, b, modo) })
}
