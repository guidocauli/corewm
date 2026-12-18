// Core:Project — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Importazione ed esportazione: tutto l'archivio in JSON (copia completa,
// si reimporta senza doppioni grazie agli ID), le attività in CSV (per un
// foglio di calcolo, e da un foglio di calcolo), le scadenze in Core:Cal
// (un calendario di sola lettura con un VTODO per attività).

package proj

import (
	"database/sql"
	"encoding/csv"
	"encoding/json"
	"io"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"time"

	"corewm/internal/cal"
	"corewm/internal/i18n"
)

// Copia: l'archivio intero
type Copia struct {
	Formato  string       `json:"format"`
	Versione int          `json:"version"`
	Data     string       `json:"exported"`
	Progetti []Progetto   `json:"projects"`
	Attivita []Attivita   `json:"tasks"`
	Dip      []Dipendenza `json:"dependencies"`
	Ore      []Ore        `json:"time_entries"`
}

const formatoCopia = "corewm-project"

func (a *Archivio) EsportaJSON(w io.Writer) error {
	c := Copia{Formato: formatoCopia, Versione: versioneSchema, Data: a.adesso()}
	var err error
	if c.Progetti, err = a.Progetti(true); err != nil {
		return err
	}
	if c.Attivita, err = a.attivitaDove(`1=1`); err != nil {
		return err
	}
	r, err := a.DB.Query(`SELECT task_id, depends_on, kind, lag, updated FROM deps`)
	if err != nil {
		return err
	}
	for r.Next() {
		var d Dipendenza
		r.Scan(&d.TaskID, &d.DipendeDa, &d.Tipo, &d.Ritardo, &d.Modificato)
		c.Dip = append(c.Dip, d)
	}
	r.Close()
	r, err = a.DB.Query(`SELECT id, task_id, day, hours, note, created, updated FROM time_entries ORDER BY day`)
	if err != nil {
		return err
	}
	for r.Next() {
		var o Ore
		r.Scan(&o.ID, &o.TaskID, &o.Giorno, &o.Ore, &o.Nota, &o.Creato, &o.Modificato)
		c.Ore = append(c.Ore, o)
	}
	r.Close()
	enc := json.NewEncoder(w)
	enc.SetIndent("", "  ")
	enc.SetEscapeHTML(false)
	return enc.Encode(c)
}

// Esito di un'importazione
type Esito struct {
	Nuovi       int `json:"created"`
	Aggiornati  int `json:"updated"`
	Invariati   int `json:"unchanged"`
	Dipendenze  int `json:"dependencies"`
	OreImportat int `json:"time_entries"`
}

