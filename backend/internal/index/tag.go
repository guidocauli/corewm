// tag.go — Core:Index — Guido Cauli <guido.cauli@gmail.com>
//
// Tag e argomenti estratti in automatico, in locale e senza modelli:
//   - parole: conteggio per chiave (singolare e plurale insieme), con più
//     peso a titolo, intestazioni e nome del file;
//   - tag: le parole con il TF-IDF più alto (la frequenza nei documenti
//     viene dall'indice FTS5, così le parole comuni a tutto non lo diventano);
//   - argomenti: frasi chiave di 2-3 parole che tornano più volte (stile
//     RAKE), le parole chiave dichiarate nei metadati e il linguaggio dei
//     sorgenti.

package index

import (
	"math"
	"path/filepath"
	"sort"
	"strings"
)

// Conteggio di una parola in un documento.
type Conteggio struct {
	Forma  string  `json:"word"`  // come compare (la forma più frequente)
	Norm   string  `json:"-"`     // senza accenti, per la frequenza nell'indice
	Chiave string  `json:"-"`     // senza desinenza
	N      int     `json:"count"` // volte nel testo
	Peso   float64 `json:"-"`     // N più i punti di titolo, intestazioni e nome
}

// Analisi di un documento.
type Analisi struct {
	Lingua    string
	Parole    []Conteggio // le più pesanti (MaxParole)
	Argomenti []string
	Totale    int      // parole nel testo
	Termini   []string // parole distinte (normalizzate), per la frequenza nei documenti
}

// quante parole si tengono per documento (per i tag e per «parole più usate»)
const MaxParole = 60

// Analizza conta le parole e cerca gli argomenti di un contenuto.
func Analizza(c Contenuto, nome string) Analisi {
	testo := c.Testo
	if c.Formato == "code" {
		// sorgenti: parole e tag dai commenti, se dicono abbastanza
		if com := Commenti(testo, nome); len(dividi(com, 40)) >= 40 {
			testo = com
		}
	}
	p := dividi(testo, 400000)
	a := Analisi{Totale: len(p), Lingua: riconosciLingua(p)}
	vuote := vuotePer(a.Lingua)
	type voce struct {
		forme map[string]int
		norm  map[string]int
		n     int
		peso  float64
	}
	conti := map[string]*voce{}
	conta := func(w parola, peso float64, testo bool) {
		if !utile(w, vuote) {
			return
		}
		k := chiave(w.norm, a.Lingua)
		v := conti[k]
		if v == nil {
			v = &voce{forme: map[string]int{}, norm: map[string]int{}}
			conti[k] = v
		}
		v.forme[w.forma]++
		v.norm[w.norm]++
		if testo {
			v.n++
		}
		v.peso += peso
	}
	distinte := map[string]bool{}
	for _, w := range p {
		conta(w, 1, true)
		distinte[w.norm] = true
	}
	for _, x := range []string{c.Titolo, strings.TrimSuffix(nome, filepath.Ext(nome))} {
		for _, w := range dividi(x, 200) {
			distinte[w.norm] = true
		}
	}
	for w := range distinte {
		a.Termini = append(a.Termini, w)
	}
	for _, w := range dividi(c.Titolo, 200) {
		conta(w, 5, false)
	}
	for _, h := range c.Titoli {
		for _, w := range dividi(h, 100) {
			conta(w, 2, false)
		}
	}
	base := strings.TrimSuffix(nome, filepath.Ext(nome))
	for _, w := range dividi(base, 50) {
		conta(w, 3, false)
	}
	for k, v := range conti {
		a.Parole = append(a.Parole, Conteggio{Forma: piuFrequente(v.forme), Norm: piuFrequente(v.norm), Chiave: k, N: v.n, Peso: v.peso})
	}
	sort.Slice(a.Parole, func(i, j int) bool {
		if a.Parole[i].Peso != a.Parole[j].Peso {
			return a.Parole[i].Peso > a.Parole[j].Peso
		}
		return a.Parole[i].Forma < a.Parole[j].Forma
	})
	if len(a.Parole) > MaxParole {
		a.Parole = a.Parole[:MaxParole]
	}
	// argomenti: parole chiave dei metadati, linguaggio, frasi
	visti := map[string]bool{}
	aggiungi := func(s string) {
		s = strings.TrimSpace(strings.ToLower(s))
		if s != "" && !visti[senzaAccenti(s)] {
			visti[senzaAccenti(s)] = true
			a.Argomenti = append(a.Argomenti, s)
		}
	}
	for _, k := range c.Chiavi {
		aggiungi(k)
	}
	if l := linguaggi[strings.ToLower(filepath.Ext(nome))]; l != "" {
		aggiungi(l)
	}
	if c.Formato != "code" {
		for _, f := range frasi(p, c, a.Lingua, vuote, 6) {
			aggiungi(f)
		}
	}
	if len(a.Argomenti) > 10 {
		a.Argomenti = a.Argomenti[:10]
	}
	return a
}

