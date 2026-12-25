// formati.go — Core:Cal — Guido Cauli <guido.cauli@gmail.com>
//
// Import ed export: iCalendar (.ics), todo.txt, CSV (colonne alla Outlook e
// Google, anche con intestazioni italiane), Markdown (caselle "- [ ]",
// scadenze 📅 / due: / @due(), priorità, #tag) e Org-mode (TODO/DONE,
// [#A], :tag:, SCHEDULED, DEADLINE, timestamp con orari per gli eventi).
// Senza UID nel formato, l'UID viene dal contenuto: reimportare lo stesso
// file non crea doppioni.

package cal

import (
	"bufio"
	"bytes"
	"crypto/sha1"
	"encoding/csv"
	"encoding/hex"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"time"

	"github.com/emersion/go-ical"

	"corewm/internal/i18n"
)

// Formati supportati.
var Formati = []string{"ics", "todotxt", "csv", "markdown", "org"}

// FormatoDi: dal nome del file (todo.txt e done.txt sono todo.txt).
func FormatoDi(p string) string {
	n := strings.ToLower(filepath.Base(p))
	switch {
	case strings.HasSuffix(n, ".ics") || strings.HasSuffix(n, ".ical") || strings.HasSuffix(n, ".ifb"):
		return "ics"
	case strings.HasSuffix(n, ".csv"):
		return "csv"
	case strings.HasSuffix(n, ".md") || strings.HasSuffix(n, ".markdown"):
		return "markdown"
	case strings.HasSuffix(n, ".org"):
		return "org"
	case strings.HasSuffix(n, ".txt"):
		return "todotxt"
	}
	return ""
}

func uidDa(parti ...string) string {
	h := sha1.Sum([]byte(strings.Join(parti, "\x00")))
	return hex.EncodeToString(h[:10]) + "@import.corewm"
}

// EsitoImport: quanti elementi nuovi e aggiornati.
type EsitoImport struct {
	Nuovi      int `json:"added"`
	Aggiornati int `json:"updated"`
	Saltati    int `json:"skipped"`
}

// Importa un file in un calendario (formato "" = dal nome).
func Importa(calID, file, formato string) (EsitoImport, error) {
	var e EsitoImport
	if formato == "" {
		formato = FormatoDi(file)
	}
	b, err := os.ReadFile(file)
	if err != nil {
		return e, err
	}
	c, err := LeggiCalendario(calID)
	if err != nil {
		return e, err
	}
	if c.SolaLettura {
		return e, i18n.Errorf("%s: calendar is read-only", c.Nome)
	}
	if formato == "ics" {
		return importaICS(c, b)
	}
	var l []Elemento
	switch formato {
	case "todotxt":
		l = leggiTodoTxt(string(b))
	case "csv":
		l, err = leggiCSV(b)
	case "markdown":
		l = leggiMarkdown(string(b))
	case "org":
		l = leggiOrg(string(b))
	default:
		return e, i18n.Errorf("%s: unknown format (ics, todotxt, csv, markdown, org)", file)
	}
	if err != nil {
		return e, err
	}
	for _, x := range l {
		x.Calendario = c.ID
		gia := c.Trova(x.UID) != nil
		if _, err := Salva(x, "all", ""); err != nil {
			e.Saltati++
			continue
		}
		if gia {
			e.Aggiornati++
		} else {
			e.Nuovi++
		}
	}
	return e, nil
}

func importaICS(c Calendario, b []byte) (EsitoImport, error) {
	var e EsitoImport
	dec := ical.NewDecoder(bytes.NewReader(b))
	sblocca, err := blocca(c.Dir)
	if err != nil {
		return e, err
	}
	defer sblocca()
	for {
		cal, err := dec.Decode()
		if err == io.EOF {
			break
		}
		if err != nil {
			return e, err
		}
		o := &Oggetto{Cal: cal, tz: fusiDelFile(cal)}
		parti := dividi(o)
		if parti == nil {
			for _, x := range cal.Children {
				if x.Name == ical.CompEvent || x.Name == ical.CompToDo {
					o.UID = testo(x, ical.PropUID)
					break
				}
			}
			if o.UID == "" {
				continue
			}
			o.File = nomeFile(o.UID)
			parti = []*Oggetto{o}
		}
		for _, p := range parti {
			if v := c.Trova(p.UID); v != nil {
				p.File = v.File
				e.Aggiornati++
			} else {
				e.Nuovi++
			}
			if err := c.scrivi(p); err != nil {
				return e, err
			}
		}
	}
	return e, nil
}

