// db.go — Core:Index — Guido Cauli <guido.cauli@gmail.com>
//
// L'indice in SQLite (modernc.org/sqlite, senza cgo) con FTS5:
//   docs      un file: percorso, nome, cartella, tipo MIME, dimensione, data,
//             lingua, titolo, numero di parole
//   fts       testo cercabile (nome, titolo, contenuto, tag, percorso),
//             rowid = docs.id; tokenizzatore unicode61 senza accenti
//   vocab     fts5vocab: in quanti documenti c'è una parola (per il TF-IDF)
//   words     le parole più pesanti di ogni documento
//   autotags  tag e argomenti estratti (kind tag, topic)
//   usertags  tag dell'utente per percorso, e tag automatici tolti
//             (removed = 1); restano anche se il file si reindicizza

package index

import (
	"context"
	"database/sql"
	"errors"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"

	_ "modernc.org/sqlite"
)

const schema = `
PRAGMA journal_mode = WAL;
PRAGMA synchronous = NORMAL;
CREATE TABLE IF NOT EXISTS docs(
	id INTEGER PRIMARY KEY, path TEXT UNIQUE NOT NULL, name TEXT NOT NULL, dir TEXT NOT NULL,
	mime TEXT NOT NULL, format TEXT NOT NULL DEFAULT '', size INTEGER NOT NULL, mtime INTEGER NOT NULL,
	indexed INTEGER NOT NULL, lang TEXT NOT NULL DEFAULT '', title TEXT NOT NULL DEFAULT '',
	words INTEGER NOT NULL DEFAULT 0, error TEXT NOT NULL DEFAULT '');
CREATE INDEX IF NOT EXISTS docs_dir ON docs(dir);
CREATE VIRTUAL TABLE IF NOT EXISTS fts USING fts5(name, title, body, tags, path,
	tokenize = 'unicode61 remove_diacritics 2');
CREATE VIRTUAL TABLE IF NOT EXISTS vocab USING fts5vocab(fts, 'row');
CREATE TABLE IF NOT EXISTS words(doc INTEGER NOT NULL, word TEXT NOT NULL, norm TEXT NOT NULL,
	n INTEGER NOT NULL, weight REAL NOT NULL, PRIMARY KEY(doc, word)) WITHOUT ROWID;
CREATE TABLE IF NOT EXISTS autotags(doc INTEGER NOT NULL, tag TEXT NOT NULL, norm TEXT NOT NULL,
	kind TEXT NOT NULL, rank INTEGER NOT NULL, PRIMARY KEY(doc, kind, norm)) WITHOUT ROWID;
CREATE INDEX IF NOT EXISTS autotags_norm ON autotags(norm);
CREATE TABLE IF NOT EXISTS usertags(path TEXT NOT NULL, tag TEXT NOT NULL, norm TEXT NOT NULL,
	removed INTEGER NOT NULL DEFAULT 0, added INTEGER NOT NULL, PRIMARY KEY(path, norm)) WITHOUT ROWID;
CREATE INDEX IF NOT EXISTS usertags_norm ON usertags(norm);
CREATE TABLE IF NOT EXISTS meta(k TEXT PRIMARY KEY, v TEXT NOT NULL);
`

// quanti tag automatici per documento
const MaxTag = 8

// DB è l'indice aperto.
type DB struct {
	db   *sql.DB
	path string
	// durante una scansione: in quanti documenti c'è ogni parola (letto una
	// volta da vocab e aggiornato con i documenti nuovi; una ricerca in
	// vocab costa ~0,2 ms, troppo per 60 parole per documento)
	df map[string]int
}

// caricaDF legge tutta la frequenza delle parole (una volta per scansione).
func (d *DB) caricaDF() error {
	rows, err := d.db.Query(`SELECT term, doc FROM vocab`)
	if err != nil {
		return err
	}
	defer rows.Close()
	m := map[string]int{}
	for rows.Next() {
		var t string
		var n int
		if err := rows.Scan(&t, &n); err != nil {
			return err
		}
		m[t] = n
	}
	d.df = m
	return rows.Err()
}

