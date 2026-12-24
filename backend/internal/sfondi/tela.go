// Package sfondi disegna gli sfondi al neon di Core:WM con i colori del tema
// — Guido Cauli <guido.cauli@gmail.com>
//
// Le trame sono esagoni collegati. Si disegnano alla risoluzione dello
// schermo, una volta: poi sono un'immagine ferma (niente carico a riposo).
// Lo stesso seme dà sempre lo stesso disegno, con qualunque tema.
package sfondi

import (
	"image"
	"math"
	"runtime"
	"sync"
)

type rgb [3]float32

// tela: per ogni punto il fondo, la luce (colore pesato e peso) e il nucleo
// delle linee, che si combina col massimo (niente nodi più chiari agli
// incroci). Con lo schema chiaro la luce tinge il fondo invece di schiarirlo.
type tela struct {
	w, h   int
	fondo  []rgb
	luce   []rgb
	peso   []float32
	nucleo []float32
	colN   []rgb
	gruppo []int32
	giaDi  []float32
	chiaro bool
}

func nuovaTela(w, h int, chiaro bool) *tela {
	n := w * h
	return &tela{w: w, h: h, fondo: make([]rgb, n), luce: make([]rgb, n), peso: make([]float32, n),
		nucleo: make([]float32, n), colN: make([]rgb, n), gruppo: make([]int32, n), giaDi: make([]float32, n), chiaro: chiaro}
}

// aRighe divide il lavoro tra i processori, a fasce di righe
func aRighe(h int, f func(da, a int)) {
	p := runtime.GOMAXPROCS(0)
	passo := (h + p*4 - 1) / (p * 4)
	var g sync.WaitGroup
	lim := make(chan struct{}, p)
	for y := 0; y < h; y += passo {
		g.Add(1)
		lim <- struct{}{}
		go func(da, a int) {
			defer func() { <-lim; g.Done() }()
			f(da, a)
		}(y, min(y+passo, h))
	}
	g.Wait()
}

// segno: un tratto (o un punto, se gli estremi coincidono) da disegnare
type segno struct {
	x1, y1, x2, y2 float64
	largo          float64 // mezzo spessore del nucleo, in punti
	alone          float64 // raggio della luce attorno
	forza          float64
	col            rgb
	col2           rgb // colore dell'altro estremo
	// tratti di una stessa linea (di seguito, stesso numero): la luce è quella
	// del più vicino, non la somma, o ai vertici farebbe una macchia
	gruppo int32
}

// disegna i segni: ogni fascia di righe guarda solo quelli che la toccano
func (t *tela) disegna(l []segno) {
	aRighe(t.h, func(da, a int) {
		for i := range l {
			s := &l[i]
			r := s.alone*2.6 + s.largo + 1
			y0, y1 := max(da, int(math.Min(s.y1, s.y2)-r)), min(a-1, int(math.Max(s.y1, s.y2)+r)+1)
			x0, x1 := max(0, int(math.Min(s.x1, s.x2)-r)), min(t.w-1, int(math.Max(s.x1, s.x2)+r)+1)
			dx, dy := s.x2-s.x1, s.y2-s.y1
			l2 := dx*dx + dy*dy
			for y := y0; y <= y1; y++ {
				for x := x0; x <= x1; x++ {
					px, py := float64(x)+.5-s.x1, float64(y)+.5-s.y1
					u := 0.0
					if l2 > 0 {
						u = math.Max(0, math.Min(1, (px*dx+py*dy)/l2))
					}
					ex, ey := px-u*dx, py-u*dy
					d2 := ex*ex + ey*ey
					if d2 > r*r {
						continue
					}
					d := math.Sqrt(d2)
					c := s.col
					if s.col2 != s.col {
						c = mescola(s.col, s.col2, float32(u))
					}
					i := y*t.w + x
					// la luce: una campana stretta e una larga
					q := d / s.alone
					g := float32(s.forza * (0.55*math.Exp(-q*q*3) + 0.22*math.Exp(-q*1.9)*(1-d/r)))
					if s.gruppo != 0 {
						if t.gruppo[i] == s.gruppo {
							v := g
							g -= t.giaDi[i]
							t.giaDi[i] = max(t.giaDi[i], v)
						} else {
							t.gruppo[i], t.giaDi[i] = s.gruppo, g
						}
					}
					if g > 0.0005 {
						for k := 0; k < 3; k++ {
							t.luce[i][k] += c[k] * g
						}
						t.peso[i] += g
					}
					if n := float32(math.Max(0, math.Min(1, s.largo+.5-d)) * math.Min(1, s.forza*1.15)); n > t.nucleo[i] {
						t.nucleo[i], t.colN[i] = n, c
					}
				}
			}
		}
	})
}