// Esporta i calendari scelti (vuoto: tutti i visibili) nel formato.
func Esporta(calendari []string, formato string) ([]byte, error) {
	cs, err := scelti(calendari)
	if err != nil {
		return nil, err
	}
	switch formato {
	case "ics":
		cal := ical.NewCalendar()
		cal.Props.SetText(ical.PropProductID, "-//Core:WM//Core:Cal//IT")
		cal.Props.SetText(ical.PropVersion, "2.0")
		for _, c := range cs {
			for _, o := range c.Oggetti() {
				for _, x := range o.Cal.Children {
					if x.Name != ical.CompTimezone {
						cal.Children = append(cal.Children, x)
					}
				}
			}
		}
		if len(cal.Children) == 0 {
			return nil, i18n.Errorf("nothing to export: the calendar is empty")
		}
		aggiustaFusi(cal)
		var b bytes.Buffer
		err := ical.NewEncoder(&b).Encode(cal)
		return b.Bytes(), err
	}
	// gli altri formati: elementi principali
	var l []Elemento
	for _, c := range cs {
		for _, o := range c.Oggetti() {
			if m := o.principale(); m != nil {
				e := dalComponente(m, o.tz)
				arricchisci(&e, c)
				l = append(l, e)
			}
		}
	}
	sort.SliceStable(l, func(i, j int) bool { return quandoOrdina(l[i]).Before(quandoOrdina(l[j])) })
	switch formato {
	case "todotxt":
		return []byte(scriviTodoTxt(l)), nil
	case "csv":
		return scriviCSV(l)
	case "markdown":
		return []byte(scriviMarkdown(l)), nil
	case "org":
		return []byte(scriviOrg(l)), nil
	}
	return nil, i18n.Errorf("%s: unknown format (ics, todotxt, csv, markdown, org)", formato)
}

// ---------------------------------------------------------------- todo.txt

var (
	reTodoFatto = regexp.MustCompile(`^x\s+(?:(\d{4}-\d{2}-\d{2})\s+)?(?:(\d{4}-\d{2}-\d{2})\s+)?`)
	reTodoPrio  = regexp.MustCompile(`^\(([A-Z])\)\s+`)
	reTodoData  = regexp.MustCompile(`^(\d{4}-\d{2}-\d{2})\s+`)
)

func giorno(s string) *time.Time {
	t, err := time.ParseInLocation("2006-01-02", s, Locale())
	if err != nil {
		return nil
	}
	return &t
}