// funzione df: dalla mappa della scansione, altrimenti da vocab
func (d *DB) dfFunc(q interface {
	QueryRow(string, ...any) *sql.Row
}) func(string) int {
	if d.df != nil {
		return func(t string) int { return d.df[t] }
	}
	return dfDa(q)
}

// Apri apre (e se serve crea) l'indice.
func Apri(p string) (*DB, error) {
	if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
		return nil, err
	}
	db, err := sql.Open("sqlite", "file:"+p+"?_pragma=busy_timeout(10000)&_pragma=foreign_keys(0)")
	if err != nil {
		return nil, err
	}
	db.SetMaxOpenConns(1) // un solo scrittore: niente "database is locked" interni
	if _, err := db.Exec(schema); err != nil {
		db.Close()
		return nil, fmt.Errorf("%s: %w", p, err)
	}
	return &DB{db: db, path: p}, nil
}

func (d *DB) Chiudi() error { return d.db.Close() }

// Doc: i dati di un file nell'indice.
type Doc struct {
	ID      int64     `json:"-"`
	Path    string    `json:"path"`
	Name    string    `json:"name"`
	Dir     string    `json:"dir"`
	Mime    string    `json:"mime"`
	Formato string    `json:"format"`
	Size    int64     `json:"size"`
	Mtime   time.Time `json:"modified"`
	Lingua  string    `json:"lang,omitempty"`
	Titolo  string    `json:"title,omitempty"`
	Parole  int       `json:"words"`
	Errore  string    `json:"error,omitempty"`
	Indic   time.Time `json:"indexed"`
}

// noto: dimensione e data di un percorso già nell'indice
type noto struct {
	id          int64
	size, mtime int64
}

func (d *DB) noti(dentro []string) (map[string]noto, error) {
	out := map[string]noto{}
	rows, err := d.db.Query(`SELECT id, path, size, mtime FROM docs`)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	for rows.Next() {
		var n noto
		var p string
		if err := rows.Scan(&n.id, &p, &n.size, &n.mtime); err != nil {
			return nil, err
		}
		out[p] = n
	}
	return out, rows.Err()
}

func nTot(q interface {
	QueryRow(string, ...any) *sql.Row
}) int {
	var n int
	q.QueryRow(`SELECT count(*) FROM docs`).Scan(&n)
	return n
}

// df: in quanti documenti compare una parola (normalizzata)
func dfDa(q interface {
	QueryRow(string, ...any) *sql.Row
}) func(string) int {
	cache := map[string]int{}
	return func(norm string) int {
		if v, ok := cache[norm]; ok {
			return v
		}
		var n int
		q.QueryRow(`SELECT doc FROM vocab WHERE term = ?`, norm).Scan(&n)
		cache[norm] = n
		return n
	}
}

