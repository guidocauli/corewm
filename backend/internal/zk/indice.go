// Core:Zettel — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// L'indice del vault: tutte le note, i collegamenti risolti, i backlink,
// i tag. Si aggiorna rileggendo solo i file cambiati (data e misura).

package zk

import (
	"io/fs"
	"os"
	"path"
	"path/filepath"
	"sort"
	"strings"
	"sync"
	"unicode"
	"unicode/utf8"

	"corewm/internal/i18n"
)

// Vault: la cartella delle note e il suo indice
type Vault struct {
	Dir string
	// stile dei nomi dei nuovi file: "title" (Obsidian) o "slug" (zettelnote)
	StileNomi string

	mu       sync.RWMutex
	note     map[string]*Nota
	perNome  map[string][]string // nome del file minuscolo → ID
	perTit   map[string][]string // titolo minuscolo → ID
	perAlias map[string][]string
	entrata  map[string][]string // ID → note che lo collegano (una volta per nota)
	versione int                 // cresce a ogni cambiamento

	aggMu sync.Mutex // un aggiornamento alla volta (app e osservatore)

	// posizioni dei nodi del grafo (restano da un calcolo all'altro)
	posMu sync.Mutex
	pos   map[string][2]float64
	grafi map[string]Grafo // gli ultimi grafi calcolati (per versione)
}

// Apri: un vault (la cartella deve esistere; si crea se manca)
func Apri(dir string) (*Vault, error) {
	if dir == "" {
		return nil, i18n.Errorf("no notes folder")
	}
	abs, err := filepath.Abs(dir)
	if err != nil {
		return nil, err
	}
	if err := os.MkdirAll(abs, 0o755); err != nil {
		return nil, err
	}
	v := &Vault{Dir: abs, StileNomi: "title", note: map[string]*Nota{}}
	if _, err := v.Aggiorna(); err != nil {
		return nil, err
	}
	return v, nil
}

// cartelle e file che non sono note: nascosti (.obsidian, .git, .trash)
func nascosto(nome string) bool {
	return strings.HasPrefix(nome, ".") || strings.HasPrefix(nome, "_resources")
}

// ID dal percorso relativo
func idDi(rel string) string {
	rel = filepath.ToSlash(rel)
	return strings.TrimSuffix(rel, path.Ext(rel))
}

func eNota(nome string) bool {
	e := strings.ToLower(filepath.Ext(nome))
	return e == ".md" || e == ".markdown"
}

// Aggiorna: rilegge i file nuovi o cambiati, toglie quelli spariti.
// Restituisce gli ID cambiati (anche tolti).
func (v *Vault) Aggiorna() ([]string, error) {
	v.aggMu.Lock()
	defer v.aggMu.Unlock()
	visti := map[string]bool{}
	var cambiati []string
	nuove := map[string]*Nota{}
	v.mu.RLock()
	vecchie := v.note
	v.mu.RUnlock()
	err := filepath.WalkDir(v.Dir, func(p string, d fs.DirEntry, err error) error {
		if err != nil {
			if p == v.Dir {
				return err
			}
			return nil
		}
		if p != v.Dir && nascosto(d.Name()) {
			if d.IsDir() {
				return filepath.SkipDir
			}
			return nil
		}
		if d.IsDir() || !eNota(d.Name()) {
			return nil
		}
		info, err := d.Info()
		if err != nil || !info.Mode().IsRegular() {
			return nil
		}
		rel, _ := filepath.Rel(v.Dir, p)
		id := idDi(rel)
		if visti[id] { // nota.md e nota.markdown: vince la prima
			return nil
		}
		visti[id] = true
		if n := vecchie[id]; n != nil && n.Modifica == info.ModTime().UnixNano() && n.Byte == info.Size() && n.Percorso == p {
			nuove[id] = n
			return nil
		}
		b, err := os.ReadFile(p)
		if err != nil {
			return nil
		}
		n, _ := Analizza(id, string(b))
		n.Percorso = p
		n.Modifica = info.ModTime().UnixNano()
		n.Byte = info.Size()
		nuove[id] = n
		cambiati = append(cambiati, id)
		return nil
	})
	if err != nil {
		return nil, err
	}
	for id := range vecchie {
		if !visti[id] {
			cambiati = append(cambiati, id)
		}
	}
	if len(cambiati) == 0 && vecchie != nil && len(vecchie) == len(nuove) {
		return nil, nil
	}
	v.mu.Lock()
	v.note = nuove
	v.ricostruisci()
	v.mu.Unlock()
	sort.Strings(cambiati)
	return cambiati, nil
}