func leggiTodoTxt(s string) []Elemento {
	var out []Elemento
	for _, riga := range strings.Split(s, "\n") {
		riga = strings.TrimSpace(riga)
		if riga == "" {
			continue
		}
		e := Elemento{Tipo: "todo", UID: uidDa("todotxt", riga), Stato: "NEEDS-ACTION"}
		resto := riga
		if m := reTodoFatto.FindStringSubmatch(resto); m != nil {
			e.Stato = "COMPLETED"
			if t := giorno(m[1]); t != nil {
				e.Fatto = t
			} else {
				x := time.Now()
				e.Fatto = &x
			}
			resto = resto[len(m[0]):]
			// l'UID non cambia quando l'attività viene completata
			e.UID = uidDa("todotxt", strings.TrimSpace(reTodoData.ReplaceAllString(resto, "")))
		}
		if m := reTodoPrio.FindStringSubmatch(resto); m != nil {
			e.Priorita = min(9, int(m[1][0]-'A')+1)
			resto = resto[len(m[0]):]
		}
		resto = reTodoData.ReplaceAllString(resto, "") // data di creazione
		if e.Stato != "COMPLETED" {
			e.UID = uidDa("todotxt", strings.TrimSpace(resto))
		}
		var parole []string
		for _, w := range strings.Fields(resto) {
			switch {
			case strings.HasPrefix(w, "+") && len(w) > 1:
				e.Categorie = append(e.Categorie, w[1:])
			case strings.HasPrefix(w, "@") && len(w) > 1:
				e.Categorie = append(e.Categorie, w)
			case strings.HasPrefix(w, "due:"):
				if t := giorno(w[4:]); t != nil {
					e.Scadenza, e.ScadGiorno = t, true
					continue
				}
				parole = append(parole, w)
			case strings.HasPrefix(w, "pri:") || strings.HasPrefix(w, "t:") || strings.HasPrefix(w, "rec:"):
				// estensioni che non hanno un posto in VTODO
			default:
				parole = append(parole, w)
			}
		}
		e.Titolo = strings.Join(parole, " ")
		if e.Titolo != "" {
			out = append(out, e)
		}
	}
	return out
}

func scriviTodoTxt(l []Elemento) string {
	var b strings.Builder
	for _, e := range l {
		if e.Tipo != "todo" {
			continue
		}
		if e.Fatto != nil || e.Stato == "COMPLETED" {
			b.WriteString("x ")
			if e.Fatto != nil {
				b.WriteString(e.Fatto.Format("2006-01-02") + " ")
			}
		} else if e.Priorita >= 1 && e.Priorita <= 9 {
			b.WriteString("(" + string(rune('A'+e.Priorita-1)) + ") ")
		}
		b.WriteString(strings.ReplaceAll(e.Titolo, "\n", " "))
		for _, c := range e.Categorie {
			if strings.HasPrefix(c, "@") {
				b.WriteString(" " + strings.ReplaceAll(c, " ", "_"))
			} else {
				b.WriteString(" +" + strings.ReplaceAll(c, " ", "_"))
			}
		}
		if e.Scadenza != nil {
			b.WriteString(" due:" + e.Scadenza.Format("2006-01-02"))
		}
		b.WriteByte('\n')
	}
	return b.String()
}

// ---------------------------------------------------------------- CSV

var colonneCSV = map[string][]string{
	"type":     {"type", "tipo"},
	"subject":  {"subject", "title", "summary", "oggetto", "titolo", "attività", "attivita"},
	"sdate":    {"start date", "data inizio", "data di inizio", "inizio", "start"},
	"stime":    {"start time", "ora inizio", "ora di inizio"},
	"edate":    {"end date", "data fine", "data di fine", "fine", "end"},
	"etime":    {"end time", "ora fine", "ora di fine"},
	"allday":   {"all day event", "all day", "giornata intera", "evento giornata intera", "tutto il giorno"},
	"due":      {"due date", "scadenza", "data scadenza", "data di scadenza", "due"},
	"done":     {"completed", "complete", "completata", "fatto", "date completed"},
	"priority": {"priority", "priorità", "priorita", "importance"},
	"cats":     {"categories", "categorie", "tags"},
	"location": {"location", "luogo", "posizione"},
	"desc":     {"description", "descrizione", "notes", "note"},
}

// date nei formati comuni: ISO, europeo (gg/mm/aaaa), americano se non ambiguo
func dataCSV(d, o string) (*time.Time, bool) {
	d, o = strings.TrimSpace(d), strings.TrimSpace(o)
	if d == "" {
		return nil, false
	}
	var data time.Time
	ok := false
	for _, f := range []string{"2006-01-02", "02/01/2006", "2/1/2006", "02.01.2006", "02-01-2006", "20060102"} {
		if t, err := time.ParseInLocation(f, d, Locale()); err == nil {
			data, ok = t, true
			break
		}
	}
	if !ok {
		// americano: 12/31/2026 (il primo numero > 12 non c'era)
		if t, err := time.ParseInLocation("1/2/2006", d, Locale()); err == nil {
			data, ok = t, true
		}
	}
	if !ok {
		return nil, false
	}
	if o == "" {
		return &data, true
	}
	for _, f := range []string{"15:04", "15:04:05", "3:04 PM", "3:04:05 PM", "3:04PM"} {
		if t, err := time.Parse(f, strings.ToUpper(o)); err == nil {
			x := time.Date(data.Year(), data.Month(), data.Day(), t.Hour(), t.Minute(), t.Second(), 0, Locale())
			return &x, false
		}
	}
	return &data, true
}