// ImportaJSON: unisce una copia; per ogni elemento vince il più recente
// (data di modifica), così due copie dello stesso archivio si fondono
func (a *Archivio) ImportaJSON(rd io.Reader) (Esito, error) {
	var c Copia
	var e Esito
	if err := json.NewDecoder(rd).Decode(&c); err != nil {
		return e, err
	}
	if c.Formato != formatoCopia {
		return e, i18n.Errorf("not a Core:Project export")
	}
	err := a.transazione(func(tx *sql.Tx) error {
		for _, p := range c.Progetti {
			if p.ID == "" || validaProgetto(&p) != nil {
				continue
			}
			var mod string
			err := tx.QueryRow(`SELECT updated FROM projects WHERE id = ?`, p.ID).Scan(&mod)
			switch {
			case err == sql.ErrNoRows:
				e.Nuovi++
			case mod >= p.Modificato:
				e.Invariati++
				continue
			default:
				e.Aggiornati++
			}
			if _, err := tx.Exec(`INSERT OR REPLACE INTO projects(`+colProgetto+`) VALUES(?,?,?,?,?,?,?,?,?,?,?)`,
				p.ID, p.Nome, p.Descrizione, p.Stato, p.Colore, p.Inizio, p.Scadenza, p.Pos, jsonMappa(p.Extra), p.Creato, p.Modificato); err != nil {
				return err
			}
		}
		for _, t := range c.Attivita {
			if t.ID == "" || strings.TrimSpace(t.Titolo) == "" || !tra(t.Stato, StatiAttivita) {
				continue
			}
			var mod string
			err := tx.QueryRow(`SELECT updated FROM tasks WHERE id = ?`, t.ID).Scan(&mod)
			switch {
			case err == sql.ErrNoRows:
				e.Nuovi++
			case mod >= t.Modificato:
				e.Invariati++
				continue
			default:
				e.Aggiornati++
			}
			tags, _ := json.Marshal(pulisciTag(t.Tag))
			if _, err := tx.Exec(`INSERT OR REPLACE INTO tasks(`+colAttivita+`) VALUES(?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?,?)`,
				t.ID, t.Progetto, t.Padre, t.Pos, t.Titolo, t.Note, t.Stato, t.Priorita, t.Inizio, t.Scadenza, t.Stima,
				t.Avanzamento, t.Ripeti, string(tags), jsonMappa(t.Extra), t.Fatta, t.Creato, t.Modificato); err != nil {
				return err
			}
		}
		for _, d := range c.Dip {
			if !tra(d.Tipo, TipiDip) || d.TaskID == d.DipendeDa {
				continue
			}
			r, err := tx.Exec(`INSERT OR IGNORE INTO deps(task_id, depends_on, kind, lag, updated) VALUES(?,?,?,?,?)`, d.TaskID, d.DipendeDa, d.Tipo, d.Ritardo, d.Modificato)
			if err != nil {
				return err
			}
			if n, _ := r.RowsAffected(); n > 0 {
				e.Dipendenze++
			}
		}
		for _, o := range c.Ore {
			if o.ID == "" || o.Ore <= 0 {
				continue
			}
			r, err := tx.Exec(`INSERT OR IGNORE INTO time_entries(id, task_id, day, hours, note, created, updated) VALUES(?,?,?,?,?,?,?)`,
				o.ID, o.TaskID, o.Giorno, o.Ore, o.Nota, o.Creato, o.Modificato)
			if err != nil {
				return err
			}
			if n, _ := r.RowsAffected(); n > 0 {
				e.OreImportat++
			}
		}
		return a.registra(tx, "archive", "", "import", e)
	})
	return e, err
}

var intestCSV = []string{"id", "project", "wbs", "title", "status", "priority", "start", "due", "estimate", "progress", "hours", "tags", "repeat", "notes", "parent"}

// EsportaCSV: le attività (di un progetto, o tutte) in ordine WBS
func (a *Archivio) EsportaCSV(w io.Writer, progetto string) error {
	cw := csv.NewWriter(w)
	cw.Write(intestCSV)
	progetti := []Progetto{}
	if progetto != "" {
		p, err := a.Progetto(progetto)
		if err != nil {
			return err
		}
		progetti = append(progetti, p)
	} else {
		var err error
		if progetti, err = a.Progetti(true); err != nil {
			return err
		}
		progetti = append([]Progetto{{ID: ""}}, progetti...)
	}
	f := func(v float64) string { return strconv.FormatFloat(v, 'f', -1, 64) }
	for _, p := range progetti {
		l, err := a.Albero(p.ID, true)
		if err != nil {
			return err
		}
		for _, t := range l {
			cw.Write([]string{t.ID, p.Nome, t.WBS, t.Titolo, t.Stato, strconv.Itoa(t.Priorita), t.Inizio, t.Scadenza,
				f(t.Stima), strconv.Itoa(t.AvCalcolato), f(t.Ore), strings.Join(t.Tag, " "), t.Ripeti, t.Note, t.Padre})
		}
	}
	cw.Flush()
	return cw.Error()
}

