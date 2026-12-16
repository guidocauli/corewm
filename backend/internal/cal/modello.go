// modello.go — Core:Cal — Guido Cauli <guido.cauli@gmail.com>
//
// Un evento (VEVENT) o un'attività (VTODO) come struttura semplice per l'app
// e la riga di comando, e le conversioni da e verso il componente
// iCalendar. Nel salvataggio si cambiano solo le proprietà gestite: le altre
// (ATTENDEE, ORGANIZER, X-…) restano come le ha scritte chi le ha create.

package cal

import (
	"crypto/rand"
	"encoding/hex"
	"fmt"
	"strconv"
	"strings"
	"time"

	"github.com/emersion/go-ical"
)

// Promemoria: minuti prima dell'inizio (o della scadenza), o un'ora precisa.
type Promemoria struct {
	Minuti int        `json:"minutes"`
	Quando *time.Time `json:"at,omitempty"`
}

// Elemento: un evento o un'attività (o un'occorrenza di una ricorrenza).
type Elemento struct {
	Calendario  string       `json:"calendar"`
	UID         string       `json:"uid"`
	Tipo        string       `json:"type"` // event, todo
	Titolo      string       `json:"summary"`
	Luogo       string       `json:"location,omitempty"`
	Note        string       `json:"description,omitempty"`
	URL         string       `json:"url,omitempty"`
	Inizio      *time.Time   `json:"start,omitempty"`
	Fine        *time.Time   `json:"end,omitempty"`
	Giorno      bool         `json:"all_day,omitempty"`
	Scadenza    *time.Time   `json:"due,omitempty"`
	ScadGiorno  bool         `json:"due_all_day,omitempty"`
	Fatto       *time.Time   `json:"completed,omitempty"`
	Stato       string       `json:"status,omitempty"`
	Percentuale int          `json:"percent,omitempty"`
	Priorita    int          `json:"priority,omitempty"` // 1 alta … 9 bassa, 0 nessuna
	Categorie   []string     `json:"categories,omitempty"`
	Ricorrenza  string       `json:"rrule,omitempty"`
	Promemoria  []Promemoria `json:"alarms,omitempty"`
	Occorrenza  string       `json:"recurrence_id,omitempty"` // istanza di una ricorrenza (RFC 3339)
	Ricorrente  bool         `json:"recurring,omitempty"`
	Modificato  *time.Time   `json:"modified,omitempty"`
	Colore      string       `json:"color,omitempty"`
	NomeCal     string       `json:"calendar_name,omitempty"`
	SolaLettura bool         `json:"read_only,omitempty"`
}

// NuovoUID: un identificativo unico (come quelli degli altri programmi).
func NuovoUID() string {
	b := make([]byte, 16)
	rand.Read(b)
	h := hex.EncodeToString(b)
	return fmt.Sprintf("%s-%s-%s-%s-%s@corewm", h[:8], h[8:12], h[12:16], h[16:20], h[20:])
}

func testo(c *ical.Component, nome string) string {
	p := c.Props.Get(nome)
	if p == nil {
		return ""
	}
	if t, err := p.Text(); err == nil {
		return t
	}
	return p.Value
}

// grezzo: una proprietà con il valore così com'è (interi, scarti, date già
// formattate: SetText di go-ical aggiungerebbe VALUE=TEXT)
func grezzo(props ical.Props, nome, v string) {
	props.Set(&ical.Prop{Name: nome, Value: v, Params: ical.Params{}})
}

// durata dei promemoria in forma breve: -PT15M, -P1D, PT0S
func durataTrigger(minuti int) string {
	segno := "-"
	if minuti < 0 {
		segno, minuti = "", -minuti
	}
	switch {
	case minuti == 0:
		return "PT0S"
	case minuti%1440 == 0:
		return segno + "P" + strconv.Itoa(minuti/1440) + "D"
	case minuti%60 == 0:
		return segno + "PT" + strconv.Itoa(minuti/60) + "H"
	}
	return segno + "PT" + strconv.Itoa(minuti) + "M"
}

func impostaTesto(c *ical.Component, nome, v string) {
	if strings.TrimSpace(v) == "" {
		c.Props.Del(nome)
		return
	}
	c.Props.SetText(nome, v)
}

