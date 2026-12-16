// graph.go — Core:Cal — Guido Cauli
//
// Microsoft 365 / Outlook.com con Microsoft Graph (non ha CalDAV): eventi
// dei calendari e attività di To Do, convertiti da e verso iCalendar. Le
// ricorrenze passano da patternedRecurrence a RRULE e ritorno (giornaliera,
// settimanale, mensile per giorno o per posizione, annuale); le occorrenze
// modificate di una serie restano su Outlook. Serve un'app registrata in
// Entra ID con "Allow public client flows" (client_id nell'account).

package cal

import (
	"context"
	"net/http"
	"net/url"
	"regexp"
	"strconv"
	"strings"
	"time"

	"github.com/emersion/go-ical"

	"corewm/internal/i18n"
)

const graph = "https://graph.microsoft.com/v1.0/"

type graphRemoto struct {
	hc     *http.Client
	eventi map[string]map[string]gEvento // calendario → id → evento
	todo   map[string]map[string]gTodo
}

func nuovoGraph(ctx context.Context, a Account) (remoto, error) {
	hc, err := clientOAuth(ctx, a)
	if err != nil {
		return nil, err
	}
	return &graphRemoto{hc: hc, eventi: map[string]map[string]gEvento{}, todo: map[string]map[string]gTodo{}}, nil
}

func (g *graphRemoto) calendari(ctx context.Context) ([]calRemoto, error) {
	var out []calRemoto
	var cs struct {
		Value []struct {
			ID, Name, HexColor string
			CanEdit            bool
		} `json:"value"`
	}
	if err := getJSON(ctx, g.hc, graph+"me/calendars?$select=id,name,hexColor,canEdit&$top=100", &cs); err != nil {
		return nil, err
	}
	for _, c := range cs.Value {
		out = append(out, calRemoto{ID: "ev:" + c.ID, Nome: c.Name, Colore: c.HexColor, SolaLettura: !c.CanEdit, Componenti: []string{ical.CompEvent}})
	}
	var ls struct {
		Value []struct{ ID, DisplayName string } `json:"value"`
	}
	if err := getJSON(ctx, g.hc, graph+"me/todo/lists", &ls); err == nil {
		for _, l := range ls.Value {
			out = append(out, calRemoto{ID: "todo:" + l.ID, Nome: l.DisplayName, Componenti: []string{ical.CompToDo}})
		}
	}
	return out, nil
}

// --------------------------------------------------------------- tipi Graph

type gData struct {
	DateTime string `json:"dateTime"`
	TimeZone string `json:"timeZone"`
}

type gCorpo struct {
	ContentType string `json:"contentType"`
	Content     string `json:"content"`
}

type gRicorrenza struct {
	Pattern struct {
		Type           string   `json:"type"`
		Interval       int      `json:"interval"`
		Month          int      `json:"month,omitempty"`
		DayOfMonth     int      `json:"dayOfMonth,omitempty"`
		DaysOfWeek     []string `json:"daysOfWeek,omitempty"`
		FirstDayOfWeek string   `json:"firstDayOfWeek,omitempty"`
		Index          string   `json:"index,omitempty"`
	} `json:"pattern"`
	Range struct {
		Type                string `json:"type"`
		StartDate           string `json:"startDate"`
		EndDate             string `json:"endDate,omitempty"`
		NumberOfOccurrences int    `json:"numberOfOccurrences,omitempty"`
	} `json:"range"`
}

