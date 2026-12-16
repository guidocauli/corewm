// operazioni.go — Core:Cal — Guido Cauli <guido.cauli@gmail.com>
//
// Eventi di un periodo (con le ricorrenze espanse: RRULE, RDATE, EXDATE e
// eccezioni con RECURRENCE-ID), attività, salvataggio (anche di una sola
// occorrenza o spostando la serie), cancellazione, completamento, ricerca e
// promemoria imminenti.

package cal

import (
	"sort"
	"strconv"
	"strings"
	"time"

	"github.com/emersion/go-ical"
	"github.com/teambition/rrule-go"

	"corewm/internal/i18n"
)

// massimo di occorrenze per elemento in una richiesta (ricorrenze infinite)
const maxOccorrenze = 3000

// arricchisci: calendario, colore e sola lettura nell'elemento
func arricchisci(e *Elemento, c Calendario) {
	e.Calendario, e.Colore, e.NomeCal, e.SolaLettura = c.ID, c.Colore, c.Nome, c.SolaLettura
}

// durata di un elemento (fine - inizio; i giorni interi almeno un giorno)
func durata(e Elemento) time.Duration {
	if e.Inizio == nil {
		return 0
	}
	if e.Fine != nil && e.Fine.After(*e.Inizio) {
		return e.Fine.Sub(*e.Inizio)
	}
	if e.Giorno {
		return 24 * time.Hour
	}
	return 0
}

// insieme delle occorrenze di un componente principale (nil: non ricorre)
func ricorrenze(c *ical.Component, tz map[string]*time.Location) (*rrule.Set, error) {
	rr := c.Props.Get(ical.PropRecurrenceRule)
	rd := c.Props[ical.PropRecurrenceDates]
	if rr == nil && len(rd) == 0 {
		return nil, nil
	}
	start, err := leggiTempo(c.Props.Get(ical.PropDateTimeStart), tz)
	if err != nil {
		return nil, err
	}
	set := &rrule.Set{}
	if rr != nil {
		opt, err := rrule.StrToROptionInLocation(rr.Value, start.T.Location())
		if err != nil {
			return nil, err
		}
		opt.Dtstart = start.T
		// UNTIL in UTC o data: per i giorni interi vale tutto il giorno
		if !opt.Until.IsZero() && start.Giorno {
			opt.Until = time.Date(opt.Until.Year(), opt.Until.Month(), opt.Until.Day(), 23, 59, 59, 0, start.T.Location())
		}
		r, err := rrule.NewRRule(*opt)
		if err != nil {
			return nil, err
		}
		set.RRule(r)
	} else {
		set.RDate(start.T)
	}
	date := func(nome string, f func(time.Time)) {
		for _, p := range c.Props[nome] {
			for _, v := range strings.Split(p.Value, ",") {
				q := p
				q.Value = strings.TrimSpace(v)
				if t, err := leggiTempo(&q, tz); err == nil {
					f(t.T)
				}
			}
		}
	}
	date(ical.PropRecurrenceDates, set.RDate)
	date(ical.PropExceptionDates, set.ExDate)
	return set, nil
}

