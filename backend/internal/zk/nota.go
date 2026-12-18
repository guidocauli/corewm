// Package zk — Core:Zettel, le note Zettelkasten di Core:WM
// Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Una nota è un file Markdown in una cartella (il "vault"), anche in
// sottocartelle. Il formato è quello di zettelnote e di Obsidian:
//   - titolo: "title" nel frontmatter YAML, o il primo "# Titolo", o il
//     nome del file;
//   - collegamenti [[Nota]], [[Nota|testo]], [[Nota#Sezione]], ![[Nota]]
//     e i link Markdown [testo](nota.md);
//   - tag #tag (anche #a/b) nel testo e "tags" nel frontmatter;
//   - alias: "aliases" nel frontmatter.
//
// L'ID di una nota è il percorso relativo senza ".md" (con "/").
package zk

import (
	"net/url"
	"path"
	"regexp"
	"strings"
	"unicode"
	"unicode/utf8"
)

// Collegamento: un [[link]] o un [link](file.md) in una nota. Inizio e
// Fine sono le posizioni (in byte) di tutto il link; DaT e AT quelle del
// solo bersaglio (la parte che la rinomina riscrive).
type Collegamento struct {
	Bersaglio string `json:"target"`            // come scritto, senza #sezione
	Sezione   string `json:"heading,omitempty"` // dopo # (o ^blocco)
	Testo     string `json:"text,omitempty"`    // dopo |, o il testo del link Markdown
	Incorpora bool   `json:"embed,omitempty"`   // ![[...]]
	Markdown  bool   `json:"markdown,omitempty"`
	Riga      int    `json:"line"` // da 1
	Inizio    int    `json:"-"`
	Fine      int    `json:"-"`
	DaT       int    `json:"-"`
	AT        int    `json:"-"`
	Risolto   string `json:"id,omitempty"` // l'ID della nota, se esiste
}

// Nota: quello che serve all'indice (il testo non resta in memoria).
type Nota struct {
	ID       string         `json:"id"`
	Percorso string         `json:"path"`
	Titolo   string         `json:"title"`
	Alias    []string       `json:"aliases,omitempty"`
	Tag      []string       `json:"tags,omitempty"`
	Modifica int64          `json:"mtime"` // ns
	Byte     int64          `json:"size"`
	Parole   int            `json:"words"`
	Estratto string         `json:"excerpt,omitempty"`
	Link     []Collegamento `json:"-"`
	// testo minuscolo e mascherato: ricerca e menzioni senza rileggere il file
	minuscolo string
}

// Nome del file senza cartella né estensione
func (n *Nota) Nome() string { return path.Base(n.ID) }

var (
	reWiki   = regexp.MustCompile(`(!?)\[\[([^\[\]\n]+?)\]\]`)
	reMdLnk  = regexp.MustCompile(`(!?)\[([^\[\]\n]*)\]\(([^()\s]+)(?:\s+"[^"\n]*")?\)`)
	reTitolo = regexp.MustCompile(`(?m)^#[ \t]+(.+?)[ \t#]*$`)
	reFence  = regexp.MustCompile("(?m)^[ \t]{0,3}(`{3,}|~{3,})")
)

// Frontmatter: le chiavi che servono, e dove finisce (0 se non c'è).
type Frontmatter struct {
	Titolo string
	Tag    []string
	Alias  []string
	Fine   int // byte dopo la riga "---" di chiusura
	righe  map[string][2]int
}

