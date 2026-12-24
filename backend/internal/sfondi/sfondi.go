package sfondi

import (
	"image"
	"image/png"
	"io"
	"math"
	"math/rand"
	"slices"
	"strconv"
	"strings"

	"corewm/internal/i18n"
)

// Trame disponibili ([wallpapers] all = "neon:network")
var Trame = []string{"network", "cells", "horizon", "nodes"}

// Voce è uno sfondo al neon: neon:TRAMA[|cell=46][|seed=1][|glow=100]
type Voce struct {
	Trama string
	Cella int // lato degli esagoni su uno schermo alto 1080 punti
	Seme  int
	Luce  int // percento
}

// Colori del tema (#rrggbb)
type Colori struct {
	Fondo, Pannello, Linea, Primo, Secondo string
}

// Leggi interpreta una voce di [wallpapers].
func Leggi(s string) (Voce, error) {
	v := Voce{Cella: 46, Seme: 1, Luce: 100}
	r, ok := strings.CutPrefix(s, "neon:")
	if !ok {
		return v, i18n.Errorf("not a neon wallpaper: %s", s)
	}
	p := strings.Split(r, "|")
	v.Trama = p[0]
	if !slices.Contains(Trame, v.Trama) {
		return v, i18n.Errorf("neon wallpaper: %s", strings.Join(Trame, ", "))
	}
	for _, x := range p[1:] {
		k, t, _ := strings.Cut(x, "=")
		n, err := strconv.Atoi(t)
		if err != nil {
			return v, i18n.Errorf("neon wallpaper: invalid value: %s", x)
		}
		switch k {
		case "cell":
			v.Cella = min(max(n, 16), 160)
		case "seed":
			v.Seme = min(max(n, 0), 9999)
		case "glow":
			v.Luce = min(max(n, 20), 200)
		default:
			return v, i18n.Errorf("neon wallpaper: invalid value: %s", x)
		}
	}
	return v, nil
}

func esadecimale(s string) (rgb, bool) {
	if len(s) != 7 || s[0] != '#' {
		return rgb{}, false
	}
	n, err := strconv.ParseUint(s[1:], 16, 32)
	if err != nil {
		return rgb{}, false
	}
	return rgb{float32(n>>16) / 255, float32(n>>8&255) / 255, float32(n&255) / 255}, true
}

// Disegna lo sfondo alla misura data.
func Disegna(v Voce, c Colori, w, h int) (*image.NRGBA, error) {
	if w < 16 || h < 16 || w > 16384 || h > 16384 || w*h > 70_000_000 {
		return nil, i18n.Errorf("size out of range: %dx%d", w, h)
	}
	var k Colori4
	for _, x := range []struct {
		da string
		a  *rgb
	}{{c.Fondo, &k.fondo}, {c.Pannello, &k.pannello}, {c.Linea, &k.linea}, {c.Primo, &k.primo}, {c.Secondo, &k.secondo}} {
		r, ok := esadecimale(x.da)
		if !ok {
			return nil, i18n.Errorf("invalid color: %q", x.da)
		}
		*x.a = r
	}
	chiaro := .299*k.fondo[0]+.587*k.fondo[1]+.114*k.fondo[2] > .5
	d := &disegno{t: nuovaTela(w, h, chiaro), c: k, u: math.Max(.12, float64(h)/1080),
		r: rand.New(rand.NewSource(int64(v.Seme)*7919 + 17)), s: uint32(v.Seme), f: float64(v.Luce) / 100}
	// schermi in verticale: conta la larghezza
	if w < h {
		d.u = math.Max(.12, float64(w)/1080)
	}
	cella := float64(v.Cella)
	switch v.Trama {
	case "cells":
		d.celle(cella)
	case "horizon":
		d.orizzonte(cella)
	case "nodes":
		d.nodi(cella)
	default:
		d.rete(cella)
	}
	return d.t.immagine(), nil
}

// Scrivi in PNG.
func Scrivi(w io.Writer, im image.Image) error {
	e := png.Encoder{CompressionLevel: png.BestSpeed}
	return e.Encode(w, im)
}
