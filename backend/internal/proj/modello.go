// Core:Project — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Progetti, attività, dipendenze e ore: lettura, scrittura, registro.

package proj

import (
	"database/sql"
	"encoding/json"
	"errors"
	"fmt"
	"sort"
	"strings"
	"time"

	"github.com/google/uuid"

	"corewm/internal/i18n"
)

// Stati di progetti e attività
var (
	StatiProgetto = []string{"active", "onhold", "done", "archived"}
	StatiAttivita = []string{"todo", "doing", "waiting", "done", "cancelled"}
	TipiDip       = []string{"FS", "SS", "FF", "SF"}
)

func tra(v string, l []string) bool {
	for _, x := range l {
		if x == v {
			return true
		}
	}
	return false
}

// Progetto
type Progetto struct {
	ID          string         `json:"id"`
	Nome        string         `json:"name"`
	Descrizione string         `json:"description"`
	Stato       string         `json:"status"`
	Colore      string         `json:"color"`
	Inizio      string         `json:"start"`
	Scadenza    string         `json:"due"`
	Pos         float64        `json:"pos"`
	Extra       map[string]any `json:"extra"`
	Creato      string         `json:"created"`
	Modificato  string         `json:"updated"`
	// calcolati nell'elenco
	Aperte      int     `json:"open"`
	Chiuse      int     `json:"closed"`
	InRitardo   int     `json:"overdue"`
	Avanzamento int     `json:"progress"`
	Ore         float64 `json:"hours"`
}

// Attivita: un'attività (o sotto-attività: Padre non vuoto)
type Attivita struct {
	ID          string         `json:"id"`
	Progetto    string         `json:"project"`
	Padre       string         `json:"parent"`
	Pos         float64        `json:"pos"`
	Titolo      string         `json:"title"`
	Note        string         `json:"notes"`
	Stato       string         `json:"status"`
	Priorita    int            `json:"priority"`
	Inizio      string         `json:"start"`
	Scadenza    string         `json:"due"`
	Stima       float64        `json:"estimate"`
	Avanzamento int            `json:"progress"`
	Ripeti      string         `json:"repeat"`
	Tag         []string       `json:"tags"`
	Extra       map[string]any `json:"extra"`
	Fatta       string         `json:"done_at"`
	Creato      string         `json:"created"`
	Modificato  string         `json:"updated"`
	// calcolati nelle viste
	WBS          string  `json:"wbs,omitempty"`
	Livello      int     `json:"level"`
	Figli        int     `json:"children"`
	Ore          float64 `json:"hours"`
	AvCalcolato  int     `json:"progress_total"`
	Bloccata     bool    `json:"blocked,omitempty"`
	Ritardo      bool    `json:"overdue,omitempty"`
	NomeProgetto string  `json:"project_name,omitempty"`
	ColProgetto  string  `json:"project_color,omitempty"`
}

// Aperta: da fare, in corso o in attesa
func (t *Attivita) Aperta() bool { return t.Stato != "done" && t.Stato != "cancelled" }

// Dipendenza: TaskID dipende da DipendeDa (FS: comincia quando l'altra è finita…)
type Dipendenza struct {
	TaskID     string `json:"task"`
	DipendeDa  string `json:"depends_on"`
	Tipo       string `json:"kind"`
	Ritardo    int    `json:"lag"`
	Modificato string `json:"updated"`
	// calcolati
	Titolo string `json:"title,omitempty"`
	Stato  string `json:"status,omitempty"`
}

// Ore: ore lavorate su un'attività, inserite a mano
type Ore struct {
	ID         string  `json:"id"`
	TaskID     string  `json:"task"`
	Giorno     string  `json:"day"`
	Ore        float64 `json:"hours"`
	Nota       string  `json:"note"`
	Creato     string  `json:"created"`
	Modificato string  `json:"updated"`
}

// --- registro --------------------------------------------------------------

func (a *Archivio) registra(tx *sql.Tx, entita, id, azione string, dati any) error {
	b := []byte{}
	if dati != nil {
		b, _ = json.Marshal(dati)
	}
	_, err := tx.Exec(`INSERT INTO changes(at, entity, entity_id, action, data) VALUES(?,?,?,?,?)`,
		a.adesso(), entita, id, azione, string(b))
	return err
}

// Modifica: una voce del registro
type Modifica struct {
	Seq    int64  `json:"seq"`
	At     string `json:"at"`
	Entita string `json:"entity"`
	ID     string `json:"id"`
	Azione string `json:"action"`
}

