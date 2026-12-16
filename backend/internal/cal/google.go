// google.go — Core:Cal — Guido Cauli
//
// Google: i calendari dalla calendarList (REST), i loro eventi via CalDAV
// con OAuth (apidata.googleusercontent.com/caldav/v2/ID/events/), le
// attività da Google Tasks (REST: titolo, note, scadenza, fatto) convertite
// in VTODO. Serve un client OAuth "Desktop" del proprio progetto Google
// Cloud (client_id e client_secret nell'account).

package cal

import (
	"context"
	"crypto/sha1"
	"encoding/hex"
	"net/http"
	"net/url"
	"strings"
	"time"

	"github.com/emersion/go-ical"
)

const (
	googleDAV   = "https://apidata.googleusercontent.com/caldav/v2/"
	googleCal   = "https://www.googleapis.com/calendar/v3/"
	googleTasks = "https://tasks.googleapis.com/tasks/v1/"
)

func hashBreve(b []byte) string {
	h := sha1.Sum(b)
	return hex.EncodeToString(h[:8])
}

type googleRemoto struct {
	hc    *http.Client
	dav   *davRemoto
	tasks map[string]map[string]gTask // lista → id → attività (dall'ultimo elenco)
}

func nuovoGoogle(ctx context.Context, a Account) (remoto, error) {
	hc, err := clientOAuth(ctx, a)
	if err != nil {
		return nil, err
	}
	d, err := nuovoDAV(hc, googleDAV)
	if err != nil {
		return nil, err
	}
	return &googleRemoto{hc: hc, dav: d, tasks: map[string]map[string]gTask{}}, nil
}

func (g *googleRemoto) calendari(ctx context.Context) ([]calRemoto, error) {
	var out []calRemoto
	var cl struct {
		Items []struct {
			ID, Summary, SummaryOverride, BackgroundColor, AccessRole string
		} `json:"items"`
	}
	if err := getJSON(ctx, g.hc, googleCal+"users/me/calendarList?maxResults=250", &cl); err != nil {
		return nil, err
	}
	for _, c := range cl.Items {
		nome := firstNonEmpty(c.SummaryOverride, c.Summary, c.ID)
		out = append(out, calRemoto{ID: "/caldav/v2/" + url.PathEscape(c.ID) + "/events/", Nome: nome, Colore: c.BackgroundColor,
			SolaLettura: c.AccessRole == "reader" || c.AccessRole == "freeBusyReader", Componenti: []string{ical.CompEvent}})
	}
	var tl struct {
		Items []struct{ ID, Title string } `json:"items"`
	}
	if err := getJSON(ctx, g.hc, googleTasks+"users/@me/lists?maxResults=100", &tl); err == nil {
		for _, l := range tl.Items {
			out = append(out, calRemoto{ID: "tasks:" + l.ID, Nome: l.Title, Componenti: []string{ical.CompToDo}})
		}
	}
	return out, nil
}

func listaTasks(c calRemoto) (string, bool) {
	if strings.HasPrefix(c.ID, "tasks:") {
		return strings.TrimPrefix(c.ID, "tasks:"), true
	}
	return "", false
}

// gTask: un'attività di Google Tasks
type gTask struct {
	ID        string `json:"id,omitempty"`
	ETag      string `json:"etag,omitempty"`
	Title     string `json:"title"`
	Notes     string `json:"notes,omitempty"`
	Status    string `json:"status,omitempty"` // needsAction, completed
	Due       string `json:"due,omitempty"`    // RFC 3339 (solo la data conta)
	Completed string `json:"completed,omitempty"`
	Updated   string `json:"updated,omitempty"`
	Deleted   bool   `json:"deleted,omitempty"`
}

// gTaskInICS: un'attività come VTODO (UID = id dell'attività)
func gTaskInICS(t gTask) *ical.Calendar {
	cal := ical.NewCalendar()
	cal.Props.SetText(ical.PropProductID, "-//Core:WM//Core:Cal Google Tasks//IT")
	cal.Props.SetText(ical.PropVersion, "2.0")
	c := ical.NewComponent(ical.CompToDo)
	e := Elemento{UID: t.ID + "@tasks.google.com", Tipo: "todo", Titolo: t.Title, Note: t.Notes, Stato: "NEEDS-ACTION"}
	if d, err := time.Parse(time.RFC3339, t.Due); err == nil {
		g := time.Date(d.Year(), d.Month(), d.Day(), 0, 0, 0, 0, Locale())
		e.Scadenza, e.ScadGiorno = &g, true
	}
	if t.Status == "completed" {
		e.Stato = "COMPLETED"
		if f, err := time.Parse(time.RFC3339, t.Completed); err == nil {
			e.Fatto = &f
		}
	}
	nelComponente(c, e)
	grezzo(c.Props, ical.PropSequence, "0")
	cal.Children = append(cal.Children, c)
	return cal
}

