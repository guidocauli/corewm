// scansione.go — Core:Index — Guido Cauli <guido.cauli@gmail.com>
//
// Scansione incrementale delle cartelle: legge solo i file nuovi o cambiati
// (dimensione o data), toglie quelli spariti o fuori dalle cartelle, e
// riconosce gli spostamenti (stesso nome, dimensione e data) così i tag
// dell'utente seguono il file. Un file alla volta si indicizza con
// IndicizzaFile (lo usa il servizio quando inotify segnala un cambio).

package index

import (
	"context"
	"database/sql"
	"io/fs"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"syscall"
	"time"

	"corewm/internal/fm"
	"corewm/internal/i18n"
)

// Avanzamento di una scansione.
type Avanzamento struct {
	Fase   string `json:"phase"` // scan, index, tags
	Fatti  int    `json:"done"`
	Totale int    `json:"total"`
	File   string `json:"file,omitempty"`
}

// Esito di una scansione.
type Esito struct {
	Visti     int           `json:"seen"`
	Nuovi     int           `json:"indexed"`
	Tolti     int           `json:"removed"`
	Spostati  int           `json:"moved"`
	Errori    int           `json:"errors"`
	Durata    time.Duration `json:"-"`
	DurataSec float64       `json:"seconds"`
}

// Blocco: un solo processo alla volta scansiona lo stesso indice.
type Blocco struct{ f *os.File }

// Blocca prende il blocco dell'indice (falso se lo tiene già un altro processo).
func Blocca(db string) (*Blocco, bool, error) {
	f, err := os.OpenFile(db+".lock", os.O_CREATE|os.O_RDWR, 0o644)
	if err != nil {
		return nil, false, err
	}
	if err := syscall.Flock(int(f.Fd()), syscall.LOCK_EX|syscall.LOCK_NB); err != nil {
		f.Close()
		return nil, false, nil
	}
	return &Blocco{f}, true, nil
}

func (b *Blocco) Libera() {
	if b != nil && b.f != nil {
		syscall.Flock(int(b.f.Fd()), syscall.LOCK_UN)
		b.f.Close()
	}
}

// tipo MIME: dall'estensione; se non dice niente, dal contenuto
func tipoDi(p string, st fs.FileInfo) string {
	t, _ := fm.Kind(st.Name(), false, st.Mode()&0o111 != 0, st.Mode())
	if t == "application/octet-stream" || t == "application/x-executable" {
		if f, err := os.Open(p); err == nil {
			b := make([]byte, 512)
			n, _ := f.Read(b)
			f.Close()
			if x := http.DetectContentType(b[:n]); x != "application/octet-stream" {
				if i := strings.IndexByte(x, ';'); i > 0 {
					x = x[:i]
				}
				// text/plain senza estensione: un file di testo (README, LICENSE…)
				return x
			}
		}
	}
	return t
}

// leggi un file e prepara documento, contenuto e analisi (fuori dalla
// transazione: è la parte lenta)
type pronto struct {
	doc Doc
	c   Contenuto
	a   Analisi
}

func prepara(ctx context.Context, p string, st fs.FileInfo, imp Impostazioni) pronto {
	doc := Doc{Path: p, Name: st.Name(), Dir: filepath.Dir(p), Size: st.Size(), Mtime: st.ModTime(), Mime: tipoDi(p, st)}
	var c Contenuto
	if st.Size() <= int64(imp.MaxMB)<<20 {
		var err error
		c, err = Estrai(ctx, p, doc.Mime)
		if err != nil {
			doc.Errore = err.Error()
		}
	}
	return pronto{doc, c, Analizza(c, doc.Name)}
}

func (d *DB) scrivi(ctx context.Context, l []pronto) error {
	if len(l) == 0 {
		return nil
	}
	tx, err := d.db.BeginTx(ctx, nil)
	if err != nil {
		return err
	}
	defer tx.Rollback()
	n := nTot(tx)
	for _, x := range l {
		if err := d.salva(tx, x.doc, x.c, x.a, n); err != nil {
			return err
		}
	}
	return tx.Commit()
}