// Registro: le ultime modifiche (per l'elemento id, se dato)
func (a *Archivio) Registro(id string, max int) ([]Modifica, error) {
	if max <= 0 {
		max = 100
	}
	q := `SELECT seq, at, entity, entity_id, action FROM changes`
	args := []any{}
	if id != "" {
		q += ` WHERE entity_id = ?`
		args = append(args, id)
	}
	q += ` ORDER BY seq DESC LIMIT ?`
	args = append(args, max)
	r, err := a.DB.Query(q, args...)
	if err != nil {
		return nil, err
	}
	defer r.Close()
	out := []Modifica{}
	for r.Next() {
		var m Modifica
		if err := r.Scan(&m.Seq, &m.At, &m.Entita, &m.ID, &m.Azione); err != nil {
			return nil, err
		}
		out = append(out, m)
	}
	return out, r.Err()
}

func (a *Archivio) transazione(f func(tx *sql.Tx) error) error {
	a.mu.Lock()
	defer a.mu.Unlock()
	tx, err := a.DB.Begin()
	if err != nil {
		return err
	}
	if err := f(tx); err != nil {
		tx.Rollback()
		return err
	}
	return tx.Commit()
}

// --- validazione --------------------------------------------------------------

func data(s string) (string, error) {
	s = strings.TrimSpace(s)
	if s == "" {
		return "", nil
	}
	if len(s) > 10 {
		s = s[:10]
	}
	if _, err := time.Parse("2006-01-02", s); err != nil {
		return "", i18n.Errorf("invalid date: %s", s)
	}
	return s, nil
}

func pulisciTag(l []string) []string {
	out := []string{}
	visti := map[string]bool{}
	for _, t := range l {
		t = strings.ToLower(strings.TrimSpace(strings.TrimPrefix(strings.TrimSpace(t), "#")))
		if t != "" && !visti[t] {
			visti[t] = true
			out = append(out, t)
		}
	}
	sort.Strings(out)
	return out
}

func jsonMappa(m map[string]any) string {
	if m == nil {
		return "{}"
	}
	b, _ := json.Marshal(m)
	return string(b)
}

// --- progetti -------------------------------------------------------------------

const colProgetto = `id, name, description, status, color, start, due, pos, extra, created, updated`

func scanProgetto(s interface{ Scan(...any) error }) (Progetto, error) {
	var p Progetto
	var extra string
	err := s.Scan(&p.ID, &p.Nome, &p.Descrizione, &p.Stato, &p.Colore, &p.Inizio, &p.Scadenza, &p.Pos, &extra, &p.Creato, &p.Modificato)
	json.Unmarshal([]byte(extra), &p.Extra)
	if p.Extra == nil {
		p.Extra = map[string]any{}
	}
	return p, err
}

func (a *Archivio) Progetto(id string) (Progetto, error) {
	p, err := scanProgetto(a.DB.QueryRow(`SELECT `+colProgetto+` FROM projects WHERE id = ?`, id))
	if errors.Is(err, sql.ErrNoRows) {
		return p, i18n.Errorf("project not found: %s", id)
	}
	return p, err
}

func validaProgetto(p *Progetto) error {
	p.Nome = strings.TrimSpace(p.Nome)
	if p.Nome == "" {
		return i18n.Errorf("empty name")
	}
	if p.Stato == "" {
		p.Stato = "active"
	}
	if !tra(p.Stato, StatiProgetto) {
		return i18n.Errorf("invalid status: %s", p.Stato)
	}
	var err error
	if p.Inizio, err = data(p.Inizio); err != nil {
		return err
	}
	if p.Scadenza, err = data(p.Scadenza); err != nil {
		return err
	}
	return nil
}

// SalvaProgetto: nuovo (ID vuoto) o modificato
func (a *Archivio) SalvaProgetto(p Progetto) (Progetto, error) {
	if err := validaProgetto(&p); err != nil {
		return p, err
	}
	err := a.transazione(func(tx *sql.Tx) error {
		ora := a.adesso()
		p.Modificato = ora
		azione := "update"
		if p.ID == "" {
			p.ID = uuid.NewString()
			p.Creato = ora
			azione = "create"
			var max sql.NullFloat64
			tx.QueryRow(`SELECT MAX(pos) FROM projects`).Scan(&max)
			p.Pos = max.Float64 + 1
			_, err := tx.Exec(`INSERT INTO projects(`+colProgetto+`) VALUES(?,?,?,?,?,?,?,?,?,?,?)`,
				p.ID, p.Nome, p.Descrizione, p.Stato, p.Colore, p.Inizio, p.Scadenza, p.Pos, jsonMappa(p.Extra), p.Creato, p.Modificato)
			if err != nil {
				return err
			}
		} else {
			r, err := tx.Exec(`UPDATE projects SET name=?, description=?, status=?, color=?, start=?, due=?, extra=?, updated=? WHERE id=?`,
				p.Nome, p.Descrizione, p.Stato, p.Colore, p.Inizio, p.Scadenza, jsonMappa(p.Extra), p.Modificato, p.ID)
			if err != nil {
				return err
			}
			if n, _ := r.RowsAffected(); n == 0 {
				return i18n.Errorf("project not found: %s", p.ID)
			}
		}
		return a.registra(tx, "project", p.ID, azione, p)
	})
	if err != nil {
		return p, err
	}
	return a.Progetto(p.ID)
}

