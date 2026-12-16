// cal_test.go — Core:Cal — Guido Cauli <guido.cauli@gmail.com>

package cal

import (
	"bytes"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/emersion/go-ical"
)

func ambiente(t *testing.T) *time.Location {
	t.Helper()
	t.Setenv("COREWM_CAL_DIR", t.TempDir())
	t.Setenv("TZ", "Europe/Rome")
	cache = map[string]*Oggetto{}
	roma, _ := time.LoadLocation("Europe/Rome")
	for _, c := range []Calendario{{ID: "personale", Nome: "Personale", Colore: "#ff2bd6"}, {ID: "lavoro", Nome: "Lavoro", Colore: "#19f0ff"}} {
		if err := SalvaCalendario(c); err != nil {
			t.Fatal(err)
		}
	}
	return roma
}

func ora(loc *time.Location, a, m, g, h, min int) *time.Time {
	x := time.Date(a, time.Month(m), g, h, min, 0, 0, loc)
	return &x
}

func TestEventiRicorrenze(t *testing.T) {
	roma := ambiente(t)
	// riunione settimanale alle 9:00 dal 2 marzo 2026 (attraversa l'ora legale del 29 marzo)
	e, err := Salva(Elemento{Calendario: "lavoro", Tipo: "event", Titolo: "Riunione CNR", Luogo: "Bari",
		Inizio: ora(roma, 2026, 3, 2, 9, 0), Fine: ora(roma, 2026, 3, 2, 10, 30),
		Ricorrenza: "FREQ=WEEKLY;BYDAY=MO;COUNT=6", Promemoria: []Promemoria{{Minuti: 15}}}, "", "")
	if err != nil {
		t.Fatal(err)
	}
	l, _ := Eventi(time.Date(2026, 3, 1, 0, 0, 0, 0, roma), time.Date(2026, 5, 1, 0, 0, 0, 0, roma), nil)
	if len(l) != 6 {
		t.Fatalf("occorrenze: %d", len(l))
	}
	for _, x := range l {
		if x.Inizio.In(roma).Hour() != 9 || x.Fine.Sub(*x.Inizio) != 90*time.Minute || x.Colore != "#19f0ff" {
			t.Fatalf("occorrenza: %v %v", x.Inizio, x.Fine)
		}
	}
	// il file: TZID e VTIMEZONE
	b, _ := os.ReadFile(filepath.Join(Base(), "lavoro", nomeFile(e.UID)))
	s := string(b)
	for _, x := range []string{"DTSTART;TZID=Europe/Rome:20260302T090000", "BEGIN:VTIMEZONE", "BYMONTH=3;BYDAY=-1SU", "BYMONTH=10;BYDAY=-1SU", "TRIGGER:-PT15M", "RRULE:FREQ=WEEKLY"} {
		if !strings.Contains(s, x) {
			t.Fatalf("manca %q in:\n%s", x, s)
		}
	}
	// solo la terza: spostata alle 11
	terza := l[2]
	terza.Inizio, terza.Fine = ora(roma, 2026, 3, 16, 11, 0), ora(roma, 2026, 3, 16, 12, 0)
	terza.Titolo = "Riunione CNR (spostata)"
	if _, err := Salva(terza, "this", ""); err != nil {
		t.Fatal(err)
	}
	// via la quarta
	if err := Elimina("lavoro", e.UID, l[3].Occorrenza, "this"); err != nil {
		t.Fatal(err)
	}
	l2, _ := Eventi(time.Date(2026, 3, 1, 0, 0, 0, 0, roma), time.Date(2026, 5, 1, 0, 0, 0, 0, roma), nil)
	if len(l2) != 5 || l2[2].Titolo != "Riunione CNR (spostata)" || l2[2].Inizio.Hour() != 11 || l2[3].Inizio.Day() != 30 {
		for _, x := range l2 {
			t.Log(x.Titolo, x.Inizio)
		}
		t.Fatalf("eccezioni")
	}
	// tutta la serie un'ora dopo, a partire da un'occorrenza: la ricorrenza resta
	quinta := l2[3]
	quinta.Inizio, quinta.Fine = ora(roma, 2026, 3, 30, 10, 0), ora(roma, 2026, 3, 30, 11, 30)
	if _, err := Salva(quinta, "all", ""); err != nil {
		t.Fatal(err)
	}
	l3, _ := Eventi(time.Date(2026, 3, 1, 0, 0, 0, 0, roma), time.Date(2026, 5, 1, 0, 0, 0, 0, roma), nil)
	if len(l3) != 5 || l3[0].Inizio.Hour() != 10 || l3[0].Inizio.Day() != 2 {
		for _, x := range l3 {
			t.Log(x.Titolo, x.Inizio, x.Occorrenza)
		}
		t.Fatalf("serie spostata: %d", len(l3))
	}
	// promemoria
	av, _ := Avvisi(time.Date(2026, 3, 2, 9, 0, 0, 0, roma), time.Date(2026, 3, 2, 10, 0, 0, 0, roma))
	if len(av) != 1 || av[0].Quando.Hour() != 9 || av[0].Quando.Minute() != 45 {
		t.Fatalf("avvisi: %+v", av)
	}
	// cerca
	if r, _ := Cerca("riunione bari", 10); len(r) != 1 {
		t.Fatalf("cerca: %v", r)
	}
	// sposta in un altro calendario
	e.Calendario = "personale"
	e.Inizio, e.Fine = ora(roma, 2026, 3, 2, 10, 0), ora(roma, 2026, 3, 2, 11, 30)
	if _, err := Salva(e, "all", "lavoro"); err != nil {
		t.Fatal(err)
	}
	if l, _ := Eventi(time.Date(2026, 3, 1, 0, 0, 0, 0, roma), time.Date(2026, 5, 1, 0, 0, 0, 0, roma), []string{"lavoro"}); len(l) != 0 {
		t.Fatalf("rimasto in lavoro: %d", len(l))
	}
	if l, _ := Eventi(time.Date(2026, 3, 1, 0, 0, 0, 0, roma), time.Date(2026, 5, 1, 0, 0, 0, 0, roma), []string{"personale"}); len(l) != 5 || l[2].Titolo != "Riunione CNR (spostata)" {
		t.Fatalf("in personale: %d", len(l))
	}
}