type gEvento struct {
	ID        string  `json:"id,omitempty"`
	ICalUID   string  `json:"iCalUId,omitempty"`
	ChangeKey string  `json:"changeKey,omitempty"`
	Subject   string  `json:"subject"`
	Body      *gCorpo `json:"body,omitempty"`
	Start     *gData  `json:"start,omitempty"`
	End       *gData  `json:"end,omitempty"`
	IsAllDay  bool    `json:"isAllDay"`
	Location  *struct {
		DisplayName string `json:"displayName"`
	} `json:"location,omitempty"`
	Categories      []string     `json:"categories,omitempty"`
	Recurrence      *gRicorrenza `json:"recurrence,omitempty"`
	IsReminderOn    bool         `json:"isReminderOn"`
	ReminderMinutes int          `json:"reminderMinutesBeforeStart"`
	Type            string       `json:"type,omitempty"`
	IsCancelled     bool         `json:"isCancelled,omitempty"`
	ETag            string       `json:"@odata.etag,omitempty"`
}

type gTodo struct {
	ID         string   `json:"id,omitempty"`
	ETag       string   `json:"@odata.etag,omitempty"`
	Title      string   `json:"title"`
	Body       *gCorpo  `json:"body,omitempty"`
	Status     string   `json:"status,omitempty"`     // notStarted, inProgress, completed…
	Importance string   `json:"importance,omitempty"` // low, normal, high
	Due        *gData   `json:"dueDateTime,omitempty"`
	Completed  *gData   `json:"completedDateTime,omitempty"`
	Categories []string `json:"categories,omitempty"`
	Reminder   *gData   `json:"reminderDateTime,omitempty"`
	ReminderOn bool     `json:"isReminderOn"`
}

// data di Graph → tempo (il fuso è Windows o IANA; "UTC" se non c'è)
func daGData(d *gData) (time.Time, bool) {
	if d == nil || d.DateTime == "" {
		return time.Time{}, false
	}
	loc := time.UTC
	if d.TimeZone != "" && d.TimeZone != "UTC" {
		if l := fusoDi(d.TimeZone); l != nil {
			loc = l
		}
	}
	v := d.DateTime
	if i := strings.IndexByte(v, '.'); i > 0 {
		v = v[:i]
	}
	t, err := time.ParseInLocation("2006-01-02T15:04:05", v, loc)
	return t, err == nil
}

func inGData(t time.Time) *gData {
	return &gData{DateTime: t.UTC().Format("2006-01-02T15:04:05"), TimeZone: "UTC"}
}

var reTagHTML = regexp.MustCompile(`(?s)<[^>]*>`)

func testoCorpo(b *gCorpo) string {
	if b == nil {
		return ""
	}
	if strings.EqualFold(b.ContentType, "html") {
		t := regexp.MustCompile(`(?i)<br\s*/?>|</p>|</div>`).ReplaceAllString(b.Content, "\n")
		t = reTagHTML.ReplaceAllString(t, "")
		return strings.TrimSpace(strings.NewReplacer("&nbsp;", " ", "&amp;", "&", "&lt;", "<", "&gt;", ">", "&quot;", `"`, "&#39;", "'").Replace(t))
	}
	return b.Content
}

// --------------------------------------------------------------- ricorrenze

var giorniGraph = map[string]string{"sunday": "SU", "monday": "MO", "tuesday": "TU", "wednesday": "WE", "thursday": "TH", "friday": "FR", "saturday": "SA"}
var indiciGraph = map[string]string{"first": "1", "second": "2", "third": "3", "fourth": "4", "last": "-1"}

func giorniRRULE(l []string, pos string) string {
	var out []string
	for _, d := range l {
		out = append(out, pos+giorniGraph[strings.ToLower(d)])
	}
	return strings.Join(out, ",")
}