// aggiornaUna: dopo una scrittura fatta da qui (senza rileggere tutto)
func (v *Vault) aggiornaUna(id, p, testo string) {
	v.aggMu.Lock()
	defer v.aggMu.Unlock()
	info, err := os.Stat(p)
	n, _ := Analizza(id, testo)
	n.Percorso = p
	if err == nil {
		n.Modifica = info.ModTime().UnixNano()
		n.Byte = info.Size()
	}
	v.mu.Lock()
	nuove := make(map[string]*Nota, len(v.note)+1)
	for k, x := range v.note {
		nuove[k] = x
	}
	nuove[id] = n
	v.note = nuove
	v.ricostruisci()
	v.mu.Unlock()
}

func (v *Vault) togliUna(id string) {
	v.aggMu.Lock()
	defer v.aggMu.Unlock()
	v.mu.Lock()
	nuove := make(map[string]*Nota, len(v.note))
	for k, x := range v.note {
		if k != id {
			nuove[k] = x
		}
	}
	v.note = nuove
	v.ricostruisci()
	v.mu.Unlock()
}

// ricostruisci: tabelle dei nomi, risoluzione dei link, backlink (con il lucchetto)
func (v *Vault) ricostruisci() {
	v.versione++
	v.perNome = map[string][]string{}
	v.perTit = map[string][]string{}
	v.perAlias = map[string][]string{}
	for id, n := range v.note {
		k := strings.ToLower(n.Nome())
		v.perNome[k] = append(v.perNome[k], id)
		t := strings.ToLower(n.Titolo)
		v.perTit[t] = append(v.perTit[t], id)
		for _, a := range n.Alias {
			a = strings.ToLower(a)
			v.perAlias[a] = append(v.perAlias[a], id)
		}
	}
	for _, m := range []map[string][]string{v.perNome, v.perTit, v.perAlias} {
		for _, l := range m {
			sort.Strings(l)
		}
	}
	v.entrata = map[string][]string{}
	for id, n := range v.note {
		visti := map[string]bool{}
		for i := range n.Link {
			n.Link[i].Risolto = v.risolvi(id, n.Link[i])
			r := n.Link[i].Risolto
			if r != "" && r != id && !visti[r] {
				visti[r] = true
				v.entrata[r] = append(v.entrata[r], id)
			}
		}
	}
	for _, l := range v.entrata {
		sort.Strings(l)
	}
}

// vicina: fra più note con lo stesso nome, quella nella cartella della
// nota di partenza, poi quella col percorso più corto (come Obsidian)
func vicina(da string, l []string) string {
	if len(l) == 0 {
		return ""
	}
	dir := path.Dir(da)
	best := l[0]
	for _, x := range l {
		if path.Dir(x) == dir {
			return x
		}
		if strings.Count(x, "/") < strings.Count(best, "/") {
			best = x
		}
	}
	return best
}

// risolvi: l'ID della nota collegata, o "" (con il lucchetto)
func (v *Vault) risolvi(da string, c Collegamento) string {
	b := c.Bersaglio
	if b == "" {
		return da // [[#Sezione]]: la nota stessa
	}
	if c.Markdown {
		p := b
		if !strings.HasPrefix(p, "/") {
			p = path.Join(path.Dir(da), p)
		}
		p = strings.TrimPrefix(path.Clean(p), "/")
		id := idDi(p)
		if _, ok := v.note[id]; ok {
			return id
		}
		for k := range v.note {
			if strings.EqualFold(k, id) {
				return k
			}
		}
		return ""
	}
	return v.risolviNome(da, b)
}