// dalComponente legge un VEVENT o VTODO.
func dalComponente(c *ical.Component, tz map[string]*time.Location) Elemento {
	e := Elemento{UID: testo(c, ical.PropUID), Titolo: testo(c, ical.PropSummary), Luogo: testo(c, ical.PropLocation),
		Note: testo(c, ical.PropDescription), URL: testo(c, ical.PropURL), Stato: strings.ToUpper(testo(c, ical.PropStatus))}
	if c.Name == ical.CompToDo {
		e.Tipo = "todo"
	} else {
		e.Tipo = "event"
	}
	loc := Locale()
	if t, err := leggiTempo(c.Props.Get(ical.PropDateTimeStart), tz); err == nil {
		x := t.T.In(loc)
		e.Inizio, e.Giorno = &x, t.Giorno
	}
	if t, err := leggiTempo(c.Props.Get(ical.PropDateTimeEnd), tz); err == nil {
		x := t.T.In(loc)
		e.Fine = &x
	} else if d := c.Props.Get(ical.PropDuration); d != nil && e.Inizio != nil {
		if dur, err := d.Duration(); err == nil {
			x := e.Inizio.Add(dur)
			e.Fine = &x
		}
	} else if e.Inizio != nil && e.Tipo == "event" {
		// senza fine: un giorno per i giorni interi, altrimenti istantaneo
		x := *e.Inizio
		if e.Giorno {
			x = x.AddDate(0, 0, 1)
		}
		e.Fine = &x
	}
	if t, err := leggiTempo(c.Props.Get(ical.PropDue), tz); err == nil {
		x := t.T.In(loc)
		e.Scadenza, e.ScadGiorno = &x, t.Giorno
	}
	if t, err := leggiTempo(c.Props.Get(ical.PropCompleted), tz); err == nil {
		x := t.T.In(loc)
		e.Fatto = &x
	}
	if t, err := leggiTempo(c.Props.Get(ical.PropLastModified), tz); err == nil {
		x := t.T.In(loc)
		e.Modificato = &x
	}
	if p := c.Props.Get(ical.PropPercentComplete); p != nil {
		e.Percentuale, _ = strconv.Atoi(strings.TrimSpace(p.Value))
	}
	if p := c.Props.Get(ical.PropPriority); p != nil {
		e.Priorita, _ = strconv.Atoi(strings.TrimSpace(p.Value))
	}
	for _, p := range c.Props[ical.PropCategories] {
		for _, v := range strings.Split(p.Value, ",") {
			if v = strings.TrimSpace(strings.ReplaceAll(v, `\,`, ",")); v != "" {
				e.Categorie = append(e.Categorie, v)
			}
		}
	}
	if p := c.Props.Get(ical.PropRecurrenceRule); p != nil {
		e.Ricorrenza, e.Ricorrente = p.Value, true
	}
	if c.Props.Get(ical.PropRecurrenceDates) != nil {
		e.Ricorrente = true
	}
	if t, err := leggiTempo(c.Props.Get(ical.PropRecurrenceID), tz); err == nil {
		e.Occorrenza = t.T.UTC().Format(time.RFC3339)
	}
	for _, a := range c.Children {
		if a.Name != ical.CompAlarm {
			continue
		}
		tr := a.Props.Get(ical.PropTrigger)
		if tr == nil {
			continue
		}
		if tr.ValueType() == ical.ValueDateTime || (len(tr.Value) >= 15 && tr.Value[0] != '-' && tr.Value[0] != 'P' && tr.Value[0] != '+') {
			if t, err := leggiTempo(tr, tz); err == nil {
				x := t.T.In(loc)
				e.Promemoria = append(e.Promemoria, Promemoria{Quando: &x})
			}
			continue
		}
		if d, err := tr.Duration(); err == nil {
			e.Promemoria = append(e.Promemoria, Promemoria{Minuti: int(-d / time.Minute)})
		}
	}
	return e
}