// ImportaCSV: righe con almeno "title"; "project" per nome (creato se
// manca), "wbs" (1.2.3) per mettere le sotto-attività sotto i padri della
// stessa importazione. Le colonne si riconoscono dall'intestazione, in
// inglese o in italiano.
func (a *Archivio) ImportaCSV(rd io.Reader) (Esito, error) {
	var e Esito
	tutto, err := io.ReadAll(rd)
	if err != nil {
		return e, err
	}
	// separatore: la virgola, o il punto e virgola (i fogli di calcolo in
	// italiano), quello più presente nella prima riga
	prima, _, _ := strings.Cut(string(tutto), "\n")
	cr := csv.NewReader(strings.NewReader(string(tutto)))
	if strings.Count(prima, ";") > strings.Count(prima, ",") {
		cr.Comma = ';'
	} else if strings.Count(prima, "\t") > strings.Count(prima, ",") {
		cr.Comma = '\t'
	}
	cr.FieldsPerRecord = -1
	cr.LazyQuotes = true
	righe, err := cr.ReadAll()
	if err != nil {
		return e, err
	}
	if len(righe) < 2 {
		return e, nil
	}
	sinonimi := map[string]string{"titolo": "title", "progetto": "project", "stato": "status", "priorità": "priority", "priorita": "priority",
		"inizio": "start", "scadenza": "due", "stima": "estimate", "avanzamento": "progress", "tag": "tags", "ripeti": "repeat",
		"note": "notes", "name": "title", "task": "title", "attività": "title"}
	col := map[string]int{}
	for i, h := range righe[0] {
		h = strings.ToLower(strings.TrimSpace(strings.TrimPrefix(h, "\ufeff")))
		if s, ok := sinonimi[h]; ok {
			h = s
		}
		if _, ok := col[h]; !ok {
			col[h] = i
		}
	}
	if _, ok := col["title"]; !ok {
		return e, i18n.Errorf("the CSV file has no title column")
	}
	campo := func(r []string, n string) string {
		if i, ok := col[n]; ok && i < len(r) {
			return strings.TrimSpace(r[i])
		}
		return ""
	}
	progetti := map[string]string{}
	if l, err := a.Progetti(true); err == nil {
		for _, p := range l {
			progetti[strings.ToLower(p.Nome)] = p.ID
		}
	}
	perWBS := map[string]string{} // progetto + wbs → id
	for _, r := range righe[1:] {
		titolo := campo(r, "title")
		if titolo == "" {
			continue
		}
		t := Attivita{Titolo: titolo, Note: campo(r, "notes"), Inizio: campo(r, "start"), Scadenza: campo(r, "due"), Ripeti: campo(r, "repeat")}
		if nome := campo(r, "project"); nome != "" {
			id, ok := progetti[strings.ToLower(nome)]
			if !ok {
				p, err := a.SalvaProgetto(Progetto{Nome: nome})
				if err != nil {
					return e, err
				}
				id = p.ID
				progetti[strings.ToLower(nome)] = id
			}
			t.Progetto = id
		}
		if s := campo(r, "status"); tra(s, StatiAttivita) {
			t.Stato = s
		}
		t.Priorita, _ = strconv.Atoi(campo(r, "priority"))
		t.Stima, _ = strconv.ParseFloat(strings.ReplaceAll(campo(r, "estimate"), ",", "."), 64)
		t.Avanzamento, _ = strconv.Atoi(campo(r, "progress"))
		t.Tag = strings.FieldsFunc(campo(r, "tags"), func(c rune) bool { return c == ' ' || c == ',' || c == ';' })
		wbs := campo(r, "wbs")
		if i := strings.LastIndex(wbs, "."); i > 0 {
			t.Padre = perWBS[t.Progetto+"|"+wbs[:i]]
		}
		// una data in un altro formato non ferma l'importazione
		if _, err := data(t.Inizio); err != nil {
			t.Inizio = ""
		}
		if _, err := data(t.Scadenza); err != nil {
			t.Scadenza = ""
		}
		if t.Priorita < 0 || t.Priorita > 3 {
			t.Priorita = 0
		}
		if t.Avanzamento < 0 || t.Avanzamento > 100 {
			t.Avanzamento = 0
		}
		if _, _, err := leggiRipeti(t.Ripeti); t.Ripeti != "" && err != nil {
			t.Ripeti = ""
		}
		stato := t.Stato
		t.Stato = "todo" // una chiusa con ricorrenza non va riaperta subito
		n, err := a.SalvaAttivita(t)
		if err != nil {
			return e, err
		}
		if stato != "" && stato != "todo" {
			n.Stato = stato
			n.Ripeti = ""
			if t.Ripeti != "" && stato != "done" {
				n.Ripeti = t.Ripeti
			}
			if n, err = a.SalvaAttivita(n); err != nil {
				return e, err
			}
		}
		if wbs != "" {
			perWBS[t.Progetto+"|"+wbs] = n.ID
		}
		e.Nuovi++
	}
	return e, nil
}