func vero(s string) bool {
	switch strings.ToLower(strings.TrimSpace(s)) {
	case "true", "vero", "sì", "si", "yes", "1", "x":
		return true
	}
	return false
}

func leggiCSV(b []byte) ([]Elemento, error) {
	b = bytes.TrimPrefix(b, []byte("\xef\xbb\xbf"))
	r := csv.NewReader(bytes.NewReader(b))
	r.FieldsPerRecord = -1
	r.LazyQuotes = true
	// separatore: virgola o punto e virgola (Excel in italiano)
	if prima, _, _ := bufio.NewReader(bytes.NewReader(b)).ReadLine(); bytes.Count(prima, []byte(";")) > bytes.Count(prima, []byte(",")) {
		r.Comma = ';'
	}
	righe, err := r.ReadAll()
	if err != nil {
		return nil, err
	}
	if len(righe) < 2 {
		return nil, nil
	}
	col := map[string]int{}
	for i, h := range righe[0] {
		h = strings.ToLower(strings.TrimSpace(h))
		for k, nomi := range colonneCSV {
			for _, n := range nomi {
				if h == n {
					if _, gia := col[k]; !gia {
						col[k] = i
					}
				}
			}
		}
	}
	if _, ok := col["subject"]; !ok {
		return nil, i18n.Errorf("CSV: no title column (Subject, Titolo…)")
	}
	val := func(r []string, k string) string {
		if i, ok := col[k]; ok && i < len(r) {
			return strings.TrimSpace(r[i])
		}
		return ""
	}
	var out []Elemento
	for _, r := range righe[1:] {
		titolo := val(r, "subject")
		if titolo == "" {
			continue
		}
		e := Elemento{Titolo: titolo, Luogo: val(r, "location"), Note: val(r, "desc"), UID: uidDa("csv", strings.Join(r, "\x1f"))}
		for _, c := range strings.FieldsFunc(val(r, "cats"), func(r rune) bool { return r == ',' || r == ';' }) {
			if c = strings.TrimSpace(c); c != "" {
				e.Categorie = append(e.Categorie, c)
			}
		}
		tipo := strings.ToLower(val(r, "type"))
		inizio, giornoI := dataCSV(val(r, "sdate"), val(r, "stime"))
		if tipo == "todo" || tipo == "task" || tipo == "attività" || (inizio == nil && val(r, "due") != "") {
			e.Tipo, e.Stato = "todo", "NEEDS-ACTION"
			if d, g := dataCSV(val(r, "due"), ""); d != nil {
				e.Scadenza, e.ScadGiorno = d, g
			}
			if d := val(r, "done"); d != "" && !strings.EqualFold(d, "false") {
				e.Stato = "COMPLETED"
				if t, _ := dataCSV(d, ""); t != nil {
					e.Fatto = t
				}
			}
			if p, err := strconv.Atoi(val(r, "priority")); err == nil {
				e.Priorita = p
			} else {
				switch strings.ToLower(val(r, "priority")) {
				case "high", "alta":
					e.Priorita = 1
				case "low", "bassa":
					e.Priorita = 9
				}
			}
			out = append(out, e)
			continue
		}
		if inizio == nil {
			continue
		}
		e.Tipo, e.Inizio = "event", inizio
		e.Giorno = giornoI || vero(val(r, "allday"))
		if fine, _ := dataCSV(firstNonEmpty(val(r, "edate"), val(r, "sdate")), val(r, "etime")); fine != nil {
			if e.Giorno {
				x := time.Date(fine.Year(), fine.Month(), fine.Day(), 0, 0, 0, 0, Locale()).AddDate(0, 0, 1)
				fine = &x
			}
			e.Fine = fine
		}
		if e.Giorno {
			x := time.Date(inizio.Year(), inizio.Month(), inizio.Day(), 0, 0, 0, 0, Locale())
			e.Inizio = &x
		}
		out = append(out, e)
	}
	return out, nil
}