// icsInGTask: il VTODO come attività di Google (quello che Tasks sa tenere)
func icsInGTask(cal *ical.Calendar) gTask {
	for _, c := range cal.Children {
		if c.Name != ical.CompToDo {
			continue
		}
		e := dalComponente(c, fusiDelFile(cal))
		t := gTask{Title: e.Titolo, Notes: e.Note, Status: "needsAction"}
		if e.Scadenza != nil {
			s := e.Scadenza.In(Locale())
			t.Due = time.Date(s.Year(), s.Month(), s.Day(), 0, 0, 0, 0, time.UTC).Format(time.RFC3339)
		}
		if e.Fatto != nil || e.Stato == "COMPLETED" {
			t.Status = "completed"
			if e.Fatto != nil {
				t.Completed = e.Fatto.UTC().Format(time.RFC3339)
			}
		}
		return t
	}
	return gTask{}
}

func (g *googleRemoto) elenco(ctx context.Context, c calRemoto) (map[string]string, error) {
	lista, ok := listaTasks(c)
	if !ok {
		return g.dav.elenco(ctx, c)
	}
	m := map[string]string{}
	g.tasks[lista] = map[string]gTask{}
	pagina := ""
	for {
		var r struct {
			Items         []gTask `json:"items"`
			NextPageToken string  `json:"nextPageToken"`
		}
		u := googleTasks + "lists/" + url.PathEscape(lista) + "/tasks?showCompleted=true&showHidden=true&maxResults=100"
		if pagina != "" {
			u += "&pageToken=" + url.QueryEscape(pagina)
		}
		if err := getJSON(ctx, g.hc, u, &r); err != nil {
			return nil, err
		}
		for _, t := range r.Items {
			if t.Deleted {
				continue
			}
			m[t.ID] = t.ETag
			g.tasks[lista][t.ID] = t
		}
		if r.NextPageToken == "" {
			break
		}
		pagina = r.NextPageToken
	}
	return m, nil
}

func (g *googleRemoto) leggi(ctx context.Context, c calRemoto, hrefs []string) (map[string]oggRemoto, error) {
	lista, ok := listaTasks(c)
	if !ok {
		return g.dav.leggi(ctx, c, hrefs)
	}
	m := map[string]oggRemoto{}
	for _, h := range hrefs {
		if t, ok := g.tasks[lista][h]; ok {
			m[h] = oggRemoto{ETag: t.ETag, Cal: gTaskInICS(t)}
		}
	}
	return m, nil
}

func (g *googleRemoto) scrivi(ctx context.Context, c calRemoto, href, etag string, cal *ical.Calendar) (string, string, error) {
	lista, ok := listaTasks(c)
	if !ok {
		return g.dav.scrivi(ctx, c, href, etag, cal)
	}
	t := icsInGTask(cal)
	var r gTask
	base := googleTasks + "lists/" + url.PathEscape(lista) + "/tasks"
	var err error
	if href == "" {
		err = inviaJSON(ctx, g.hc, http.MethodPost, base, "", t, &r)
	} else {
		if t.Status == "needsAction" {
			t.Completed = "" // riaperta: Tasks vuole completed nullo
		}
		err = inviaJSON(ctx, g.hc, http.MethodPatch, base+"/"+url.PathEscape(href), "", t, &r)
	}
	if err != nil {
		return "", "", err
	}
	return r.ID, r.ETag, nil
}

func (g *googleRemoto) elimina(ctx context.Context, c calRemoto, href, etag string) error {
	lista, ok := listaTasks(c)
	if !ok {
		return g.dav.elimina(ctx, c, href, etag)
	}
	return inviaJSON(ctx, g.hc, http.MethodDelete, googleTasks+"lists/"+url.PathEscape(lista)+"/tasks/"+url.PathEscape(href), "", nil, nil)
}