// --- Core:Cal ---------------------------------------------------------------------

// IDCalendario: il calendario delle scadenze in Core:Cal
const IDCalendario = "corewm-project"

// PubblicaCal: un VTODO per ogni attività aperta con una scadenza (o
// chiusa da poco), nel calendario di sola lettura "Core:Project".
// Riscrive solo i file cambiati; toglie quelli delle attività sparite.
func (a *Archivio) PubblicaCal() (int, error) {
	dir := filepath.Join(cal.Base(), IDCalendario)
	// il calendario nasce con la prima scadenza, non prima
	if _, err := os.Stat(dir); err != nil {
		var n int
		a.DB.QueryRow(`SELECT COUNT(*) FROM tasks WHERE due != '' AND status NOT IN ('done','cancelled')`).Scan(&n)
		if n == 0 {
			return 0, nil
		}
	}
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return 0, err
	}
	scrivi := func(nome, testo string) error {
		p := filepath.Join(dir, nome)
		if b, err := os.ReadFile(p); err == nil && string(b) == testo {
			return nil
		}
		tmp := filepath.Join(dir, "."+nome+".corewm")
		if err := os.WriteFile(tmp, []byte(testo), 0o644); err != nil {
			return err
		}
		return os.Rename(tmp, p)
	}
	if err := scrivi("displayname", "Core:Project"); err != nil {
		return 0, err
	}
	if _, err := os.Stat(filepath.Join(dir, "color")); err != nil {
		scrivi("color", "#ffb000")
	}
	scrivi(".corewm.json", `{"read_only":true,"components":["VTODO"]}`)

	l, err := a.Vista(Filtro{Vista: "all", Chiuse: true})
	if err != nil {
		return 0, err
	}
	limite := a.Ora().AddDate(0, 0, -30).UTC().Format(time.RFC3339)
	validi := map[string]bool{}
	n := 0
	for _, t := range l {
		if t.Scadenza == "" || t.Stato == "cancelled" || (t.Stato == "done" && t.Fatta < limite) {
			continue
		}
		nome := t.ID + ".ics"
		validi[nome] = true
		if err := scrivi(nome, vtodo(t)); err != nil {
			return n, err
		}
		n++
	}
	voci, _ := os.ReadDir(dir)
	for _, v := range voci {
		if strings.HasSuffix(v.Name(), ".ics") && !validi[v.Name()] {
			os.Remove(filepath.Join(dir, v.Name()))
		}
	}
	return n, nil
}