func scriviCSV(l []Elemento) ([]byte, error) {
	var b bytes.Buffer
	w := csv.NewWriter(&b)
	w.Write([]string{"Type", "Subject", "Start Date", "Start Time", "End Date", "End Time", "All Day Event", "Due Date", "Completed", "Priority", "Categories", "Location", "Description", "Calendar"})
	data := func(t *time.Time) string {
		if t == nil {
			return ""
		}
		return t.In(Locale()).Format("2006-01-02")
	}
	orario := func(t *time.Time, g bool) string {
		if t == nil || g {
			return ""
		}
		return t.In(Locale()).Format("15:04")
	}
	for _, e := range l {
		fine := e.Fine
		if e.Giorno && fine != nil {
			x := fine.AddDate(0, 0, -1) // CSV: ultimo giorno incluso
			fine = &x
		}
		fatto := ""
		if e.Fatto != nil {
			fatto = data(e.Fatto)
		}
		prio := ""
		if e.Priorita > 0 {
			prio = strconv.Itoa(e.Priorita)
		}
		w.Write([]string{e.Tipo, e.Titolo, data(e.Inizio), orario(e.Inizio, e.Giorno), data(fine), orario(fine, e.Giorno),
			map[bool]string{true: "True", false: "False"}[e.Giorno], data(e.Scadenza), fatto, prio,
			strings.Join(e.Categorie, ", "), e.Luogo, e.Note, e.NomeCal})
	}
	w.Flush()
	return b.Bytes(), w.Error()
}

// ---------------------------------------------------------------- Markdown

var (
	reMdCasella = regexp.MustCompile(`^\s*[-*+]\s+\[([ xX/-])\]\s+(.*)$`)
	reMdScad    = regexp.MustCompile(`(?:📅|🗓️?|due:|@due\()\s*(\d{4}-\d{2}-\d{2})\)?`)
	reMdFatto   = regexp.MustCompile(`✅\s*(\d{4}-\d{2}-\d{2})`)
	reMdTag     = regexp.MustCompile(`(^|\s)#([\p{L}\p{N}_/-]+)`)
	reMdTitolo  = regexp.MustCompile(`^#{1,6}\s+(.*)$`)
)

var prioMarkdown = map[string]int{"🔺": 1, "⏫": 2, "🔼": 4, "🔽": 7, "⏬": 9}

func leggiMarkdown(s string) []Elemento {
	var out []Elemento
	sezione := ""
	for _, riga := range strings.Split(s, "\n") {
		if m := reMdTitolo.FindStringSubmatch(strings.TrimSpace(riga)); m != nil {
			sezione = strings.TrimSpace(m[1])
			continue
		}
		m := reMdCasella.FindStringSubmatch(riga)
		if m == nil {
			continue
		}
		t := m[2]
		e := Elemento{Tipo: "todo", Stato: "NEEDS-ACTION"}
		switch m[1] {
		case "x", "X":
			e.Stato = "COMPLETED"
			x := time.Now()
			e.Fatto = &x
		case "/":
			e.Stato = "IN-PROCESS"
		case "-":
			e.Stato = "CANCELLED"
		}
		if f := reMdFatto.FindStringSubmatch(t); f != nil {
			e.Fatto = giorno(f[1])
			t = strings.Replace(t, f[0], "", 1)
		}
		if f := reMdScad.FindStringSubmatch(t); f != nil {
			e.Scadenza, e.ScadGiorno = giorno(f[1]), true
			t = strings.Replace(t, f[0], "", 1)
		}
		for simbolo, p := range prioMarkdown {
			if strings.Contains(t, simbolo) {
				e.Priorita = p
				t = strings.ReplaceAll(t, simbolo, "")
			}
		}
		for _, tg := range reMdTag.FindAllStringSubmatch(t, -1) {
			e.Categorie = append(e.Categorie, tg[2])
		}
		t = reMdTag.ReplaceAllString(t, "$1")
		if sezione != "" {
			e.Categorie = append(e.Categorie, sezione)
		}
		e.Titolo = strings.Join(strings.Fields(t), " ")
		if e.Titolo == "" {
			continue
		}
		e.UID = uidDa("markdown", sezione, e.Titolo)
		out = append(out, e)
	}
	return out
}