func piuFrequente(m map[string]int) string {
	meglio, n := "", -1
	for k, v := range m {
		if v > n || (v == n && k < meglio) {
			meglio, n = k, v
		}
	}
	return meglio
}

// frasi chiave: sequenze di 2-3 parole utili, senza punteggiatura in mezzo,
// che tornano almeno due volte (o stanno nel titolo). p: le parole del testo.
func frasi(p []parola, c Contenuto, lingua string, vuote map[string]bool, max int) []string {
	type voce struct {
		forme map[string]int
		n     int
		parti int
	}
	conti := map[string]*voce{}
	scorri := func(ws []parola, peso int) {
		corsa := []parola{}
		chiudi := func() {
			for n := 2; n <= 3; n++ {
				for i := 0; i+n <= len(corsa); i++ {
					g := corsa[i : i+n]
					var k, f []string
					for _, w := range g {
						k = append(k, chiave(w.norm, lingua))
						f = append(f, w.forma)
					}
					kk := strings.Join(k, " ")
					v := conti[kk]
					if v == nil {
						v = &voce{forme: map[string]int{}, parti: n}
						conti[kk] = v
					}
					v.forme[strings.Join(f, " ")]++
					v.n += peso
				}
			}
			corsa = corsa[:0]
		}
		for _, w := range ws {
			if w.rompe {
				chiudi()
			}
			if utile(w, vuote) {
				corsa = append(corsa, w)
			} else {
				chiudi()
			}
		}
		chiudi()
	}
	// le prime 200.000 parole bastano per gli argomenti
	if len(p) > 200000 {
		p = p[:200000]
	}
	scorri(p, 1)
	scorri(dividi(c.Titolo, 200), 2)
	for _, h := range c.Titoli {
		scorri(dividi(h, 100), 2)
	}
	type cand struct {
		testo string
		k     string
		score float64
		parti int
	}
	var l []cand
	for k, v := range conti {
		if v.n < 2 {
			continue
		}
		l = append(l, cand{piuFrequente(v.forme), k, float64(v.n) * math.Sqrt(float64(v.parti)), v.parti})
	}
	sort.Slice(l, func(i, j int) bool {
		if l[i].score != l[j].score {
			return l[i].score > l[j].score
		}
		return l[i].testo < l[j].testo
	})
	// una frase di 2 parole contenuta in una di 3 già scelta non serve
	var out []string
	var scelte []string
	for _, x := range l {
		dentro := false
		for _, s := range scelte {
			if strings.Contains(s, x.k) || strings.Contains(x.k, s) {
				dentro = true
				break
			}
		}
		if dentro {
			continue
		}
		scelte = append(scelte, x.k)
		out = append(out, x.testo)
		if len(out) >= max {
			break
		}
	}
	return out
}

// Scegli i tag tra le parole di un documento: TF-IDF con la frequenza nei
// documenti dell'indice (df) su n documenti.
func ScegliTag(parole []Conteggio, n int, df func(norm string) int, max int) []string {
	type cand struct {
		forma string
		score float64
	}
	var l []cand
	for _, p := range parole {
		if p.Peso < 2 {
			continue
		}
		d := df(p.Norm)
		// in più della metà dei documenti: non distingue niente
		if n >= 20 && float64(d) > 0.5*float64(n) {
			continue
		}
		idf := math.Log(float64(n+1) / float64(d+1))
		if n < 5 {
			idf = 1 // indice troppo piccolo per pesare le parole
		}
		l = append(l, cand{p.Forma, math.Log1p(p.Peso) * (0.5 + idf)})
	}
	sort.SliceStable(l, func(i, j int) bool { return l[i].score > l[j].score })
	var out []string
	for _, c := range l {
		out = append(out, c.forma)
		if len(out) >= max {
			break
		}
	}
	return out
}