// Scansiona aggiorna l'indice con le cartelle delle impostazioni.
func (d *DB) Scansiona(ctx context.Context, imp Impostazioni, avanza func(Avanzamento)) (Esito, error) {
	inizio := time.Now()
	var e Esito
	if avanza == nil {
		avanza = func(Avanzamento) {}
	}
	if err := d.caricaDF(); err != nil {
		return e, err
	}
	defer func() { d.df = nil }()
	noti, err := d.noti(imp.Cartelle)
	if err != nil {
		return e, err
	}
	visti := map[string]bool{}
	type daFare struct {
		p  string
		st fs.FileInfo
	}
	var lista []daFare
	for _, c := range imp.Cartelle {
		_ = filepath.WalkDir(c, func(p string, de fs.DirEntry, err error) error {
			if ctx.Err() != nil {
				return ctx.Err()
			}
			if err != nil {
				if de != nil && de.IsDir() {
					return fs.SkipDir
				}
				return nil
			}
			if p != c && imp.escluso(de.Name()) {
				if de.IsDir() {
					return fs.SkipDir
				}
				return nil
			}
			if !de.Type().IsRegular() {
				return nil
			}
			st, err := de.Info()
			if err != nil {
				return nil
			}
			e.Visti++
			if e.Visti%500 == 0 {
				avanza(Avanzamento{Fase: "scan", Fatti: e.Visti})
			}
			visti[p] = true
			if n, ok := noti[p]; ok && n.size == st.Size() && n.mtime == st.ModTime().Unix() {
				return nil
			}
			lista = append(lista, daFare{p, st})
			return nil
		})
	}
	if ctx.Err() != nil {
		return e, ctx.Err()
	}
	// spariti: per nome, dimensione e data si riconosce uno spostamento
	type firma struct {
		nome        string
		size, mtime int64
	}
	spariti := map[firma]string{}
	var daTogliere []int64
	for p, n := range noti {
		if !visti[p] {
			daTogliere = append(daTogliere, n.id)
			spariti[firma{filepath.Base(p), n.size, n.mtime}] = p
		}
	}
	var resto []daFare
	for _, x := range lista {
		if _, gia := noti[x.p]; !gia {
			if da, ok := spariti[firma{x.st.Name(), x.st.Size(), x.st.ModTime().Unix()}]; ok {
				if err := sposta(d.db, da, x.p); err != nil {
					return e, err
				}
				delete(spariti, firma{x.st.Name(), x.st.Size(), x.st.ModTime().Unix()})
				e.Spostati++
				continue
			}
		}
		resto = append(resto, x)
	}
	// i documenti spariti (gli spostati hanno già il percorso nuovo)
	if len(daTogliere) > 0 {
		tx, err := d.db.BeginTx(ctx, nil)
		if err != nil {
			return e, err
		}
		for _, id := range daTogliere {
			var p string
			if tx.QueryRow(`SELECT path FROM docs WHERE id = ?`, id).Scan(&p) == nil && visti[p] {
				continue // spostato qui
			}
			if err := rimuovi(tx, id); err != nil {
				tx.Rollback()
				return e, err
			}
			e.Tolti++
		}
		if err := tx.Commit(); err != nil {
			return e, err
		}
	}
	// lettura e scrittura a gruppi
	var gruppo []pronto
	for i, x := range resto {
		if ctx.Err() != nil {
			return e, ctx.Err()
		}
		avanza(Avanzamento{Fase: "index", Fatti: i, Totale: len(resto), File: x.p})
		pr := prepara(ctx, x.p, x.st, imp)
		if pr.doc.Errore != "" {
			e.Errori++
		}
		gruppo = append(gruppo, pr)
		e.Nuovi++
		if len(gruppo) >= 40 {
			if err := d.scrivi(ctx, gruppo); err != nil {
				return e, err
			}
			gruppo = gruppo[:0]
		}
	}
	if err := d.scrivi(ctx, gruppo); err != nil {
		return e, err
	}
	d.db.Exec(`INSERT OR REPLACE INTO meta(k, v) VALUES('last_scan', ?)`, time.Now().Format(time.RFC3339))
	// l'indice è cambiato molto: i tag di tutti si ricalcolano
	if err := d.forseRitagga(ctx, avanza); err != nil {
		return e, err
	}
	e.Durata = time.Since(inizio)
	e.DurataSec = e.Durata.Seconds()
	return e, nil
}

