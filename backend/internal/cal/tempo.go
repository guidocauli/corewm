// tempo.go — Core:Cal — Guido Cauli <guido.cauli@gmail.com>
//
// Date e fusi orari di iCalendar: DATE (giorno intero), DATE-TIME in UTC,
// con TZID o senza (ora locale); i TZID sono IANA (Europe/Rome), nomi di
// Windows (Outlook, Exchange: "W. Europe Standard Time") o descritti da un
// VTIMEZONE del file. In scrittura: TZID IANA con il suo VTIMEZONE.

package cal

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"time"

	"github.com/emersion/go-ical"
)

// fusi di Windows più comuni → IANA (CLDR windowsZones, territorio 001)
var fusiWindows = map[string]string{
	"W. Europe Standard Time": "Europe/Berlin", "Central Europe Standard Time": "Europe/Budapest",
	"Romance Standard Time": "Europe/Paris", "Central European Standard Time": "Europe/Warsaw",
	"GMT Standard Time": "Europe/London", "Greenwich Standard Time": "Atlantic/Reykjavik",
	"E. Europe Standard Time": "Europe/Chisinau", "FLE Standard Time": "Europe/Kiev", "GTB Standard Time": "Europe/Bucharest",
	"Russian Standard Time": "Europe/Moscow", "Turkey Standard Time": "Europe/Istanbul", "Israel Standard Time": "Asia/Jerusalem",
	"Eastern Standard Time": "America/New_York", "Central Standard Time": "America/Chicago",
	"Mountain Standard Time": "America/Denver", "Pacific Standard Time": "America/Los_Angeles",
	"US Mountain Standard Time": "America/Phoenix", "Alaskan Standard Time": "America/Anchorage",
	"Hawaiian Standard Time": "Pacific/Honolulu", "Atlantic Standard Time": "America/Halifax",
	"E. South America Standard Time": "America/Sao_Paulo", "Argentina Standard Time": "America/Buenos_Aires",
	"China Standard Time": "Asia/Shanghai", "Tokyo Standard Time": "Asia/Tokyo", "Korea Standard Time": "Asia/Seoul",
	"India Standard Time": "Asia/Calcutta", "Singapore Standard Time": "Asia/Singapore", "Arabian Standard Time": "Asia/Dubai",
	"AUS Eastern Standard Time": "Australia/Sydney", "New Zealand Standard Time": "Pacific/Auckland",
	"South Africa Standard Time": "Africa/Johannesburg", "Egypt Standard Time": "Africa/Cairo",
	"UTC": "UTC", "Coordinated Universal Time": "UTC",
}

// Locale: il fuso dell'utente (TZ, /etc/localtime), con il nome IANA.
func Locale() *time.Location {
	if tz := os.Getenv("TZ"); tz != "" {
		if l, err := time.LoadLocation(strings.TrimPrefix(tz, ":")); err == nil {
			return l
		}
	}
	if p, err := filepath.EvalSymlinks("/etc/localtime"); err == nil {
		if i := strings.Index(p, "zoneinfo/"); i >= 0 {
			if l, err := time.LoadLocation(p[i+len("zoneinfo/"):]); err == nil {
				return l
			}
		}
	}
	if b, err := os.ReadFile("/etc/timezone"); err == nil {
		if l, err := time.LoadLocation(strings.TrimSpace(string(b))); err == nil {
			return l
		}
	}
	return time.Local
}

// fuso per un TZID (IANA, Windows, prefissi tipo "/mozilla.org/…/Europe/Rome")
func fusoDi(tzid string) *time.Location {
	tzid = strings.Trim(tzid, `"`)
	if tzid == "" {
		return nil
	}
	if l, err := time.LoadLocation(tzid); err == nil {
		return l
	}
	if n, ok := fusiWindows[tzid]; ok {
		if l, err := time.LoadLocation(n); err == nil {
			return l
		}
	}
	// prefissi vecchi: l'ultima parte con la regione
	parti := strings.Split(tzid, "/")
	for i := range parti {
		if l, err := time.LoadLocation(strings.Join(parti[i:], "/")); err == nil && i > 0 {
			return l
		}
	}
	return nil
}

// Tempo letto da una proprietà: il momento, se è un giorno intero, e il
// fuso in cui va mostrato (quello del TZID o il locale).
type Tempo struct {
	T      time.Time
	Giorno bool // DATE: giorno intero (DTEND esclusivo)
	Fuso   *time.Location
}