// LeggiFrontmatter: YAML semplice tra due righe "---" in cima al file.
// Capisce "chiave: valore", "chiave: [a, b]" e le liste "  - a".
func LeggiFrontmatter(s string) Frontmatter {
	f := Frontmatter{righe: map[string][2]int{}}
	s0 := strings.TrimPrefix(s, "\ufeff")
	off := len(s) - len(s0)
	if !strings.HasPrefix(s0, "---\n") && !strings.HasPrefix(s0, "---\r\n") {
		return f
	}
	pos := off + strings.IndexByte(s0, '\n') + 1
	chiave := ""
	valori := map[string][]string{}
	for pos < len(s) {
		fine := strings.IndexByte(s[pos:], '\n')
		var riga string
		prossima := len(s)
		if fine >= 0 {
			riga = s[pos : pos+fine]
			prossima = pos + fine + 1
		} else {
			riga = s[pos:]
		}
		r := strings.TrimRight(riga, "\r")
		if r == "---" || r == "..." {
			f.Fine = prossima
			break
		}
		t := strings.TrimSpace(r)
		switch {
		case t == "" || strings.HasPrefix(t, "#"):
		case strings.HasPrefix(t, "- ") && chiave != "" && (r[0] == ' ' || r[0] == '\t' || r[0] == '-'):
			valori[chiave] = append(valori[chiave], pulisciYAML(t[2:]))
		case r[0] != ' ' && r[0] != '\t' && strings.Contains(r, ":"):
			k, v, _ := strings.Cut(r, ":")
			chiave = strings.ToLower(strings.TrimSpace(k))
			f.righe[chiave] = [2]int{pos, pos + len(riga)}
			v = strings.TrimSpace(v)
			if strings.HasPrefix(v, "[") && strings.HasSuffix(v, "]") {
				for _, x := range strings.Split(v[1:len(v)-1], ",") {
					if x = pulisciYAML(x); x != "" {
						valori[chiave] = append(valori[chiave], x)
					}
				}
			} else if v != "" && v != "|" && v != ">" {
				valori[chiave] = append(valori[chiave], pulisciYAML(v))
			}
		}
		pos = prossima
	}
	if f.Fine == 0 {
		return Frontmatter{}
	}
	if t := valori["title"]; len(t) > 0 {
		f.Titolo = t[0]
	}
	for _, k := range []string{"tags", "tag"} {
		for _, v := range valori[k] {
			// "tags: a b" o "tags: a, b" (Obsidian accetta entrambi)
			for _, x := range strings.FieldsFunc(v, func(r rune) bool { return r == ',' || unicode.IsSpace(r) }) {
				if x = normaTag(strings.TrimPrefix(x, "#")); x != "" {
					f.Tag = append(f.Tag, x)
				}
			}
		}
	}
	for _, k := range []string{"aliases", "alias"} {
		for _, v := range valori[k] {
			if v != "" {
				f.Alias = append(f.Alias, v)
			}
		}
	}
	return f
}

func pulisciYAML(v string) string {
	v = strings.TrimSpace(v)
	if len(v) >= 2 && (v[0] == '"' && v[len(v)-1] == '"' || v[0] == '\'' && v[len(v)-1] == '\'') {
		v = v[1 : len(v)-1]
	} else if i := strings.Index(v, " #"); i >= 0 {
		v = strings.TrimSpace(v[:i])
	}
	return v
}

// Maschera: il testo con il codice (blocchi ``` e `in linea`) e il
// frontmatter sostituiti da spazi, a parità di lunghezza in byte: tag,
// link e titoli si cercano lì, e le posizioni valgono per il testo vero.
func Maschera(s string, fm int) []byte {
	b := []byte(s)
	for i := 0; i < fm && i < len(b); i++ {
		if b[i] != '\n' {
			b[i] = ' '
		}
	}
	// blocchi recintati
	pos := fm
	for pos < len(b) {
		loc := reFence.FindSubmatchIndex(b[pos:])
		if loc == nil {
			break
		}
		ap := pos + loc[0]
		recinto := string(b[pos+loc[2] : pos+loc[3]])
		fineRiga := indiceDa(b, ap, '\n')
		chiusura := len(b)
		cerca := fineRiga
		for cerca < len(b) {
			l := reFence.FindSubmatchIndex(b[cerca:])
			if l == nil {
				break
			}
			r := string(b[cerca+l[2] : cerca+l[3]])
			if r[0] == recinto[0] && len(r) >= len(recinto) {
				chiusura = indiceDa(b, cerca+l[0], '\n')
				break
			}
			cerca = indiceDa(b, cerca+l[0], '\n')
		}
		for i := ap; i < chiusura; i++ {
			if b[i] != '\n' {
				b[i] = ' '
			}
		}
		pos = chiusura
	}
	// codice in linea (sulla stessa riga)
	for i := fm; i < len(b); i++ {
		if b[i] != '`' {
			continue
		}
		n := 1
		for i+n < len(b) && b[i+n] == '`' {
			n++
		}
		j := i + n
		trovato := -1
		for j < len(b) && b[j] != '\n' {
			if b[j] == '`' {
				m := 1
				for j+m < len(b) && b[j+m] == '`' {
					m++
				}
				if m == n {
					trovato = j + m
					break
				}
				j += m
				continue
			}
			j++
		}
		if trovato < 0 {
			i += n - 1
			continue
		}
		for k := i; k < trovato; k++ {
			b[k] = ' '
		}
		i = trovato - 1
	}
	return b
}