// EliminaProgetto: con tutte le sue attività, dipendenze e ore
func (a *Archivio) EliminaProgetto(id string) error {
	return a.transazione(func(tx *sql.Tx) error {
		r, err := tx.Exec(`DELETE FROM projects WHERE id = ?`, id)
		if err != nil {
			return err
		}
		if n, _ := r.RowsAffected(); n == 0 {
			return i18n.Errorf("project not found: %s", id)
		}
		ids, err := idsDi(tx, `SELECT id FROM tasks WHERE project_id = ?`, id)
		if err != nil {
			return err
		}
		if err := eliminaAttivita(tx, ids); err != nil {
			return err
		}
		return a.registra(tx, "project", id, "delete", nil)
	})
}

func idsDi(tx *sql.Tx, q string, args ...any) ([]string, error) {
	r, err := tx.Query(q, args...)
	if err != nil {
		return nil, err
	}
	defer r.Close()
	var out []string
	for r.Next() {
		var s string
		if err := r.Scan(&s); err != nil {
			return nil, err
		}
		out = append(out, s)
	}
	return out, r.Err()
}

func eliminaAttivita(tx *sql.Tx, ids []string) error {
	for _, id := range ids {
		for _, q := range []string{`DELETE FROM tasks WHERE id = ?`, `DELETE FROM deps WHERE task_id = ? OR depends_on = ?`, `DELETE FROM time_entries WHERE task_id = ?`} {
			args := []any{id}
			if strings.Count(q, "?") == 2 {
				args = append(args, id)
			}
			if _, err := tx.Exec(q, args...); err != nil {
				return err
			}
		}
	}
	return nil
}

// Progetti: tutti (gli archiviati solo con archiviati), con i conteggi
func (a *Archivio) Progetti(archiviati bool) ([]Progetto, error) {
	q := `SELECT ` + colProgetto + ` FROM projects`
	if !archiviati {
		q += ` WHERE status != 'archived'`
	}
	q += ` ORDER BY pos, name`
	r, err := a.DB.Query(q)
	if err != nil {
		return nil, err
	}
	out := []Progetto{}
	for r.Next() {
		p, err := scanProgetto(r)
		if err != nil {
			r.Close()
			return nil, err
		}
		out = append(out, p)
	}
	r.Close()
	oggi := a.oggi()
	for i := range out {
		l, err := a.attivitaDove(`project_id = ?`, out[i].ID)
		if err != nil {
			return nil, err
		}
		albero := a.componiAlbero(l, oggi)
		somma, n := 0, 0
		for _, t := range albero {
			if t.Aperta() {
				out[i].Aperte++
				if t.Ritardo {
					out[i].InRitardo++
				}
			} else {
				out[i].Chiuse++
			}
			out[i].Ore += t.oreProprie
			if t.Padre == "" && t.Stato != "cancelled" {
				somma += t.AvCalcolato
				n++
			}
		}
		if n > 0 {
			out[i].Avanzamento = somma / n
		}
	}
	return out, nil
}

// --- attività ----------------------------------------------------------------------

const colAttivita = `id, project_id, parent_id, pos, title, notes, status, priority, start, due, estimate, progress, repeat, tags, extra, done_at, created, updated`

type attivitaInt struct {
	Attivita
	oreProprie float64
}

func scanAttivita(s interface{ Scan(...any) error }) (Attivita, error) {
	var t Attivita
	var tags, extra string
	err := s.Scan(&t.ID, &t.Progetto, &t.Padre, &t.Pos, &t.Titolo, &t.Note, &t.Stato, &t.Priorita, &t.Inizio, &t.Scadenza,
		&t.Stima, &t.Avanzamento, &t.Ripeti, &tags, &extra, &t.Fatta, &t.Creato, &t.Modificato)
	json.Unmarshal([]byte(tags), &t.Tag)
	json.Unmarshal([]byte(extra), &t.Extra)
	if t.Tag == nil {
		t.Tag = []string{}
	}
	if t.Extra == nil {
		t.Extra = map[string]any{}
	}
	return t, err
}

