// Package espr: cerca e sostituisci di Core:Edit.
//
// Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Il motore delle espressioni regolari di Qt non ha metà di ciò che serve
// (niente lookbehind, gruppi con nome, \p{…}, (?i) e (?s)), quello di Go non
// torna indietro (niente lookaround e \1): si usa regexp2, la sintassi di
// Perl e .NET. Lo stesso motore cerca nel testo aperto e nei file.
//
// Nel testo che sostituisce, con le espressioni:
//
//	$1 ${1} \1           un gruppo           $& $0     tutta l'occorrenza
//	${nome} $<nome>      un gruppo con nome  $$ \$     un dollaro
//	\n \t \r \\ \xHH \x{HHHH}                caratteri
//	\U \L … \E           maiuscole, minuscole fin lì
//	\u \l                solo la lettera dopo
//
// Con «esteso» (senza espressioni) \n \t \r \0 \\ \xHH valgono nel testo
// cercato e in quello che sostituisce.
// Le posizioni sono in unità UTF-16, come nel campo di testo di Qt.
package espr

import (
	"errors"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"

	"corewm/internal/i18n"

	"github.com/dlclark/regexp2"
	"github.com/dlclark/regexp2/syntax"
)

// Attesa: oltre, un'espressione che esplode si ferma.
const Attesa = 3 * time.Second

// ErrLento: l'espressione ci mette troppo.
var ErrLento = errors.New("the expression takes too long on this text")

// Richiesta di ricerca.
type Richiesta struct {
	Modello    string  `json:"pattern"`
	Sostituto  *string `json:"replace"`     // nil: solo cercare
	Regex      bool    `json:"regex"`       // espressione regolare
	Esteso     bool    `json:"extended"`    // \n \t … anche senza espressioni
	Maiuscole  bool    `json:"case"`        // distingue maiuscole e minuscole
	Parola     bool    `json:"word"`        // parola intera
	PuntoRighe bool    `json:"dotall"`      // il punto prende anche l'a capo
	Da         int     `json:"from"`        // solo da qui…
	A          int     `json:"to"`          // …a qui (0: fino in fondo)
	Limite     int     `json:"limit"`       // al massimo tante (0: tutte)
	Righe      bool    `json:"lines"`       // con riga, colonna e testo della riga
	Gruppi     bool    `json:"with_groups"` // con i gruppi catturati
}

// Trovata è un'occorrenza.
type Trovata struct {
	Da     int      `json:"s"`
	A      int      `json:"e"`
	Nuovo  *string  `json:"r,omitempty"`    // il testo che la sostituirebbe
	Gruppi []Gruppo `json:"g,omitempty"`    // i gruppi catturati, senza lo zero
	Riga   int      `json:"line,omitempty"` // da 1
	Col    int      `json:"col,omitempty"`  // da 1
	Testo  string   `json:"text,omitempty"` // la riga (accorciata)
	In     int      `json:"at,omitempty"`   // dove comincia in Testo
	Lungo  int      `json:"len,omitempty"`  // quanto è lunga in Testo
}

// Gruppo catturato.
type Gruppo struct {
	Nome  string `json:"n"`
	Testo string `json:"t"`
	Preso bool   `json:"ok"`
}

// Esito della ricerca.
type Esito struct {
	Trovate  []Trovata `json:"matches"`
	Troncata bool      `json:"truncated,omitempty"`
}

// Compilata è una richiesta pronta.
type Compilata struct {
	r    Richiesta
	re   *regexp2.Regexp
	mod  []pezzo
	nomi map[int]string // i nomi dei gruppi (qui numerati da sinistra)
}

