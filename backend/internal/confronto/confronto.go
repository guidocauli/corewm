// Package confronto: le differenze fra due testi, per Core:Edit.
//
// Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Le righe si allineano prima su quelle che compaiono una volta sola nei due
// testi (come «git diff --patience»: i blocchi spostati non si mescolano) e,
// fra l'una e l'altra, con l'algoritmo di Myers. Dentro un blocco cambiato
// si accoppiano le righe che si somigliano e si dice quali parole cambiano.
// Righe da 0, posizioni in una riga in unità UTF-16 (come il campo di testo).
package confronto

import (
	"sort"
	"strings"
	"unicode"
	"unicode/utf8"
)

// Opzioni del confronto.
type Opzioni struct {
	Spazi     bool `json:"ignore_space"` // non contano gli spazi a inizio e fine, e quanti
	Maiuscole bool `json:"ignore_case"`  // non contano maiuscole e minuscole
	Vuote     bool `json:"ignore_blank"` // non contano le righe vuote in più
}

// Blocco: le righe [A0,A1) del primo e [B0,B1) del secondo sono diverse.
type Blocco struct {
	A0     int      `json:"a0"`
	A1     int      `json:"a1"`
	B0     int      `json:"b0"`
	B1     int      `json:"b1"`
	Coppie []Coppia `json:"pairs,omitempty"`
}

// Coppia di righe simili dentro un blocco, con i pezzi che cambiano.
type Coppia struct {
	A    int      `json:"a"`
	B    int      `json:"b"`
	InA  [][2]int `json:"in_a"`
	InB  [][2]int `json:"in_b"`
	peso float64
}

// Confronta due testi: i blocchi diversi, in ordine.
func Confronta(a, b string, o Opzioni) []Blocco {
	ra, rb := strings.Split(a, "\n"), strings.Split(b, "\n")
	ids := map[string]int{}
	numeri := func(l []string) []int {
		out := make([]int, len(l))
		for i, r := range l {
			k := o.norma(r)
			n, ok := ids[k]
			if !ok {
				n = len(ids)
				ids[k] = n
			}
			out[i] = n
		}
		return out
	}
	out := []Blocco{}
	for _, d := range Diverse(numeri(ra), numeri(rb)) {
		if o.Vuote && vuote(ra[d.A0:d.A1]) && vuote(rb[d.B0:d.B1]) {
			continue
		}
		bl := Blocco{A0: d.A0, A1: d.A1, B0: d.B0, B1: d.B1}
		if d.A1 > d.A0 && d.B1 > d.B0 {
			bl.Coppie = accoppia(ra[d.A0:d.A1], rb[d.B0:d.B1], o)
			for i := range bl.Coppie {
				bl.Coppie[i].A += d.A0
				bl.Coppie[i].B += d.B0
			}
		}
		out = append(out, bl)
	}
	return out
}

func vuote(l []string) bool {
	for _, r := range l {
		if strings.TrimSpace(r) != "" {
			return false
		}
	}
	return true
}

func (o Opzioni) norma(r string) string {
	if o.Spazi {
		r = strings.Join(strings.Fields(r), " ")
	}
	if o.Maiuscole {
		r = strings.ToLower(r)
	}
	return r
}

// --- sequenze ----------------------------------------------------------------

// Tratto: [A0,A1) e [B0,B1) sono diversi.
type Tratto struct{ A0, A1, B0, B1 int }

// Diverse: i tratti diversi fra due sequenze, in ordine e mai attaccati.
func Diverse(a, b []int) []Tratto {
	s := &sequenze{a: a, b: b}
	s.dividi(0, len(a), 0, len(b))
	// i tratti che si toccano sono uno
	out := s.out[:0]
	for _, t := range s.out {
		if n := len(out); n > 0 && out[n-1].A1 == t.A0 && out[n-1].B1 == t.B0 {
			out[n-1].A1, out[n-1].B1 = t.A1, t.B1
			continue
		}
		out = append(out, t)
	}
	return out
}

type sequenze struct {
	a, b []int
	out  []Tratto
}

// oltre tante modifiche il tratto si dà per diverso tutto: due testi che non
// hanno niente in comune non devono costare tempo e memoria al quadrato
const massimoMyers = 1500

func (s *sequenze) metti(a0, a1, b0, b1 int) {
	if a1 > a0 || b1 > b0 {
		s.out = append(s.out, Tratto{a0, a1, b0, b1})
	}
}

