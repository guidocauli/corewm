package sfondi

import (
	"math"
	"math/rand"
)

// griglia di esagoni con la punta in alto; lato = lunghezza del lato
type griglia struct{ lato, ox, oy float64 }

const r3 = 1.7320508075688772

func (g griglia) centro(q, r int) (float64, float64) {
	return g.ox + g.lato*r3*(float64(q)+float64(r)/2), g.oy + g.lato*1.5*float64(r)
}

// cella che contiene il punto
func (g griglia) cella(x, y float64) (int, int) {
	x, y = x-g.ox, y-g.oy
	q, r := (r3/3*x-y/3)/g.lato, (2.0/3*y)/g.lato
	s := -q - r
	rq, rr, rs := math.Round(q), math.Round(r), math.Round(s)
	dq, dr, ds := math.Abs(rq-q), math.Abs(rr-r), math.Abs(rs-s)
	if dq > dr && dq > ds {
		rq = -rr - rs
	} else if dr > ds {
		rr = -rq - rs
	}
	return int(rq), int(rr)
}

// dal bordo della cella: distanza (0 sul lato) e, da 0 a 1, dal centro
func (g griglia) bordo(x, y float64, q, r int) float64 {
	cx, cy := g.centro(q, r)
	dx, dy := math.Abs(x-cx), math.Abs(y-cy)
	return g.lato*r3/2 - math.Max(dx, dx/2+dy*r3/2)
}

// i vertici della griglia come punti interi: (colonna in mezzi esagoni, riga
// in mezzi lati), così due celle vicine danno lo stesso vertice
type nodo struct{ x, y int }

func nodoDi(q, r, i int) nodo {
	cx, cy := 2*q+r, 3*r
	d := [6][2]int{{0, -2}, {1, -1}, {1, 1}, {0, 2}, {-1, 1}, {-1, -1}}[i]
	return nodo{cx + d[0], cy + d[1]}
}

func (g griglia) punto(n nodo) (float64, float64) {
	return g.ox + float64(n.x)*g.lato*r3/2, g.oy + float64(n.y)*g.lato/2
}

// vicini di un vertice: sempre tre
func (n nodo) vicini() [3]nodo {
	// i vertici "in alto" (y ≡ 1 mod 3 rispetto al centro -2) hanno il lato
	// verticale verso l'alto, gli altri verso il basso
	if ((n.y%3)+3)%3 == 1 {
		return [3]nodo{{n.x, n.y - 2}, {n.x + 1, n.y + 1}, {n.x - 1, n.y + 1}}
	}
	return [3]nodo{{n.x, n.y + 2}, {n.x + 1, n.y - 1}, {n.x - 1, n.y - 1}}
}

// fondoSfumato: dal fondo del tema a un tono appena più luminoso
func (d *disegno) fondoSfumato(cx, cy, raggio float64) {
	t := d.t
	aRighe(t.h, func(da, a int) {
		for y := da; y < a; y++ {
			for x := 0; x < t.w; x++ {
				dx, dy := (float64(x)/float64(t.w)-cx)*float64(t.w)/float64(t.h), float64(y)/float64(t.h)-cy
				v := math.Exp(-(dx*dx + dy*dy) / (raggio * raggio))
				t.fondo[y*t.w+x] = mescola(d.c.fondo, d.c.pannello, float32(v*.55))
			}
		}
	})
}

type disegno struct {
	t *tela
	c Colori4
	u float64 // un'unità: l'altezza dello schermo / 1080
	r *rand.Rand
	s uint32
	f float64 // forza della luce
}

// Colori4: i colori del tema che servono, 0..1
type Colori4 struct {
	fondo, pannello, linea, primo, secondo rgb
}