// occorrenze di un oggetto che toccano [da, a)
func occorrenze(o *Oggetto, cal Calendario, da, a time.Time) []Elemento {
	m := o.principale()
	if m == nil {
		return nil
	}
	base := dalComponente(m, o.tz)
	arricchisci(&base, cal)
	dentro := func(e Elemento) bool {
		if e.Tipo == "todo" {
			t := e.Scadenza
			if t == nil {
				t = e.Inizio
			}
			return t != nil && !t.Before(da) && t.Before(a)
		}
		if e.Inizio == nil {
			return false
		}
		fine := e.Inizio.Add(durata(e))
		if fine.Equal(*e.Inizio) {
			return !e.Inizio.Before(da) && e.Inizio.Before(a)
		}
		return e.Inizio.Before(a) && fine.After(da)
	}
	set, err := ricorrenze(m, o.tz)
	if err != nil || set == nil {
		if dentro(base) {
			return []Elemento{base}
		}
		return nil
	}
	ecc := o.eccezioni()
	dur := durata(base)
	var out []Elemento
	visti := map[int64]bool{}
	// anche le occorrenze iniziate prima e ancora in corso
	for _, t := range set.Between(da.Add(-dur-time.Second), a, true) {
		if len(out) >= maxOccorrenze {
			break
		}
		visti[t.Unix()] = true
		var e Elemento
		if c := ecc[t.Unix()]; c != nil {
			e = dalComponente(c, o.tz)
			arricchisci(&e, cal)
			// l'eccezione non ha la regola: è quella della serie
			e.Ricorrenza = base.Ricorrenza
		} else {
			e = base
			ti := t.In(Locale())
			e.Inizio = &ti
			if base.Fine != nil {
				f := ti.Add(dur)
				e.Fine = &f
			}
			if base.Tipo == "todo" && base.Scadenza != nil && base.Inizio != nil {
				s := ti.Add(base.Scadenza.Sub(*base.Inizio))
				e.Scadenza = &s
			}
			e.Occorrenza = t.UTC().Format(time.RFC3339)
		}
		e.Ricorrente = true
		if dentro(e) {
			out = append(out, e)
		}
	}
	// eccezioni spostate dentro il periodo da un'occorrenza fuori
	for t, c := range ecc {
		if visti[t] {
			continue
		}
		e := dalComponente(c, o.tz)
		arricchisci(&e, cal)
		e.Ricorrente = true
		e.Ricorrenza = base.Ricorrenza
		if dentro(e) {
			out = append(out, e)
		}
	}
	return out
}

// calendari scelti (vuoto: tutti quelli non nascosti)
func scelti(ids []string) ([]Calendario, error) {
	tutti, err := Calendari()
	if err != nil {
		return nil, err
	}
	if len(ids) == 0 {
		var l []Calendario
		for _, c := range tutti {
			if !c.Nascosto {
				l = append(l, c)
			}
		}
		return l, nil
	}
	voluti := map[string]bool{}
	for _, id := range ids {
		voluti[id] = true
	}
	var l []Calendario
	for _, c := range tutti {
		if voluti[c.ID] {
			l = append(l, c)
		}
	}
	return l, nil
}

// Eventi: eventi (e attività con scadenza) in [da, a), per inizio.
func Eventi(da, a time.Time, calendari []string) ([]Elemento, error) {
	cs, err := scelti(calendari)
	if err != nil {
		return nil, err
	}
	out := []Elemento{}
	for _, c := range cs {
		for _, o := range c.Oggetti() {
			out = append(out, occorrenze(o, c, da, a)...)
		}
	}
	sort.SliceStable(out, func(i, j int) bool {
		ti, tj := quandoOrdina(out[i]), quandoOrdina(out[j])
		if !ti.Equal(tj) {
			return ti.Before(tj)
		}
		if out[i].Giorno != out[j].Giorno {
			return out[i].Giorno
		}
		return out[i].Titolo < out[j].Titolo
	})
	return out, nil
}

func quandoOrdina(e Elemento) time.Time {
	if e.Inizio != nil {
		return *e.Inizio
	}
	if e.Scadenza != nil {
		return *e.Scadenza
	}
	return time.Time{}
}