func TestGiornoInteroEAttivita(t *testing.T) {
	roma := ambiente(t)
	g := time.Date(2026, 12, 24, 0, 0, 0, 0, roma)
	f := g.AddDate(0, 0, 3)
	if _, err := Salva(Elemento{Calendario: "personale", Titolo: "Vacanze", Inizio: &g, Fine: &f, Giorno: true}, "", ""); err != nil {
		t.Fatal(err)
	}
	// compleanno annuale, giorno intero
	c := time.Date(2020, 12, 25, 0, 0, 0, 0, roma)
	if _, err := Salva(Elemento{Calendario: "personale", Titolo: "Compleanno", Inizio: &c, Giorno: true, Ricorrenza: "FREQ=YEARLY"}, "", ""); err != nil {
		t.Fatal(err)
	}
	l, _ := Eventi(time.Date(2026, 12, 25, 0, 0, 0, 0, roma), time.Date(2026, 12, 26, 0, 0, 0, 0, roma), nil)
	if len(l) != 2 || !l[0].Giorno || !l[1].Giorno {
		t.Fatalf("giorno intero: %+v", l)
	}
	if l, _ := Eventi(time.Date(2026, 12, 27, 0, 0, 0, 0, roma), time.Date(2026, 12, 28, 0, 0, 0, 0, roma), nil); len(l) != 0 {
		t.Fatalf("fine esclusiva: %d", len(l))
	}
	// attività
	s := time.Date(2026, 12, 20, 0, 0, 0, 0, roma)
	a, err := Salva(Elemento{Calendario: "personale", Tipo: "todo", Titolo: "Rinnovare certificato TLS", Scadenza: &s, ScadGiorno: true, Priorita: 1, Categorie: []string{"lavoro", "sicurezza"}}, "", "")
	if err != nil {
		t.Fatal(err)
	}
	Salva(Elemento{Calendario: "personale", Tipo: "todo", Titolo: "Comprare pane"}, "", "")
	l, _ = Attivita(false, nil)
	if len(l) != 2 || l[0].Titolo != "Rinnovare certificato TLS" || len(l[0].Categorie) != 2 {
		t.Fatalf("attività: %+v", l)
	}
	if _, err := Completa("personale", a.UID, true); err != nil {
		t.Fatal(err)
	}
	if l, _ := Attivita(false, nil); len(l) != 1 {
		t.Fatalf("aperte: %d", len(l))
	}
	if l, _ := Attivita(true, nil); len(l) != 2 || l[1].Fatto == nil || l[1].Percentuale != 100 {
		t.Fatalf("tutte: %+v", l)
	}
	if _, err := Salva(Elemento{Calendario: "personale", Titolo: ""}, "", ""); err == nil {
		t.Fatal("titolo vuoto accettato")
	}
}