func scriviMarkdown(l []Elemento) string {
	var b strings.Builder
	b.WriteString("# Core:Cal\n")
	var ev, td []Elemento
	for _, e := range l {
		if e.Tipo == "todo" {
			td = append(td, e)
		} else {
			ev = append(ev, e)
		}
	}
	if len(ev) > 0 {
		b.WriteString("\n## " + i18n.T("ui.cal_eventi") + "\n\n")
		for _, e := range ev {
			b.WriteString("- " + quandoTesto(e) + " **" + strings.ReplaceAll(e.Titolo, "\n", " ") + "**")
			if e.Luogo != "" {
				b.WriteString(" — " + e.Luogo)
			}
			if e.Ricorrenza != "" {
				b.WriteString(" 🔁 `" + e.Ricorrenza + "`")
			}
			b.WriteByte('\n')
		}
	}
	if len(td) > 0 {
		b.WriteString("\n## " + i18n.T("ui.cal_attivita") + "\n\n")
		for _, e := range td {
			c := " "
			switch {
			case e.Fatto != nil || e.Stato == "COMPLETED":
				c = "x"
			case e.Stato == "CANCELLED":
				c = "-"
			case e.Stato == "IN-PROCESS":
				c = "/"
			}
			b.WriteString("- [" + c + "] " + strings.ReplaceAll(e.Titolo, "\n", " "))
			for s, p := range map[string]int{"🔺": 1, "⏫": 2, "🔼": 4, "🔽": 7} {
				if e.Priorita == p {
					b.WriteString(" " + s)
				}
			}
			for _, cat := range e.Categorie {
				b.WriteString(" #" + strings.ReplaceAll(cat, " ", "_"))
			}
			if e.Scadenza != nil {
				b.WriteString(" 📅 " + e.Scadenza.Format("2006-01-02"))
			}
			if e.Fatto != nil {
				b.WriteString(" ✅ " + e.Fatto.Format("2006-01-02"))
			}
			b.WriteByte('\n')
		}
	}
	return b.String()
}

func quandoTesto(e Elemento) string {
	if e.Inizio == nil {
		return ""
	}
	if e.Giorno {
		s := e.Inizio.Format("2006-01-02")
		if e.Fine != nil && e.Fine.Sub(*e.Inizio) > 24*time.Hour {
			s += " → " + e.Fine.AddDate(0, 0, -1).Format("2006-01-02")
		}
		return s
	}
	s := e.Inizio.Format("2006-01-02 15:04")
	if e.Fine != nil {
		if e.Fine.Format("2006-01-02") == e.Inizio.Format("2006-01-02") {
			s += "–" + e.Fine.Format("15:04")
		} else {
			s += " → " + e.Fine.Format("2006-01-02 15:04")
		}
	}
	return s
}

// ---------------------------------------------------------------- Org-mode

var (
	reOrgTitolo = regexp.MustCompile(`^(\*+)\s+(?:(TODO|DONE|NEXT|WAITING|CANCELLED|CANCELED)\s+)?(?:\[#([A-Z])\]\s+)?(.*?)(?:\s+(:[\p{L}\p{N}_@#%:]+:))?\s*$`)
	reOrgTempo  = regexp.MustCompile(`<(\d{4}-\d{2}-\d{2})(?:\s+\p{L}+\.?)?(?:\s+(\d{1,2}:\d{2})(?:-(\d{1,2}:\d{2}))?)?[^>]*>(?:--<(\d{4}-\d{2}-\d{2})(?:\s+\p{L}+\.?)?(?:\s+(\d{1,2}:\d{2}))?[^>]*>)?`)
	reOrgPiano  = regexp.MustCompile(`(SCHEDULED|DEADLINE|CLOSED):\s*[<\[](\d{4}-\d{2}-\d{2})(?:\s+\p{L}+\.?)?(?:\s+(\d{1,2}:\d{2}))?[^>\]]*[>\]]`)
)

