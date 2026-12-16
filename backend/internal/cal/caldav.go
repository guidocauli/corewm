// caldav.go — Core:Cal — Guido Cauli
//
// CalDAV (Nextcloud, Radicale, Baïkal, iCloud, Fastmail, SOGo, Zimbra…):
// scoperta dei calendari (principal → calendar-home-set, o /.well-known
// dal solo dominio, o l'indirizzo di una collezione), elenco con gli etag
// (PROPFIND), lettura a gruppi (calendar-multiget), scrittura con
// If-Match / If-None-Match, cancellazione. Anche gli eventi di Google
// passano da qui (CalDAV con OAuth). E gli abbonamenti .ics in sola lettura.

package cal

import (
	"bytes"
	"context"
	"io"
	"net/http"
	"net/url"
	"path"
	"strings"

	"github.com/emersion/go-ical"
	"github.com/emersion/go-webdav"
	"github.com/emersion/go-webdav/caldav"

	"corewm/internal/i18n"
)

type davRemoto struct {
	c    *caldav.Client
	hc   *http.Client
	base string
}

// indirizzo completo (https:// se manca)
func completaURL(u string) string {
	u = strings.TrimSpace(u)
	if strings.HasPrefix(u, "webcal://") {
		u = "https://" + strings.TrimPrefix(u, "webcal://")
	}
	if !strings.Contains(u, "://") {
		u = "https://" + u
	}
	return u
}

func nuovoCalDAV(ctx context.Context, a Account) (remoto, error) {
	pass := ""
	if a.Utente != "" || a.ComandoPass != "" {
		var err error
		if pass, err = Segreto(a); err != nil {
			return nil, err
		}
	}
	return nuovoDAV(clientBasic(a.Utente, pass), completaURL(a.URL))
}

func nuovoDAV(hc *http.Client, base string) (*davRemoto, error) {
	c, err := caldav.NewClient(hc, base)
	if err != nil {
		return nil, err
	}
	return &davRemoto{c: c, hc: hc, base: base}, nil
}

func quota(etag string) webdav.ConditionalMatch {
	if etag == "" {
		return ""
	}
	if strings.HasPrefix(etag, `"`) || strings.HasPrefix(etag, `W/"`) {
		return webdav.ConditionalMatch(etag)
	}
	return webdav.ConditionalMatch(`"` + etag + `"`)
}

func senzaVirgolette(etag string) string { return strings.Trim(strings.TrimPrefix(etag, "W/"), `"`) }

func (d *davRemoto) calendari(ctx context.Context) ([]calRemoto, error) {
	principal, err := d.c.FindCurrentUserPrincipal(ctx)
	if err != nil {
		// solo il dominio: /.well-known/caldav
		if u, e := url.Parse(d.base); e == nil && (u.Path == "" || u.Path == "/") {
			if ctxURL, e := caldav.DiscoverContextURL(ctx, u.Host); e == nil {
				if nd, e := nuovoDAV(d.hc, ctxURL); e == nil {
					d.c, d.base = nd.c, ctxURL
					principal, err = d.c.FindCurrentUserPrincipal(ctx)
				}
			}
		}
	}
	var cals []caldav.Calendar
	if err == nil {
		home, e := d.c.FindCalendarHomeSet(ctx, principal)
		if e != nil {
			return nil, errHTTP(e, "calendar-home-set")
		}
		cals, err = d.c.FindCalendars(ctx, home)
	}
	if err != nil || len(cals) == 0 {
		// l'indirizzo è già una collezione
		u, _ := url.Parse(d.base)
		if c, e := d.c.FindCalendar(ctx, u.Path); e == nil {
			cals, err = []caldav.Calendar{*c}, nil
		}
	}
	if err != nil {
		return nil, errHTTP(err, "CalDAV")
	}
	var out []calRemoto
	for _, c := range cals {
		comps := c.SupportedComponentSet
		ok := len(comps) == 0
		for _, x := range comps {
			if x == ical.CompEvent || x == ical.CompToDo {
				ok = true
			}
		}
		if !ok {
			continue // solo VJOURNAL, VAVAILABILITY…
		}
		nome := c.Name
		if nome == "" {
			nome = path.Base(strings.TrimSuffix(c.Path, "/"))
		}
		out = append(out, calRemoto{ID: c.Path, Nome: nome, Colore: c.Color, SolaLettura: c.ReadOnly, Componenti: comps})
	}
	return out, nil
}

func (d *davRemoto) elenco(ctx context.Context, c calRemoto) (map[string]string, error) {
	infos, err := d.c.ReadDir(ctx, c.ID, false)
	if err != nil {
		return nil, errHTTP(err, "PROPFIND")
	}
	m := map[string]string{}
	coll := strings.TrimSuffix(c.ID, "/")
	for _, i := range infos {
		if i.IsDir || strings.TrimSuffix(i.Path, "/") == coll {
			continue
		}
		m[i.Path] = senzaVirgolette(i.ETag)
	}
	return m, nil
}