// leggiTempo interpreta DTSTART, DTEND, DUE, RECURRENCE-ID, EXDATE…
func leggiTempo(p *ical.Prop, tzFile map[string]*time.Location) (Tempo, error) {
	if p == nil {
		return Tempo{}, fmt.Errorf("missing date")
	}
	v := strings.TrimSpace(p.Value)
	loc := Locale()
	if tzid := p.Params.Get(ical.PropTimezoneID); tzid != "" {
		if l := fusoDi(tzid); l != nil {
			loc = l
		} else if l := tzFile[tzid]; l != nil {
			loc = l
		}
	}
	if p.ValueType() == ical.ValueDate || len(v) == 8 {
		t, err := time.ParseInLocation("20060102", v[:min(8, len(v))], Locale())
		return Tempo{T: t, Giorno: true, Fuso: Locale()}, err
	}
	if strings.HasSuffix(v, "Z") {
		t, err := time.Parse("20060102T150405Z", v)
		return Tempo{T: t, Fuso: Locale()}, err
	}
	t, err := time.ParseInLocation("20060102T150405", v, loc)
	return Tempo{T: t, Fuso: loc}, err
}

// scriviTempo imposta una proprietà data: giorno intero o ora con TZID.
func scriviTempo(p *ical.Prop, t time.Time, giorno bool) {
	p.Params = ical.Params{}
	if giorno {
		p.SetValueType(ical.ValueDate)
		p.Value = t.Format("20060102")
		return
	}
	p.SetValueType(ical.ValueDefault)
	if t.Location() == time.UTC || t.Location().String() == "UTC" {
		p.Value = t.UTC().Format("20060102T150405Z")
		return
	}
	nome := t.Location().String()
	if nome == "Local" {
		t = t.In(Locale())
		nome = t.Location().String()
	}
	if nome == "Local" { // nessun nome IANA noto: UTC
		p.Value = t.UTC().Format("20060102T150405Z")
		return
	}
	p.Params.Set(ical.PropTimezoneID, nome)
	p.Value = t.Format("20060102T150405")
}

// fusiDelFile: i VTIMEZONE del calendario con un TZID non IANA (Outlook
// scrive a volte nomi inventati): si cerca un fuso IANA con gli stessi scarti.
func fusiDelFile(c *ical.Calendar) map[string]*time.Location {
	out := map[string]*time.Location{}
	for _, z := range c.Children {
		if z.Name != ical.CompTimezone {
			continue
		}
		id := z.Props.Get(ical.PropTimezoneID)
		if id == nil || fusoDi(id.Value) != nil {
			continue
		}
		std, est := 0, 0
		for _, s := range z.Children {
			off := s.Props.Get("TZOFFSETTO")
			if off == nil {
				continue
			}
			if s.Name == "STANDARD" {
				std = scarto(off.Value)
			} else if s.Name == "DAYLIGHT" {
				est = scarto(off.Value)
			}
		}
		out[id.Value] = fusoPerScarti(std, est)
	}
	return out
}

// "+0100" → 3600
func scarto(v string) int {
	v = strings.TrimSpace(v)
	if len(v) < 5 {
		return 0
	}
	s := 1
	if v[0] == '-' {
		s = -1
	}
	var h, m int
	fmt.Sscanf(v[1:3], "%d", &h)
	fmt.Sscanf(v[3:5], "%d", &m)
	return s * (h*3600 + m*60)
}

// un fuso IANA comune con questi scarti (inverno, estate), altrimenti fisso
func fusoPerScarti(std, est int) *time.Location {
	for _, n := range []string{"Europe/Rome", "Europe/London", "America/New_York", "America/Chicago", "America/Denver",
		"America/Los_Angeles", "Europe/Helsinki", "Europe/Moscow", "Asia/Tokyo", "Asia/Shanghai", "Asia/Calcutta",
		"Australia/Sydney", "Pacific/Auckland", "America/Sao_Paulo", "UTC"} {
		l, err := time.LoadLocation(n)
		if err != nil {
			continue
		}
		y := time.Now().Year()
		_, o1 := time.Date(y, 1, 15, 12, 0, 0, 0, l).Zone()
		_, o7 := time.Date(y, 7, 15, 12, 0, 0, 0, l).Zone()
		inv, est2 := o1, o7
		if o7 < o1 { // emisfero sud
			inv, est2 = o7, o1
		}
		if inv == std && (est == 0 || est2 == est) {
			return l
		}
	}
	return time.FixedZone(fmt.Sprintf("UTC%+d", std/3600), std)
}