// RRULE da patternedRecurrence
func rruleDaGraph(r *gRicorrenza) string {
	if r == nil {
		return ""
	}
	p := r.Pattern
	var parti []string
	pos := indiciGraph[p.Index]
	switch p.Type {
	case "daily":
		parti = append(parti, "FREQ=DAILY")
	case "weekly":
		parti = append(parti, "FREQ=WEEKLY", "BYDAY="+giorniRRULE(p.DaysOfWeek, ""))
	case "absoluteMonthly":
		parti = append(parti, "FREQ=MONTHLY", "BYMONTHDAY="+strconv.Itoa(p.DayOfMonth))
	case "relativeMonthly":
		parti = append(parti, "FREQ=MONTHLY", "BYDAY="+giorniRRULE(p.DaysOfWeek, pos))
	case "absoluteYearly":
		parti = append(parti, "FREQ=YEARLY", "BYMONTH="+strconv.Itoa(p.Month), "BYMONTHDAY="+strconv.Itoa(p.DayOfMonth))
	case "relativeYearly":
		parti = append(parti, "FREQ=YEARLY", "BYMONTH="+strconv.Itoa(p.Month), "BYDAY="+giorniRRULE(p.DaysOfWeek, pos))
	default:
		return ""
	}
	if p.Interval > 1 {
		parti = append(parti, "INTERVAL="+strconv.Itoa(p.Interval))
	}
	switch r.Range.Type {
	case "endDate":
		if d, err := time.Parse("2006-01-02", r.Range.EndDate); err == nil {
			parti = append(parti, "UNTIL="+d.Format("20060102")+"T235959Z")
		}
	case "numbered":
		parti = append(parti, "COUNT="+strconv.Itoa(r.Range.NumberOfOccurrences))
	}
	return strings.Join(parti, ";")
}

// patternedRecurrence da RRULE (errore se Graph non la sa dire)
func graphDaRRULE(rr string, inizio time.Time) (*gRicorrenza, error) {
	if rr == "" {
		return nil, nil
	}
	campi := map[string]string{}
	for _, x := range strings.Split(strings.TrimPrefix(rr, "RRULE:"), ";") {
		if k, v, ok := strings.Cut(x, "="); ok {
			campi[strings.ToUpper(k)] = strings.ToUpper(v)
		}
	}
	r := &gRicorrenza{}
	r.Pattern.Interval = 1
	if n, err := strconv.Atoi(campi["INTERVAL"]); err == nil && n > 0 {
		r.Pattern.Interval = n
	}
	inversi := map[string]string{}
	for k, v := range giorniGraph {
		inversi[v] = k
	}
	giorni := func(v string) ([]string, string, error) {
		var l []string
		pos := ""
		for _, d := range strings.Split(v, ",") {
			n := strings.TrimLeft(d, "+-0123456789")
			p := strings.TrimSuffix(d, n)
			if p != "" {
				pos = p
			}
			if inversi[n] == "" {
				return nil, "", i18n.Errorf("recurrence not supported by Microsoft 365: %s", rr)
			}
			l = append(l, inversi[n])
		}
		return l, pos, nil
	}
	indice := map[string]string{"1": "first", "+1": "first", "2": "second", "3": "third", "4": "fourth", "-1": "last"}
	switch campi["FREQ"] {
	case "DAILY":
		r.Pattern.Type = "daily"
	case "WEEKLY":
		r.Pattern.Type = "weekly"
		g := campi["BYDAY"]
		if g == "" {
			g = []string{"SU", "MO", "TU", "WE", "TH", "FR", "SA"}[inizio.Weekday()]
		}
		l, _, err := giorni(g)
		if err != nil {
			return nil, err
		}
		r.Pattern.DaysOfWeek = l
	case "MONTHLY", "YEARLY":
		annuale := campi["FREQ"] == "YEARLY"
		if annuale {
			r.Pattern.Month = int(inizio.Month())
			if m, err := strconv.Atoi(campi["BYMONTH"]); err == nil {
				r.Pattern.Month = m
			}
		}
		if g := campi["BYDAY"]; g != "" {
			l, pos, err := giorni(g)
			if err != nil {
				return nil, err
			}
			if pos == "" {
				pos = campi["BYSETPOS"]
			}
			if indice[pos] == "" {
				return nil, i18n.Errorf("recurrence not supported by Microsoft 365: %s", rr)
			}
			r.Pattern.DaysOfWeek, r.Pattern.Index = l, indice[pos]
			r.Pattern.Type = map[bool]string{false: "relativeMonthly", true: "relativeYearly"}[annuale]
		} else {
			r.Pattern.DayOfMonth = inizio.Day()
			if d, err := strconv.Atoi(campi["BYMONTHDAY"]); err == nil && d > 0 {
				r.Pattern.DayOfMonth = d
			}
			r.Pattern.Type = map[bool]string{false: "absoluteMonthly", true: "absoluteYearly"}[annuale]
		}
	default:
		return nil, i18n.Errorf("recurrence not supported by Microsoft 365: %s", rr)
	}
	r.Range.StartDate = inizio.Format("2006-01-02")
	r.Range.Type = "noEnd"
	if c, err := strconv.Atoi(campi["COUNT"]); err == nil && c > 0 {
		r.Range.Type, r.Range.NumberOfOccurrences = "numbered", c
	} else if u := campi["UNTIL"]; len(u) >= 8 {
		if d, err := time.Parse("20060102", u[:8]); err == nil {
			r.Range.Type, r.Range.EndDate = "endDate", d.Format("2006-01-02")
		}
	}
	return r, nil
}

