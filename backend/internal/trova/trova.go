// Package trova: la ricerca di file per nome del selettore di Core:WM, con
// i glob e il sottoalbero.
//
// Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// La richiesta è un elenco di modelli separati da spazi (basta che uno
// corrisponda); quelli con «!» davanti escludono:
//
//	relazione            testo semplice: il nome lo contiene
//	*.png *.jpg          glob sul nome: * ? [abc] [!abc] [a-z]
//	*.{png,jpg}          graffe: le alternative
//	src/**/*.go          con «/»: glob sul percorso relativo alla cartella;
//	                     ** sono le cartelle a qualsiasi profondità
//	**/test/*            idem, a qualsiasi profondità
//	*.go !*_test.go      esclusione
//	"nome con spazi"     tra virgolette, uno solo
//
// Maiuscole come fd e ripgrep: senza maiuscole nella richiesta non contano,
// con una maiuscola sì. Un modello con «/» o «**» scende da sé nelle
// sottocartelle anche senza Sottoalbero.
package trova

import (
	"context"
	"io/fs"
	"os"
	"path/filepath"
	"regexp"
	"strings"
	"unicode"
)

// Opzioni della ricerca.
type Opzioni struct {
	Sottoalbero  bool     // scende nelle sottocartelle
	Profondita   int      // profondità massima (0: senza limite, entro 64)
	Nascosti     bool     // anche i nomi con il punto davanti (e le loro cartelle)
	SoloCartelle bool     // solo cartelle
	SoloFile     bool     // solo file (e collegamenti a file)
	Tipi         []string // glob sul nome che il risultato deve rispettare (tipo di file scelto)
	Limite       int      // risultati al più (0: 5000)
}

// Voce: un risultato.
type Voce struct {
	Path     string `json:"path"`
	Rel      string `json:"rel"`
	Name     string `json:"name"`
	Dir      bool   `json:"dir"`
	Size     int64  `json:"size"`
	Modified int64  `json:"mtime"` // millisecondi (per Date di QML)
}

type modello struct {
	re       *regexp.Regexp
	percorso bool // confronta il percorso relativo, non il nome
}

// Richiesta compilata.
type Richiesta struct {
	si, no   []modello
	tipi     []*regexp.Regexp
	profondo bool // un modello chiede le sottocartelle
	livelli  int  // senza Sottoalbero: fin dove servono i modelli con «/» (0: senza limite, con **)
	nascosti bool // un modello nomina un nome nascosto (.config/…): ci si entra
}

// Dividi separa i modelli: spazi, con le virgolette per tenerli insieme.
func Dividi(q string) []string {
	var out []string
	var cur strings.Builder
	quote := rune(0)
	dentro := false
	for _, r := range q {
		switch {
		case quote != 0 && r == quote:
			quote = 0
		case quote == 0 && (r == '"' || r == '\''):
			quote, dentro = r, true
		case quote == 0 && unicode.IsSpace(r):
			if dentro {
				out = append(out, cur.String())
				cur.Reset()
				dentro = false
			}
		default:
			cur.WriteRune(r)
			dentro = true
		}
	}
	if dentro {
		out = append(out, cur.String())
	}
	return out
}

// eGlob: il modello usa caratteri speciali.
func eGlob(s string) bool { return strings.ContainsAny(s, "*?[{") }