func (s *sequenze) dividi(a0, a1, b0, b1 int) {
	for a0 < a1 && b0 < b1 && s.a[a0] == s.b[b0] {
		a0, b0 = a0+1, b0+1
	}
	for a0 < a1 && b0 < b1 && s.a[a1-1] == s.b[b1-1] {
		a1, b1 = a1-1, b1-1
	}
	if a0 == a1 || b0 == b1 {
		s.metti(a0, a1, b0, b1)
		return
	}
	punti := s.unici(a0, a1, b0, b1)
	if len(punti) == 0 {
		s.myers(a0, a1, b0, b1)
		return
	}
	for _, p := range punti {
		if p[0] < a0 || p[1] < b0 {
			continue // già preso da un'estensione
		}
		s.dividi(a0, p[0], b0, p[1])
		a0, b0 = p[0]+1, p[1]+1
	}
	s.dividi(a0, a1, b0, b1)
}

// unici: gli elementi che ci sono una volta sola di qua e di là, nella
// sottosequenza crescente più lunga
func (s *sequenze) unici(a0, a1, b0, b1 int) [][2]int {
	type c struct{ na, nb, ia, ib int }
	m := map[int]*c{}
	for i := a0; i < a1; i++ {
		if x := m[s.a[i]]; x != nil {
			x.na++
		} else {
			m[s.a[i]] = &c{na: 1, ia: i}
		}
	}
	for i := b0; i < b1; i++ {
		if x := m[s.b[i]]; x != nil {
			x.nb++
			x.ib = i
		}
	}
	var l [][2]int
	for i := a0; i < a1; i++ {
		if x := m[s.a[i]]; x.na == 1 && x.nb == 1 {
			l = append(l, [2]int{i, x.ib})
		}
	}
	if len(l) == 0 {
		return nil
	}
	prima := make([]int, len(l))
	var cime []int // per ogni lunghezza, l'indice con la b più piccola
	for i, p := range l {
		k := sort.Search(len(cime), func(k int) bool { return l[cime[k]][1] >= p[1] })
		prima[i] = -1
		if k > 0 {
			prima[i] = cime[k-1]
		}
		if k == len(cime) {
			cime = append(cime, i)
		} else {
			cime[k] = i
		}
	}
	out := make([][2]int, len(cime))
	for i, k := len(cime)-1, cime[len(cime)-1]; i >= 0; i, k = i-1, prima[k] {
		out[i] = l[k]
	}
	return out
}

func (s *sequenze) myers(a0, a1, b0, b1 int) {
	a, b := s.a[a0:a1], s.b[b0:b1]
	n, m := len(a), len(b)
	max := min(n+m, massimoMyers)
	v := make([]int32, 2*max+2)
	var tracce [][]int32
	trovato := -1
	for d := 0; d <= max && trovato < 0; d++ {
		for k := -d; k <= d; k += 2 {
			var x int
			if k == -d || k != d && v[max+k-1] < v[max+k+1] {
				x = int(v[max+k+1])
			} else {
				x = int(v[max+k-1]) + 1
			}
			y := x - k
			for x < n && y >= 0 && y < m && a[x] == b[y] {
				x, y = x+1, y+1
			}
			v[max+k] = int32(x)
			if x >= n && y >= m {
				trovato = d
				break
			}
		}
		// solo le diagonali toccate
		tracce = append(tracce, append([]int32(nil), v[max-d:max+d+1]...))
	}
	if trovato < 0 {
		s.metti(a0, a1, b0, b1)
		return
	}
	// all'indietro: i passi uguali
	var uguali [][3]int // da x, da y, quanti
	x, y := n, m
	for d := trovato; d > 0; d-- {
		p := tracce[d-1] // diagonali da -(d-1) a d-1
		val := func(k int) int {
			if k < -(d-1) || k > d-1 {
				return -1
			}
			return int(p[k+d-1])
		}
		k := x - y
		pk := k - 1
		if k == -d || k != d && val(k-1) < val(k+1) {
			pk = k + 1
		}
		px := val(pk)
		py := px - pk
		// la diagonale dopo il passo
		ix, iy := px, py+1
		if pk == k-1 {
			ix, iy = px+1, py
		}
		if x > ix {
			uguali = append(uguali, [3]int{ix, iy, x - ix})
		}
		x, y = px, py
	}
	if x > 0 {
		uguali = append(uguali, [3]int{0, 0, x})
	}
	qa, qb := 0, 0
	for i := len(uguali) - 1; i >= 0; i-- {
		u := uguali[i]
		s.metti(a0+qa, a0+u[0], b0+qb, b0+u[1])
		qa, qb = u[0]+u[2], u[1]+u[2]
	}
	s.metti(a0+qa, a1, b0+qb, b1)
}