// Attivita: tutte le attività (fatte solo con tutte), prima le aperte per
// scadenza e priorità.
func Attivita(tutte bool, calendari []string) ([]Elemento, error) {
	cs, err := scelti(calendari)
	if err != nil {
		return nil, err
	}
	out := []Elemento{}
	for _, c := range cs {
		for _, o := range c.Oggetti() {
			m := o.principale()
			if m == nil || m.Name != ical.CompToDo {
				continue
			}
			e := dalComponente(m, o.tz)
			arricchisci(&e, c)
			if !tutte && (e.Stato == "COMPLETED" || e.Stato == "CANCELLED" || e.Fatto != nil) {
				continue
			}
			out = append(out, e)
		}
	}
	sort.SliceStable(out, func(i, j int) bool {
		a, b := out[i], out[j]
		fa, fb := a.Fatto != nil || a.Stato == "COMPLETED", b.Fatto != nil || b.Stato == "COMPLETED"
		if fa != fb {
			return !fa
		}
		if (a.Scadenza == nil) != (b.Scadenza == nil) {
			return a.Scadenza != nil
		}
		if a.Scadenza != nil && !a.Scadenza.Equal(*b.Scadenza) {
			return a.Scadenza.Before(*b.Scadenza)
		}
		pa, pb := a.Priorita, b.Priorita
		if pa == 0 {
			pa = 10
		}
		if pb == 0 {
			pb = 10
		}
		if pa != pb {
			return pa < pb
		}
		return strings.ToLower(a.Titolo) < strings.ToLower(b.Titolo)
	})
	return out, nil
}

// Leggi: un elemento (il principale) per calendario e UID.
func Leggi(calID, uid string) (Elemento, error) {
	c, err := LeggiCalendario(calID)
	if err != nil {
		return Elemento{}, err
	}
	o := c.Trova(uid)
	if o == nil || o.principale() == nil {
		return Elemento{}, i18n.Errorf("%s: not found", uid)
	}
	e := dalComponente(o.principale(), o.tz)
	arricchisci(&e, c)
	return e, nil
}

// copia profonda di un componente
func clona(c *ical.Component) *ical.Component {
	n := ical.NewComponent(c.Name)
	for k, ps := range c.Props {
		for _, p := range ps {
			q := ical.Prop{Name: p.Name, Value: p.Value, Params: ical.Params{}}
			for pk, pv := range p.Params {
				q.Params[pk] = append([]string(nil), pv...)
			}
			n.Props[k] = append(n.Props[k], q)
		}
	}
	for _, f := range c.Children {
		n.Children = append(n.Children, clona(f))
	}
	return n
}

// prop data come quella di riferimento (stesso TZID o giorno intero)
func dataCome(nome string, rif *ical.Prop, t time.Time, tz map[string]*time.Location) *ical.Prop {
	p := ical.NewProp(nome)
	r, err := leggiTempo(rif, tz)
	if err == nil && r.Giorno {
		scriviTempo(p, t.In(Locale()), true)
		return p
	}
	if err == nil && rif.Params.Get(ical.PropTimezoneID) != "" {
		scriviTempo(p, t.In(r.T.Location()), false)
		return p
	}
	if err == nil && !strings.HasSuffix(rif.Value, "Z") {
		scriviTempo(p, t.In(Locale()), false)
		return p
	}
	scriviTempo(p, t.UTC(), false)
	return p
}