// Compila prepara la richiesta; tipi sono i glob del tipo di file scelto.
func Compila(q string, tipi []string) (*Richiesta, error) {
	parti := Dividi(q)
	maiuscole := false
	for _, p := range parti {
		if strings.IndexFunc(p, unicode.IsUpper) >= 0 {
			maiuscole = true
		}
	}
	r := &Richiesta{}
	for _, p := range parti {
		neg := strings.HasPrefix(p, "!") && len(p) > 1
		if neg {
			p = p[1:]
		}
		m, err := compilaUno(p, !maiuscole)
		if err != nil {
			return nil, err
		}
		if !neg {
			pulito := strings.TrimPrefix(strings.TrimPrefix(p, "./"), "/")
			if strings.HasPrefix(pulito, ".") || strings.Contains(pulito, "/.") {
				r.nascosti = true
			}
			if m.percorso {
				// quanti livelli servono: tanti quanti i pezzi del percorso,
				// senza limite con **
				n := strings.Count(pulito, "/") + 1
				if strings.Contains(pulito, "**") {
					n = 0
				}
				if !r.profondo || (r.livelli != 0 && (n == 0 || n > r.livelli)) {
					r.livelli = n
				}
				r.profondo = true
			}
		}
		if neg {
			r.no = append(r.no, m)
		} else {
			r.si = append(r.si, m)
		}
	}
	for _, t := range tipi {
		t = strings.TrimSpace(t)
		if t == "" {
			continue
		}
		re, err := regexp.Compile("^(?i)" + GlobRegexp(t) + "$")
		if err != nil {
			return nil, err
		}
		r.tipi = append(r.tipi, re)
	}
	return r, nil
}

func compilaUno(p string, ignora bool) (modello, error) {
	flag := ""
	if ignora {
		flag = "(?i)"
	}
	// «./x» o «/x»: rispetto alla cartella di partenza
	p = strings.TrimPrefix(strings.TrimPrefix(p, "./"), "/")
	percorso := strings.Contains(p, "/") || strings.Contains(p, "**")
	var expr string
	if eGlob(p) || percorso {
		expr = "^" + GlobRegexp(p) + "$"
	} else {
		expr = regexp.QuoteMeta(p) // testo semplice: contenuto nel nome
	}
	re, err := regexp.Compile(flag + expr)
	return modello{re: re, percorso: percorso}, err
}

// GlobRegexp traduce un glob in espressione regolare (senza ancore):
// ** attraversa le cartelle, * e ? no, [..] classi ([!..] negata), {a,b}
// alternative (anche annidate), \ toglie il significato al carattere dopo.
func GlobRegexp(g string) string {
	var b strings.Builder
	rs := []rune(g)
	graffe := 0
	for i := 0; i < len(rs); i++ {
		c := rs[i]
		switch c {
		case '\\':
			if i+1 < len(rs) {
				i++
				b.WriteString(regexp.QuoteMeta(string(rs[i])))
			} else {
				b.WriteString(`\\`)
			}
		case '*':
			if i+1 < len(rs) && rs[i+1] == '*' {
				i++
				// «**/»: zero o più cartelle intere
				if i+1 < len(rs) && rs[i+1] == '/' {
					i++
					b.WriteString(`(?:.*/)?`)
				} else {
					b.WriteString(`.*`)
				}
			} else {
				b.WriteString(`[^/]*`)
			}
		case '?':
			b.WriteString(`[^/]`)
		case '[':
			j := i + 1
			if j < len(rs) && (rs[j] == '!' || rs[j] == '^') {
				j++
			}
			if j < len(rs) && rs[j] == ']' {
				j++
			}
			for j < len(rs) && rs[j] != ']' {
				j++
			}
			if j >= len(rs) {
				b.WriteString(`\[`) // classe non chiusa: è un carattere
				continue
			}
			cl := rs[i+1 : j]
			b.WriteByte('[')
			if len(cl) > 0 && (cl[0] == '!' || cl[0] == '^') {
				b.WriteByte('^')
				cl = cl[1:]
			}
			for _, x := range cl {
				if x == '\\' || x == '[' || x == ']' {
					b.WriteByte('\\')
				}
				b.WriteRune(x)
			}
			b.WriteByte(']')
			i = j
		case '{':
			if strings.ContainsRune(string(rs[i:]), '}') {
				graffe++
				b.WriteString(`(?:`)
			} else {
				b.WriteString(`\{`)
			}
		case '}':
			if graffe > 0 {
				graffe--
				b.WriteByte(')')
			} else {
				b.WriteString(`\}`)
			}
		case ',':
			if graffe > 0 {
				b.WriteByte('|')
			} else {
				b.WriteByte(',')
			}
		default:
			b.WriteString(regexp.QuoteMeta(string(c)))
		}
	}
	for ; graffe > 0; graffe-- {
		b.WriteByte(')')
	}
	return b.String()
}