// Compila prepara la richiesta; l'errore dell'espressione è già tradotto.
func Compila(r Richiesta) (*Compilata, error) {
	m := r.Modello
	if !r.Regex {
		if r.Esteso {
			m = scappa(m)
		}
		m = regexp2.Escape(m)
		// Escape lascia spazi e # con la barra: vanno bene comunque
	}
	if m == "" {
		return nil, i18n.Errorf("nothing to search for")
	}
	var nomi map[int]string
	if r.Regex {
		m, nomi = numera(unicodeEsteso(m))
	}
	opz := regexp2.RegexOptions(regexp2.Multiline)
	if !r.Maiuscole {
		opz |= regexp2.IgnoreCase
	}
	if r.PuntoRighe {
		opz |= regexp2.Singleline
	}
	// prima da sola: l'errore non deve parlare di ciò che si aggiunge
	re, err := regexp2.Compile(m, opz)
	if err != nil {
		return nil, tradotto(err)
	}
	if r.Parola {
		// \b non va se il testo comincia o finisce con un segno; l'a capo
		// chiude un eventuale commento di (?x)
		p := `(?<!\w)(?:` + m
		if r.Regex && strings.Contains(m, "(?x") {
			p += "\n"
		}
		if re, err = regexp2.Compile(p+`)(?!\w)`, opz); err != nil {
			return nil, tradotto(err)
		}
	}
	re.MatchTimeout = Attesa
	c := &Compilata{r: r, re: re, nomi: nomi}
	if r.Sostituto != nil {
		switch {
		case r.Regex:
			c.mod = modello(*r.Sostituto)
			for i, p := range c.mod {
				for n, nome := range nomi {
					if p.gruppo == nome {
						c.mod[i].gruppo = strconv.Itoa(n)
						break
					}
				}
			}
		case r.Esteso:
			c.mod = []pezzo{{testo: scappa(*r.Sostituto)}}
		default:
			c.mod = []pezzo{{testo: *r.Sostituto}}
		}
	}
	return c, nil
}

func tradotto(err error) error {
	var se *syntax.Error
	if errors.As(err, &se) {
		if len(se.Args) > 0 {
			return i18n.Errorf(se.Code.String(), se.Args...)
		}
		return i18n.Errorf(se.Code.String())
	}
	return err
}

// Cerca nel testo.
func (c *Compilata) Cerca(testo string) (Esito, error) {
	out := Esito{Trovate: []Trovata{}}
	rr := []rune(testo)
	// posizioni UTF-16: uguali agli indici se non ci sono caratteri oltre
	// il piano di base (emoji…)
	u16 := unita(rr)
	da, a := 0, len(rr)
	if c.r.Da > 0 {
		da = u16.rune(c.r.Da)
	}
	if c.r.A > 0 {
		a = min(a, u16.rune(c.r.A))
	}
	var conta *contaRighe
	if c.r.Righe {
		conta = &contaRighe{rr: rr, inizio: -1}
	}
	fine := time.Now().Add(Attesa * 2)
	m, err := c.re.FindRunesMatchStartingAt(rr, da)
	for ; m != nil && err == nil; m, err = c.re.FindNextMatch(m) {
		if m.Index > a {
			break
		}
		if m.Index+m.Length > a {
			// a cavallo della fine: non è nella selezione
			continue
		}
		if c.r.Limite > 0 && len(out.Trovate) >= c.r.Limite {
			out.Troncata = true
			break
		}
		t := Trovata{Da: u16.unita(m.Index), A: u16.unita(m.Index + m.Length)}
		if c.r.Sostituto != nil {
			s := componi(c.mod, m)
			t.Nuovo = &s
		}
		if c.r.Gruppi {
			for i, g := range m.Groups()[1:] {
				nome := g.Name
				if x := c.nomi[i+1]; x != "" {
					nome = x
				}
				t.Gruppi = append(t.Gruppi, Gruppo{Nome: nome, Testo: g.String(), Preso: len(g.Captures) > 0})
			}
		}
		if conta != nil {
			conta.metti(&t, m.Index, m.Length)
		}
		out.Trovate = append(out.Trovate, t)
		if len(out.Trovate)%256 == 0 && time.Now().After(fine) {
			return out, ErrLento
		}
	}
	if err != nil {
		if strings.Contains(err.Error(), "timeout") {
			return out, ErrLento
		}
		return out, err
	}
	return out, nil
}

// Applica sostituisce nel testo le occorrenze trovate (con Nuovo).
func Applica(testo string, l []Trovata) string {
	rr := []rune(testo)
	u16 := unita(rr)
	var b strings.Builder
	b.Grow(len(testo))
	q := 0
	for _, t := range l {
		da, a := u16.rune(t.Da), u16.rune(t.A)
		b.WriteString(string(rr[q:da]))
		if t.Nuovo != nil {
			b.WriteString(*t.Nuovo)
		}
		q = a
	}
	b.WriteString(string(rr[q:]))
	return b.String()
}

// --- posizioni -------------------------------------------------------------

// mappa fra indici di rune e unità UTF-16
type mappa struct {
	n     int
	oltre []int // indici delle rune che valgono due unità
}