func tempoOrg(d, h string) *time.Time {
	t := giorno(d)
	if t == nil || h == "" {
		return t
	}
	var hh, mm int
	fmt.Sscanf(h, "%d:%d", &hh, &mm)
	x := time.Date(t.Year(), t.Month(), t.Day(), hh, mm, 0, 0, Locale())
	return &x
}

func leggiOrg(s string) []Elemento {
	var out []Elemento
	var cur *Elemento
	var note []string
	chiudi := func() {
		if cur == nil {
			return
		}
		cur.Note = strings.TrimSpace(strings.Join(note, "\n"))
		if cur.Tipo != "" {
			cur.UID = uidDa("org", cur.Titolo, quandoTesto(*cur))
			out = append(out, *cur)
		}
		cur, note = nil, nil
	}
	for _, riga := range strings.Split(s, "\n") {
		if m := reOrgTitolo.FindStringSubmatch(riga); m != nil {
			chiudi()
			e := Elemento{Titolo: strings.TrimSpace(m[4])}
			if m[2] != "" {
				e.Tipo, e.Stato = "todo", "NEEDS-ACTION"
				switch m[2] {
				case "DONE":
					e.Stato = "COMPLETED"
					x := time.Now()
					e.Fatto = &x
				case "CANCELLED", "CANCELED":
					e.Stato = "CANCELLED"
				case "NEXT":
					e.Stato = "IN-PROCESS"
				}
			}
			if m[3] != "" {
				e.Priorita = min(9, int(m[3][0]-'A')*4+1) // A=1, B=5, C=9
			}
			for _, tg := range strings.Split(strings.Trim(m[5], ":"), ":") {
				if tg != "" {
					e.Categorie = append(e.Categorie, tg)
				}
			}
			// un timestamp nel titolo: evento
			if t := reOrgTempo.FindStringSubmatch(e.Titolo); t != nil {
				e.Titolo = strings.TrimSpace(strings.Replace(e.Titolo, t[0], "", 1))
				applicaTempoOrg(&e, t)
			}
			cur = &e
			continue
		}
		if cur == nil {
			continue
		}
		trovato := false
		for _, p := range reOrgPiano.FindAllStringSubmatch(riga, -1) {
			trovato = true
			t := tempoOrg(p[2], p[3])
			switch p[1] {
			case "DEADLINE":
				if cur.Tipo == "" {
					cur.Tipo, cur.Stato = "todo", "NEEDS-ACTION"
				}
				cur.Scadenza, cur.ScadGiorno = t, p[3] == ""
			case "SCHEDULED":
				if cur.Tipo == "todo" {
					cur.Inizio, cur.Giorno = t, p[3] == ""
				} else {
					cur.Tipo, cur.Inizio, cur.Giorno = "event", t, p[3] == ""
					if cur.Giorno && t != nil {
						f := t.AddDate(0, 0, 1)
						cur.Fine = &f
					}
				}
			case "CLOSED":
				cur.Fatto = t
			}
		}
		if trovato {
			continue
		}
		if cur.Tipo == "" {
			if t := reOrgTempo.FindStringSubmatch(riga); t != nil {
				applicaTempoOrg(cur, t)
				continue
			}
		}
		if r := strings.TrimSpace(riga); strings.HasPrefix(r, ":") {
			if strings.HasPrefix(strings.ToUpper(r), ":LOCATION:") {
				cur.Luogo = strings.TrimSpace(r[len(":LOCATION:"):])
			}
			continue // :PROPERTIES: e simili
		}
		note = append(note, riga)
	}
	chiudi()
	return out
}