func (a *Archivio) attivitaDove(dove string, args ...any) ([]Attivita, error) {
	r, err := a.DB.Query(`SELECT `+colAttivita+` FROM tasks WHERE `+dove+` ORDER BY pos, created`, args...)
	if err != nil {
		return nil, err
	}
	defer r.Close()
	out := []Attivita{}
	for r.Next() {
		t, err := scanAttivita(r)
		if err != nil {
			return nil, err
		}
		out = append(out, t)
	}
	return out, r.Err()
}

// Attivita: una, con i dati calcolati
func (a *Archivio) Attivita(id string) (Attivita, error) {
	l, err := a.attivitaDove(`id = ?`, id)
	if err != nil {
		return Attivita{}, err
	}
	if len(l) == 0 {
		return Attivita{}, i18n.Errorf("task not found: %s", id)
	}
	t := l[0]
	// i calcoli (wbs, avanzamento, ore) vengono dall'albero del progetto
	tutte, err := a.attivitaDove(`project_id = ?`, t.Progetto)
	if err == nil {
		for _, x := range a.componiAlbero(tutte, a.oggi()) {
			if x.ID == id {
				x.Attivita.NomeProgetto, x.Attivita.ColProgetto = a.nomeProgetto(t.Progetto)
				return x.Attivita, nil
			}
		}
	}
	return t, nil
}

func (a *Archivio) nomeProgetto(id string) (string, string) {
	if id == "" {
		return "", ""
	}
	var n, c string
	a.DB.QueryRow(`SELECT name, color FROM projects WHERE id = ?`, id).Scan(&n, &c)
	return n, c
}

func (a *Archivio) validaAttivita(tx *sql.Tx, t *Attivita) error {
	t.Titolo = strings.TrimSpace(t.Titolo)
	if t.Titolo == "" {
		return i18n.Errorf("empty title")
	}
	if t.Stato == "" {
		t.Stato = "todo"
	}
	if !tra(t.Stato, StatiAttivita) {
		return i18n.Errorf("invalid status: %s", t.Stato)
	}
	if t.Priorita < 0 || t.Priorita > 3 {
		return i18n.Errorf("invalid priority: %d", t.Priorita)
	}
	if t.Avanzamento < 0 || t.Avanzamento > 100 {
		return i18n.Errorf("invalid progress: %d", t.Avanzamento)
	}
	if t.Stima < 0 {
		t.Stima = 0
	}
	var err error
	if t.Inizio, err = data(t.Inizio); err != nil {
		return err
	}
	if t.Scadenza, err = data(t.Scadenza); err != nil {
		return err
	}
	if t.Inizio != "" && t.Scadenza != "" && t.Scadenza < t.Inizio {
		return i18n.Errorf("the due date is before the start")
	}
	if t.Ripeti != "" {
		if _, _, err := leggiRipeti(t.Ripeti); err != nil {
			return err
		}
	}
	t.Tag = pulisciTag(t.Tag)
	if t.Progetto != "" {
		var n int
		tx.QueryRow(`SELECT COUNT(*) FROM projects WHERE id = ?`, t.Progetto).Scan(&n)
		if n == 0 {
			return i18n.Errorf("project not found: %s", t.Progetto)
		}
	}
	if t.Padre != "" {
		var prog string
		if err := tx.QueryRow(`SELECT project_id FROM tasks WHERE id = ?`, t.Padre).Scan(&prog); err != nil {
			return i18n.Errorf("task not found: %s", t.Padre)
		}
		if prog != t.Progetto {
			return i18n.Errorf("the parent task is in another project")
		}
		// niente cicli: il padre non può stare sotto l'attività
		for p := t.Padre; p != ""; {
			if p == t.ID {
				return i18n.Errorf("a task cannot go under itself")
			}
			if err := tx.QueryRow(`SELECT parent_id FROM tasks WHERE id = ?`, p).Scan(&p); err != nil {
				break
			}
		}
	}
	return nil
}