// fine della riga che contiene p (dopo il \n), o la fine del testo
func indiceDa(b []byte, p int, c byte) int {
	for i := p; i < len(b); i++ {
		if b[i] == c {
			return i + 1
		}
	}
	return len(b)
}

// normaTag: minuscolo, senza "/" in fondo; vuoto se non è un tag (solo cifre)
func normaTag(t string) string {
	t = strings.Trim(strings.ToLower(t), "/")
	if t == "" {
		return ""
	}
	for _, r := range t {
		if !unicode.IsDigit(r) {
			return t
		}
	}
	return ""
}

func carattereTag(r rune) bool {
	return unicode.IsLetter(r) || unicode.IsDigit(r) || r == '_' || r == '-' || r == '/'
}

// tagDelTesto: #tag preceduti da inizio riga, spazio o parentesi
func tagDelTesto(m []byte) []string {
	var out []string
	for i := 0; i < len(m); i++ {
		if m[i] != '#' {
			continue
		}
		if i > 0 {
			p, _ := utf8.DecodeLastRune(m[:i])
			if !(unicode.IsSpace(p) || p == '(' || p == '[' || p == ',' || p == ';') {
				continue
			}
		}
		j := i + 1
		for j < len(m) {
			r, n := utf8.DecodeRune(m[j:])
			if !carattereTag(r) {
				break
			}
			j += n
		}
		if j > i+1 {
			if t := normaTag(string(m[i+1 : j])); t != "" {
				out = append(out, t)
			}
		}
		i = j - 1
	}
	return out
}

// Analizza: titolo, tag, alias e collegamenti di una nota.
func Analizza(id, testo string) (*Nota, []byte) {
	n := &Nota{ID: id}
	fm := LeggiFrontmatter(testo)
	m := Maschera(testo, fm.Fine)
	n.Titolo = fm.Titolo
	if n.Titolo == "" {
		if loc := reTitolo.FindSubmatchIndex(m); loc != nil {
			n.Titolo = strings.TrimSpace(testo[loc[2]:loc[3]])
		}
	}
	if n.Titolo == "" {
		n.Titolo = path.Base(id)
	}
	n.Alias = fm.Alias
	visti := map[string]bool{}
	for _, t := range append(append([]string{}, fm.Tag...), tagDelTesto(m)...) {
		if !visti[t] {
			visti[t] = true
			n.Tag = append(n.Tag, t)
		}
	}
	n.Link = collegamenti(testo, m)
	n.Parole = len(strings.Fields(string(m)))
	n.Estratto = estratto(testo, m)
	n.minuscolo = strings.ToLower(string(m))
	return n, m
}