func (v *Vault) risolviNome(da, b string) string {
	b = strings.TrimSpace(b)
	low := strings.ToLower(b)
	low = strings.TrimSuffix(strings.TrimSuffix(low, ".md"), ".markdown")
	if strings.Contains(low, "/") {
		low = strings.TrimPrefix(low, "/")
		for id := range v.note {
			if strings.ToLower(id) == low {
				return id
			}
		}
		// percorso relativo alla nota (../altra)
		rel := strings.ToLower(path.Clean(path.Join(path.Dir(da), low)))
		for id := range v.note {
			if strings.ToLower(id) == rel {
				return id
			}
		}
		// basta la fine del percorso
		for id := range v.note {
			if strings.HasSuffix(strings.ToLower(id), "/"+low) {
				return id
			}
		}
		return ""
	}
	if l := v.perNome[low]; len(l) > 0 {
		return vicina(da, l)
	}
	if l := v.perTit[strings.ToLower(b)]; len(l) > 0 {
		return vicina(da, l)
	}
	if l := v.perAlias[strings.ToLower(b)]; len(l) > 0 {
		return vicina(da, l)
	}
	return ""
}

// Risolvi: per chi chiama da fuori (testo di un [[link]] scritto in una nota)
func (v *Vault) Risolvi(da, bersaglio string) string {
	v.mu.RLock()
	defer v.mu.RUnlock()
	if i := strings.IndexAny(bersaglio, "#^"); i >= 0 {
		bersaglio = bersaglio[:i]
	}
	if strings.TrimSpace(bersaglio) == "" {
		return ""
	}
	return v.risolviNome(da, bersaglio)
}

// Versione: cresce a ogni cambiamento dell'indice
func (v *Vault) Versione() int {
	v.mu.RLock()
	defer v.mu.RUnlock()
	return v.versione
}

// Voce: una nota nell'elenco (con i conteggi dei collegamenti)
type Voce struct {
	*Nota
	Uscita  int `json:"links"`
	Entrata int `json:"backlinks"`
	Rotti   int `json:"broken,omitempty"`
}

// Elenco: tutte le note (per titolo)
func (v *Vault) Elenco() []Voce {
	v.mu.RLock()
	defer v.mu.RUnlock()
	out := make([]Voce, 0, len(v.note))
	for id, n := range v.note {
		u, r := 0, 0
		visti := map[string]bool{}
		for _, c := range n.Link {
			if c.Risolto == "" {
				r++
			} else if c.Risolto != id && !visti[c.Risolto] {
				visti[c.Risolto] = true
				u++
			}
		}
		out = append(out, Voce{Nota: n, Uscita: u, Entrata: len(v.entrata[id]), Rotti: r})
	}
	sort.Slice(out, func(i, j int) bool {
		a, b := strings.ToLower(out[i].Titolo), strings.ToLower(out[j].Titolo)
		if a != b {
			return a < b
		}
		return out[i].ID < out[j].ID
	})
	return out
}

// Nota per ID (copia dei dati, senza testo)
func (v *Vault) Nota(id string) *Nota {
	v.mu.RLock()
	defer v.mu.RUnlock()
	return v.note[id]
}

// NomeLink: come scrivere [[...]] per arrivare a id da qualunque nota: il
// nome del file se è unico nel vault, altrimenti il percorso
func (v *Vault) NomeLink(id string) string {
	v.mu.RLock()
	defer v.mu.RUnlock()
	return v.nomeLink(id)
}

func (v *Vault) nomeLink(id string) string {
	nome := path.Base(id)
	if len(v.perNome[strings.ToLower(nome)]) <= 1 {
		return nome
	}
	return id
}

// --- tag ------------------------------------------------------------------

// Tag: un tag e quante note lo usano
type Tag struct {
	Nome string `json:"name"`
	Note int    `json:"count"`
}

func (v *Vault) Tags() []Tag {
	v.mu.RLock()
	defer v.mu.RUnlock()
	conta := map[string]int{}
	for _, n := range v.note {
		visti := map[string]bool{}
		for _, t := range n.Tag {
			// #a/b conta anche per #a (i tag annidati come in Obsidian)
			parti := strings.Split(t, "/")
			for i := range parti {
				k := strings.Join(parti[:i+1], "/")
				if !visti[k] {
					visti[k] = true
					conta[k]++
				}
			}
		}
	}
	out := make([]Tag, 0, len(conta))
	for k, c := range conta {
		out = append(out, Tag{k, c})
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Nome < out[j].Nome })
	return out
}

// HaTag: la nota ha il tag (o uno annidato sotto di lui)
func HaTag(n *Nota, t string) bool {
	t = strings.ToLower(strings.TrimPrefix(t, "#"))
	for _, x := range n.Tag {
		if x == t || strings.HasPrefix(x, t+"/") {
			return true
		}
	}
	return false
}

// --- collegamenti di una nota ---------------------------------------------------