func (d *DB) forseRitagga(ctx context.Context, avanza func(Avanzamento)) error {
	n := nTot(d.db)
	ricarica := d.df == nil
	var v string
	prima := 0
	if d.db.QueryRow(`SELECT v FROM meta WHERE k = 'tagged_docs'`).Scan(&v) == nil {
		for _, r := range v {
			prima = prima*10 + int(r-'0')
		}
	}
	if n == prima || (prima > 0 && n > prima*10/13 && n < prima*13/10) {
		return nil
	}
	if avanza != nil {
		avanza(Avanzamento{Fase: "tags", Totale: n})
	}
	// frequenze esatte (i documenti cambiati o tolti non le aggiornano)
	if err := d.caricaDF(); err != nil {
		return err
	}
	if ricarica {
		defer func() { d.df = nil }()
	}
	return d.Ritagga(ctx)
}

// IndicizzaFile indicizza (o toglie, se non c'è più o è fuori dalle
// cartelle) un file solo.
func (d *DB) IndicizzaFile(ctx context.Context, p string, imp Impostazioni) error {
	st, err := os.Lstat(p)
	if err != nil || !st.Mode().IsRegular() || !imp.Contiene(p) {
		return d.Togli(p)
	}
	var size, mtime int64
	if d.db.QueryRow(`SELECT size, mtime FROM docs WHERE path = ?`, p).Scan(&size, &mtime) == nil &&
		size == st.Size() && mtime == st.ModTime().Unix() {
		return nil
	}
	return d.scrivi(ctx, []pronto{prepara(ctx, p, st, imp)})
}

// Togli toglie un file, o tutto quello che sta sotto una cartella.
func (d *DB) Togli(p string) error {
	tx, err := d.db.Begin()
	if err != nil {
		return err
	}
	defer tx.Rollback()
	rows, err := tx.Query(`SELECT id FROM docs WHERE path = ? OR path LIKE ? ESCAPE '\'`, p, like(p)+"/%")
	if err != nil {
		return err
	}
	var ids []int64
	for rows.Next() {
		var id int64
		rows.Scan(&id)
		ids = append(ids, id)
	}
	rows.Close()
	for _, id := range ids {
		if err := rimuovi(tx, id); err != nil {
			return err
		}
	}
	return tx.Commit()
}

// Sposta aggiorna l'indice per un file o una cartella spostati.
func (d *DB) Sposta(da, a string) error {
	tx, err := d.db.Begin()
	if err != nil {
		return err
	}
	defer tx.Rollback()
	if err := sposta(tx, da, a); err != nil {
		return err
	}
	if err := spostaCartella(tx, da, a); err != nil {
		return err
	}
	return tx.Commit()
}

// DocDi: l'id di un percorso (0 se non c'è).
func (d *DB) idDi(p string) int64 {
	var id int64
	if err := d.db.QueryRow(`SELECT id FROM docs WHERE path = ?`, p).Scan(&id); err != nil && err != sql.ErrNoRows {
		return 0
	}
	return id
}

// ErrOccupato: l'indice è già in aggiornamento (di solito dal servizio).
var ErrOccupato = errOccupato{}

type errOccupato struct{}

func (errOccupato) Error() string {
	return i18n.Sprintf("the index is already being updated by another process (corewm-index serve)")
}