// SalvaAttivita: nuova (ID vuoto, in fondo tra le sorelle) o modificata.
// Chiudendo un'attività che si ripete, se ne sposta la scadenza alla
// prossima e la si riapre.
func (a *Archivio) SalvaAttivita(t Attivita) (Attivita, error) {
	err := a.transazione(func(tx *sql.Tx) error {
		if err := a.validaAttivita(tx, &t); err != nil {
			return err
		}
		ora := a.adesso()
		t.Modificato = ora
		var prima Attivita
		nuova := t.ID == ""
		if !nuova {
			l, err := scanAttivita(tx.QueryRow(`SELECT `+colAttivita+` FROM tasks WHERE id = ?`, t.ID))
			if err != nil {
				return i18n.Errorf("task not found: %s", t.ID)
			}
			prima = l
		}
		// chiusa adesso
		if t.Stato == "done" && (nuova || prima.Stato != "done") {
			t.Fatta = ora
			t.Avanzamento = 100
			if t.Ripeti != "" {
				// una ricorrenza: la prossima volta, di nuovo da fare
				t.Inizio, t.Scadenza = prossima(t.Ripeti, t.Inizio, t.Scadenza, a.oggi())
				t.Stato, t.Avanzamento, t.Fatta = "todo", 0, ""
				if err := a.registra(tx, "task", t.ID, "repeat", map[string]string{"done": ora}); err != nil {
					return err
				}
			}
		} else if t.Stato != "done" {
			t.Fatta = ""
		}
		if nuova {
			t.ID = uuid.NewString()
			t.Creato = ora
			var max sql.NullFloat64
			tx.QueryRow(`SELECT MAX(pos) FROM tasks WHERE project_id = ? AND parent_id = ?`, t.Progetto, t.Padre).Scan(&max)
			t.Pos = max.Float64 + 1
		} else if t.Padre != prima.Padre || t.Progetto != prima.Progetto {
			// spostata altrove: in fondo
			var max sql.NullFloat64
			tx.QueryRow(`SELECT MAX(pos) FROM tasks WHERE project_id = ? AND parent_id = ?`, t.Progetto, t.Padre).Scan(&max)
			t.Pos = max.Float64 + 1
		} else {
			t.Pos = prima.Pos
			t.Creato = prima.Creato
		}
		tags, _ := json.Marshal(t.Tag)
		if nuova {
			_, err := tx.Exec(`INSERT INTO tasks(`+colAttivita+`) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)`,
				t.ID, t.Progetto, t.Padre, t.Pos, t.Titolo, t.Note, t.Stato, t.Priorita, t.Inizio, t.Scadenza, t.Stima,
				t.Avanzamento, t.Ripeti, string(tags), jsonMappa(t.Extra), t.Fatta, t.Creato, t.Modificato)
			if err != nil {
				return err
			}
		} else {
			_, err := tx.Exec(`UPDATE tasks SET project_id=?, parent_id=?, pos=?, title=?, notes=?, status=?, priority=?, start=?, due=?,
				estimate=?, progress=?, repeat=?, tags=?, extra=?, done_at=?, updated=? WHERE id=?`,
				t.Progetto, t.Padre, t.Pos, t.Titolo, t.Note, t.Stato, t.Priorita, t.Inizio, t.Scadenza, t.Stima, t.Avanzamento,
				t.Ripeti, string(tags), jsonMappa(t.Extra), t.Fatta, t.Modificato, t.ID)
			if err != nil {
				return err
			}
			// cambiando progetto le sotto-attività seguono
			if t.Progetto != prima.Progetto {
				if err := spostaFigli(tx, t.ID, t.Progetto, ora); err != nil {
					return err
				}
			}
		}
		azione := "update"
		if nuova {
			azione = "create"
		}
		return a.registra(tx, "task", t.ID, azione, t)
	})
	if err != nil {
		return t, err
	}
	return a.Attivita(t.ID)
}

func spostaFigli(tx *sql.Tx, padre, progetto, ora string) error {
	figli, err := idsDi(tx, `SELECT id FROM tasks WHERE parent_id = ?`, padre)
	if err != nil {
		return err
	}
	for _, f := range figli {
		if _, err := tx.Exec(`UPDATE tasks SET project_id = ?, updated = ? WHERE id = ?`, progetto, ora, f); err != nil {
			return err
		}
		if err := spostaFigli(tx, f, progetto, ora); err != nil {
			return err
		}
	}
	return nil
}

// Patch: cambia solo i campi presenti (dall'app: {"status":"done"}…)
func (a *Archivio) Patch(id string, campi map[string]json.RawMessage) (Attivita, error) {
	l, err := a.attivitaDove(`id = ?`, id)
	if err != nil {
		return Attivita{}, err
	}
	if len(l) == 0 {
		return Attivita{}, i18n.Errorf("task not found: %s", id)
	}
	t := l[0]
	b, _ := json.Marshal(t)
	var m map[string]json.RawMessage
	json.Unmarshal(b, &m)
	for k, v := range campi {
		switch k {
		case "project", "parent", "title", "notes", "status", "priority", "start", "due", "estimate", "progress", "repeat", "tags", "extra":
			m[k] = v
		default:
			return t, i18n.Errorf("unknown field: %s", k)
		}
	}
	b, _ = json.Marshal(m)
	var n Attivita
	if err := json.Unmarshal(b, &n); err != nil {
		return t, err
	}
	// spostata in un altro progetto senza dire il padre: va in cima all'albero
	if _, ok := campi["project"]; ok && n.Progetto != t.Progetto {
		if _, ok := campi["parent"]; !ok {
			n.Padre = ""
		}
	}
	return a.SalvaAttivita(n)
}