func unita(rr []rune) *mappa {
	m := &mappa{n: len(rr)}
	for i, r := range rr {
		if r > 0xFFFF {
			m.oltre = append(m.oltre, i)
		}
	}
	return m
}

// unita: da indice di runa a unità
func (m *mappa) unita(i int) int {
	lo, hi := 0, len(m.oltre)
	for lo < hi {
		if h := (lo + hi) / 2; m.oltre[h] < i {
			lo = h + 1
		} else {
			hi = h
		}
	}
	return i + lo
}

// rune: da unità a indice di runa
func (m *mappa) rune(u int) int {
	if len(m.oltre) == 0 {
		return max(0, min(u, m.n))
	}
	lo, hi := 0, m.n
	for lo < hi {
		if h := (lo + hi) / 2; m.unita(h) < u {
			lo = h + 1
		} else {
			hi = h
		}
	}
	return lo
}

// contaRighe conta le righe andando avanti con le occorrenze
type contaRighe struct {
	rr     []rune
	pos    int
	riga   int
	inizio int
}

const lungoRiga = 240 // quanto si mostra di una riga

func (r *contaRighe) metti(t *Trovata, da, n int) {
	if r.inizio < 0 {
		r.inizio, r.riga = 0, 1
	}
	for ; r.pos < da; r.pos++ {
		if r.rr[r.pos] == '\n' {
			r.riga++
			r.inizio = r.pos + 1
		}
	}
	fine := da
	for fine < len(r.rr) && r.rr[fine] != '\n' && fine-r.inizio < 1<<16 {
		fine++
	}
	// una riga lunga: solo il pezzo intorno
	ini := r.inizio
	if da-ini > lungoRiga/2 {
		ini = da - lungoRiga/3
	}
	if fine-ini > lungoRiga {
		fine = ini + lungoRiga
	}
	fine = max(fine, da)
	u := unita(r.rr[ini:fine])
	t.Riga, t.Col = r.riga, da-r.inizio+1
	t.Testo = strings.ReplaceAll(string(r.rr[ini:fine]), "\r", "")
	t.In = u.unita(da - ini)
	t.Lungo = u.unita(min(da+n, fine)-ini) - t.In
}

// --- il testo che sostituisce ----------------------------------------------

type pezzo struct {
	testo  string
	gruppo string // numero o nome del gruppo ("" = testo)
	forma  byte   // U L E u l: cambia le maiuscole da qui
}

// modello divide il testo che sostituisce in pezzi.
func modello(s string) []pezzo {
	var out []pezzo
	var b strings.Builder
	chiudi := func() {
		if b.Len() > 0 {
			out = append(out, pezzo{testo: b.String()})
			b.Reset()
		}
	}
	gruppo := func(g string) { chiudi(); out = append(out, pezzo{gruppo: g}) }
	rr := []rune(s)
	cifra := func(i int) bool { return i < len(rr) && rr[i] >= '0' && rr[i] <= '9' }
	for i := 0; i < len(rr); i++ {
		c := rr[i]
		if i+1 >= len(rr) || (c != '$' && c != '\\') {
			b.WriteRune(c)
			continue
		}
		d := rr[i+1]
		if c == '$' {
			switch {
			case d == '$':
				b.WriteByte('$')
				i++
			case d == '&':
				gruppo("0")
				i++
			case cifra(i + 1):
				n := 1
				if cifra(i + 2) {
					n = 2
				}
				gruppo(string(rr[i+1 : i+1+n]))
				i += n
			case d == '{' || d == '<':
				f := '}'
				if d == '<' {
					f = '>'
				}
				j := i + 2
				for j < len(rr) && rr[j] != f && (unicode.IsLetter(rr[j]) || unicode.IsDigit(rr[j]) || rr[j] == '_') {
					j++
				}
				if j >= len(rr) || rr[j] != f || j == i+2 {
					b.WriteByte('$')
					break
				}
				gruppo(string(rr[i+2 : j]))
				i = j
			default:
				b.WriteByte('$')
			}
			continue
		}
		switch d {
		case 'U', 'L', 'E', 'u', 'l':
			chiudi()
			out = append(out, pezzo{forma: byte(d)})
			i++
		case '1', '2', '3', '4', '5', '6', '7', '8', '9':
			gruppo(string(d))
			i++
		default:
			r, n := carattere(rr[i:])
			b.WriteString(r)
			i += n - 1
		}
	}
	chiudi()
	return out
}