func applicaTempoOrg(e *Elemento, t []string) {
	inizio := tempoOrg(t[1], t[2])
	if inizio == nil {
		return
	}
	if e.Tipo == "todo" {
		e.Inizio = inizio
		return
	}
	e.Tipo, e.Inizio, e.Giorno = "event", inizio, t[2] == ""
	switch {
	case t[3] != "":
		e.Fine = tempoOrg(t[1], t[3])
	case t[4] != "":
		f := tempoOrg(t[4], t[5])
		if e.Giorno && f != nil {
			x := f.AddDate(0, 0, 1)
			f = &x
		}
		e.Fine = f
	case e.Giorno:
		f := inizio.AddDate(0, 0, 1)
		e.Fine = &f
	}
}

func tsOrg(t time.Time, conOra bool) string {
	g := []string{"Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"}[t.Weekday()]
	if conOra {
		return t.Format("2006-01-02") + " " + g + " " + t.Format("15:04")
	}
	return t.Format("2006-01-02") + " " + g
}

func scriviOrg(l []Elemento) string {
	var b strings.Builder
	b.WriteString("#+TITLE: Core:Cal\n")
	for _, e := range l {
		b.WriteString("* ")
		if e.Tipo == "todo" {
			switch {
			case e.Fatto != nil || e.Stato == "COMPLETED":
				b.WriteString("DONE ")
			case e.Stato == "CANCELLED":
				b.WriteString("CANCELLED ")
			default:
				b.WriteString("TODO ")
			}
			if e.Priorita > 0 {
				b.WriteString("[#" + string(rune('A'+min(2, (e.Priorita-1)/4))) + "] ")
			}
		}
		b.WriteString(strings.ReplaceAll(e.Titolo, "\n", " "))
		if len(e.Categorie) > 0 {
			var tg []string
			for _, c := range e.Categorie {
				tg = append(tg, strings.ReplaceAll(strings.ReplaceAll(c, " ", "_"), ":", "_"))
			}
			b.WriteString(" :" + strings.Join(tg, ":") + ":")
		}
		b.WriteByte('\n')
		if e.Tipo == "todo" {
			var piani []string
			if e.Fatto != nil {
				piani = append(piani, "CLOSED: ["+tsOrg(*e.Fatto, true)+"]")
			}
			if e.Inizio != nil {
				piani = append(piani, "SCHEDULED: <"+tsOrg(*e.Inizio, !e.Giorno)+">")
			}
			if e.Scadenza != nil {
				piani = append(piani, "DEADLINE: <"+tsOrg(*e.Scadenza, !e.ScadGiorno)+">")
			}
			if len(piani) > 0 {
				b.WriteString(strings.Join(piani, " ") + "\n")
			}
		} else if e.Inizio != nil {
			switch {
			case e.Giorno && e.Fine != nil && e.Fine.Sub(*e.Inizio) > 24*time.Hour:
				b.WriteString("<" + tsOrg(*e.Inizio, false) + ">--<" + tsOrg(e.Fine.AddDate(0, 0, -1), false) + ">\n")
			case e.Giorno:
				b.WriteString("<" + tsOrg(*e.Inizio, false) + ">\n")
			case e.Fine != nil && e.Fine.Format("20060102") == e.Inizio.Format("20060102"):
				b.WriteString("<" + tsOrg(*e.Inizio, true) + "-" + e.Fine.Format("15:04") + ">\n")
			case e.Fine != nil:
				b.WriteString("<" + tsOrg(*e.Inizio, true) + ">--<" + tsOrg(*e.Fine, true) + ">\n")
			default:
				b.WriteString("<" + tsOrg(*e.Inizio, true) + ">\n")
			}
		}
		if e.Luogo != "" {
			b.WriteString(":PROPERTIES:\n:LOCATION: " + e.Luogo + "\n:END:\n")
		}
		if e.Note != "" {
			b.WriteString(e.Note + "\n")
		}
	}
	return b.String()
}
