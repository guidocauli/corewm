// Core:Zettel — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Il grafo dei collegamenti, già disposto: le posizioni si calcolano qui
// (forze di Fruchterman-Reingold con una griglia per le repulsioni) e
// l'app le disegna soltanto, senza simulazioni che consumano processore.
// Le posizioni restano tra un calcolo e l'altro: aggiungendo una nota il
// grafo non si rimescola.

package zk

import (
	"fmt"
	"hash/fnv"
	"math"
	"sort"
)

// NodoGrafo: una nota nel grafo
type NodoGrafo struct {
	ID     string  `json:"id"`
	Titolo string  `json:"title"`
	X      float64 `json:"x"`
	Y      float64 `json:"y"`
	Grado  int     `json:"degree"`
	Tag    string  `json:"tag,omitempty"` // il primo tag: dà il colore
	Centro bool    `json:"center,omitempty"`
}

// Grafo: nodi e archi (indici nei nodi, senza direzione né doppioni)
type Grafo struct {
	Nodi  []NodoGrafo `json:"nodes"`
	Archi [][2]int    `json:"edges"`
}

// distanza ideale tra due nodi collegati (unità ≈ pixel a zoom 1)
const kGrafo = 70.0

func hashPos(id string, r float64) (float64, float64) {
	h := fnv.New64a()
	h.Write([]byte(id))
	x := h.Sum64()
	a := float64(x&0xffff) / 65536 * 2 * math.Pi
	d := math.Sqrt(float64((x>>16)&0xffff)/65536) * r
	return math.Cos(a) * d, math.Sin(a) * d
}

// Grafo: tutto il vault (centro vuoto) o le note entro "profondita" passi
// da centro. Senza orfane: le note senza collegamenti restano fuori.
func (v *Vault) Grafo(centro string, profondita int, orfane bool, tag string) Grafo {
	// stesso indice e stesse scelte: lo stesso grafo (niente calcoli)
	chiave := fmt.Sprintf("%d\x00%s\x00%d\x00%v\x00%s", v.Versione(), centro, profondita, orfane, tag)
	v.posMu.Lock()
	if g, ok := v.grafi[chiave]; ok {
		v.posMu.Unlock()
		return g
	}
	v.posMu.Unlock()
	g := v.calcolaGrafo(centro, profondita, orfane, tag)
	v.posMu.Lock()
	if len(v.grafi) > 16 {
		v.grafi = nil
	}
	if v.grafi == nil {
		v.grafi = map[string]Grafo{}
	}
	v.grafi[chiave] = g
	v.posMu.Unlock()
	return g
}

func (v *Vault) calcolaGrafo(centro string, profondita int, orfane bool, tag string) Grafo {
	v.mu.RLock()
	vicini := map[string]map[string]bool{}
	aggiungi := func(a, b string) {
		if a == b {
			return
		}
		if vicini[a] == nil {
			vicini[a] = map[string]bool{}
		}
		if vicini[b] == nil {
			vicini[b] = map[string]bool{}
		}
		vicini[a][b] = true
		vicini[b][a] = true
	}
	for id, n := range v.note {
		for _, c := range n.Link {
			if c.Risolto != "" {
				aggiungi(id, c.Risolto)
			}
		}
	}
	var scelti []string
	if centro != "" {
		if v.note[centro] == nil {
			v.mu.RUnlock()
			return Grafo{Nodi: []NodoGrafo{}, Archi: [][2]int{}}
		}
		if profondita < 1 {
			profondita = 1
		}
		visti := map[string]bool{centro: true}
		fronte := []string{centro}
		for p := 0; p < profondita; p++ {
			var prossimo []string
			for _, x := range fronte {
				for y := range vicini[x] {
					if !visti[y] {
						visti[y] = true
						prossimo = append(prossimo, y)
					}
				}
			}
			fronte = prossimo
		}
		for x := range visti {
			scelti = append(scelti, x)
		}
	} else {
		for id, n := range v.note {
			if tag != "" && !HaTag(n, tag) {
				continue
			}
			if orfane || len(vicini[id]) > 0 {
				scelti = append(scelti, id)
			}
		}
	}
	sort.Strings(scelti)
	indice := map[string]int{}
	g := Grafo{Nodi: make([]NodoGrafo, len(scelti)), Archi: [][2]int{}}
	for i, id := range scelti {
		indice[id] = i
		n := v.note[id]
		g.Nodi[i] = NodoGrafo{ID: id, Titolo: n.Titolo, Centro: id == centro}
		if len(n.Tag) > 0 {
			g.Nodi[i].Tag = n.Tag[0]
		}
	}
	for i, id := range scelti {
		for y := range vicini[id] {
			if j, ok := indice[y]; ok && i < j {
				g.Archi = append(g.Archi, [2]int{i, j})
			}
		}
	}
	v.mu.RUnlock()
	sort.Slice(g.Archi, func(a, b int) bool {
		if g.Archi[a][0] != g.Archi[b][0] {
			return g.Archi[a][0] < g.Archi[b][0]
		}
		return g.Archi[a][1] < g.Archi[b][1]
	})
	for _, e := range g.Archi {
		g.Nodi[e[0]].Grado++
		g.Nodi[e[1]].Grado++
	}

	// posizioni di partenza: quelle dell'ultima volta, se ci sono
	v.posMu.Lock()
	if v.pos == nil {
		v.pos = map[string][2]float64{}
	}
	note := 0
	r := math.Sqrt(float64(len(g.Nodi))) * kGrafo * 0.6
	for i := range g.Nodi {
		if p, ok := v.pos[g.Nodi[i].ID]; ok && centro == "" {
			g.Nodi[i].X, g.Nodi[i].Y = p[0], p[1]
			note++
		} else {
			g.Nodi[i].X, g.Nodi[i].Y = hashPos(g.Nodi[i].ID, r)
		}
	}
	v.posMu.Unlock()
	giri := 300
	if len(g.Nodi) > 1000 {
		giri = 160 // vault grandi: meno giri (bastano a sciogliere i nodi)
	}
	if note > len(g.Nodi)*9/10 {
		giri = 60 // quasi tutto già disposto: un ritocco
	}
	disponi(&g, giri, centro != "")
	if centro == "" && tag == "" {
		v.posMu.Lock()
		for _, n := range g.Nodi {
			v.pos[n.ID] = [2]float64{n.X, n.Y}
		}
		v.posMu.Unlock()
	}
	return g
}