// carattere legge un carattere con la barra (\n \t \xHH…) all'inizio di rr:
// il testo e quante rune prende. Un'altra lettera resta com'è, senza barra
// solo se è un segno (\. \$ \\).
func carattere(rr []rune) (string, int) {
	if len(rr) < 2 {
		return string(rr), len(rr)
	}
	switch rr[1] {
	case 'n':
		return "\n", 2
	case 't':
		return "\t", 2
	case 'r':
		// le righe del testo finiscono sempre con \n (il fine riga CRLF si
		// rimette salvando)
		return "", 2
	case '0':
		return "\x00", 2
	case 'x':
		es, n := "", 2
		if len(rr) > 3 && rr[2] == '{' {
			for n = 3; n < len(rr) && rr[n] != '}'; n++ {
				es += string(rr[n])
			}
			n++
		} else if len(rr) >= 4 {
			es, n = string(rr[2:4]), 4
		}
		if v, err := strconv.ParseUint(es, 16, 32); err == nil && n <= len(rr) && utf8.ValidRune(rune(v)) {
			return string(rune(v)), n
		}
		return `\x`, 2
	}
	if unicode.IsLetter(rr[1]) || unicode.IsDigit(rr[1]) {
		return string(rr[:2]), 2
	}
	return string(rr[1]), 2
}

// scappa risolve le barre di un testo semplice.
func scappa(s string) string {
	rr := []rune(s)
	var b strings.Builder
	for i := 0; i < len(rr); {
		if rr[i] != '\\' {
			b.WriteRune(rr[i])
			i++
			continue
		}
		t, n := carattere(rr[i:])
		b.WriteString(t)
		i += n
	}
	return b.String()
}

// componi scrive il testo di un'occorrenza.
func componi(mod []pezzo, m *regexp2.Match) string {
	var b strings.Builder
	var tutto, una byte // \U \L in corso; \u \l per la prossima lettera
	for _, p := range mod {
		if p.forma != 0 {
			switch p.forma {
			case 'U', 'L':
				tutto = p.forma
			case 'E':
				tutto, una = 0, 0
			default:
				una = p.forma
			}
			continue
		}
		t := p.testo
		if p.gruppo != "" {
			t = valore(m, p.gruppo)
		}
		switch tutto {
		case 'U':
			t = strings.ToUpper(t)
		case 'L':
			t = strings.ToLower(t)
		}
		if una != 0 && t != "" {
			r, n := utf8.DecodeRuneInString(t)
			if una == 'u' {
				r = unicode.ToUpper(r)
			} else {
				r = unicode.ToLower(r)
			}
			t = string(r) + t[n:]
			una = 0
		}
		b.WriteString(t)
	}
	return b.String()
}

// valore di un gruppo; $12 con meno di 12 gruppi è $1 seguito da 2.
func valore(m *regexp2.Match, g string) string {
	if n, err := strconv.Atoi(g); err == nil {
		if x := m.GroupByNumber(n); x != nil && n < m.GroupCount() || x != nil && x.Name == g {
			return x.String()
		}
		if len(g) == 2 {
			if x := m.GroupByNumber(int(g[0] - '0')); x != nil {
				return x.String() + g[1:]
			}
		}
		return ""
	}
	if x := m.GroupByName(g); x != nil {
		return x.String()
	}
	return ""
}

// il riferimento a un gruppo con nome di Python
var pyRif = regexp.MustCompile(`\(\?P=(\w+)\)`)

// le classi POSIX, che valgono dentro le parentesi quadre
var posix = strings.NewReplacer("[:alpha:]", `\p{L}`, "[:alnum:]", `\p{L}\p{N}`, "[:digit:]", `\d`,
	"[:space:]", `\s`, "[:blank:]", ` \t`, "[:upper:]", `\p{Lu}`, "[:lower:]", `\p{Ll}`,
	"[:punct:]", `\p{P}\p{S}`, "[:word:]", `\w`, "[:xdigit:]", `0-9A-Fa-f`)