// VTimezone: il VTIMEZONE di un fuso IANA per l'anno dato, con le regole dei
// cambi d'ora (n-esima o ultima domenica del mese) ricavate dai dati del
// sistema. Senza cambi d'ora: solo STANDARD.
func VTimezone(loc *time.Location, anno int) *ical.Component {
	z := ical.NewComponent(ical.CompTimezone)
	z.Props.SetText(ical.PropTimezoneID, loc.String())
	// i cambi d'ora dell'anno: dove lo scarto cambia (passi di un'ora)
	type cambio struct {
		quando time.Time
		da, a  int
		nome   string
	}
	var cambi []cambio
	t := time.Date(anno, 1, 1, 0, 0, 0, 0, loc)
	_, prec := t.Zone()
	for i := 0; i < 366*24; i++ {
		u := t.Add(time.Duration(i) * time.Hour)
		nome, off := u.Zone()
		if off != prec {
			// l'istante esatto: al minuto
			inizio := u.Add(-time.Hour)
			for m := 0; m <= 60; m++ {
				x := inizio.Add(time.Duration(m) * time.Minute)
				if _, o := x.Zone(); o == off {
					u = x
					break
				}
			}
			cambi = append(cambi, cambio{u, prec, off, nome})
			prec = off
		}
	}
	fmtOff := func(s int) string {
		segno := "+"
		if s < 0 {
			segno, s = "-", -s
		}
		return fmt.Sprintf("%s%02d%02d", segno, s/3600, (s%3600)/60)
	}
	if len(cambi) == 0 {
		nome, off := t.Zone()
		s := ical.NewComponent("STANDARD")
		grezzo(s.Props, "DTSTART", "19700101T000000")
		grezzo(s.Props, "TZOFFSETFROM", fmtOff(off))
		grezzo(s.Props, "TZOFFSETTO", fmtOff(off))
		grezzo(s.Props, "TZNAME", nome)
		z.Children = append(z.Children, s)
		return z
	}
	giorni := []string{"SU", "MO", "TU", "WE", "TH", "FR", "SA"}
	for _, c := range cambi {
		tipo := "STANDARD"
		if c.a > c.da {
			tipo = "DAYLIGHT"
		}
		s := ical.NewComponent(tipo)
		// l'ora del cambio nel tempo di prima (come vuole RFC 5545)
		locale := c.quando.Add(time.Duration(c.da) * time.Second).UTC()
		grezzo(s.Props, "TZOFFSETFROM", fmtOff(c.da))
		grezzo(s.Props, "TZOFFSETTO", fmtOff(c.a))
		grezzo(s.Props, "TZNAME", c.nome)
		g := locale.Day()
		ultimo := g+7 > time.Date(locale.Year(), locale.Month()+1, 0, 0, 0, 0, 0, time.UTC).Day()
		n := (g-1)/7 + 1
		pos := fmt.Sprint(n)
		if ultimo {
			pos = "-1"
		}
		r := ical.NewProp("RRULE")
		r.SetValueType(ical.ValueRecurrence)
		r.Value = fmt.Sprintf("FREQ=YEARLY;BYMONTH=%d;BYDAY=%s%s", int(locale.Month()), pos, giorni[locale.Weekday()])
		s.Props.Set(r)
		// DTSTART del 1970 deve cadere su una delle date della regola: si
		// prende quella del 1970
		d := primaData1970(int(locale.Month()), locale.Weekday(), n, ultimo)
		grezzo(s.Props, "DTSTART", fmt.Sprintf("1970%02d%02dT%s", int(locale.Month()), d, locale.Format("150405")))
		z.Children = append(z.Children, s)
	}
	return z
}

func primaData1970(mese int, wd time.Weekday, n int, ultimo bool) int {
	if ultimo {
		d := time.Date(1970, time.Month(mese)+1, 0, 0, 0, 0, 0, time.UTC)
		for d.Weekday() != wd {
			d = d.AddDate(0, 0, -1)
		}
		return d.Day()
	}
	d := time.Date(1970, time.Month(mese), 1, 0, 0, 0, 0, time.UTC)
	for d.Weekday() != wd {
		d = d.AddDate(0, 0, 1)
	}
	return d.Day() + 7*(n-1)
}