// Uscente: un collegamento di una nota, con il titolo della nota collegata
type Uscente struct {
	Collegamento
	Titolo string `json:"title,omitempty"`
}

// Entrante: una nota che collega questa, con le righe del collegamento
type Entrante struct {
	ID     string `json:"id"`
	Titolo string `json:"title"`
	Righe  []Riga `json:"lines"`
}

// Riga: una riga di testo con la posizione di ciò che interessa
type Riga struct {
	N      int    `json:"line"`
	Testo  string `json:"text"`
	Da     int    `json:"from"` // in caratteri nel Testo
	A      int    `json:"to"`
	Offset int    `json:"offset,omitempty"` // in byte nel file
	Parola string `json:"term,omitempty"`
}

func (v *Vault) Uscenti(id string) []Uscente {
	v.mu.RLock()
	defer v.mu.RUnlock()
	n := v.note[id]
	if n == nil {
		return nil
	}
	out := make([]Uscente, 0, len(n.Link))
	for _, c := range n.Link {
		u := Uscente{Collegamento: c}
		if x := v.note[c.Risolto]; x != nil {
			u.Titolo = x.Titolo
		}
		out = append(out, u)
	}
	return out
}

// Entranti: le note che collegano id, con il contesto (le righe dei link)
func (v *Vault) Entranti(id string) []Entrante {
	v.mu.RLock()
	fonti := append([]string{}, v.entrata[id]...)
	note := map[string]*Nota{}
	for _, f := range fonti {
		note[f] = v.note[f]
	}
	v.mu.RUnlock()
	out := []Entrante{}
	for _, f := range fonti {
		n := note[f]
		if n == nil {
			continue
		}
		b, err := os.ReadFile(n.Percorso)
		if err != nil {
			continue
		}
		testo := string(b)
		e := Entrante{ID: f, Titolo: n.Titolo}
		// i link vanno riletti: il file può essere cambiato dopo l'indice
		nn, _ := Analizza(f, testo)
		v.mu.RLock()
		for _, c := range nn.Link {
			if v.risolvi(f, c) == id {
				e.Righe = append(e.Righe, rigaDi(testo, c.Inizio, c.Fine))
			}
		}
		v.mu.RUnlock()
		if len(e.Righe) > 0 {
			out = append(out, e)
		}
	}
	sort.Slice(out, func(i, j int) bool { return strings.ToLower(out[i].Titolo) < strings.ToLower(out[j].Titolo) })
	return out
}

// rigaDi: la riga che contiene [da, a), accorciata attorno al punto
func rigaDi(testo string, da, a int) Riga {
	ini := strings.LastIndexByte(testo[:da], '\n') + 1
	fin := strings.IndexByte(testo[da:], '\n')
	if fin < 0 {
		fin = len(testo)
	} else {
		fin += da
	}
	if a > fin {
		a = fin
	}
	r := Riga{N: 1 + strings.Count(testo[:da], "\n"), Offset: da}
	prima, dentro, dopo := testo[ini:da], testo[da:a], testo[a:fin]
	// al massimo 70 caratteri prima e 90 dopo
	if utf8.RuneCountInString(prima) > 70 {
		rs := []rune(prima)
		prima = "…" + string(rs[len(rs)-70:])
	}
	if utf8.RuneCountInString(dopo) > 90 {
		rs := []rune(dopo)
		dopo = string(rs[:90]) + "…"
	}
	prima = strings.TrimLeft(prima, " \t")
	r.Testo = prima + dentro + strings.TrimRight(dopo, " \t\r")
	r.Da = utf8.RuneCountInString(prima)
	r.A = r.Da + utf8.RuneCountInString(dentro)
	return r
}

// --- scoperta -----------------------------------------------------------------

// Menzione: una nota che nomina id senza collegarlo
type Menzione struct {
	ID     string `json:"id"`
	Titolo string `json:"title"`
	Righe  []Riga `json:"lines"`
}

// parole con cui si nomina una nota: titolo, nome del file, alias (≥ 3 caratteri)
func nomiDi(n *Nota) []string {
	var out []string
	visti := map[string]bool{}
	for _, s := range append([]string{n.Titolo, n.Nome()}, n.Alias...) {
		s = strings.TrimSpace(s)
		k := strings.ToLower(s)
		if utf8.RuneCountInString(s) < 3 || visti[k] {
			continue
		}
		visti[k] = true
		out = append(out, s)
	}
	// le più lunghe prima: "Teoria dei grafi" vince su "Grafi"
	sort.SliceStable(out, func(i, j int) bool { return len(out[i]) > len(out[j]) })
	return out
}