// Salva un elemento. ambito "this" con Occorrenza: solo quell'occorrenza
// (un'eccezione con RECURRENCE-ID); altrimenti tutta la serie (spostata
// della stessa differenza se si è cambiata un'occorrenza). da: il
// calendario di prima, se l'elemento cambia calendario.
func Salva(e Elemento, ambito, da string) (Elemento, error) {
	c, err := LeggiCalendario(e.Calendario)
	if err != nil {
		return e, err
	}
	if c.SolaLettura {
		return e, i18n.Errorf("%s: calendar is read-only", c.Nome)
	}
	if e.Tipo != "todo" {
		e.Tipo = "event"
	}
	if e.Tipo == "event" && e.Inizio == nil {
		return e, i18n.Errorf("an event needs a start")
	}
	if strings.TrimSpace(e.Titolo) == "" {
		return e, i18n.Errorf("the title is empty")
	}
	// cambio di calendario: si porta il componente com'è
	if da != "" && da != e.Calendario && e.UID != "" {
		vecchio, err := LeggiCalendario(da)
		if err != nil {
			return e, err
		}
		if vecchio.SolaLettura {
			return e, i18n.Errorf("%s: calendar is read-only", vecchio.Nome)
		}
		sblocca, err := blocca(vecchio.Dir)
		if err != nil {
			return e, err
		}
		o := vecchio.Trova(e.UID)
		if o != nil {
			if err := vecchio.eliminaFile(o); err != nil {
				sblocca()
				return e, err
			}
			o.File = nomeFile(e.UID)
			sblocca()
			sb, err := blocca(c.Dir)
			if err != nil {
				return e, err
			}
			err = c.scrivi(o)
			sb()
			if err != nil {
				return e, err
			}
		} else {
			sblocca()
		}
	}
	sblocca, err := blocca(c.Dir)
	if err != nil {
		return e, err
	}
	defer sblocca()
	var o *Oggetto
	if e.UID != "" {
		o = c.Trova(e.UID)
	}
	if o == nil {
		if e.UID == "" {
			e.UID = NuovoUID()
		}
		cal := ical.NewCalendar()
		cal.Props.SetText(ical.PropProductID, "-//Core:WM//Core:Cal//IT")
		cal.Props.SetText(ical.PropVersion, "2.0")
		nome := ical.CompEvent
		if e.Tipo == "todo" {
			nome = ical.CompToDo
		}
		comp := ical.NewComponent(nome)
		e.Occorrenza = ""
		nelComponente(comp, e)
		cal.Children = append(cal.Children, comp)
		o = &Oggetto{File: nomeFile(e.UID), UID: e.UID, Cal: cal, tz: map[string]*time.Location{}}
	} else {
		m := o.principale()
		if m == nil {
			return e, i18n.Errorf("%s: not found", e.UID)
		}
		if e.Occorrenza != "" && ambito == "this" {
			occ, err := time.Parse(time.RFC3339, e.Occorrenza)
			if err != nil {
				return e, err
			}
			ecc := o.eccezioni()[occ.Unix()]
			if ecc == nil {
				ecc = clona(m)
				for _, x := range []string{ical.PropRecurrenceRule, ical.PropRecurrenceDates, ical.PropExceptionDates} {
					ecc.Props.Del(x)
				}
				ecc.Props.Set(dataCome(ical.PropRecurrenceID, m.Props.Get(ical.PropDateTimeStart), occ, o.tz))
				o.Cal.Children = append(o.Cal.Children, ecc)
			}
			// un'eccezione non porta regole (sono della serie)
			e.Ricorrenza = ""
			nelComponente(ecc, e)
		} else {
			if e.Occorrenza != "" && e.Inizio != nil {
				// cambiata un'occorrenza per tutta la serie: la serie si
				// sposta della stessa differenza, la ricorrenza resta
				occ, err := time.Parse(time.RFC3339, e.Occorrenza)
				if err == nil {
					if prima, err := leggiTempo(m.Props.Get(ical.PropDateTimeStart), o.tz); err == nil {
						delta := e.Inizio.Sub(occ)
						dur := durata(e)
						ni := prima.T.Add(delta).In(Locale())
						e.Inizio = &ni
						if e.Fine != nil {
							nf := ni.Add(dur)
							e.Fine = &nf
						}
					}
				}
				e.Occorrenza = ""
			}
			prima, errPrima := leggiTempo(m.Props.Get(ical.PropDateTimeStart), o.tz)
			nelComponente(m, e)
			// la serie si è spostata: EXDATE ed eccezioni la seguono
			if dopo, err := leggiTempo(m.Props.Get(ical.PropDateTimeStart), o.tz); err == nil && errPrima == nil {
				if delta := dopo.T.Sub(prima.T); delta != 0 {
					spostaSerie(o, m, delta)
				}
			}
		}
	}
	if err := c.scrivi(o); err != nil {
		return e, err
	}
	salvato := dalComponente(o.principale(), o.tz)
	arricchisci(&salvato, c)
	return salvato, nil
}