// disponi: Fruchterman-Reingold; repulsioni solo tra nodi vicini (griglia
// di lato 2k), attrazione lungo gli archi, un poco di gravità verso il
// centro (tiene insieme le isole). Con "fisso" il nodo centrale sta in 0,0.
func disponi(g *Grafo, giri int, fisso bool) {
	n := len(g.Nodi)
	if n == 0 {
		return
	}
	k := kGrafo
	dx := make([]float64, n)
	dy := make([]float64, n)
	t0 := k * 2
	if giri < 100 {
		t0 = k * 0.4
	}
	cella := 2 * k
	type chiave struct{ x, y int }
	griglia := map[chiave][]int{}
	for it := 0; it < giri; it++ {
		t := t0 * (1 - float64(it)/float64(giri))
		for i := range dx {
			dx[i], dy[i] = 0, 0
		}
		for c, l := range griglia {
			griglia[c] = l[:0]
		}
		for i, nd := range g.Nodi {
			c := chiave{int(math.Floor(nd.X / cella)), int(math.Floor(nd.Y / cella))}
			griglia[c] = append(griglia[c], i)
		}
		for i, nd := range g.Nodi {
			cx, cy := int(math.Floor(nd.X/cella)), int(math.Floor(nd.Y/cella))
			for ox := -1; ox <= 1; ox++ {
				for oy := -1; oy <= 1; oy++ {
					for _, j := range griglia[chiave{cx + ox, cy + oy}] {
						if j <= i {
							continue
						}
						ddx := nd.X - g.Nodi[j].X
						ddy := nd.Y - g.Nodi[j].Y
						d2 := ddx*ddx + ddy*ddy
						if d2 < 0.01 {
							// sovrapposti: una spinta deterministica
							ddx, ddy, d2 = float64(i-j)*0.1, 0.1, 0.02+float64((i-j)*(i-j))*0.01
						}
						if d2 > cella*cella {
							continue
						}
						f := k * k / d2
						dx[i] += ddx * f
						dy[i] += ddy * f
						dx[j] -= ddx * f
						dy[j] -= ddy * f
					}
				}
			}
		}
		for _, e := range g.Archi {
			a, b := &g.Nodi[e[0]], &g.Nodi[e[1]]
			ddx, ddy := a.X-b.X, a.Y-b.Y
			d := math.Sqrt(ddx*ddx + ddy*ddy)
			if d < 0.01 {
				continue
			}
			f := d / k
			dx[e[0]] -= ddx * f
			dy[e[0]] -= ddy * f
			dx[e[1]] += ddx * f
			dy[e[1]] += ddy * f
		}
		for i := range g.Nodi {
			nd := &g.Nodi[i]
			if fisso && nd.Centro {
				nd.X, nd.Y = 0, 0
				continue
			}
			dx[i] -= nd.X * 0.03
			dy[i] -= nd.Y * 0.03
			d := math.Sqrt(dx[i]*dx[i] + dy[i]*dy[i])
			if d > 0 {
				m := math.Min(d, t) / d
				nd.X += dx[i] * m
				nd.Y += dy[i] * m
			}
		}
	}
	for i := range g.Nodi {
		g.Nodi[i].X = math.Round(g.Nodi[i].X*10) / 10
		g.Nodi[i].Y = math.Round(g.Nodi[i].Y*10) / 10
	}
}