// percorsi: cammini lungo i lati degli esagoni, senza tornare indietro e
// senza passare due volte dallo stesso lato
func (d *disegno) percorsi(g griglia, quanti, lungo int, forza float64, zona func(x, y float64) float64) {
	usati := map[[2]nodo]bool{}
	lato := func(a, b nodo) [2]nodo {
		if a.x < b.x || a.x == b.x && a.y < b.y {
			return [2]nodo{a, b}
		}
		return [2]nodo{b, a}
	}
	W, H := float64(d.t.w), float64(d.t.h)
	var l []segno
	for k := 0; k < quanti; k++ {
		var n nodo
		// partenze più fitte dove la zona è luminosa
		for giro := 0; giro < 40; giro++ {
			x, y := d.r.Float64()*W, d.r.Float64()*H
			q, r := g.cella(x, y)
			n = nodoDi(q, r, d.r.Intn(6))
			if d.r.Float64() < zona(x/W, y/H) {
				break
			}
		}
		passi := lungo/2 + d.r.Intn(lungo)
		c := mescola(d.c.primo, d.c.secondo, float32(liscio(.35, .75, d.r.Float64()*.6+zonaColore(d, g, n)*.4)))
		altro := c
		if d.r.Float64() < .25 {
			altro = mescola(d.c.primo, d.c.secondo, float32(d.r.Intn(2)))
		}
		f := forza * (.45 + .75*d.r.Float64())
		prima := nodo{1 << 30, 0}
		inizio := n
		fatti := 0
		dir := d.r.Intn(2)
		for p := 0; p < passi; p++ {
			v := n.vicini()
			// si alternano le svolte: il cammino attraversa lo schermo invece
			// di chiudersi su un esagono
			scelto, ok := nodo{}, false
			ord := []int{(p + dir) % 2, 1, 2, 0}
			if d.r.Float64() < .3 {
				ord = d.r.Perm(3)
			}
			for _, i := range ord {
				i %= 3
				if v[i] != prima && !usati[lato(n, v[i])] {
					scelto, ok = v[i], true
					break
				}
			}
			if !ok {
				break
			}
			usati[lato(n, scelto)] = true
			x1, y1 := g.punto(n)
			x2, y2 := g.punto(scelto)
			a, b := float32(p)/float32(passi), float32(p+1)/float32(passi)
			// la luce nasce e muore lungo il cammino
			fp := f * (1 - .75*math.Abs(2*float64(p)/float64(passi)-1))
			l = append(l, segno{x1, y1, x2, y2, .8 * d.u, 13 * d.u, fp * d.f, mescola(c, altro, a), mescola(c, altro, b), int32(k + 1)})
			prima, n = n, scelto
			fatti++
		}
		if fatti == 0 {
			continue
		}
		for i, e := range []nodo{inizio, n} {
			x, y := g.punto(e)
			col := c
			if i == 1 {
				col = altro
			}
			l = append(l, segno{x, y, x, y, 3 * d.u, 20 * d.u, 1.1 * f * d.f, col, col, 0})
		}
	}
	d.t.disegna(l)
}

func zonaColore(d *disegno, g griglia, n nodo) float64 {
	x, y := g.punto(n)
	return nuvole(x/float64(d.t.w)*2.2, y/float64(d.t.h)*1.6, d.s+5)
}

// maglia: i lati di tutti gli esagoni, appena visibili, a chiazze
func (d *disegno) maglia(g griglia, forza float64, zona func(x, y float64) float64) {
	t := d.t
	mezzo := .55 * d.u
	aRighe(t.h, func(da, a int) {
		for y := da; y < a; y++ {
			for x := 0; x < t.w; x++ {
				px, py := float64(x)+.5, float64(y)+.5
				q, r := g.cella(px, py)
				b := g.bordo(px, py, q, r)
				if b > mezzo+1 {
					continue
				}
				v := forza * zona(px/float64(t.w), py/float64(t.h)) * math.Max(0, math.Min(1, mezzo+.5-b))
				i := y*t.w + x
				t.fondo[i] = mescola(t.fondo[i], d.c.linea, float32(math.Min(1, v)))
			}
		}
	})
}

