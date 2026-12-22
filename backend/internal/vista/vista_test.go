// Core:view — Guido Cauli <guido.cauli@gmail.com>

package vista

import (
	"bytes"
	"encoding/binary"
	"image"
	"image/color"
	"image/jpeg"
	"image/png"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

const bbox = `<!DOCTYPE html><html xmlns="http://www.w3.org/1999/xhtml"><head><title></title></head><body><doc>
<page width="200.000000" height="100.000000"><flow><block xMin="0" yMin="0" xMax="200" yMax="20">
<line xMin="0" yMin="0" xMax="200" yMax="10"><word xMin="0" yMin="0" xMax="40" yMax="10">Il</word><word xMin="50" yMin="0" xMax="100" yMax="10">caffè</word></line>
<line xMin="0" yMin="10" xMax="200" yMax="20"><word xMin="0" yMin="10" xMax="60" yMax="20">&amp;server</word><word xMin="70" yMin="10" xMax="90" yMax="20">città</word></line>
</block></flow></page>
<page width="100" height="100"></page>
</doc></body></html>`

func TestBboxERicerca(t *testing.T) {
	p, err := leggiBbox(strings.NewReader(bbox))
	if err != nil || len(p) != 2 || len(p[0]) != 4 || len(p[1]) != 0 {
		t.Fatalf("%v %+v", err, p)
	}
	w := p[0][1]
	if w.T != "caffè" || w.X0 != 0.25 || w.X1 != 0.5 || w.Y1 != 0.1 || w.Fine != 1 {
		t.Fatalf("parola: %+v", w)
	}
	if p[0][3].T != "città" || p[0][3].Fine != 2 {
		t.Fatalf("accento combinato: %q", p[0][3].T)
	}
	if p[0][2].T != "&server" || p[0][2].Fine != 0 {
		t.Fatalf("fine blocco/entità: %+v", p[0][2])
	}
	// senza accenti, maiuscole, su due righe; rettangolo ristretto
	r := cercaIn(p, "CAFFE  &serv", 10)
	if len(r) != 1 || r[0].Pagina != 1 || len(r[0].Rett) != 2 {
		t.Fatalf("ricerca: %+v", r)
	}
	if x := r[0].Rett[1]; x[0] != 0 || x[2] < 0.214 || x[2] > 0.2145 {
		t.Fatalf("rettangolo parziale: %+v", x)
	}
	if len(cercaIn(p, "server citta", 10)) != 1 || len(cercaIn(p, "CITTÀ", 10)) != 1 || len(cercaIn(p, "citta\u0300", 10)) != 1 {
		t.Fatal("accenti")
	}
	if len(cercaIn(p, "zz", 10)) != 0 || len(cercaIn(p, "  ", 10)) != 0 {
		t.Fatal("niente da trovare")
	}
	if n := len(cercaIn([][]Parola{{{T: "aa"}, {T: "aa"}, {T: "aa"}}}, "aa", 2)); n != 2 {
		t.Fatal("massimo:", n)
	}
}

func TestPasso(t *testing.T) {
	for _, c := range [][2]int{{10, 128}, {800, 896}, {1025, 1280}, {99999, 6144}} {
		if passo(c[0]) != c[1] {
			t.Fatal(c, passo(c[0]))
		}
	}
}

// un JPEG minimo con EXIF: marca, modello, esposizione e GPS
func TestExif(t *testing.T) {
	var tb bytes.Buffer
	o := binary.LittleEndian
	w16 := func(v uint16) { binary.Write(&tb, o, v) }
	w32 := func(v uint32) { binary.Write(&tb, o, v) }
	tb.WriteString("II*\x00")
	w32(8)
	// IFD0 a 8: Make, Model, puntatore EXIF, puntatore GPS
	const ifd0 = 8
	const n0 = 4
	dati := ifd0 + 2 + n0*12 + 4 // dove cominciano i valori lunghi
	make_ := "Canon\x00"
	model := "EOS R6\x00"
	exifAt := dati + len(make_) + len(model)
	gpsAt := exifAt + 2 + 12 + 4 + 8
	w16(n0)
	w16(0x010F)
	w16(2)
	w32(uint32(len(make_)))
	w32(uint32(dati))
	w16(0x0110)
	w16(2)
	w32(uint32(len(model)))
	w32(uint32(dati + len(make_)))
	w16(0x8769)
	w16(4)
	w32(1)
	w32(uint32(exifAt))
	w16(0x8825)
	w16(4)
	w32(1)
	w32(uint32(gpsAt))
	w32(0)
	tb.WriteString(make_)
	tb.WriteString(model)
	// EXIF: ExposureTime 1/250
	w16(1)
	w16(0x829A)
	w16(5)
	w32(1)
	w32(uint32(exifAt + 2 + 12 + 4))
	w32(0)
	w32(1)
	w32(250)
	// GPS: N 41°7'30", E 16°52'12"
	w16(4)
	val := gpsAt + 2 + 4*12 + 4
	w16(1)
	w16(2)
	w32(2)
	tb.Write([]byte("N\x00\x00\x00"))
	w16(2)
	w16(5)
	w32(3)
	w32(uint32(val))
	w16(3)
	w16(2)
	w32(2)
	tb.Write([]byte("E\x00\x00\x00"))
	w16(4)
	w16(5)
	w32(3)
	w32(uint32(val + 24))
	w32(0)
	for _, r := range [][2]uint32{{41, 1}, {7, 1}, {30, 1}, {16, 1}, {52, 1}, {12, 1}} {
		w32(r[0])
		w32(r[1])
	}
	tiff := tb.Bytes()
	var j bytes.Buffer
	j.Write([]byte{0xFF, 0xD8, 0xFF, 0xE1})
	binary.Write(&j, binary.BigEndian, uint16(len(tiff)+8))
	j.WriteString("Exif\x00\x00")
	j.Write(tiff)
	j.Write([]byte{0xFF, 0xDA, 0, 2})
	e := daByte(j.Bytes())
	got := map[string]string{}
	for _, d := range e.Voci {
		got[d.K] = d.V
	}
	if got["Make"] != "Canon" || got["Model"] != "EOS R6" || got["ExposureTime"] != "1/250" {
		t.Fatalf("voci: %+v", e.Voci)
	}
	if !e.GPS || e.Lat < 41.12 || e.Lat > 41.13 || e.Lon < 16.86 || e.Lon > 16.88 {
		t.Fatalf("gps: %+v", e)
	}
	// dati rotti non fanno cadere niente
	for n := 0; n < len(tiff); n += 7 {
		daByte(append([]byte{0xFF, 0xD8, 0xFF, 0xE1, 0, byte(n + 8)}, append([]byte("Exif\x00\x00"), tiff[:n]...)...))
		leggiTiff(tiff[:n])
	}
}

func TestEsporta(t *testing.T) {
	dir := t.TempDir()
	src := filepath.Join(dir, "a.png")
	im := image.NewNRGBA(image.Rect(0, 0, 40, 30))
	im.Set(5, 5, color.NRGBA{255, 0, 0, 255}) // il resto trasparente
	f, _ := os.Create(src)
	png.Encode(f, im)
	f.Close()
	for _, d := range []string{"b.png", "c.jpg", "d.JPEG"} {
		if err := Esporta(src, filepath.Join(dir, d), 80); err != nil {
			t.Fatal(d, err)
		}
		g, err := os.Open(filepath.Join(dir, d))
		if err != nil {
			t.Fatal(err)
		}
		c, formato, err := image.DecodeConfig(g)
		g.Close()
		if err != nil || c.Width != 40 || c.Height != 30 {
			t.Fatal(d, formato, c, err)
		}
	}
	// JPEG: la trasparenza diventa bianco
	g, _ := os.Open(filepath.Join(dir, "c.jpg"))
	j, _ := jpeg.Decode(g)
	g.Close()
	if r, gg, b, _ := j.At(30, 20).RGBA(); r>>8 < 240 || gg>>8 < 240 || b>>8 < 240 {
		t.Fatal("sfondo non bianco")
	}
	if err := Esporta(src, filepath.Join(dir, "e.xyz"), 80); err == nil {
		t.Fatal("formato sconosciuto")
	}
	if m, _ := filepath.Glob(filepath.Join(dir, "*.tmp-*")); len(m) > 0 {
		t.Fatal("temporanei", m)
	}
}