// EliminaAttivita: con le sotto-attività
func (a *Archivio) EliminaAttivita(id string) error {
	return a.transazione(func(tx *sql.Tx) error {
		var n int
		tx.QueryRow(`SELECT COUNT(*) FROM tasks WHERE id = ?`, id).Scan(&n)
		if n == 0 {
			return i18n.Errorf("task not found: %s", id)
		}
		ids := []string{id}
		for i := 0; i < len(ids); i++ {
			f, err := idsDi(tx, `SELECT id FROM tasks WHERE parent_id = ?`, ids[i])
			if err != nil {
				return err
			}
			ids = append(ids, f...)
		}
		if err := eliminaAttivita(tx, ids); err != nil {
			return err
		}
		return a.registra(tx, "task", id, "delete", map[string]int{"subtasks": len(ids) - 1})
	})
}

// Sposta: l'attività sotto padre ("" = in cima al progetto), prima di
// "prima" (ID di una sorella; "" = in fondo)
func (a *Archivio) Sposta(id, padre, prima string) (Attivita, error) {
	err := a.transazione(func(tx *sql.Tx) error {
		t, err := scanAttivita(tx.QueryRow(`SELECT `+colAttivita+` FROM tasks WHERE id = ?`, id))
		if err != nil {
			return i18n.Errorf("task not found: %s", id)
		}
		t.Padre = padre
		if err := a.validaAttivita(tx, &t); err != nil {
			return err
		}
		sorelle, err := a.posizioni(tx, t.Progetto, padre, id)
		if err != nil {
			return err
		}
		pos := 1.0
		if len(sorelle) > 0 {
			pos = sorelle[len(sorelle)-1].pos + 1
		}
		if prima != "" {
			for i, s := range sorelle {
				if s.id == prima {
					prec := s.pos - 1
					if i > 0 {
						prec = sorelle[i-1].pos
					}
					pos = (prec + s.pos) / 2
					break
				}
			}
		}
		ora := a.adesso()
		if _, err := tx.Exec(`UPDATE tasks SET parent_id = ?, pos = ?, updated = ? WHERE id = ?`, padre, pos, ora, id); err != nil {
			return err
		}
		// posizioni troppo vicine: si rinumerano
		if prima != "" {
			if err := a.rinumera(tx, t.Progetto, padre); err != nil {
				return err
			}
		}
		return a.registra(tx, "task", id, "move", map[string]string{"parent": padre, "before": prima})
	})
	if err != nil {
		return Attivita{}, err
	}
	return a.Attivita(id)
}

type posizione struct {
	id  string
	pos float64
}

func (a *Archivio) posizioni(tx *sql.Tx, progetto, padre, escluso string) ([]posizione, error) {
	r, err := tx.Query(`SELECT id, pos FROM tasks WHERE project_id = ? AND parent_id = ? AND id != ? ORDER BY pos, created`, progetto, padre, escluso)
	if err != nil {
		return nil, err
	}
	defer r.Close()
	var out []posizione
	for r.Next() {
		var p posizione
		r.Scan(&p.id, &p.pos)
		out = append(out, p)
	}
	return out, r.Err()
}

func (a *Archivio) rinumera(tx *sql.Tx, progetto, padre string) error {
	l, err := a.posizioni(tx, progetto, padre, "")
	if err != nil {
		return err
	}
	for i, p := range l {
		if _, err := tx.Exec(`UPDATE tasks SET pos = ? WHERE id = ?`, float64(i+1), p.id); err != nil {
			return err
		}
	}
	return nil
}

// --- dipendenze ------------------------------------------------------------------------