const outlook = `BEGIN:VCALENDAR
PRODID:Microsoft Exchange Server 2010
VERSION:2.0
BEGIN:VTIMEZONE
TZID:Fuso personalizzato
BEGIN:STANDARD
DTSTART:16010101T030000
TZOFFSETFROM:+0200
TZOFFSETTO:+0100
RRULE:FREQ=YEARLY;INTERVAL=1;BYDAY=-1SU;BYMONTH=10
END:STANDARD
BEGIN:DAYLIGHT
DTSTART:16010101T020000
TZOFFSETFROM:+0100
TZOFFSETTO:+0200
RRULE:FREQ=YEARLY;INTERVAL=1;BYDAY=-1SU;BYMONTH=3
END:DAYLIGHT
END:VTIMEZONE
BEGIN:VEVENT
UID:040000008200E00074C5B7101A82E00800000000
SUMMARY:Call con Elixir
DTSTART;TZID=W. Europe Standard Time:20260710T150000
DTEND;TZID=W. Europe Standard Time:20260710T160000
ORGANIZER;CN=Mario Rossi:mailto:mario@example.org
ATTENDEE;ROLE=REQ-PARTICIPANT;PARTSTAT=NEEDS-ACTION:mailto:anna@example.org
X-MICROSOFT-CDO-BUSYSTATUS:BUSY
END:VEVENT
BEGIN:VEVENT
UID:altro
SUMMARY:Con fuso del file
DTSTART;TZID=Fuso personalizzato:20260115T090000
DTEND;TZID=Fuso personalizzato:20260115T100000
END:VEVENT
END:VCALENDAR
`

func TestOutlookConservaProprieta(t *testing.T) {
	roma := ambiente(t)
	c, _ := LeggiCalendario("lavoro")
	os.WriteFile(filepath.Join(c.Dir, "outlook.ics"), []byte(strings.ReplaceAll(outlook, "\n", "\r\n")), 0o644)
	l, _ := Eventi(time.Date(2026, 7, 10, 0, 0, 0, 0, roma), time.Date(2026, 7, 11, 0, 0, 0, 0, roma), nil)
	if len(l) != 1 || l[0].Inizio.In(roma).Hour() != 15 {
		t.Fatalf("fuso di Windows: %+v", l)
	}
	// il primo UID del file è quello letto; modifica e controllo che il resto resti
	e := l[0]
	e.Titolo = "Call con Elixir Italy"
	if _, err := Salva(e, "all", ""); err != nil {
		t.Fatal(err)
	}
	// il file con due UID è diviso in due file
	if _, err := os.Stat(filepath.Join(c.Dir, "outlook.ics")); err == nil {
		t.Fatal("file con due UID non diviso")
	}
	b, _ := os.ReadFile(filepath.Join(c.Dir, nomeFile(e.UID)))
	for _, x := range []string{"ATTENDEE;", "ORGANIZER;CN=Mario Rossi", "X-MICROSOFT-CDO-BUSYSTATUS:BUSY", "SUMMARY:Call con Elixir Italy", "SEQUENCE:"} {
		if !bytes.Contains(b, []byte(x)) {
			t.Fatalf("manca %q:\n%s", x, b)
		}
	}
	// VTIMEZONE con nome inventato: fuso IANA con gli stessi scarti
	cal, _ := ical.NewDecoder(strings.NewReader(outlook)).Decode()
	tz := fusiDelFile(cal)
	if l := tz["Fuso personalizzato"]; l == nil || l.String() != "Europe/Rome" {
		t.Fatalf("fuso del file: %v", l)
	}
}

func TestVTimezone(t *testing.T) {
	for _, n := range []string{"Europe/Rome", "America/New_York", "Australia/Sydney", "Asia/Tokyo"} {
		l, _ := time.LoadLocation(n)
		z := VTimezone(l, 2026)
		cal := ical.NewCalendar()
		cal.Props.SetText(ical.PropProductID, "x")
		cal.Props.SetText(ical.PropVersion, "2.0")
		cal.Children = append(cal.Children, z)
		var b bytes.Buffer
		if err := ical.NewEncoder(&b).Encode(cal); err != nil {
			t.Fatalf("%s: %v", n, err)
		}
		if n == "Asia/Tokyo" && strings.Contains(b.String(), "DAYLIGHT") {
			t.Fatalf("Tokyo con ora legale:\n%s", b.String())
		}
		if n == "America/New_York" && !strings.Contains(b.String(), "BYMONTH=3;BYDAY=2SU") {
			t.Fatalf("New York:\n%s", b.String())
		}
		if n == "Australia/Sydney" && !strings.Contains(b.String(), "BYMONTH=10;BYDAY=1SU") {
			t.Fatalf("Sydney:\n%s", b.String())
		}
	}
}