// nelComponente scrive i campi di e in c (le altre proprietà restano).
func nelComponente(c *ical.Component, e Elemento) {
	ora := time.Now().UTC()
	if c.Props.Get(ical.PropUID) == nil {
		c.Props.SetText(ical.PropUID, e.UID)
	}
	if c.Props.Get(ical.PropCreated) == nil {
		p := ical.NewProp(ical.PropCreated)
		p.SetDateTime(ora)
		c.Props.Set(p)
	}
	for _, nome := range []string{ical.PropDateTimeStamp, ical.PropLastModified} {
		p := ical.NewProp(nome)
		p.SetDateTime(ora)
		c.Props.Set(p)
	}
	// SEQUENCE cresce a ogni modifica (i server e gli altri client la usano)
	seq := 0
	if p := c.Props.Get(ical.PropSequence); p != nil {
		seq, _ = strconv.Atoi(strings.TrimSpace(p.Value))
		seq++
	}
	grezzo(c.Props, ical.PropSequence, strconv.Itoa(seq))
	impostaTesto(c, ical.PropSummary, e.Titolo)
	impostaTesto(c, ical.PropLocation, e.Luogo)
	impostaTesto(c, ical.PropDescription, e.Note)
	impostaTesto(c, ical.PropURL, e.URL)
	data := func(nome string, t *time.Time, giorno bool) {
		if t == nil {
			c.Props.Del(nome)
			return
		}
		p := ical.NewProp(nome)
		scriviTempo(p, *t, giorno)
		c.Props.Set(p)
	}
	data(ical.PropDateTimeStart, e.Inizio, e.Giorno)
	if e.Tipo == "event" {
		c.Props.Del(ical.PropDuration)
		fine := e.Fine
		if fine != nil && e.Inizio != nil && !fine.After(*e.Inizio) {
			// fine non dopo l'inizio: un giorno (giorno intero) o niente
			if e.Giorno {
				x := e.Inizio.AddDate(0, 0, 1)
				fine = &x
			} else {
				fine = nil
			}
		}
		data(ical.PropDateTimeEnd, fine, e.Giorno)
	} else {
		data(ical.PropDue, e.Scadenza, e.ScadGiorno)
		// stato e completamento delle attività
		if e.Fatto != nil || e.Stato == "COMPLETED" {
			if e.Fatto == nil {
				x := ora
				e.Fatto = &x
			}
			e.Stato, e.Percentuale = "COMPLETED", 100
		}
		if e.Fatto != nil {
			p := ical.NewProp(ical.PropCompleted)
			p.SetDateTime(e.Fatto.UTC())
			c.Props.Set(p)
		} else {
			c.Props.Del(ical.PropCompleted)
		}
		if e.Percentuale > 0 {
			grezzo(c.Props, ical.PropPercentComplete, strconv.Itoa(min(100, e.Percentuale)))
		} else {
			c.Props.Del(ical.PropPercentComplete)
		}
	}
	impostaTesto(c, ical.PropStatus, e.Stato)
	if e.Priorita > 0 && e.Priorita <= 9 {
		grezzo(c.Props, ical.PropPriority, strconv.Itoa(e.Priorita))
	} else {
		c.Props.Del(ical.PropPriority)
	}
	c.Props.Del(ical.PropCategories)
	if len(e.Categorie) > 0 {
		p := ical.NewProp(ical.PropCategories)
		var l []string
		for _, x := range e.Categorie {
			if x = strings.TrimSpace(x); x != "" {
				l = append(l, strings.ReplaceAll(x, ",", `\,`))
			}
		}
		p.Value = strings.Join(l, ",")
		c.Props.Set(p)
	}
	if e.Occorrenza == "" { // le eccezioni non hanno RRULE
		if strings.TrimSpace(e.Ricorrenza) == "" {
			c.Props.Del(ical.PropRecurrenceRule)
		} else {
			p := ical.NewProp(ical.PropRecurrenceRule)
			p.SetValueType(ical.ValueRecurrence)
			p.Value = strings.TrimPrefix(strings.TrimSpace(e.Ricorrenza), "RRULE:")
			c.Props.Set(p)
		}
	}
	// promemoria: si riscrivono quelli con azione DISPLAY o AUDIO, gli altri
	// (EMAIL…) restano
	var figli []*ical.Component
	for _, a := range c.Children {
		if a.Name == ical.CompAlarm {
			az := strings.ToUpper(testo(a, ical.PropAction))
			if az == "DISPLAY" || az == "AUDIO" || az == "" {
				continue
			}
		}
		figli = append(figli, a)
	}
	for _, pr := range e.Promemoria {
		a := ical.NewComponent(ical.CompAlarm)
		a.Props.SetText(ical.PropAction, "DISPLAY")
		a.Props.SetText(ical.PropDescription, firstNonEmpty(e.Titolo, "Reminder"))
		tr := ical.NewProp(ical.PropTrigger)
		if pr.Quando != nil {
			tr.Params.Set(ical.ParamValue, "DATE-TIME")
			tr.Value = pr.Quando.UTC().Format("20060102T150405Z")
		} else {
			tr.Value = durataTrigger(pr.Minuti)
			if e.Tipo == "todo" && e.Inizio == nil && e.Scadenza != nil {
				tr.Params.Set(ical.ParamRelated, "END")
			}
		}
		a.Props.Set(tr)
		figli = append(figli, a)
	}
	c.Children = figli
}

func firstNonEmpty(l ...string) string {
	for _, s := range l {
		if strings.TrimSpace(s) != "" {
			return s
		}
	}
	return ""
}