// --------------------------------------------------------------- conversioni

func gEventoInICS(ev gEvento) *ical.Calendar {
	cal := ical.NewCalendar()
	cal.Props.SetText(ical.PropProductID, "-//Core:WM//Core:Cal Microsoft 365//IT")
	cal.Props.SetText(ical.PropVersion, "2.0")
	c := ical.NewComponent(ical.CompEvent)
	e := Elemento{UID: firstNonEmpty(ev.ICalUID, ev.ID), Tipo: "event", Titolo: ev.Subject, Note: testoCorpo(ev.Body),
		Categorie: ev.Categories, Giorno: ev.IsAllDay, Ricorrenza: rruleDaGraph(ev.Recurrence)}
	if ev.Location != nil {
		e.Luogo = ev.Location.DisplayName
	}
	if t, ok := daGData(ev.Start); ok {
		if ev.IsAllDay {
			t = time.Date(t.Year(), t.Month(), t.Day(), 0, 0, 0, 0, Locale())
		} else {
			t = t.In(Locale())
		}
		e.Inizio = &t
	}
	if t, ok := daGData(ev.End); ok {
		if ev.IsAllDay {
			t = time.Date(t.Year(), t.Month(), t.Day(), 0, 0, 0, 0, Locale())
		} else {
			t = t.In(Locale())
		}
		e.Fine = &t
	}
	if ev.IsCancelled {
		e.Stato = "CANCELLED"
	}
	if ev.IsReminderOn {
		e.Promemoria = []Promemoria{{Minuti: ev.ReminderMinutes}}
	}
	nelComponente(c, e)
	grezzo(c.Props, ical.PropSequence, "0")
	cal.Children = append(cal.Children, c)
	return cal
}

func icsInGEvento(cal *ical.Calendar) (gEvento, error) {
	for _, c := range cal.Children {
		if c.Name != ical.CompEvent || c.Props.Get(ical.PropRecurrenceID) != nil {
			continue
		}
		e := dalComponente(c, fusiDelFile(cal))
		ev := gEvento{Subject: e.Titolo, Body: &gCorpo{ContentType: "text", Content: e.Note}, IsAllDay: e.Giorno, Categories: e.Categorie}
		if ev.Categories == nil {
			ev.Categories = []string{}
		}
		ev.Location = &struct {
			DisplayName string `json:"displayName"`
		}{e.Luogo}
		if e.Inizio == nil {
			return ev, i18n.Errorf("an event needs a start")
		}
		fine := e.Inizio.Add(durata(e))
		if e.Giorno {
			// giorni interi: mezzanotte del giorno, senza fuso
			ev.Start = &gData{DateTime: e.Inizio.Format("2006-01-02") + "T00:00:00", TimeZone: "UTC"}
			ev.End = &gData{DateTime: fine.Format("2006-01-02") + "T00:00:00", TimeZone: "UTC"}
		} else {
			ev.Start, ev.End = inGData(*e.Inizio), inGData(fine)
		}
		r, err := graphDaRRULE(e.Ricorrenza, *e.Inizio)
		if err != nil {
			return ev, err
		}
		ev.Recurrence = r
		if len(e.Promemoria) > 0 && e.Promemoria[0].Quando == nil {
			ev.IsReminderOn, ev.ReminderMinutes = true, e.Promemoria[0].Minuti
		}
		return ev, nil
	}
	return gEvento{}, i18n.Errorf("no event")
}