func (d *davRemoto) leggi(ctx context.Context, c calRemoto, hrefs []string) (map[string]oggRemoto, error) {
	objs, err := d.c.MultiGetCalendar(ctx, c.ID, &caldav.CalendarMultiGet{Paths: hrefs,
		CompRequest: caldav.CalendarCompRequest{Name: ical.CompCalendar, AllProps: true, AllComps: true}})
	if err != nil {
		return nil, errHTTP(err, "calendar-multiget")
	}
	m := map[string]oggRemoto{}
	for _, o := range objs {
		m[o.Path] = oggRemoto{ETag: senzaVirgolette(o.ETag), Cal: o.Data}
	}
	return m, nil
}

func (d *davRemoto) scrivi(ctx context.Context, c calRemoto, href, etag string, cal *ical.Calendar) (string, string, error) {
	opt := &caldav.PutCalendarObjectOptions{}
	if href == "" {
		uid := ""
		for _, x := range cal.Children {
			if x.Name == ical.CompEvent || x.Name == ical.CompToDo {
				uid = testo(x, ical.PropUID)
				break
			}
		}
		href = path.Join(c.ID, nomeFile(uid))
		opt.IfNoneMatch = "*"
	} else if etag != "" {
		opt.IfMatch = quota(etag)
	}
	o, err := d.c.PutCalendarObject(ctx, href, cal, opt)
	if err != nil {
		return "", "", errHTTP(err, "PUT")
	}
	return href, senzaVirgolette(o.ETag), nil
}

func (d *davRemoto) elimina(ctx context.Context, c calRemoto, href, etag string) error {
	return errHTTP(d.c.RemoveAll(ctx, href, &webdav.RemoveAllOptions{IfMatch: quota(etag)}), "DELETE")
}

// ---------------------------------------------------------------- .ics

// abbonamento: un file .ics pubblico (festività, calendari condivisi), in
// sola lettura; ogni UID diventa un elemento.
type icsRemoto struct {
	a      Account
	hc     *http.Client
	ultimo map[string]oggRemoto
}

func nuovoICS(a Account) remoto {
	pass := ""
	if a.Utente != "" || a.ComandoPass != "" {
		pass, _ = Segreto(a)
	}
	return &icsRemoto{a: a, hc: clientBasic(a.Utente, pass)}
}

func (r *icsRemoto) calendari(ctx context.Context) ([]calRemoto, error) {
	return []calRemoto{{ID: completaURL(r.a.URL), Nome: r.a.Nome, Colore: r.a.Colore, SolaLettura: true}}, nil
}

func (r *icsRemoto) elenco(ctx context.Context, c calRemoto) (map[string]string, error) {
	req, _ := http.NewRequestWithContext(ctx, http.MethodGet, c.ID, nil)
	res, err := r.hc.Do(req)
	if err != nil {
		return nil, err
	}
	defer res.Body.Close()
	if res.StatusCode >= 300 {
		return nil, i18n.Errorf("%s: HTTP %d", c.ID, res.StatusCode)
	}
	b, err := io.ReadAll(io.LimitReader(res.Body, 50<<20))
	if err != nil {
		return nil, err
	}
	cal, err := ical.NewDecoder(bytes.NewReader(b)).Decode()
	if err != nil {
		return nil, err
	}
	// un elemento per UID: l'etag è il contenuto (cambia solo se cambia)
	o := &Oggetto{Cal: cal, tz: fusiDelFile(cal)}
	parti := dividi(o)
	if parti == nil {
		for _, x := range cal.Children {
			if x.Name == ical.CompEvent || x.Name == ical.CompToDo {
				o.UID = testo(x, ical.PropUID)
				break
			}
		}
		if o.UID != "" {
			parti = []*Oggetto{o}
		}
	}
	r.ultimo = map[string]oggRemoto{}
	m := map[string]string{}
	for _, p := range parti {
		var buf bytes.Buffer
		aggiustaFusi(p.Cal)
		if ical.NewEncoder(&buf).Encode(p.Cal) != nil {
			continue
		}
		h := hashBreve(buf.Bytes())
		m[p.UID] = h
		r.ultimo[p.UID] = oggRemoto{ETag: h, Cal: p.Cal}
	}
	return m, nil
}

func (r *icsRemoto) leggi(ctx context.Context, c calRemoto, hrefs []string) (map[string]oggRemoto, error) {
	m := map[string]oggRemoto{}
	for _, h := range hrefs {
		if o, ok := r.ultimo[h]; ok {
			m[h] = o
		}
	}
	return m, nil
}

func (r *icsRemoto) scrivi(context.Context, calRemoto, string, string, *ical.Calendar) (string, string, error) {
	return "", "", i18n.Errorf("subscriptions are read-only")
}

func (r *icsRemoto) elimina(context.Context, calRemoto, string, string) error {
	return i18n.Errorf("subscriptions are read-only")
}