// salva un documento (in una transazione): dati, testo cercabile, parole,
// argomenti e tag. id > 0 sostituisce quello esistente.
func (d *DB) salva(tx *sql.Tx, doc Doc, c Contenuto, a Analisi, n int) error {
	var id int64
	err := tx.QueryRow(`SELECT id FROM docs WHERE path = ?`, doc.Path).Scan(&id)
	switch {
	case errors.Is(err, sql.ErrNoRows):
		r, err := tx.Exec(`INSERT INTO docs(path, name, dir, mime, format, size, mtime, indexed, lang, title, words, error)
			VALUES(?,?,?,?,?,?,?,?,?,?,?,?)`, doc.Path, doc.Name, doc.Dir, doc.Mime, c.Formato, doc.Size, doc.Mtime.Unix(),
			time.Now().Unix(), a.Lingua, c.Titolo, a.Totale, doc.Errore)
		if err != nil {
			return err
		}
		id, _ = r.LastInsertId()
		n++
	case err != nil:
		return err
	default:
		if _, err := tx.Exec(`UPDATE docs SET name=?, dir=?, mime=?, format=?, size=?, mtime=?, indexed=?, lang=?, title=?, words=?, error=? WHERE id=?`,
			doc.Name, doc.Dir, doc.Mime, c.Formato, doc.Size, doc.Mtime.Unix(), time.Now().Unix(), a.Lingua, c.Titolo, a.Totale, doc.Errore, id); err != nil {
			return err
		}
		for _, t := range []string{"fts WHERE rowid", "words WHERE doc", "autotags WHERE doc"} {
			if _, err := tx.Exec(`DELETE FROM `+t+` = ?`, id); err != nil {
				return err
			}
		}
	}
	for _, p := range a.Parole {
		if _, err := tx.Exec(`INSERT OR REPLACE INTO words(doc, word, norm, n, weight) VALUES(?,?,?,?,?)`, id, p.Forma, p.Norm, p.N, p.Peso); err != nil {
			return err
		}
	}
	for i, t := range a.Argomenti {
		// un argomento che hanno già troppi documenti è formulario
		if formulario(tx, senzaAccenti(t), n) {
			continue
		}
		if _, err := tx.Exec(`INSERT OR IGNORE INTO autotags(doc, tag, norm, kind, rank) VALUES(?,?,?,?,?)`, id, t, senzaAccenti(t), "topic", i); err != nil {
			return err
		}
	}
	// i tag prima del testo cercabile: così l'FTS si scrive una volta sola
	// (ogni aggiornamento di una riga FTS5 rilegge tutto il testo). Il
	// documento conta già nella frequenza delle sue parole.
	df := d.dfFunc(tx)
	if d.df != nil {
		for _, t := range a.Termini {
			d.df[t]++
		}
	} else {
		suoi := make(map[string]bool, len(a.Termini))
		for _, t := range a.Termini {
			suoi[t] = true
		}
		base := df
		df = func(t string) int {
			if suoi[t] {
				return base(t) + 1
			}
			return base(t)
		}
	}
	if err := taggaDoc(tx, id, a.Parole, n, df); err != nil {
		return err
	}
	_, err = tx.Exec(`INSERT INTO fts(rowid, name, title, body, tags, path) VALUES(?,?,?,?,?,?)`,
		id, doc.Name, c.Titolo, c.Testo, testoTag(tx, id, doc.Path), percorsoCercabile(doc.Dir))
	return err
}

// le cartelle del percorso come parole ("/home/guido/Lavoro/CNR" → "home guido Lavoro CNR")
func percorsoCercabile(dir string) string {
	return strings.ReplaceAll(strings.Trim(dir, "/"), "/", " ")
}

func taggaDoc(tx *sql.Tx, id int64, parole []Conteggio, n int, df func(string) int) error {
	if _, err := tx.Exec(`DELETE FROM autotags WHERE doc = ? AND kind = 'tag'`, id); err != nil {
		return err
	}
	for i, t := range ScegliTag(parole, n, df, MaxTag) {
		if _, err := tx.Exec(`INSERT OR IGNORE INTO autotags(doc, tag, norm, kind, rank) VALUES(?,?,?,?,?)`, id, t, senzaAccenti(t), "tag", i); err != nil {
			return err
		}
	}
	return nil
}

// parole di un documento salvate (per ricalcolare i tag)
func paroleDi(q interface {
	Query(string, ...any) (*sql.Rows, error)
}, id int64) ([]Conteggio, error) {
	rows, err := q.Query(`SELECT word, norm, n, weight FROM words WHERE doc = ? ORDER BY weight DESC`, id)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	var out []Conteggio
	for rows.Next() {
		var c Conteggio
		if err := rows.Scan(&c.Forma, &c.Norm, &c.N, &c.Peso); err != nil {
			return nil, err
		}
		out = append(out, c)
	}
	return out, rows.Err()
}