// --- rete: esagoni collegati, con percorsi accesi lungo i lati -------------------
func (d *disegno) rete(cella float64) {
	W, H := float64(d.t.w), float64(d.t.h)
	g := griglia{cella * d.u, W * .5, H * .5}
	zona := func(x, y float64) float64 {
		return .12 + .88*liscio(.36, .72, nuvole(x*2.4*W/H*.7, y*2.4, d.s))
	}
	d.fondoSfumato(.62, .42, .85)
	d.nebbia(.16)
	d.maglia(g, .95, zona)
	area := W * H / (g.lato * g.lato * 2.6)
	d.percorsi(g, int(area/20)+4, 15, .8, zona)
}

// nebbia: chiazze larghe dei due colori
func (d *disegno) nebbia(forza float64) {
	t := d.t
	H := float64(t.h)
	aRighe(t.h, func(da, a int) {
		for y := da; y < a; y++ {
			for x := 0; x < t.w; x++ {
				u, v := float64(x)/H, float64(y)/H
				i := y*t.w + x
				t.tinta(i, d.c.primo, float32(forza*d.f*liscio(.5, .95, nuvole(u*1.3, v*1.3, d.s+21))))
				t.tinta(i, d.c.secondo, float32(forza*d.f*liscio(.52, .95, nuvole(u*1.1+9, v*1.1, d.s+42))))
			}
		}
	})
}

// --- celle: piastrelle scure con la luce al neon che esce dalle fughe ---------------
func (d *disegno) celle(cella float64) {
	t := d.t
	W, H := float64(t.w), float64(t.h)
	g := griglia{cella * d.u, W * .5, H * .5}
	fuga := 2.6 * d.u
	apotema := g.lato * r3 / 2
	aRighe(t.h, func(da, a int) {
		for y := da; y < a; y++ {
			for x := 0; x < t.w; x++ {
				px, py := float64(x)+.5, float64(y)+.5
				i := y*t.w + x
				q, r := g.cella(px, py)
				b := g.bordo(px, py, q, r)
				cx, cy := g.centro(q, r)
				n := rumore(uint32(int32(q))+d.s*77, uint32(int32(r))+d.s)
				// la luce sotto le piastrelle: chiazze continue
				u, v := px/H, py/H
				l1 := liscio(.5, .82, nuvole(u*1.5, v*1.5, d.s+3))
				l2 := liscio(.5, .82, nuvole(u*1.5+20, v*1.5, d.s+8))
				sotto := math.Min(1.3, l1+l2)
				col := d.c.primo
				if l1+l2 > 0 {
					col = mescola(d.c.primo, d.c.secondo, float32(l2/(l1+l2)))
				}
				if b < fuga {
					t.fondo[i] = mescola(d.c.fondo, rgb{}, .35)
					if t.chiaro {
						t.fondo[i] = d.c.linea
					}
					k := liscio(0, fuga, fuga-b)
					t.tinta(i, col, float32((.10+2.1*sotto)*(.35+.65*k)*d.f))
					continue
				}
				// la faccia: tono diverso per piastrella, luce dall'alto a sinistra,
				// smusso sul bordo
				base := mescola(d.c.fondo, d.c.pannello, float32(.10+.42*n))
				ombra := ((cx-px)+(cy-py)*1.4)/apotema*.09 + .02
				f := mescola(base, d.c.pannello, float32(math.Max(0, ombra)))
				if ombra < 0 {
					f = mescola(base, rgb{}, float32(-ombra*1.6))
					if t.chiaro {
						f = mescola(base, d.c.linea, float32(-ombra*1.6))
					}
				}
				smusso := liscio(fuga+3.4*d.u, fuga, b)
				f = mescola(f, d.c.linea, float32(smusso*.55))
				t.fondo[i] = f
				// la luce sale sui bordi delle piastrelle
				t.tinta(i, col, float32(sotto*(.62*math.Exp(-(b-fuga)/(5.5*d.u))+.10*math.Exp(-(b-fuga)/(26*d.u)))*d.f))
				// qualche piastrella accesa
				if n > .955 && sotto > .15 {
					t.tinta(i, col, float32(.30*sotto*d.f))
				}
			}
		}
	})
}