func escICS(s string) string {
	r := strings.NewReplacer(`\`, `\\`, ";", `\;`, ",", `\,`, "\r\n", `\n`, "\n", `\n`)
	return r.Replace(s)
}

// piega: righe di 75 ottetti al massimo (RFC 5545), senza spezzare UTF-8
func piega(riga string) string {
	var b strings.Builder
	max := 75
	for len(riga) > max {
		i := max
		for i > 0 && riga[i]&0xC0 == 0x80 {
			i--
		}
		b.WriteString(riga[:i])
		b.WriteString("\r\n ")
		riga = riga[i:]
		max = 74 // lo spazio iniziale conta
	}
	b.WriteString(riga)
	b.WriteString("\r\n")
	return b.String()
}

func vtodo(t Attivita) string {
	g := func(d string) string { return strings.ReplaceAll(d, "-", "") }
	stamp := t.Modificato
	if tm, err := time.Parse(time.RFC3339Nano, t.Modificato); err == nil {
		stamp = tm.UTC().Format("20060102T150405Z")
	}
	var b strings.Builder
	b.WriteString("BEGIN:VCALENDAR\r\nVERSION:2.0\r\nPRODID:-//Guido Cauli//Core:Project//IT\r\nBEGIN:VTODO\r\n")
	b.WriteString("UID:" + t.ID + "@corewm-project\r\n")
	b.WriteString("DTSTAMP:" + stamp + "\r\n")
	titolo := t.Titolo
	if t.NomeProgetto != "" {
		titolo = t.NomeProgetto + ": " + titolo
	}
	b.WriteString(piega("SUMMARY:" + escICS(titolo)))
	if t.Note != "" {
		b.WriteString(piega("DESCRIPTION:" + escICS(t.Note)))
	}
	if t.Inizio != "" && t.Inizio <= t.Scadenza {
		b.WriteString("DTSTART;VALUE=DATE:" + g(t.Inizio) + "\r\n")
	}
	b.WriteString("DUE;VALUE=DATE:" + g(t.Scadenza) + "\r\n")
	stato := map[string]string{"todo": "NEEDS-ACTION", "waiting": "NEEDS-ACTION", "doing": "IN-PROCESS", "done": "COMPLETED"}[t.Stato]
	b.WriteString("STATUS:" + stato + "\r\n")
	if t.AvCalcolato > 0 {
		b.WriteString("PERCENT-COMPLETE:" + strconv.Itoa(t.AvCalcolato) + "\r\n")
	}
	// priorità iCalendar: 1 alta … 9 bassa (0 = nessuna)
	if p := map[int]string{1: "9", 2: "5", 3: "1"}[t.Priorita]; p != "" {
		b.WriteString("PRIORITY:" + p + "\r\n")
	}
	if len(t.Tag) > 0 {
		tag := make([]string, len(t.Tag))
		for i, x := range t.Tag {
			tag[i] = escICS(x)
		}
		b.WriteString(piega("CATEGORIES:" + strings.Join(tag, ",")))
	}
	if t.Fatta != "" {
		if tm, err := time.Parse(time.RFC3339Nano, t.Fatta); err == nil {
			b.WriteString("COMPLETED:" + tm.UTC().Format("20060102T150405Z") + "\r\n")
		}
	}
	b.WriteString("END:VTODO\r\nEND:VCALENDAR\r\n")
	return b.String()
}

// Cattura: un'attività veloce nella raccolta da una riga di testo:
// "Chiamare Mario #lavoro !2 @2026-12-20" (tag, priorità 1-3, scadenza;
// anche @oggi, @domani, @lun…@dom per il prossimo giorno della settimana)
func (a *Archivio) Cattura(riga, progetto string) (Attivita, error) {
	t := Attivita{Progetto: progetto}
	var parole []string
	oggi, _ := time.Parse("2006-01-02", a.oggi())
	giorni := map[string]int{"dom": 0, "lun": 1, "mar": 2, "mer": 3, "gio": 4, "ven": 5, "sab": 6,
		"sun": 0, "mon": 1, "tue": 2, "wed": 3, "thu": 4, "fri": 5, "sat": 6}
	for _, p := range strings.Fields(riga) {
		switch {
		case len(p) > 1 && p[0] == '#':
			t.Tag = append(t.Tag, p[1:])
		case len(p) == 2 && p[0] == '!' && p[1] >= '1' && p[1] <= '3':
			t.Priorita = int(p[1] - '0')
		case len(p) > 1 && p[0] == '@':
			d := strings.ToLower(p[1:])
			switch {
			case d == "oggi" || d == "today":
				t.Scadenza = oggi.Format("2006-01-02")
			case d == "domani" || d == "tomorrow":
				t.Scadenza = oggi.AddDate(0, 0, 1).Format("2006-01-02")
			case len(d) >= 3 && giorno(giorni, d[:3]) >= 0:
				n := (giorni[d[:3]] - int(oggi.Weekday()) + 7) % 7
				if n == 0 {
					n = 7
				}
				t.Scadenza = oggi.AddDate(0, 0, n).Format("2006-01-02")
			default:
				if _, err := time.Parse("2006-01-02", d); err == nil {
					t.Scadenza = d
				} else {
					parole = append(parole, p)
				}
			}
		default:
			parole = append(parole, p)
		}
	}
	t.Titolo = strings.Join(parole, " ")
	return a.SalvaAttivita(t)
}

func giorno(m map[string]int, k string) int {
	if v, ok := m[k]; ok {
		return v
	}
	return -1
}