func gTodoInICS(t gTodo) *ical.Calendar {
	cal := ical.NewCalendar()
	cal.Props.SetText(ical.PropProductID, "-//Core:WM//Core:Cal Microsoft To Do//IT")
	cal.Props.SetText(ical.PropVersion, "2.0")
	c := ical.NewComponent(ical.CompToDo)
	e := Elemento{UID: t.ID + "@todo.microsoft.com", Tipo: "todo", Titolo: t.Title, Note: testoCorpo(t.Body), Categorie: t.Categories, Stato: "NEEDS-ACTION"}
	switch t.Importance {
	case "high":
		e.Priorita = 1
	case "low":
		e.Priorita = 9
	}
	switch t.Status {
	case "completed":
		e.Stato = "COMPLETED"
		if f, ok := daGData(t.Completed); ok {
			e.Fatto = &f
		}
	case "inProgress":
		e.Stato = "IN-PROCESS"
	}
	if d, ok := daGData(t.Due); ok {
		g := time.Date(d.Year(), d.Month(), d.Day(), 0, 0, 0, 0, Locale())
		e.Scadenza, e.ScadGiorno = &g, true
	}
	if r, ok := daGData(t.Reminder); ok && t.ReminderOn {
		x := r.In(Locale())
		e.Promemoria = []Promemoria{{Quando: &x}}
	}
	nelComponente(c, e)
	grezzo(c.Props, ical.PropSequence, "0")
	cal.Children = append(cal.Children, c)
	return cal
}

func icsInGTodo(cal *ical.Calendar) gTodo {
	for _, c := range cal.Children {
		if c.Name != ical.CompToDo {
			continue
		}
		e := dalComponente(c, fusiDelFile(cal))
		t := gTodo{Title: e.Titolo, Body: &gCorpo{ContentType: "text", Content: e.Note}, Status: "notStarted", Importance: "normal", Categories: e.Categorie}
		if t.Categories == nil {
			t.Categories = []string{}
		}
		switch {
		case e.Priorita >= 1 && e.Priorita <= 4:
			t.Importance = "high"
		case e.Priorita >= 6:
			t.Importance = "low"
		}
		switch {
		case e.Fatto != nil || e.Stato == "COMPLETED":
			t.Status = "completed"
			if e.Fatto != nil {
				t.Completed = inGData(*e.Fatto)
			}
		case e.Stato == "IN-PROCESS":
			t.Status = "inProgress"
		}
		if e.Scadenza != nil {
			s := e.Scadenza.In(Locale())
			t.Due = &gData{DateTime: s.Format("2006-01-02") + "T00:00:00", TimeZone: "UTC"}
		}
		for _, p := range e.Promemoria {
			if p.Quando != nil {
				t.Reminder, t.ReminderOn = inGData(*p.Quando), true
				break
			}
			if rif := firstTime(e.Scadenza, e.Inizio); rif != nil {
				t.Reminder, t.ReminderOn = inGData(rif.Add(-time.Duration(p.Minuti)*time.Minute)), true
				break
			}
		}
		return t
	}
	return gTodo{}
}

func firstTime(l ...*time.Time) *time.Time {
	for _, t := range l {
		if t != nil {
			return t
		}
	}
	return nil
}

// --------------------------------------------------------------- remoto

func idGraph(c calRemoto) (tipo, id string) {
	tipo, id, _ = strings.Cut(c.ID, ":")
	return
}