// --- orizzonte: pavimento e soffitto di esagoni fino a una linea di luce -------------
func (d *disegno) orizzonte(cella float64) {
	t := d.t
	W, H := float64(t.w), float64(t.h)
	oriz := .54 * H
	k1, k2 := 10*46/cella, 7*46/cella
	g := griglia{1, 0, 0}
	aRighe(t.h, func(da, a int) {
		for y := da; y < a; y++ {
			for x := 0; x < t.w; x++ {
				px, py := float64(x)+.5, float64(y)+.5
				i := y*t.w + x
				dx, dy := (px-W/2)/H, (py-oriz)/H
				centro := math.Exp(-dx * dx * 1.6)
				// sopra l'orizzonte il soffitto: più alto e meno illuminato
				forza, quota, sopra := 1.0, .16, uint32(0)
				if dy < 0 {
					dy, forza, quota, sopra = -dy, .42, .21, 1
				}
				z := quota / (dy + .0015)
				wx, wz := dx*z*k1+.5*float64(sopra), z*k2
				t.fondo[i] = mescola(d.c.fondo, d.c.pannello, float32(.42*math.Exp(-dy*4)))
				q, r := g.cella(wx, wz)
				b := g.bordo(wx, wz, q, r)
				// quanto piano copre un punto dello schermo, nella direzione del
				// lato più vicino: linee sottili senza sfarfallio, in ogni verso
				cx, cy := g.centro(q, r)
				nx, nz := math.Abs(wx-cx), math.Abs(wz-cy)
				if nx > nx/2+nz*r3/2 {
					nx, nz = 1, 0
				} else {
					nx, nz = .5, r3/2
				}
				largo := math.Hypot(nx*z*k1/H, nx*dx*z*z*k1/quota/H+nz*z*z*k2/quota/H)
				sp := .013
				linea := math.Max(0, math.Min(1, (sp+largo*.75-b)/(largo*1.5))) * math.Min(1, sp/largo*1.7)
				// lontano svanisce per distanza, non per punti: il 4K non cambia
				// l'aspetto, aggiunge solo dettaglio
				lontano := math.Exp(-z * .19)
				n := rumore(uint32(int32(q))+d.s*13+sopra*97, uint32(int32(r))+d.s*3)
				lum := (.22 + .95*nuvole(wx*.10+50+31*float64(sopra), wz*.10, d.s+2)) * lontano * forza
				col := mescola(d.c.secondo, d.c.primo, float32(liscio(0, .30, dy)))
				t.tinta(i, col, float32(d.f*lum*(2.0*linea+.34*math.Exp(-b*13))))
				if n > .93 {
					t.tinta(i, col, float32(d.f*.34*lontano*forza*(1.1-b)))
				}
				t.tinta(i, d.c.secondo, float32(d.f*.5*math.Exp(-dy*20)*(.3+.7*centro)))
				t.tinta(i, d.c.primo, float32(d.f*.9*math.Exp(-dy*80)*centro))
			}
		}
	})
	m := mescola(d.c.primo, d.c.secondo, .15)
	t.disegna([]segno{{W * .04, oriz, W / 2, oriz, .9 * d.u, 16 * d.u, .55 * d.f, d.c.secondo, m, 1},
		{W / 2, oriz, W * .96, oriz, .9 * d.u, 16 * d.u, .55 * d.f, m, d.c.secondo, 1}})
}