// numera: regexp2 (come .NET) numera i gruppi con nome dopo tutti gli altri;
// altrove (Perl, PCRE, Python, Go) contano insieme, da sinistra. Qui come
// altrove: i gruppi con nome diventano gruppi normali e si tiene la tabella
// dei nomi. Se c'è una forma che non si sa riscrivere, tutto resta com'è.
func numera(s string) (string, map[int]string) {
	if !strings.Contains(s, "(?<") && !strings.Contains(s, "(?'") {
		return s, nil
	}
	rr := []rune(s)
	nomi, numeri := map[int]string{}, map[string]int{}
	// prima passata: i gruppi e i loro numeri
	type taglio struct {
		da, a int // [da, a) di rr
		testo string
	}
	var tagli []taglio
	type rif struct {
		da, a int
		nome  string
		cond  bool
	}
	var rinvii []rif
	nome := func(i int, fine rune) (string, int) { // il nome da i e dove finisce
		j := i
		for j < len(rr) && (rr[j] == '_' || unicode.IsLetter(rr[j]) || unicode.IsDigit(rr[j])) {
			j++
		}
		if j == i || j >= len(rr) || rr[j] != fine {
			return "", 0
		}
		return string(rr[i:j]), j + 1
	}
	n, classe := 0, false
	at := func(i int) rune {
		if i < len(rr) {
			return rr[i]
		}
		return 0
	}
	for i := 0; i < len(rr); i++ {
		switch c := rr[i]; {
		case c == '\\':
			if at(i+1) == 'k' && !classe {
				f := map[rune]rune{'<': '>', '\'': '\'', '{': '}'}[at(i+2)]
				if x, j := nome(i+3, f); f != 0 && j > 0 {
					rinvii = append(rinvii, rif{i, j, x, false})
				}
			}
			i++
		case classe:
			classe = c != ']'
		case c == '[':
			classe = true
			// ] subito dopo [ o [^ è un carattere
			if at(i+1) == '^' {
				i++
			}
			if at(i+1) == ']' {
				i++
			}
		case c != '(':
		case at(i+1) != '?':
			n++
		case at(i+2) == '(':
			if x, j := nome(i+3, ')'); j > 0 {
				rinvii = append(rinvii, rif{i + 3, j - 1, x, true})
			}
			// la condizione non è un gruppo
			i += 2
		case at(i+2) == '<' && at(i+3) != '=' && at(i+3) != '!', at(i+2) == '\'':
			f := '>'
			if at(i+2) == '\'' {
				f = '\''
			}
			x, j := nome(i+3, f)
			if j == 0 || unicode.IsDigit([]rune(x)[0]) {
				return s, nil
			}
			if _, gia := numeri[x]; gia {
				return s, nil
			}
			n++
			nomi[n], numeri[x] = x, n
			tagli = append(tagli, taglio{i, j, "("})
		}
	}
	for _, r := range rinvii {
		k, ok := numeri[r.nome]
		if !ok {
			if r.cond {
				continue
			}
			return s, nil // l'errore lo dà regexp2, con il nome
		}
		t := strconv.Itoa(k)
		if !r.cond {
			t = `(?:\` + t + `)`
		}
		tagli = append(tagli, taglio{r.da, r.a, t})
	}
	sort.Slice(tagli, func(a, b int) bool { return tagli[a].da < tagli[b].da })
	var b strings.Builder
	q := 0
	for _, t := range tagli {
		b.WriteString(string(rr[q:t.da]))
		b.WriteString(t.testo)
		q = t.a
	}
	b.WriteString(string(rr[q:]))
	return b.String(), nomi
}

// unicodeEsteso porta alla sintassi di regexp2 le forme comuni altrove:
// (?P<nome>…) di Python e Go, \x{HHHH} di Perl, [[:alpha:]] POSIX.
func unicodeEsteso(s string) string {
	s = strings.ReplaceAll(s, "(?P<", "(?<")
	s = pyRif.ReplaceAllString(s, `\k<$1>`)
	if strings.Contains(s, "[:") {
		s = posix.Replace(s)
	}
	if !strings.Contains(s, `\x{`) {
		return s
	}
	rr := []rune(s)
	var b strings.Builder
	for i := 0; i < len(rr); i++ {
		if rr[i] != '\\' || i+1 >= len(rr) {
			b.WriteRune(rr[i])
			continue
		}
		if rr[i+1] == 'x' && i+2 < len(rr) && rr[i+2] == '{' {
			if t, n := carattere(rr[i:]); t != `\x` {
				b.WriteString(regexp2.Escape(t))
				i += n - 1
				continue
			}
		}
		b.WriteRune(rr[i])
		b.WriteRune(rr[i+1])
		i++
	}
	return b.String()
}
