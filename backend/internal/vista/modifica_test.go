// Core:view — Guido Cauli <guido.cauli@gmail.com>

package vista

import (
	"errors"
	"math"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

// un PDF minimo di due pagine (qpdf ricostruisce la tabella xref)
func pdfMinimo(t *testing.T, dir string) string {
	t.Helper()
	p := filepath.Join(dir, "doc.pdf")
	s := "%PDF-1.4\n1 0 obj <</Type/Catalog/Pages 2 0 R>> endobj\n" +
		"2 0 obj <</Type/Pages/Kids[3 0 R 4 0 R]/Count 2>> endobj\n" +
		"3 0 obj <</Type/Page/Parent 2 0 R/MediaBox[0 0 600 800]>> endobj\n" +
		"4 0 obj <</Type/Page/Parent 2 0 R/MediaBox[0 0 600 800]/Rotate 90>> endobj\n" +
		"trailer <</Root 1 0 R/Size 5>>\n%%EOF\n"
	if err := os.WriteFile(p, []byte(s), 0o644); err != nil {
		t.Fatal(err)
	}
	return p
}

func serveQpdf(t *testing.T) {
	if _, err := exec.LookPath("qpdf"); err != nil {
		t.Skip("qpdf non c'è")
	}
}

func TestRotazioniVista(t *testing.T) {
	for _, r := range []int{0, 90, 180, 270} {
		d := &documento{l: &lettore{ogg: map[string]any{"3 0 R": map[string]any{"/Rotate": float64(r)}}, misura: map[int][4]float64{1: {10, 20, 610, 820}}}, pagine: []string{"3 0 R"}}
		for _, p := range [][2]float64{{0.1, 0.2}, {0.9, 0.7}, {0.5, 0.5}} {
			x, y := d.daVista(1, p[0], p[1])
			u, v := d.inVista(1, x, y)
			if math.Abs(u-p[0]) > 1e-9 || math.Abs(v-p[1]) > 1e-9 {
				t.Fatalf("rot %d: %v → %v,%v → %v,%v", r, p, x, y, u, v)
			}
		}
	}
	// senza rotazione: in alto a sinistra è (x0, y1)
	d := &documento{l: &lettore{ogg: map[string]any{"3 0 R": map[string]any{}}, misura: map[int][4]float64{1: {0, 0, 600, 800}}}, pagine: []string{"3 0 R"}}
	if x, y := d.daVista(1, 0, 0); x != 0 || y != 800 {
		t.Fatal(x, y)
	}
}

func TestModificaPDF(t *testing.T) {
	serveQpdf(t)
	dir := t.TempDir()
	src := pdfMinimo(t, dir)
	// ricomporre: la seconda prima, ruotata, poi la prima due volte
	out := filepath.Join(dir, "c.pdf")
	if err := Componi(src, out, []PaginaDi{{src, 2, 90}, {src, 1, 0}, {src, 1, -90}}); err != nil {
		t.Fatal(err)
	}
	d, err := leggiDocumento(out)
	if err != nil || len(d.pagine) != 3 {
		t.Fatalf("%v %d", err, len(d.pagine))
	}
	if d.rotazione(1) != 180 || d.rotazione(2) != 0 || d.rotazione(3) != 270 {
		t.Fatal("rotazioni", d.rotazione(1), d.rotazione(2), d.rotazione(3))
	}
	if err := Componi(src, out, nil); err == nil {
		t.Fatal("documento vuoto")
	}
	// annotazioni: aggiunte, elencate, tolte
	an := filepath.Join(dir, "a.pdf")
	err = Annota(out, an, []Annotazione{
		{Pagina: 2, Tipo: "highlight", Rett: [4]float64{0.1, 0.1, 0.5, 0.12}, Colore: [3]float64{1, 1, 0}},
		{Pagina: 2, Tipo: "text", Rett: [4]float64{0.1, 0.5, 0.6, 0.55}, Testo: "Ciao (è) \\ \"x\"", Colore: [3]float64{1, 0, 0}},
		{Pagina: 3, Tipo: "ink", Tratti: [][2]float64{{0.1, 0.1}, {0.2, 0.3}, {0.4, 0.4}, {0.5, 0.5}}, Stacchi: []int{2}},
		{Pagina: 1, Tipo: "arrow", Rett: [4]float64{0.1, 0.1, 0.9, 0.9}},
	})
	if err != nil {
		t.Fatal(err)
	}
	l, err := Annotazioni(an)
	if err != nil || len(l) != 4 {
		t.Fatalf("%v %+v", err, l)
	}
	var testo Esistente
	for _, e := range l {
		if e.Tipo == "FreeText" {
			testo = e
		}
	}
	if testo.Testo != "Ciao (è) \\ \"x\"" || testo.Pagina != 2 || math.Abs(testo.Rett[0]-0.1) > 1e-3 || math.Abs(testo.Rett[3]-0.55) > 1e-3 {
		t.Fatalf("testo: %+v", testo)
	}
	senza := filepath.Join(dir, "s.pdf")
	if err := Togli(an, senza, []string{testo.Oggetto}); err != nil {
		t.Fatal(err)
	}
	if l, _ := Annotazioni(senza); len(l) != 3 {
		t.Fatalf("tolta: %d", len(l))
	}
	if err := Annota(out, an, []Annotazione{{Pagina: 9, Tipo: "square"}}); err == nil {
		t.Fatal("pagina inesistente")
	}
	// password
	cif := filepath.Join(dir, "e.pdf")
	if err := Cifra(src, cif, "segr eta"); err != nil {
		t.Fatal(err)
	}
	if !ServePassword(cif) || ServePassword(src) {
		t.Fatal("serve password")
	}
	if err := Decifra(cif, filepath.Join(dir, "x.pdf"), "no"); !errors.Is(err, ErrPassword) {
		t.Fatal("password sbagliata:", err)
	}
	if err := Decifra(cif, filepath.Join(dir, "x.pdf"), "segr eta"); err != nil || ServePassword(filepath.Join(dir, "x.pdf")) {
		t.Fatal("decifra:", err)
	}
	// nessun temporaneo rimasto
	m, _ := filepath.Glob(filepath.Join(dir, "*.tmp-*"))
	m2, _ := filepath.Glob(filepath.Join(dir, ".corewm-view-*"))
	if len(m)+len(m2) > 0 {
		t.Fatal("temporanei:", m, m2)
	}
	if err := Copia(cif, filepath.Join(dir, "copia.pdf")); err != nil {
		t.Fatal(err)
	}
	if b, _ := os.ReadFile(filepath.Join(dir, "copia.pdf")); !strings.HasPrefix(string(b), "%PDF") {
		t.Fatal("copia")
	}
}