// Dipendenze: quelle dell'attività (prima: da chi dipende; dopo: chi dipende da lei)
func (a *Archivio) Dipendenze(id string) (prima, dopo []Dipendenza, err error) {
	leggi := func(q string) ([]Dipendenza, error) {
		r, err := a.DB.Query(q, id)
		if err != nil {
			return nil, err
		}
		defer r.Close()
		out := []Dipendenza{}
		for r.Next() {
			var d Dipendenza
			if err := r.Scan(&d.TaskID, &d.DipendeDa, &d.Tipo, &d.Ritardo, &d.Modificato, &d.Titolo, &d.Stato); err != nil {
				return nil, err
			}
			out = append(out, d)
		}
		return out, r.Err()
	}
	prima, err = leggi(`SELECT d.task_id, d.depends_on, d.kind, d.lag, d.updated, t.title, t.status FROM deps d JOIN tasks t ON t.id = d.depends_on WHERE d.task_id = ?`)
	if err != nil {
		return
	}
	dopo, err = leggi(`SELECT d.task_id, d.depends_on, d.kind, d.lag, d.updated, t.title, t.status FROM deps d JOIN tasks t ON t.id = d.task_id WHERE d.depends_on = ?`)
	return
}

// AggiungiDipendenza: id dipende da da (niente cicli)
func (a *Archivio) AggiungiDipendenza(id, da, tipo string, lag int) error {
	if tipo == "" {
		tipo = "FS"
	}
	if !tra(tipo, TipiDip) {
		return i18n.Errorf("invalid dependency type: %s", tipo)
	}
	if id == da {
		return i18n.Errorf("a task cannot depend on itself")
	}
	return a.transazione(func(tx *sql.Tx) error {
		var n int
		tx.QueryRow(`SELECT COUNT(*) FROM tasks WHERE id IN (?, ?)`, id, da).Scan(&n)
		if n != 2 {
			return i18n.Errorf("task not found: %s", fmt.Sprint(id, ", ", da))
		}
		// una sotto-attività e la sua madre (a qualunque livello) non dipendono
		// l'una dall'altra: la madre finisce con le sue sotto-attività
		antenati := func(x string) map[string]bool {
			m := map[string]bool{}
			for i := 0; x != "" && i < 1000; i++ {
				var p string
				if tx.QueryRow(`SELECT parent_id FROM tasks WHERE id = ?`, x).Scan(&p) != nil {
					break
				}
				if p != "" {
					m[p] = true
				}
				x = p
			}
			return m
		}
		if antenati(id)[da] || antenati(da)[id] {
			return i18n.Errorf("a task cannot depend on its parent or subtasks")
		}
		// da dipende già (anche di riflesso) da id? allora sarebbe un ciclo
		visti := map[string]bool{}
		coda := []string{da}
		for len(coda) > 0 {
			x := coda[0]
			coda = coda[1:]
			if x == id {
				return i18n.Errorf("this dependency would create a cycle")
			}
			if visti[x] {
				continue
			}
			visti[x] = true
			l, err := idsDi(tx, `SELECT depends_on FROM deps WHERE task_id = ?`, x)
			if err != nil {
				return err
			}
			coda = append(coda, l...)
		}
		_, err := tx.Exec(`INSERT INTO deps(task_id, depends_on, kind, lag, updated) VALUES(?,?,?,?,?)
			ON CONFLICT(task_id, depends_on) DO UPDATE SET kind = excluded.kind, lag = excluded.lag, updated = excluded.updated`,
			id, da, tipo, lag, a.adesso())
		if err != nil {
			return err
		}
		return a.registra(tx, "dep", id, "add", map[string]any{"depends_on": da, "kind": tipo, "lag": lag})
	})
}

func (a *Archivio) TogliDipendenza(id, da string) error {
	return a.transazione(func(tx *sql.Tx) error {
		if _, err := tx.Exec(`DELETE FROM deps WHERE task_id = ? AND depends_on = ?`, id, da); err != nil {
			return err
		}
		return a.registra(tx, "dep", id, "remove", map[string]string{"depends_on": da})
	})
}

// --- ore -----------------------------------------------------------------------------------

// AggiungiOre: ore lavorate su un'attività in un giorno (vuoto: oggi)
func (a *Archivio) AggiungiOre(o Ore) (Ore, error) {
	if o.Ore <= 0 || o.Ore > 24 {
		return o, i18n.Errorf("invalid hours: %v", o.Ore)
	}
	g, err := data(o.Giorno)
	if err != nil {
		return o, err
	}
	if g == "" {
		g = a.oggi()
	}
	o.Giorno = g
	err = a.transazione(func(tx *sql.Tx) error {
		var n int
		tx.QueryRow(`SELECT COUNT(*) FROM tasks WHERE id = ?`, o.TaskID).Scan(&n)
		if n == 0 {
			return i18n.Errorf("task not found: %s", o.TaskID)
		}
		ora := a.adesso()
		if o.ID == "" {
			o.ID = uuid.NewString()
			o.Creato = ora
		}
		o.Modificato = ora
		_, err := tx.Exec(`INSERT INTO time_entries(id, task_id, day, hours, note, created, updated) VALUES(?,?,?,?,?,?,?)
			ON CONFLICT(id) DO UPDATE SET day = excluded.day, hours = excluded.hours, note = excluded.note, updated = excluded.updated`,
			o.ID, o.TaskID, o.Giorno, o.Ore, strings.TrimSpace(o.Nota), o.Creato, o.Modificato)
		if err != nil {
			return err
		}
		return a.registra(tx, "time", o.ID, "save", o)
	})
	return o, err
}