// --- nodi: esagoni di misure diverse, collegati da linee come una rete ---------------
func (d *disegno) nodi(cella float64) {
	t := d.t
	W, H := float64(t.w), float64(t.h)
	d.fondoSfumato(.5, .5, .9)
	d.nebbia(.14)
	g := griglia{cella * .42 * d.u, W * .5, H * .5}
	d.maglia(g, .42, func(x, y float64) float64 { return liscio(.42, .75, nuvole(x*3, y*2, d.s+9)) })
	type es struct {
		x, y, r float64
		c       rgb
		f       float64
	}
	var l []es
	for k := 0; k < 900 && len(l) < 40; k++ {
		r := (14 + 74*math.Pow(d.r.Float64(), 2.4)) * d.u * cella / 46
		x, y := d.r.Float64()*W, d.r.Float64()*H
		ok := true
		for _, e := range l {
			if math.Hypot(e.x-x, e.y-y) < (e.r+r)*1.25+46*d.u {
				ok = false
				break
			}
		}
		if ok {
			c := mescola(d.c.primo, d.c.secondo, float32(liscio(.42, .58, nuvole(x/H*1.4, y/H*1.4, d.s+5))))
			l = append(l, es{x, y, r, c, .3 + .6*d.r.Float64()})
		}
	}
	var s []segno
	// ogni nodo con i due più vicini; le linee vanno da bordo a bordo
	fatte := map[[2]int]bool{}
	dentro := func(e es, ux, uy float64) float64 {
		dx, dy := math.Abs(ux), math.Abs(uy)
		return e.r * r3 / 2 / math.Max(dx, dx/2+dy*r3/2)
	}
	for i := range l {
		for giro := 0; giro < 2; giro++ {
			m, md := -1, math.Inf(1)
			for j := range l {
				if i == j || fatte[[2]int{min(i, j), max(i, j)}] {
					continue
				}
				if q := math.Hypot(l[i].x-l[j].x, l[i].y-l[j].y); q < md {
					m, md = j, q
				}
			}
			if m < 0 || md > .42*H {
				break
			}
			fatte[[2]int{min(i, m), max(i, m)}] = true
			a, b := l[i], l[m]
			ux, uy := (b.x-a.x)/md, (b.y-a.y)/md
			ra, rb := dentro(a, ux, uy)+5*d.u, dentro(b, ux, uy)+5*d.u
			f := math.Min(a.f, b.f) * .6
			x1, y1, x2, y2 := a.x+ux*ra, a.y+uy*ra, b.x-ux*rb, b.y-uy*rb
			s = append(s, segno{x1, y1, x2, y2, .6 * d.u, 8 * d.u, f * d.f, a.c, b.c, 0},
				segno{x1, y1, x1, y1, 1.9 * d.u, 8 * d.u, f * 1.3 * d.f, a.c, a.c, 0}, segno{x2, y2, x2, y2, 1.9 * d.u, 8 * d.u, f * 1.3 * d.f, b.c, b.c, 0})
		}
	}
	giro := int32(0)
	for _, e := range l {
		giri := []struct{ r, largo, alone, f float64 }{{1, .95, 13, 1}}
		if e.r > 34*d.u {
			giri = append(giri, struct{ r, largo, alone, f float64 }{.8, .5, 6, .38})
		}
		for _, k := range giri {
			giro++
			for i := 0; i < 6; i++ {
				a1, a2 := math.Pi/3*float64(i)-math.Pi/2, math.Pi/3*float64(i+1)-math.Pi/2
				s = append(s, segno{e.x + k.r*e.r*math.Cos(a1), e.y + k.r*e.r*math.Sin(a1), e.x + k.r*e.r*math.Cos(a2), e.y + k.r*e.r*math.Sin(a2),
					k.largo * d.u, k.alone * d.u, e.f * k.f * d.f, e.c, e.c, giro})
			}
		}
		s = append(s, segno{e.x, e.y, e.x, e.y, e.r * .07, e.r * .55, e.f * .55 * d.f, e.c, e.c, 0})
	}
	t.disegna(s)
}