// Vuota: niente da cercare (solo esclusioni o nulla).
func (r *Richiesta) Vuota() bool { return len(r.si) == 0 }

// Profonda: la richiesta scende da sé nelle sottocartelle.
func (r *Richiesta) Profonda() bool { return r.profondo }

// Corrisponde: rel è il percorso relativo alla cartella di partenza, con «/».
func (r *Richiesta) Corrisponde(rel string, dir bool) bool {
	nome := rel[strings.LastIndexByte(rel, '/')+1:]
	prova := func(m modello) bool {
		if m.percorso {
			return m.re.MatchString(rel)
		}
		return m.re.MatchString(nome)
	}
	ok := false
	for _, m := range r.si {
		if prova(m) {
			ok = true
			break
		}
	}
	if !ok {
		return false
	}
	for _, m := range r.no {
		if prova(m) {
			return false
		}
	}
	if len(r.tipi) > 0 && !dir {
		ok = false
		for _, t := range r.tipi {
			if t.MatchString(nome) {
				ok = true
				break
			}
		}
	}
	return ok
}

// escluse: cartelle virtuali o di sistema dove non si scende (enormi o
// infinite); si cercano solo se si parte da lì.
var escluse = map[string]bool{"/proc": true, "/sys": true, "/dev": true, "/run": true}

// Cerca scorre root (in ampiezza: prima i risultati vicini) e chiama trovato
// per ogni risultato; si ferma a Limite, alla fine o con ctx. Restituisce
// quanti risultati e se si è fermata al limite.
func Cerca(ctx context.Context, root string, r *Richiesta, o Opzioni, trovato func(Voce)) (int, bool, error) {
	root = filepath.Clean(root)
	lim := o.Limite
	if lim <= 0 {
		lim = 5000
	}
	prof := o.Profondita
	if prof <= 0 || prof > 64 {
		prof = 64
	}
	if !o.Sottoalbero {
		// senza sottocartelle: solo la cartella, o quanto chiedono i
		// modelli con «/» (src/*.go: due livelli; con ** tutti)
		switch {
		case !r.profondo:
			prof = 1
		case r.livelli > 0 && r.livelli < prof:
			prof = r.livelli
		}
	}
	nascosti := o.Nascosti || r.nascosti
	type cart struct {
		abs, rel string
		liv      int
	}
	coda := []cart{{root, "", 1}}
	n := 0
	for len(coda) > 0 {
		if ctx.Err() != nil {
			return n, false, ctx.Err()
		}
		c := coda[0]
		coda = coda[1:]
		voci, err := os.ReadDir(c.abs)
		if err != nil {
			continue // cartelle non leggibili: si va avanti
		}
		for _, v := range voci {
			nome := v.Name()
			if !nascosti && strings.HasPrefix(nome, ".") {
				continue
			}
			abs := filepath.Join(c.abs, nome)
			rel := nome
			if c.rel != "" {
				rel = c.rel + "/" + nome
			}
			dir := v.IsDir()
			var info fs.FileInfo
			if v.Type()&fs.ModeSymlink != 0 {
				// un collegamento vale per ciò a cui punta, ma non si segue
				// nelle cartelle (niente giri infiniti)
				if st, err := os.Stat(abs); err == nil {
					info, dir = st, st.IsDir()
				}
			} else if v.IsDir() && c.liv < prof && !escluse[abs] {
				coda = append(coda, cart{abs, rel, c.liv + 1})
			}
			if (o.SoloCartelle && !dir) || (o.SoloFile && dir) {
				continue
			}
			if !r.Corrisponde(rel, dir) {
				continue
			}
			if info == nil {
				info, _ = v.Info()
			}
			x := Voce{Path: abs, Rel: rel, Name: nome, Dir: dir}
			if info != nil {
				if !dir {
					x.Size = info.Size()
				}
				x.Modified = info.ModTime().UnixMilli()
			}
			trovato(x)
			n++
			if n >= lim {
				return n, true, nil
			}
		}
	}
	return n, false, nil
}