func (g *graphRemoto) elenco(ctx context.Context, c calRemoto) (map[string]string, error) {
	tipo, id := idGraph(c)
	m := map[string]string{}
	if tipo == "ev" {
		g.eventi[id] = map[string]gEvento{}
		u := graph + "me/calendars/" + url.PathEscape(id) + "/events?$top=200"
		for u != "" {
			var r struct {
				Value []gEvento `json:"value"`
				Next  string    `json:"@odata.nextLink"`
			}
			if err := getJSON(ctx, g.hc, u, &r); err != nil {
				return nil, err
			}
			for _, ev := range r.Value {
				m[ev.ID] = firstNonEmpty(ev.ChangeKey, ev.ETag)
				g.eventi[id][ev.ID] = ev
			}
			u = r.Next
		}
		return m, nil
	}
	g.todo[id] = map[string]gTodo{}
	u := graph + "me/todo/lists/" + url.PathEscape(id) + "/tasks?$top=100"
	for u != "" {
		var r struct {
			Value []gTodo `json:"value"`
			Next  string  `json:"@odata.nextLink"`
		}
		if err := getJSON(ctx, g.hc, u, &r); err != nil {
			return nil, err
		}
		for _, t := range r.Value {
			m[t.ID] = t.ETag
			g.todo[id][t.ID] = t
		}
		u = r.Next
	}
	return m, nil
}

func (g *graphRemoto) leggi(ctx context.Context, c calRemoto, hrefs []string) (map[string]oggRemoto, error) {
	tipo, id := idGraph(c)
	m := map[string]oggRemoto{}
	for _, h := range hrefs {
		if tipo == "ev" {
			if ev, ok := g.eventi[id][h]; ok {
				m[h] = oggRemoto{ETag: firstNonEmpty(ev.ChangeKey, ev.ETag), Cal: gEventoInICS(ev)}
			}
		} else if t, ok := g.todo[id][h]; ok {
			m[h] = oggRemoto{ETag: t.ETag, Cal: gTodoInICS(t)}
		}
	}
	return m, nil
}

func (g *graphRemoto) scrivi(ctx context.Context, c calRemoto, href, etag string, cal *ical.Calendar) (string, string, error) {
	tipo, id := idGraph(c)
	if tipo == "ev" {
		ev, err := icsInGEvento(cal)
		if err != nil {
			return "", "", err
		}
		var r gEvento
		if href == "" {
			err = inviaJSON(ctx, g.hc, http.MethodPost, graph+"me/calendars/"+url.PathEscape(id)+"/events", "", ev, &r)
		} else {
			err = inviaJSON(ctx, g.hc, http.MethodPatch, graph+"me/events/"+url.PathEscape(href), "", ev, &r)
		}
		if err != nil {
			return "", "", err
		}
		return r.ID, firstNonEmpty(r.ChangeKey, r.ETag), nil
	}
	t := icsInGTodo(cal)
	var r gTodo
	var err error
	base := graph + "me/todo/lists/" + url.PathEscape(id) + "/tasks"
	if href == "" {
		err = inviaJSON(ctx, g.hc, http.MethodPost, base, "", t, &r)
	} else {
		err = inviaJSON(ctx, g.hc, http.MethodPatch, base+"/"+url.PathEscape(href), "", t, &r)
	}
	if err != nil {
		return "", "", err
	}
	return r.ID, r.ETag, nil
}

func (g *graphRemoto) elimina(ctx context.Context, c calRemoto, href, etag string) error {
	tipo, id := idGraph(c)
	if tipo == "ev" {
		return inviaJSON(ctx, g.hc, http.MethodDelete, graph+"me/events/"+url.PathEscape(href), "", nil, nil)
	}
	return inviaJSON(ctx, g.hc, http.MethodDelete, graph+"me/todo/lists/"+url.PathEscape(id)+"/tasks/"+url.PathEscape(href), "", nil, nil)
}
