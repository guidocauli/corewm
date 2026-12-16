// cerca.go — Core:Index — Guido Cauli <guido.cauli@gmail.com>
//
// Ricerca nell'indice. La richiesta è testo libero più filtri:
//   tag:fattura   tag:"fattura elettronica"   (tag automatici, argomenti, utente)
//   type:pdf|text|code|office|html|markdown|epub|image|audio|video|archive|altro MIME
//   in:~/Lavoro   (sotto una cartella)
// Le parole cercano nel nome, titolo, contenuto, tag e cartelle (con il
// prefisso: "fatt" trova "fattura"), senza accenti; l'ordine è per rilevanza
// (BM25, il nome e i tag pesano più del contenuto), senza parole per data.

package index

import (
	"database/sql"
	"strings"
	"time"
	"unicode"
)

// Richiesta di ricerca.
type Richiesta struct {
	Testo  string   // parole libere
	Tag    []string // tutti questi tag
	Tipi   []string // uno di questi tipi
	Dentro string   // sotto questa cartella
	Max    int
}

// Risultato di una ricerca.
type Risultato struct {
	Path     string    `json:"path"`
	Name     string    `json:"name"`
	Dir      string    `json:"dir"`
	Mime     string    `json:"mime"`
	Formato  string    `json:"format"`
	Size     int64     `json:"size"`
	Mtime    time.Time `json:"modified"`
	Titolo   string    `json:"title,omitempty"`
	Tag      []string  `json:"tags"`
	Estratto string    `json:"snippet,omitempty"` // \x02 e \x03 intorno alle parole trovate
}

// Interpreta divide una richiesta scritta in testo e filtri.
func Interpreta(q string, max int) Richiesta {
	r := Richiesta{Max: max}
	var libere []string
	for _, t := range campi(q) {
		k, v, ok := strings.Cut(t, ":")
		if ok && v != "" {
			switch strings.ToLower(k) {
			case "tag", "#":
				r.Tag = append(r.Tag, strings.Trim(v, `"`))
				continue
			case "type", "tipo":
				r.Tipi = append(r.Tipi, strings.Split(strings.ToLower(v), ",")...)
				continue
			case "in", "dir":
				r.Dentro = Espandi(strings.Trim(v, `"`))
				continue
			}
		}
		if strings.HasPrefix(t, "#") && len(t) > 1 {
			r.Tag = append(r.Tag, strings.Trim(t[1:], `"`))
			continue
		}
		libere = append(libere, t)
	}
	r.Testo = strings.Join(libere, " ")
	return r
}

// campi: parole separate da spazi, con le virgolette che tengono insieme
func campi(q string) []string {
	var out []string
	var b strings.Builder
	dentro := false
	for _, r := range q {
		switch {
		case r == '"':
			dentro = !dentro
			b.WriteRune(r)
		case unicode.IsSpace(r) && !dentro:
			if b.Len() > 0 {
				out = append(out, b.String())
				b.Reset()
			}
		default:
			b.WriteRune(r)
		}
	}
	if b.Len() > 0 {
		out = append(out, b.String())
	}
	return out
}

// match: l'espressione FTS5 per le parole libere (ognuna con il prefisso;
// una frase tra virgolette resta una frase)
func match(t string) string {
	var parti []string
	for _, c := range campi(t) {
		frase := strings.HasPrefix(c, `"`) && strings.HasSuffix(c, `"`) && len(c) > 1
		var ws []string
		for _, w := range dividi(c, 0) {
			ws = append(ws, w.norm)
		}
		if len(ws) == 0 {
			continue
		}
		if frase {
			parti = append(parti, `"`+strings.Join(ws, " ")+`"`)
			continue
		}
		for _, w := range ws {
			parti = append(parti, `"`+w+`"*`)
		}
	}
	return strings.Join(parti, " AND ")
}

// condizione SQL per un tipo
func condTipo(t string) (string, []any) {
	switch t {
	case "pdf":
		return `d.mime = 'application/pdf'`, nil
	case "text", "testo":
		return `d.format IN ('text', 'markdown')`, nil
	case "code", "codice":
		return `d.format = 'code'`, nil
	case "office", "doc", "documenti":
		return `d.format IN ('odf', 'ooxml', 'rtf')`, nil
	case "html", "web":
		return `d.format = 'html'`, nil
	case "markdown", "md":
		return `d.format = 'markdown'`, nil
	case "epub", "ebook":
		return `d.format = 'epub'`, nil
	case "image", "immagini", "immagine":
		return `d.mime LIKE 'image/%'`, nil
	case "audio":
		return `d.mime LIKE 'audio/%'`, nil
	case "video":
		return `d.mime LIKE 'video/%'`, nil
	case "archive", "archivi":
		return `(d.mime LIKE '%zip%' OR d.mime LIKE '%tar%' OR d.mime LIKE '%compressed%' OR d.mime LIKE '%7z%' OR d.mime LIKE '%rar%')`, nil
	}
	if strings.Contains(t, "/") {
		return `d.mime LIKE ? ESCAPE '\'`, []any{like(t) + "%"}
	}
	// estensione
	return `lower(d.name) LIKE ? ESCAPE '\'`, []any{"%." + like(strings.TrimPrefix(t, "."))}
}