func mescola(a, b rgb, f float32) rgb {
	return rgb{a[0] + (b[0]-a[0])*f, a[1] + (b[1]-a[1])*f, a[2] + (b[2]-a[2])*f}
}

// tinta: aggiunge luce diffusa in un punto (nebbie, sfumature)
func (t *tela) tinta(i int, c rgb, g float32) {
	if g <= 0 {
		return
	}
	for k := 0; k < 3; k++ {
		t.luce[i][k] += c[k] * g
	}
	t.peso[i] += g
}

// immagine: la somma, con un grano di mezzo livello contro le bande
func (t *tela) immagine() *image.NRGBA {
	im := image.NewNRGBA(image.Rect(0, 0, t.w, t.h))
	bianco := rgb{1, 1, 1}
	aRighe(t.h, func(da, a int) {
		for y := da; y < a; y++ {
			for x := 0; x < t.w; x++ {
				i := y*t.w + x
				c := t.fondo[i]
				if p := t.peso[i]; p > 0 {
					l := rgb{t.luce[i][0] / p, t.luce[i][1] / p, t.luce[i][2] / p}
					// satura con dolcezza: tanta luce non diventa una macchia piatta
					f := 1 - float32(math.Exp(float64(-p)))
					if t.chiaro {
						f *= .8
					}
					c = mescola(c, l, f)
				}
				if n := t.nucleo[i]; n > 0 {
					cn := t.colN[i]
					if !t.chiaro {
						cn = mescola(cn, bianco, .35*n)
					}
					c = mescola(c, cn, n)
				}
				g := (float32(rumore(uint32(x), uint32(y))) + float32(rumore(uint32(x)+9973, uint32(y))) - 1) * .5
				o := im.PixOffset(x, y)
				for k := 0; k < 3; k++ {
					v := c[k]*255 + g + .5
					im.Pix[o+k] = uint8(max(0, min(255, v)))
				}
				im.Pix[o+3] = 255
			}
		}
	})
	return im
}

// rumore: 0..1, sempre uguale per la stessa posizione
func rumore(x, y uint32) float64 {
	h := x*374761393 + y*668265263
	h = (h ^ h>>13) * 1274126177
	return float64(h^h>>16) / 4294967295
}

// nuvole: rumore morbido a più ottave, 0..1
func nuvole(x, y float64, seme uint32) float64 {
	v, amp, tot := 0.0, 1.0, 0.0
	for o := uint32(0); o < 4; o++ {
		xi, yi := math.Floor(x), math.Floor(y)
		fx, fy := x-xi, y-yi
		fx, fy = fx*fx*(3-2*fx), fy*fy*(3-2*fy)
		r := func(a, b float64) float64 {
			return rumore(uint32(int32(xi+a))+seme*131+o*7919, uint32(int32(yi+b))+seme*17)
		}
		v += amp * ((r(0, 0)*(1-fx)+r(1, 0)*fx)*(1-fy) + (r(0, 1)*(1-fx)+r(1, 1)*fx)*fy)
		tot += amp
		amp *= .5
		x, y = x*2.03+13.7, y*2.03+7.1
	}
	return v / tot
}

func liscio(a, b, x float64) float64 {
	t := math.Max(0, math.Min(1, (x-a)/(b-a)))
	return t * t * (3 - 2*t)
}