func collegamenti(testo string, m []byte) []Collegamento {
	var out []Collegamento
	riga := func(p int) int { return 1 + strings.Count(testo[:p], "\n") }
	for _, loc := range reWiki.FindAllSubmatchIndex(m, -1) {
		c := Collegamento{Inizio: loc[0], Fine: loc[1], Incorpora: loc[3] > loc[2], Riga: riga(loc[0])}
		dentro := testo[loc[4]:loc[5]]
		bers := dentro
		if i := strings.IndexByte(dentro, '|'); i >= 0 {
			bers, c.Testo = dentro[:i], strings.TrimSpace(dentro[i+1:])
		}
		c.DaT = loc[4]
		if i := strings.IndexAny(bers, "#^"); i >= 0 {
			c.Sezione = strings.TrimSpace(bers[i+1:])
			bers = bers[:i]
		}
		// spazi attorno al bersaglio: restano fuori dalla parte da riscrivere
		c.DaT += len(bers) - len(strings.TrimLeft(bers, " \t"))
		c.Bersaglio = strings.TrimSpace(bers)
		c.AT = c.DaT + len(c.Bersaglio)
		if c.Bersaglio == "" && c.Sezione == "" {
			continue
		}
		out = append(out, c)
	}
	for _, loc := range reMdLnk.FindAllSubmatchIndex(m, -1) {
		href := testo[loc[6]:loc[7]]
		if strings.Contains(href, "://") || strings.HasPrefix(href, "mailto:") || strings.HasPrefix(href, "#") {
			continue
		}
		bers := href
		sez := ""
		if i := strings.IndexByte(bers, '#'); i >= 0 {
			bers, sez = bers[:i], bers[i+1:]
		}
		dec, err := url.PathUnescape(bers)
		if err != nil {
			dec = bers
		}
		if !strings.HasSuffix(strings.ToLower(dec), ".md") {
			continue
		}
		if s, err := url.PathUnescape(sez); err == nil {
			sez = s
		}
		out = append(out, Collegamento{
			Bersaglio: dec, Sezione: sez, Testo: testo[loc[4]:loc[5]], Markdown: true,
			Incorpora: loc[3] > loc[2], Riga: riga(loc[0]),
			Inizio: loc[0], Fine: loc[1], DaT: loc[6], AT: loc[6] + len(bers),
		})
	}
	ordinaCollegamenti(out)
	return out
}

func ordinaCollegamenti(l []Collegamento) {
	for i := 1; i < len(l); i++ {
		for j := i; j > 0 && l[j].Inizio < l[j-1].Inizio; j-- {
			l[j], l[j-1] = l[j-1], l[j]
		}
	}
}

// estratto: le prime parole del corpo (senza titolo, frontmatter, codice)
func estratto(testo string, m []byte) string {
	var b strings.Builder
	for _, r := range strings.Split(string(m), "\n") {
		t := strings.TrimSpace(r)
		if t == "" || strings.HasPrefix(t, "# ") || t == "#" {
			continue
		}
		t = strings.TrimLeft(t, "#>-*+ \t")
		if b.Len() > 0 {
			b.WriteByte(' ')
		}
		b.WriteString(t)
		if b.Len() > 160 {
			break
		}
	}
	s := b.String()
	if len(s) > 160 {
		s = s[:160]
		for !utf8.ValidString(s) {
			s = s[:len(s)-1]
		}
		s += "…"
	}
	return s
}

// Slug: come zettelnote (lettere e cifre unicode, - _ . e spazi → -)
func Slug(t string) string {
	var b strings.Builder
	for _, r := range strings.ToLower(strings.TrimSpace(t)) {
		switch {
		case unicode.IsLetter(r) || unicode.IsDigit(r) || r == '-' || r == '_' || r == '.':
			b.WriteRune(r)
		case unicode.IsSpace(r):
			b.WriteByte('-')
		}
	}
	s := strings.Trim(b.String(), ".")
	for strings.Contains(s, "--") {
		s = strings.ReplaceAll(s, "--", "-")
	}
	if s == "" {
		return "nota"
	}
	return s
}

// NomeFile: il titolo come nome di file (stile Obsidian), senza i
// caratteri che i file system o i collegamenti non accettano
func NomeFile(t string) string {
	var b strings.Builder
	for _, r := range strings.TrimSpace(t) {
		switch {
		case strings.ContainsRune(`/\:*?"<>|#^[]`, r) || r < 32:
			b.WriteByte(' ')
		default:
			b.WriteRune(r)
		}
	}
	s := strings.Join(strings.Fields(b.String()), " ")
	s = strings.Trim(s, ". ")
	if len(s) > 200 {
		s = s[:200]
		for !utf8.ValidString(s) {
			s = s[:len(s)-1]
		}
	}
	if s == "" {
		return "Nota"
	}
	return s
}