func confine(s string, i int, prima bool) bool {
	if prima {
		if i <= 0 {
			return true
		}
		r, _ := utf8.DecodeLastRuneInString(s[:i])
		return !(unicode.IsLetter(r) || unicode.IsDigit(r) || r == '_')
	}
	if i >= len(s) {
		return true
	}
	r, _ := utf8.DecodeRuneInString(s[i:])
	return !(unicode.IsLetter(r) || unicode.IsDigit(r) || r == '_')
}

// Menzioni: le note che nominano id (titolo, nome, alias) fuori dai
// collegamenti, dal codice e dal titolo (# Titolo)
func (v *Vault) Menzioni(id string, max int) []Menzione {
	v.mu.RLock()
	n := v.note[id]
	if n == nil {
		v.mu.RUnlock()
		return nil
	}
	nomi := nomiDi(n)
	var candidati []*Nota
	for k, x := range v.note {
		if k == id {
			continue
		}
		for _, s := range nomi {
			if strings.Contains(x.minuscolo, strings.ToLower(s)) {
				candidati = append(candidati, x)
				break
			}
		}
	}
	v.mu.RUnlock()
	sort.Slice(candidati, func(i, j int) bool { return candidati[i].ID < candidati[j].ID })
	out := []Menzione{}
	for _, x := range candidati {
		b, err := os.ReadFile(x.Percorso)
		if err != nil {
			continue
		}
		testo := string(b)
		righe := TrovaMenzioni(testo, nomi)
		if len(righe) > 0 {
			out = append(out, Menzione{ID: x.ID, Titolo: x.Titolo, Righe: righe})
			if max > 0 && len(out) >= max {
				break
			}
		}
	}
	return out
}

// TrovaMenzioni: dove il testo nomina una delle parole fuori da link e codice
func TrovaMenzioni(testo string, nomi []string) []Riga {
	fm := LeggiFrontmatter(testo)
	m := Maschera(testo, fm.Fine)
	// via anche i collegamenti e le righe dei titoli (# Titolo)
	for _, loc := range reWiki.FindAllIndex(m, -1) {
		cancella(m, loc[0], loc[1])
	}
	for _, loc := range reMdLnk.FindAllIndex(m, -1) {
		cancella(m, loc[0], loc[1])
	}
	for _, loc := range reTitolo.FindAllIndex(m, -1) {
		cancella(m, loc[0], loc[1])
	}
	low := strings.ToLower(string(m))
	// ToLower può cambiare la lunghezza in byte (rari casi): allora si
	// cerca senza minuscole sul testo mascherato
	stessa := len(low) == len(m)
	if !stessa {
		low = string(m)
	}
	var out []Riga
	usati := make([]bool, len(m))
	for _, s := range nomi {
		k := s
		if stessa {
			k = strings.ToLower(s)
		}
		for da := 0; ; {
			i := strings.Index(low[da:], k)
			if i < 0 {
				break
			}
			i += da
			j := i + len(k)
			da = j
			if !confine(low, i, true) || !confine(low, j, false) || usati[i] {
				continue
			}
			libero := true
			for p := i; p < j; p++ {
				if usati[p] {
					libero = false
					break
				}
			}
			if !libero {
				continue
			}
			for p := i; p < j; p++ {
				usati[p] = true
			}
			r := rigaDi(testo, i, j)
			r.Parola = s
			out = append(out, r)
		}
	}
	sort.Slice(out, func(a, b int) bool { return out[a].Offset < out[b].Offset })
	return out
}

func cancella(b []byte, da, a int) {
	for i := da; i < a && i < len(b); i++ {
		if b[i] != '\n' {
			b[i] = ' '
		}
	}
}

// Scoperta: note orfane (senza collegamenti né backlink), collegamenti
// rotti, note senza tag
type Rotto struct {
	ID        string `json:"id"`
	Titolo    string `json:"title"`
	Bersaglio string `json:"target"`
	Riga      int    `json:"line"`
}

type Scoperta struct {
	Orfane   []Voce  `json:"orphans"`
	Rotti    []Rotto `json:"broken"`
	SenzaTag []Voce  `json:"untagged"`
}