// un'eccezione mostra la regola della serie; salvarla da sola non le dà una
// RRULE e "tutta la serie" dall'eccezione non toglie la ripetizione
func TestEccezioneRegola(t *testing.T) {
	t.Setenv("COREWM_CAL_DIR", t.TempDir())
	t.Setenv("TZ", "Europe/Rome")
	if err := SalvaCalendario(Calendario{ID: "c", Nome: "C", Colore: "#fff"}); err != nil {
		t.Fatal(err)
	}
	loc := Locale()
	s := time.Date(2026, 12, 21, 9, 0, 0, 0, loc)
	f := s.Add(15 * time.Minute)
	e, err := Salva(Elemento{Calendario: "c", Titolo: "Standup", Inizio: &s, Fine: &f, Ricorrenza: "FREQ=DAILY;COUNT=5"}, "all", "")
	if err != nil {
		t.Fatal(err)
	}
	l, _ := Eventi(time.Date(2026, 12, 23, 0, 0, 0, 0, loc), time.Date(2026, 12, 24, 0, 0, 0, 0, loc), nil)
	if len(l) != 1 {
		t.Fatalf("occorrenze: %d", len(l))
	}
	o := l[0]
	ni := o.Inizio.Add(time.Hour)
	nf := o.Fine.Add(time.Hour)
	o.Inizio, o.Fine = &ni, &nf
	if _, err := Salva(o, "this", ""); err != nil {
		t.Fatal(err)
	}
	l, _ = Eventi(time.Date(2026, 12, 23, 0, 0, 0, 0, loc), time.Date(2026, 12, 24, 0, 0, 0, 0, loc), nil)
	if len(l) != 1 || l[0].Ricorrenza != "FREQ=DAILY;COUNT=5" || l[0].Inizio.Hour() != 10 {
		t.Fatalf("eccezione: %+v", l)
	}
	c, _ := LeggiCalendario("c")
	ob := c.Trova(e.UID)
	for _, x := range ob.eccezioni() {
		if x.Props.Get("RRULE") != nil {
			t.Fatal("l'eccezione ha una RRULE")
		}
	}
	// "tutta la serie" dall'eccezione: la serie resta ripetuta
	x := l[0]
	x.Titolo = "Standup quotidiano"
	if _, err := Salva(x, "all", ""); err != nil {
		t.Fatal(err)
	}
	tutti, _ := Eventi(time.Date(2026, 12, 21, 0, 0, 0, 0, loc), time.Date(2026, 12, 31, 0, 0, 0, 0, loc), nil)
	if len(tutti) != 5 {
		t.Fatalf("la serie ha %d occorrenze, attese 5", len(tutti))
	}
}

// completare un'attività ripetuta la porta alla scadenza successiva; dopo
// l'ultima (COUNT) si chiude
func TestAttivitaRipetuta(t *testing.T) {
	t.Setenv("COREWM_CAL_DIR", t.TempDir())
	t.Setenv("TZ", "Europe/Rome")
	if err := SalvaCalendario(Calendario{ID: "c", Nome: "C", Colore: "#fff"}); err != nil {
		t.Fatal(err)
	}
	d := time.Date(2026, 12, 18, 0, 0, 0, 0, Locale())
	e, err := Salva(Elemento{Calendario: "c", Tipo: "todo", Titolo: "Backup", Scadenza: &d, ScadGiorno: true, Ricorrenza: "FREQ=WEEKLY;COUNT=2"}, "all", "")
	if err != nil {
		t.Fatal(err)
	}
	e, err = Completa("c", e.UID, true)
	if err != nil {
		t.Fatal(err)
	}
	if e.Fatto != nil || e.Scadenza == nil || e.Scadenza.In(Locale()).Day() != 25 || !e.ScadGiorno {
		t.Fatalf("dopo il primo completamento: %+v", e)
	}
	e, _ = Completa("c", e.UID, true)
	if e.Fatto == nil || e.Stato != "COMPLETED" {
		t.Fatalf("l'ultima ripetizione non si chiude: %+v", e)
	}
}