// soglia degli argomenti: oltre il 15% dei documenti (con almeno 20
// documenti) una frase è formulario ("free software", "copyright notice")
func sogliaArgomenti(n int) int {
	if n < 20 {
		return n + 1
	}
	return max(3, n*15/100)
}

func formulario(q querier, norm string, n int) bool {
	var c int
	q.QueryRow(`SELECT count(*) FROM autotags WHERE norm = ? AND kind = 'topic'`, norm).Scan(&c)
	return c >= sogliaArgomenti(n)
}

// togliFormulario toglie gli argomenti diventati troppo comuni.
func togliFormulario(tx *sql.Tx, n int) error {
	_, err := tx.Exec(`DELETE FROM autotags WHERE kind = 'topic' AND norm IN
		(SELECT norm FROM autotags WHERE kind = 'topic' GROUP BY norm HAVING count(*) >= ?)`, sogliaArgomenti(n))
	return err
}

// Ritagga ricalcola i tag di tutti i documenti (quando l'indice è cresciuto
// o calato molto, la frequenza delle parole cambia).
func (d *DB) Ritagga(ctx context.Context) error {
	tx, err := d.db.BeginTx(ctx, nil)
	if err != nil {
		return err
	}
	defer tx.Rollback()
	n := nTot(tx)
	df := d.dfFunc(tx)
	if err := togliFormulario(tx, n); err != nil {
		return err
	}
	rows, err := tx.Query(`SELECT id, path FROM docs`)
	if err != nil {
		return err
	}
	type dp struct {
		id int64
		p  string
	}
	var l []dp
	for rows.Next() {
		var x dp
		rows.Scan(&x.id, &x.p)
		l = append(l, x)
	}
	rows.Close()
	for _, x := range l {
		if ctx.Err() != nil {
			return ctx.Err()
		}
		p, err := paroleDi(tx, x.id)
		if err != nil {
			return err
		}
		if err := taggaDoc(tx, x.id, p, n, df); err != nil {
			return err
		}
		if err := aggiornaTagFTS(tx, x.id, x.p); err != nil {
			return err
		}
	}
	if _, err := tx.Exec(`INSERT OR REPLACE INTO meta(k, v) VALUES('tagged_docs', ?)`, fmt.Sprint(n)); err != nil {
		return err
	}
	return tx.Commit()
}

// Tag di un file, come li vede l'utente.
type Tag struct {
	Tag    string `json:"tag"`
	Kind   string `json:"kind"`              // tag (automatico), topic, user
	Tolto  bool   `json:"removed,omitempty"` // automatico tolto dall'utente
	Utente bool   `json:"-"`
}

type querier interface {
	Query(string, ...any) (*sql.Rows, error)
	QueryRow(string, ...any) *sql.Row
	Exec(string, ...any) (sql.Result, error)
}

// tagDi: automatici, argomenti e dell'utente (con quelli tolti segnati)
func tagDi(q querier, id int64, path string) []Tag {
	var out []Tag
	tolti := map[string]bool{}
	utente := map[string]bool{}
	if rows, err := q.Query(`SELECT tag, norm, removed FROM usertags WHERE path = ? ORDER BY added`, path); err == nil {
		for rows.Next() {
			var t, n string
			var r int
			rows.Scan(&t, &n, &r)
			if r == 1 {
				tolti[n] = true
			} else {
				utente[n] = true
				out = append(out, Tag{Tag: t, Kind: "user", Utente: true})
			}
		}
		rows.Close()
	}
	if id > 0 {
		if rows, err := q.Query(`SELECT tag, norm, kind FROM autotags WHERE doc = ? ORDER BY kind = 'topic', rank`, id); err == nil {
			for rows.Next() {
				var t, n, k string
				rows.Scan(&t, &n, &k)
				if utente[n] {
					continue
				}
				out = append(out, Tag{Tag: t, Kind: k, Tolto: tolti[n]})
			}
			rows.Close()
		}
	}
	return out
}