// spostaSerie sposta EXDATE e RECURRENCE-ID delle eccezioni di delta
func spostaSerie(o *Oggetto, m *ical.Component, delta time.Duration) {
	rif := m.Props.Get(ical.PropDateTimeStart)
	var ex []ical.Prop
	for _, p := range m.Props[ical.PropExceptionDates] {
		for _, v := range strings.Split(p.Value, ",") {
			q := p
			q.Value = strings.TrimSpace(v)
			if t, err := leggiTempo(&q, o.tz); err == nil {
				ex = append(ex, *dataCome(ical.PropExceptionDates, rif, t.T.Add(delta), o.tz))
			}
		}
	}
	if len(ex) > 0 {
		m.Props[ical.PropExceptionDates] = ex
	}
	for _, c := range o.Cal.Children {
		if c == m {
			continue
		}
		if p := c.Props.Get(ical.PropRecurrenceID); p != nil {
			if t, err := leggiTempo(p, o.tz); err == nil {
				c.Props.Set(dataCome(ical.PropRecurrenceID, rif, t.T.Add(delta), o.tz))
			}
		}
	}
}

// Elimina un elemento; con occorrenza e ambito "this" solo quell'occorrenza
// (EXDATE nella serie).
func Elimina(calID, uid, occorrenza, ambito string) error {
	c, err := LeggiCalendario(calID)
	if err != nil {
		return err
	}
	if c.SolaLettura {
		return i18n.Errorf("%s: calendar is read-only", c.Nome)
	}
	sblocca, err := blocca(c.Dir)
	if err != nil {
		return err
	}
	defer sblocca()
	o := c.Trova(uid)
	if o == nil {
		return i18n.Errorf("%s: not found", uid)
	}
	if occorrenza != "" && ambito == "this" {
		occ, err := time.Parse(time.RFC3339, occorrenza)
		if err != nil {
			return err
		}
		m := o.principale()
		if m == nil {
			return i18n.Errorf("%s: not found", uid)
		}
		var figli []*ical.Component
		for _, x := range o.Cal.Children {
			if p := x.Props.Get(ical.PropRecurrenceID); p != nil {
				if t, err := leggiTempo(p, o.tz); err == nil && t.T.Unix() == occ.Unix() {
					continue
				}
			}
			figli = append(figli, x)
		}
		o.Cal.Children = figli
		m.Props.Add(dataCome(ical.PropExceptionDates, m.Props.Get(ical.PropDateTimeStart), occ, o.tz))
		nelComponente(m, dalComponente(m, o.tz))
		return c.scrivi(o)
	}
	return c.eliminaFile(o)
}

// Completa segna un'attività come fatta (o di nuovo da fare).
func Completa(calID, uid string, fatto bool) (Elemento, error) {
	e, err := Leggi(calID, uid)
	if err != nil {
		return e, err
	}
	if e.Tipo != "todo" {
		return e, i18n.Errorf("%s: not a task", e.Titolo)
	}
	if fatto {
		// un'attività che si ripete passa alla scadenza successiva; si
		// chiude solo dopo l'ultima
		if e.Ricorrenza != "" {
			if ok, err := prossimaScadenza(&e); err != nil {
				return e, err
			} else if ok {
				e.Fatto, e.Stato, e.Percentuale = nil, "NEEDS-ACTION", 0
				return Salva(e, "all", "")
			}
		}
		ora := time.Now()
		e.Fatto, e.Stato, e.Percentuale = &ora, "COMPLETED", 100
	} else {
		e.Fatto, e.Stato, e.Percentuale = nil, "NEEDS-ACTION", 0
	}
	return Salva(e, "all", "")
}