func (v *Vault) Scopri() Scoperta {
	el := v.Elenco()
	s := Scoperta{Orfane: []Voce{}, Rotti: []Rotto{}, SenzaTag: []Voce{}}
	for _, x := range el {
		if x.Uscita == 0 && x.Entrata == 0 {
			s.Orfane = append(s.Orfane, x)
		}
		if len(x.Tag) == 0 {
			s.SenzaTag = append(s.SenzaTag, x)
		}
	}
	v.mu.RLock()
	for _, x := range el {
		for _, c := range x.Link {
			if c.Risolto == "" {
				s.Rotti = append(s.Rotti, Rotto{ID: x.ID, Titolo: x.Titolo, Bersaglio: c.Bersaglio, Riga: c.Riga})
			}
		}
	}
	v.mu.RUnlock()
	return s
}

// --- ricerca -------------------------------------------------------------------

// Risultato: una nota trovata, con le righe che contengono le parole
type Risultato struct {
	ID     string `json:"id"`
	Titolo string `json:"title"`
	Punti  int    `json:"score"`
	Righe  []Riga `json:"lines"`
}

// Cerca: tutte le parole (minuscole, anche parziali) nel titolo, negli
// alias, nei tag o nel testo; "#tag" cerca il tag. Prima chi le ha nel titolo.
func (v *Vault) Cerca(q string, max int) []Risultato {
	var parole, tag []string
	for _, p := range strings.Fields(strings.ToLower(q)) {
		if strings.HasPrefix(p, "#") && len(p) > 1 {
			tag = append(tag, p[1:])
		} else {
			parole = append(parole, p)
		}
	}
	if len(parole) == 0 && len(tag) == 0 {
		return []Risultato{}
	}
	type cand struct {
		n     *Nota
		punti int
	}
	var cs []cand
	v.mu.RLock()
	for _, n := range v.note {
		ok := true
		for _, t := range tag {
			if !HaTag(n, t) {
				ok = false
				break
			}
		}
		if !ok {
			continue
		}
		punti := 0
		tit := strings.ToLower(n.Titolo + " " + n.Nome() + " " + strings.Join(n.Alias, " "))
		for _, p := range parole {
			switch {
			case strings.Contains(tit, p):
				punti += 10
				if strings.HasPrefix(strings.ToLower(n.Titolo), p) {
					punti += 5
				}
			case strings.Contains(n.minuscolo, p):
				punti++
			default:
				ok = false
			}
			if !ok {
				break
			}
		}
		if ok {
			if len(parole) == 0 {
				punti = 1
			}
			cs = append(cs, cand{n, punti})
		}
	}
	v.mu.RUnlock()
	sort.Slice(cs, func(i, j int) bool {
		if cs[i].punti != cs[j].punti {
			return cs[i].punti > cs[j].punti
		}
		return strings.ToLower(cs[i].n.Titolo) < strings.ToLower(cs[j].n.Titolo)
	})
	if max > 0 && len(cs) > max {
		cs = cs[:max]
	}
	out := make([]Risultato, 0, len(cs))
	for i, c := range cs {
		r := Risultato{ID: c.n.ID, Titolo: c.n.Titolo, Punti: c.punti, Righe: []Riga{}}
		// il contesto solo per i primi (si legge il file)
		if i < 60 && len(parole) > 0 {
			if b, err := os.ReadFile(c.n.Percorso); err == nil {
				r.Righe = righeConParole(string(b), parole, 3)
			}
		}
		out = append(out, r)
	}
	return out
}

func righeConParole(testo string, parole []string, max int) []Riga {
	low := strings.ToLower(testo)
	if len(low) != len(testo) {
		return []Riga{}
	}
	out := []Riga{}
	ultima := -1
	for da := 0; da < len(low) && len(out) < max; {
		best, bl := -1, 0
		for _, p := range parole {
			if i := strings.Index(low[da:], p); i >= 0 && (best < 0 || da+i < best) {
				best, bl = da+i, len(p)
			}
		}
		if best < 0 {
			break
		}
		r := rigaDi(testo, best, best+bl)
		if r.N != ultima {
			out = append(out, r)
			ultima = r.N
		}
		nl := strings.IndexByte(testo[best:], '\n')
		if nl < 0 {
			break
		}
		da = best + nl + 1
	}
	return out
}