// i tag nel testo cercabile: automatici non tolti, argomenti e dell'utente
func testoTag(q querier, id int64, path string) string {
	var l []string
	for _, t := range tagDi(q, id, path) {
		if !t.Tolto {
			l = append(l, t.Tag)
		}
	}
	return strings.Join(l, " ; ")
}

// aggiornaTagFTS riscrive i tag nell'FTS solo se sono cambiati (FTS5
// riscrive tutta la riga, testo compreso)
func aggiornaTagFTS(q querier, id int64, path string) error {
	nuovi := testoTag(q, id, path)
	var vecchi string
	if q.QueryRow(`SELECT tags FROM fts WHERE rowid = ?`, id).Scan(&vecchi) == nil && vecchi == nuovi {
		return nil
	}
	_, err := q.Exec(`UPDATE fts SET tags = ? WHERE rowid = ?`, nuovi, id)
	return err
}

// rimuovi un documento (i tag dell'utente restano finché non si toglie il file
// per sempre: vedi Pulisci)
func rimuovi(q querier, id int64) error {
	for _, t := range []string{"docs WHERE id", "fts WHERE rowid", "words WHERE doc", "autotags WHERE doc"} {
		if _, err := q.Exec(`DELETE FROM `+t+` = ?`, id); err != nil {
			return err
		}
	}
	return nil
}

// sposta: un file rinominato o spostato tiene indice e tag dell'utente.
func sposta(q querier, da, a string) error {
	nome, dir := filepath.Base(a), filepath.Dir(a)
	var id int64
	if err := q.QueryRow(`SELECT id FROM docs WHERE path = ?`, da).Scan(&id); err == nil {
		q.Exec(`DELETE FROM docs WHERE path = ? AND id <> ?`, a, id)
		if _, err := q.Exec(`UPDATE docs SET path = ?, name = ?, dir = ? WHERE id = ?`, a, nome, dir, id); err != nil {
			return err
		}
		if _, err := q.Exec(`UPDATE fts SET name = ?, path = ? WHERE rowid = ?`, nome, percorsoCercabile(dir), id); err != nil {
			return err
		}
	}
	_, err := q.Exec(`UPDATE OR REPLACE usertags SET path = ? WHERE path = ?`, a, da)
	return err
}

// SpostaCartella: tutto quello che sta sotto una cartella spostata.
func spostaCartella(q querier, da, a string) error {
	rows, err := q.Query(`SELECT path FROM docs WHERE path LIKE ? ESCAPE '\'`, like(da)+"/%")
	if err != nil {
		return err
	}
	var l []string
	for rows.Next() {
		var p string
		rows.Scan(&p)
		l = append(l, p)
	}
	rows.Close()
	for _, p := range l {
		if err := sposta(q, p, a+strings.TrimPrefix(p, da)); err != nil {
			return err
		}
	}
	_, err = q.Exec(`UPDATE OR REPLACE usertags SET path = ? || substr(path, ?) WHERE path LIKE ? ESCAPE '\'`, a, len(da)+1, like(da)+"/%")
	return err
}