// prossimaScadenza sposta inizio e scadenza di un'attività ripetuta alla
// ripetizione successiva (COUNT scende di uno); false se non ce ne sono più.
func prossimaScadenza(e *Elemento) (bool, error) {
	rif := e.Scadenza
	if rif == nil {
		rif = e.Inizio
	}
	if rif == nil {
		return false, nil
	}
	regola := strings.TrimPrefix(strings.TrimSpace(e.Ricorrenza), "RRULE:")
	opt, err := rrule.StrToROptionInLocation(regola, Locale())
	if err != nil {
		return false, err
	}
	if opt.Count == 1 {
		return false, nil
	}
	opt.Dtstart = rif.In(Locale())
	r, err := rrule.NewRRule(*opt)
	if err != nil {
		return false, err
	}
	dopo := r.After(opt.Dtstart, false)
	if dopo.IsZero() {
		return false, nil
	}
	delta := dopo.Sub(opt.Dtstart)
	if e.Scadenza != nil {
		s := e.Scadenza.Add(delta)
		e.Scadenza = &s
	}
	if e.Inizio != nil {
		s := e.Inizio.Add(delta)
		e.Inizio = &s
	}
	if opt.Count > 1 {
		parti := strings.Split(regola, ";")
		for i, x := range parti {
			if strings.HasPrefix(strings.ToUpper(x), "COUNT=") {
				parti[i] = "COUNT=" + strconv.Itoa(opt.Count-1)
			}
		}
		e.Ricorrenza = strings.Join(parti, ";")
	}
	return true, nil
}

// Cerca eventi e attività per titolo, luogo, note e categorie.
func Cerca(q string, max int) ([]Elemento, error) {
	parole := strings.Fields(strings.ToLower(senzaAccentiSemplice(q)))
	out := []Elemento{}
	if len(parole) == 0 {
		return out, nil
	}
	cs, err := scelti(nil)
	if err != nil {
		return nil, err
	}
	ora := time.Now()
	for _, c := range cs {
		for _, o := range c.Oggetti() {
			m := o.principale()
			if m == nil {
				continue
			}
			e := dalComponente(m, o.tz)
			arricchisci(&e, c)
			tutto := strings.ToLower(senzaAccentiSemplice(e.Titolo + " " + e.Luogo + " " + e.Note + " " + strings.Join(e.Categorie, " ")))
			ok := true
			for _, p := range parole {
				if !strings.Contains(tutto, p) {
					ok = false
					break
				}
			}
			if !ok {
				continue
			}
			// le ricorrenze mostrano la prossima occorrenza
			if e.Ricorrente {
				if l := occorrenze(o, c, ora, ora.AddDate(2, 0, 0)); len(l) > 0 {
					e = l[0]
				}
			}
			out = append(out, e)
		}
	}
	// prima i prossimi, poi i passati dal più recente
	sort.SliceStable(out, func(i, j int) bool {
		ti, tj := quandoOrdina(out[i]), quandoOrdina(out[j])
		fi, fj := !ti.Before(ora.Add(-24*time.Hour)), !tj.Before(ora.Add(-24*time.Hour))
		if fi != fj {
			return fi
		}
		if fi {
			return ti.Before(tj)
		}
		return ti.After(tj)
	})
	if max > 0 && len(out) > max {
		out = out[:max]
	}
	return out, nil
}

// Avviso: un promemoria da mostrare.
type Avviso struct {
	Quando   time.Time `json:"at"`
	Elemento Elemento  `json:"item"`
}

// Promemoria in [da, a): i VALARM degli eventi e delle attività (non fatte).
func Avvisi(da, a time.Time) ([]Avviso, error) {
	// un promemoria può precedere l'evento di giorni: si guarda avanti
	elementi, err := Eventi(da, a.AddDate(0, 0, 8), nil)
	if err != nil {
		return nil, err
	}
	var out []Avviso
	for _, e := range elementi {
		if e.Tipo == "todo" && (e.Fatto != nil || e.Stato == "COMPLETED") {
			continue
		}
		rif := e.Inizio
		if e.Tipo == "todo" && e.Scadenza != nil && (rif == nil || e.Scadenza.After(*rif)) {
			rif = e.Scadenza
		}
		for _, p := range e.Promemoria {
			var t time.Time
			switch {
			case p.Quando != nil:
				t = *p.Quando
			case rif != nil:
				t = rif.Add(-time.Duration(p.Minuti) * time.Minute)
			default:
				continue
			}
			if !t.Before(da) && t.Before(a) {
				out = append(out, Avviso{Quando: t, Elemento: e})
			}
		}
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Quando.Before(out[j].Quando) })
	return out, nil
}