func (a *Archivio) TogliOre(id string) error {
	return a.transazione(func(tx *sql.Tx) error {
		if _, err := tx.Exec(`DELETE FROM time_entries WHERE id = ?`, id); err != nil {
			return err
		}
		return a.registra(tx, "time", id, "delete", nil)
	})
}

// OreDi: le ore di un'attività (anche delle sotto-attività, con sotto)
func (a *Archivio) OreDi(id string, sotto bool) ([]Ore, error) {
	ids := []string{id}
	if sotto {
		for i := 0; i < len(ids); i++ {
			r, err := a.DB.Query(`SELECT id FROM tasks WHERE parent_id = ?`, ids[i])
			if err != nil {
				return nil, err
			}
			for r.Next() {
				var s string
				r.Scan(&s)
				ids = append(ids, s)
			}
			r.Close()
		}
	}
	out := []Ore{}
	for _, x := range ids {
		r, err := a.DB.Query(`SELECT id, task_id, day, hours, note, created, updated FROM time_entries WHERE task_id = ? ORDER BY day DESC, created DESC`, x)
		if err != nil {
			return nil, err
		}
		for r.Next() {
			var o Ore
			r.Scan(&o.ID, &o.TaskID, &o.Giorno, &o.Ore, &o.Nota, &o.Creato, &o.Modificato)
			out = append(out, o)
		}
		r.Close()
	}
	sort.SliceStable(out, func(i, j int) bool { return out[i].Giorno > out[j].Giorno })
	return out, nil
}

// TrovaProgetto: per ID, inizio dell'ID (almeno 4 caratteri) o nome
func (a *Archivio) TrovaProgetto(rif string) (Progetto, error) {
	rif = strings.TrimSpace(rif)
	if rif == "" {
		return Progetto{}, i18n.Errorf("project not found: %s", rif)
	}
	if p, err := a.Progetto(rif); err == nil {
		return p, nil
	}
	var ids []string
	q := `SELECT id FROM projects WHERE lower(name) = lower(?)`
	args := []any{rif}
	if len(rif) >= 4 {
		q += ` OR id LIKE ?`
		args = append(args, strings.ReplaceAll(rif, "%", "")+"%")
	}
	r, err := a.DB.Query(q, args...)
	if err != nil {
		return Progetto{}, err
	}
	for r.Next() {
		var s string
		r.Scan(&s)
		ids = append(ids, s)
	}
	r.Close()
	switch len(ids) {
	case 0:
		// l'inizio del nome, se basta a distinguerlo
		r, err := a.DB.Query(`SELECT id FROM projects WHERE lower(substr(name, 1, ?)) = lower(?) LIMIT 2`, len([]rune(rif)), rif)
		if err != nil {
			return Progetto{}, err
		}
		for r.Next() {
			var s string
			r.Scan(&s)
			ids = append(ids, s)
		}
		r.Close()
		if len(ids) == 1 {
			return a.Progetto(ids[0])
		}
		if len(ids) == 0 {
			return Progetto{}, i18n.Errorf("project not found: %s", rif)
		}
	case 1:
		return a.Progetto(ids[0])
	}
	return Progetto{}, i18n.Errorf("ambiguous: %s", rif)
}

// TrovaAttivita: per ID o inizio dell'ID (almeno 4 caratteri)
func (a *Archivio) TrovaAttivita(rif string) (Attivita, error) {
	rif = strings.TrimSpace(rif)
	if len(rif) < 4 {
		return Attivita{}, i18n.Errorf("task not found: %s", rif)
	}
	r, err := a.DB.Query(`SELECT id FROM tasks WHERE id LIKE ? LIMIT 2`, strings.ReplaceAll(rif, "%", "")+"%")
	if err != nil {
		return Attivita{}, err
	}
	var ids []string
	for r.Next() {
		var s string
		r.Scan(&s)
		ids = append(ids, s)
	}
	r.Close()
	switch len(ids) {
	case 0:
		return Attivita{}, i18n.Errorf("task not found: %s", rif)
	case 1:
		return a.Attivita(ids[0])
	}
	return Attivita{}, i18n.Errorf("ambiguous: %s", rif)
}