func like(s string) string {
	return strings.NewReplacer(`\`, `\\`, `%`, `\%`, `_`, `\_`).Replace(s)
}

// ---------------------------------------------------------------- tag utente

// CambiaTag aggiunge e toglie tag dell'utente su un file (anche non
// indicizzato). Togliere un tag automatico lo nasconde per quel file.
func (d *DB) CambiaTag(path string, aggiungi, togli []string) error {
	tx, err := d.db.Begin()
	if err != nil {
		return err
	}
	defer tx.Rollback()
	ora := time.Now().UnixNano()
	for i, t := range aggiungi {
		t = pulisciTag(t)
		if t == "" {
			continue
		}
		if _, err := tx.Exec(`INSERT INTO usertags(path, tag, norm, removed, added) VALUES(?,?,?,0,?)
			ON CONFLICT(path, norm) DO UPDATE SET tag = excluded.tag, removed = 0, added = excluded.added`, path, t, senzaAccenti(t), ora+int64(i)); err != nil {
			return err
		}
	}
	var id int64
	tx.QueryRow(`SELECT id FROM docs WHERE path = ?`, path).Scan(&id)
	for _, t := range togli {
		n := senzaAccenti(pulisciTag(t))
		if n == "" {
			continue
		}
		var auto int
		tx.QueryRow(`SELECT count(*) FROM autotags WHERE doc = ? AND norm = ?`, id, n).Scan(&auto)
		if auto > 0 {
			if _, err := tx.Exec(`INSERT INTO usertags(path, tag, norm, removed, added) VALUES(?,?,?,1,?)
				ON CONFLICT(path, norm) DO UPDATE SET removed = 1`, path, strings.ToLower(strings.TrimSpace(t)), n, ora); err != nil {
				return err
			}
		} else if _, err := tx.Exec(`DELETE FROM usertags WHERE path = ? AND norm = ?`, path, n); err != nil {
			return err
		}
	}
	if id > 0 {
		if err := aggiornaTagFTS(tx, id, path); err != nil {
			return err
		}
	}
	return tx.Commit()
}

// RipristinaTag: un tag automatico tolto torna visibile.
func (d *DB) RipristinaTag(path, tag string) error {
	_, err := d.db.Exec(`DELETE FROM usertags WHERE path = ? AND norm = ? AND removed = 1`, path, senzaAccenti(pulisciTag(tag)))
	if err != nil {
		return err
	}
	var id int64
	d.db.QueryRow(`SELECT id FROM docs WHERE path = ?`, path).Scan(&id)
	if id > 0 {
		return aggiornaTagFTS(d.db, id, path)
	}
	return nil
}

func pulisciTag(t string) string {
	t = strings.ToLower(strings.Join(strings.Fields(t), " "))
	if len([]rune(t)) > 40 {
		t = string([]rune(t)[:40])
	}
	return strings.Trim(t, " ,;#")
}

// ---------------------------------------------------------------- lettura

// Info: tutto quello che l'indice sa di un file.
type Info struct {
	Indicizzato bool        `json:"indexed"`
	Doc         *Doc        `json:"doc,omitempty"`
	Tag         []Tag       `json:"tags"`
	Parole      []Conteggio `json:"words"`
	Dentro      bool        `json:"in_folders"` // in una cartella indicizzata
}

func (d *DB) Info(path string) (Info, error) {
	out := Info{Tag: []Tag{}, Parole: []Conteggio{}}
	var doc Doc
	var mt, ix int64
	err := d.db.QueryRow(`SELECT id, path, name, dir, mime, format, size, mtime, indexed, lang, title, words, error FROM docs WHERE path = ?`, path).
		Scan(&doc.ID, &doc.Path, &doc.Name, &doc.Dir, &doc.Mime, &doc.Formato, &doc.Size, &mt, &ix, &doc.Lingua, &doc.Titolo, &doc.Parole, &doc.Errore)
	if err == nil {
		doc.Mtime, doc.Indic = time.Unix(mt, 0), time.Unix(ix, 0)
		out.Indicizzato, out.Doc = true, &doc
		if p, err := paroleDi(d.db, doc.ID); err == nil {
			sort.SliceStable(p, func(i, j int) bool { return p[i].N > p[j].N })
			for _, c := range p {
				if c.N > 0 {
					out.Parole = append(out.Parole, c)
				}
				if len(out.Parole) >= 25 {
					break
				}
			}
		}
	} else if !errors.Is(err, sql.ErrNoRows) {
		return out, err
	}
	out.Tag = tagDi(d.db, doc.ID, path)
	if out.Tag == nil {
		out.Tag = []Tag{}
	}
	return out, nil
}

// Conto di un tag nell'indice.
type ContoTag struct {
	Tag  string `json:"tag"`
	N    int    `json:"count"`
	Kind string `json:"kind"` // user, tag, topic (il più "forte")
}

// Tags: i tag dell'indice con quanti file li hanno (prefisso facoltativo).
func (d *DB) Tags(prefisso string, max int) ([]ContoTag, error) {
	p := like(senzaAccenti(prefisso)) + "%"
	rows, err := d.db.Query(`
		SELECT tag, norm, kind FROM (
			SELECT u.tag, u.norm, 'user' AS kind, u.path FROM usertags u WHERE u.removed = 0 AND u.norm LIKE ? ESCAPE '\'
			UNION ALL
			SELECT a.tag, a.norm, a.kind, d.path FROM autotags a JOIN docs d ON d.id = a.doc
			WHERE a.norm LIKE ? ESCAPE '\' AND NOT EXISTS (SELECT 1 FROM usertags u WHERE u.path = d.path AND u.norm = a.norm))`, p, p)
	if err != nil {
		return nil, err
	}
	defer rows.Close()
	conti := map[string]*ContoTag{}
	forza := map[string]int{"user": 3, "tag": 2, "topic": 1}
	for rows.Next() {
		var t, n, k string
		rows.Scan(&t, &n, &k)
		c := conti[n]
		if c == nil {
			c = &ContoTag{Tag: t, Kind: k}
			conti[n] = c
		}
		c.N++
		if forza[k] > forza[c.Kind] {
			c.Kind, c.Tag = k, t
		}
	}
	out := []ContoTag{}
	for _, c := range conti {
		out = append(out, *c)
	}
	sort.Slice(out, func(i, j int) bool {
		if out[i].N != out[j].N {
			return out[i].N > out[j].N
		}
		return out[i].Tag < out[j].Tag
	})
	if max > 0 && len(out) > max {
		out = out[:max]
	}
	return out, nil
}

// Stato dell'indice.
type Stato struct {
	File      string         `json:"file"`
	Documenti int            `json:"documents"`
	ConTesto  int            `json:"with_text"`
	Parole    int64          `json:"words"`
	Formati   map[string]int `json:"formats"`
	Byte      int64          `json:"db_size"`
	Ultimo    time.Time      `json:"last_scan"`
	TagUtente int            `json:"user_tags"`
	Cartelle  []string       `json:"folders"`
	Servizio  bool           `json:"service_running"`
}

func (d *DB) Stato() (Stato, error) {
	s := Stato{File: d.path, Formati: map[string]int{}, Cartelle: Carica().Cartelle}
	if s.Cartelle == nil {
		s.Cartelle = []string{} // [] e non null nel JSON (Core:File)
	}
	d.db.QueryRow(`SELECT count(*), coalesce(sum(words), 0), coalesce(sum(format <> ''), 0) FROM docs`).Scan(&s.Documenti, &s.Parole, &s.ConTesto)
	rows, err := d.db.Query(`SELECT format, count(*) FROM docs GROUP BY format`)
	if err != nil {
		return s, err
	}
	for rows.Next() {
		var f string
		var n int
		rows.Scan(&f, &n)
		if f == "" {
			f = "other"
		}
		s.Formati[f] = n
	}
	rows.Close()
	d.db.QueryRow(`SELECT count(*) FROM usertags WHERE removed = 0`).Scan(&s.TagUtente)
	var v string
	if d.db.QueryRow(`SELECT v FROM meta WHERE k = 'last_scan'`).Scan(&v) == nil {
		if t, err := time.Parse(time.RFC3339, v); err == nil {
			s.Ultimo = t
		}
	}
	for _, f := range []string{d.path, d.path + "-wal"} {
		if st, err := os.Stat(f); err == nil {
			s.Byte += st.Size()
		}
	}
	return s, nil
}

// Svuota toglie tutti i documenti (i tag dell'utente restano).
func (d *DB) Svuota() error {
	_, err := d.db.Exec(`DELETE FROM docs; DELETE FROM fts; DELETE FROM words; DELETE FROM autotags; DELETE FROM meta;`)
	if err == nil {
		_, err = d.db.Exec(`VACUUM`)
	}
	return err
}