// Cerca nell'indice.
func (d *DB) Cerca(r Richiesta) ([]Risultato, error) {
	if r.Max <= 0 {
		r.Max = 50
	}
	var where []string
	var args []any
	m := match(r.Testo)
	// solo segni senza parole e nessun filtro: niente da cercare
	if m == "" && strings.TrimSpace(r.Testo) != "" && len(r.Tag) == 0 && len(r.Tipi) == 0 && r.Dentro == "" {
		return []Risultato{}, nil
	}
	from := `docs d`
	order := `d.mtime DESC`
	snippet := `''`
	if m != "" {
		from = `fts JOIN docs d ON d.id = fts.rowid`
		where = append(where, `fts MATCH ?`)
		args = append(args, m)
		order = `bm25(fts, 8.0, 5.0, 1.0, 6.0, 2.0)`
		snippet = `snippet(fts, 2, char(2), char(3), '…', 14)`
	}
	for _, t := range r.Tag {
		n := senzaAccenti(pulisciTag(t))
		where = append(where, `(EXISTS (SELECT 1 FROM usertags u WHERE u.path = d.path AND u.norm = ? AND u.removed = 0)
			OR (EXISTS (SELECT 1 FROM autotags a WHERE a.doc = d.id AND a.norm = ?)
			    AND NOT EXISTS (SELECT 1 FROM usertags u WHERE u.path = d.path AND u.norm = ? AND u.removed = 1)))`)
		args = append(args, n, n, n)
	}
	if len(r.Tipi) > 0 {
		var o []string
		for _, t := range r.Tipi {
			c, a := condTipo(strings.TrimSpace(t))
			o = append(o, c)
			args = append(args, a...)
		}
		where = append(where, "("+strings.Join(o, " OR ")+")")
	}
	if r.Dentro != "" && r.Dentro != "/" {
		where = append(where, `(d.dir = ? OR d.dir LIKE ? ESCAPE '\')`)
		args = append(args, r.Dentro, like(r.Dentro)+"/%")
	}
	q := `SELECT d.id, d.path, d.name, d.dir, d.mime, d.format, d.size, d.mtime, d.title, ` + snippet + ` FROM ` + from
	if len(where) > 0 {
		q += ` WHERE ` + strings.Join(where, " AND ")
	}
	q += ` ORDER BY ` + order + ` LIMIT ?`
	args = append(args, r.Max)
	rows, err := d.db.Query(q, args...)
	if err != nil {
		// una richiesta che FTS5 non capisce non è un errore dell'indice
		if strings.Contains(err.Error(), "fts5") || strings.Contains(err.Error(), "syntax") {
			return []Risultato{}, nil
		}
		return nil, err
	}
	type riga struct {
		id int64
		r  Risultato
	}
	var l []riga
	for rows.Next() {
		var x riga
		var mt int64
		var est sql.NullString
		if err := rows.Scan(&x.id, &x.r.Path, &x.r.Name, &x.r.Dir, &x.r.Mime, &x.r.Formato, &x.r.Size, &mt, &x.r.Titolo, &est); err != nil {
			rows.Close()
			return nil, err
		}
		x.r.Mtime = time.Unix(mt, 0)
		// un estratto senza parole trovate (corrispondenza solo nel nome o nei
		// tag) mostrerebbe l'inizio del file: niente
		if strings.ContainsRune(est.String, '\x02') {
			x.r.Estratto = strings.Join(strings.Fields(est.String), " ")
		}
		l = append(l, x)
	}
	rows.Close()
	out := make([]Risultato, 0, len(l))
	for _, x := range l {
		x.r.Tag = []string{}
		for _, t := range tagDi(d.db, x.id, x.r.Path) {
			if !t.Tolto && t.Kind != "topic" {
				x.r.Tag = append(x.r.Tag, t.Tag)
			}
			if len(x.r.Tag) >= 6 {
				break
			}
		}
		out = append(out, x.r)
	}
	return out, nil
}