// --- dentro le righe ------------------------------------------------------------

type parola struct {
	testo  string
	da, a  int // UTF-16
	spazio bool
}

// parole: lettere e cifre insieme, spazi insieme, i segni uno per uno
func parole(r string) []parola {
	var out []parola
	pos := 0
	genere := func(c rune) int {
		switch {
		case unicode.IsLetter(c) || unicode.IsDigit(c) || c == '_':
			return 1
		case unicode.IsSpace(c):
			return 2
		}
		return 3
	}
	for i := 0; i < len(r); {
		c, n := utf8.DecodeRuneInString(r[i:])
		g := genere(c)
		j, u := i+n, largo(c)
		for g != 3 && j < len(r) {
			c2, n2 := utf8.DecodeRuneInString(r[j:])
			if genere(c2) != g {
				break
			}
			j, u = j+n2, u+largo(c2)
		}
		out = append(out, parola{r[i:j], pos, pos + u, g == 2})
		i, pos = j, pos+u
	}
	return out
}

func largo(c rune) int {
	if c > 0xFFFF {
		return 2
	}
	return 1
}

// righe più lunghe di così si segnano per intero
const massimaRiga = 4000

// confronta due righe: i pezzi che cambiano e quanto si somigliano (0-1)
func dentro(a, b string, o Opzioni) Coppia {
	if len(a) > massimaRiga || len(b) > massimaRiga {
		return Coppia{}
	}
	pa, pb := parole(a), parole(b)
	ids := map[string]int{}
	num := func(l []parola) []int {
		out := make([]int, len(l))
		for i, p := range l {
			k := p.testo
			if p.spazio && o.Spazi {
				k = " "
			}
			if o.Maiuscole {
				k = strings.ToLower(k)
			}
			n, ok := ids[k]
			if !ok {
				n = len(ids)
				ids[k] = n
			}
			out[i] = n
		}
		return out
	}
	c := Coppia{InA: [][2]int{}, InB: [][2]int{}}
	diverseA, diverseB, totA, totB := 0, 0, 0, 0
	conta := func(l []parola) (n int) {
		for _, p := range l {
			if !p.spazio {
				n += p.a - p.da
			}
		}
		return
	}
	totA, totB = conta(pa), conta(pb)
	for _, t := range Diverse(num(pa), num(pb)) {
		if t.A1 > t.A0 {
			c.InA = append(c.InA, [2]int{pa[t.A0].da, pa[t.A1-1].a})
			diverseA += conta(pa[t.A0:t.A1])
		}
		if t.B1 > t.B0 {
			c.InB = append(c.InB, [2]int{pb[t.B0].da, pb[t.B1-1].a})
			diverseB += conta(pb[t.B0:t.B1])
		}
	}
	if totA+totB > 0 {
		c.peso = 1 - float64(diverseA+diverseB)/float64(totA+totB)
	}
	return c
}

// sotto questa somiglianza due righe non sono la stessa riga cambiata
const simile = 0.35

// accoppia le righe simili, nell'ordine (programmazione dinamica nei blocchi
// piccoli; negli altri la prima con la prima, la seconda con la seconda…)
func accoppia(a, b []string, o Opzioni) []Coppia {
	n, m := len(a), len(b)
	var out []Coppia
	if n*m > 900 {
		for i := 0; i < min(n, m, 2000); i++ {
			if c := dentro(a[i], b[i], o); c.peso >= simile {
				c.A, c.B = i, i
				out = append(out, c)
			}
		}
		return out
	}
	c := make([]Coppia, n*m)
	v := make([]float64, (n+1)*(m+1))
	at := func(i, j int) *float64 { return &v[i*(m+1)+j] }
	for i := n - 1; i >= 0; i-- {
		for j := m - 1; j >= 0; j-- {
			x := dentro(a[i], b[j], o)
			c[i*m+j] = x
			w := max(*at(i+1, j), *at(i, j+1))
			if x.peso >= simile {
				w = max(w, *at(i+1, j+1)+x.peso)
			}
			*at(i, j) = w
		}
	}
	for i, j := 0, 0; i < n && j < m; {
		x := c[i*m+j]
		switch {
		case x.peso >= simile && *at(i, j) == *at(i+1, j+1)+x.peso:
			x.A, x.B = i, j
			out = append(out, x)
			i, j = i+1, j+1
		case *at(i, j) == *at(i+1, j):
			i++
		default:
			j++
		}
	}
	return out
}
