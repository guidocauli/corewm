// archivio.go — Core:Cal — Guido Cauli <guido.cauli@gmail.com>
//
// Archivio locale (offline-first) nel formato vdir di vdirsyncer e khal:
// ~/.local/share/corewm/calendars/<id>/ con un .ics per elemento, i file
// "displayname" e "color", e .corewm.json (account, indirizzo remoto, sola
// lettura, componenti) e .corewm-sync.json (stato della sincronia: etag,
// sync-token, modifiche e cancellazioni in attesa del server).

package cal

import (
	"bytes"
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"syscall"
	"time"

	"github.com/emersion/go-ical"

	"corewm/internal/desktop"
	"corewm/internal/i18n"
)

// Calendario: una cartella dell'archivio.
type Calendario struct {
	ID          string   `json:"id"`
	Nome        string   `json:"name"`
	Colore      string   `json:"color"`
	Account     string   `json:"account,omitempty"`
	Remoto      string   `json:"remote,omitempty"` // percorso o URL della collezione
	SolaLettura bool     `json:"read_only,omitempty"`
	Componenti  []string `json:"components,omitempty"` // VEVENT, VTODO (vuoto = entrambi)
	Nascosto    bool     `json:"hidden,omitempty"`
	// colore scelto dall'utente: la sincronia non lo cambia con quello del server
	ColoreScelto bool   `json:"color_set,omitempty"`
	Dir          string `json:"-"`
}

// meta in .corewm.json (nome e colore stanno nei file vdir)
type metaFile struct {
	Account      string   `json:"account,omitempty"`
	Remoto       string   `json:"remote,omitempty"`
	SolaLettura  bool     `json:"read_only,omitempty"`
	Componenti   []string `json:"components,omitempty"`
	Nascosto     bool     `json:"hidden,omitempty"`
	ColoreScelto bool     `json:"color_set,omitempty"`
}

// StatoSync: la sincronia di un calendario con il server.
type StatoSync struct {
	Token      string              `json:"sync_token,omitempty"`
	CTag       string              `json:"ctag,omitempty"`
	Voci       map[string]VoceSync `json:"items"`             // file → remoto
	Cambiati   map[string]bool     `json:"dirty,omitempty"`   // file cambiati in locale
	Cancellati map[string]string   `json:"deleted,omitempty"` // href → etag
	Ultima     time.Time           `json:"last_sync,omitempty"`
	Errore     string              `json:"error,omitempty"`
}

// VoceSync: un elemento sul server.
type VoceSync struct {
	Href string `json:"href"`
	ETag string `json:"etag"`
}

// Base: la cartella dei calendari (COREWM_CAL_DIR per le prove).
func Base() string {
	if p := os.Getenv("COREWM_CAL_DIR"); p != "" {
		return p
	}
	return filepath.Join(desktop.DataHome(), "corewm", "calendars")
}

func leggiFile(p string) string {
	b, err := os.ReadFile(p)
	if err != nil {
		return ""
	}
	return strings.TrimSpace(string(b))
}

func scriviAtomico(p string, b []byte) error {
	if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
		return err
	}
	tmp := filepath.Join(filepath.Dir(p), "."+filepath.Base(p)+".corewm")
	if err := os.WriteFile(tmp, b, 0o644); err != nil {
		return err
	}
	return os.Rename(tmp, p)
}

// Calendari elenca i calendari dell'archivio (per nome).
func Calendari() ([]Calendario, error) {
	l := []Calendario{}
	voci, err := os.ReadDir(Base())
	if err != nil {
		if errors.Is(err, os.ErrNotExist) {
			return l, nil
		}
		return nil, err
	}
	for _, v := range voci {
		if !v.IsDir() || strings.HasPrefix(v.Name(), ".") {
			continue
		}
		if c, err := LeggiCalendario(v.Name()); err == nil {
			l = append(l, c)
		}
	}
	sort.Slice(l, func(i, j int) bool { return strings.ToLower(l[i].Nome) < strings.ToLower(l[j].Nome) })
	return l, nil
}

var reID = regexp.MustCompile(`^[A-Za-z0-9._@+-]+$`)

// LeggiCalendario legge un calendario per id.
func LeggiCalendario(id string) (Calendario, error) {
	if !reID.MatchString(id) || strings.HasPrefix(id, ".") {
		return Calendario{}, i18n.Errorf("%s: invalid calendar id", id)
	}
	dir := filepath.Join(Base(), id)
	if st, err := os.Stat(dir); err != nil || !st.IsDir() {
		return Calendario{}, i18n.Errorf("%s: calendar not found", id)
	}
	c := Calendario{ID: id, Dir: dir, Nome: leggiFile(filepath.Join(dir, "displayname")), Colore: leggiFile(filepath.Join(dir, "color"))}
	if c.Nome == "" {
		c.Nome = id
	}
	if c.Colore == "" {
		c.Colore = "#19f0ff"
	}
	var m metaFile
	if b, err := os.ReadFile(filepath.Join(dir, ".corewm.json")); err == nil {
		json.Unmarshal(b, &m)
	}
	c.Account, c.Remoto, c.SolaLettura, c.Componenti, c.Nascosto, c.ColoreScelto = m.Account, m.Remoto, m.SolaLettura, m.Componenti, m.Nascosto, m.ColoreScelto
	return c, nil
}

// SalvaCalendario scrive nome, colore e meta (crea la cartella).
func SalvaCalendario(c Calendario) error {
	if c.ID == "" || !reID.MatchString(c.ID) || strings.HasPrefix(c.ID, ".") {
		return i18n.Errorf("%s: invalid calendar id", c.ID)
	}
	dir := filepath.Join(Base(), c.ID)
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return err
	}
	if err := scriviAtomico(filepath.Join(dir, "displayname"), []byte(c.Nome+"\n")); err != nil {
		return err
	}
	if err := scriviAtomico(filepath.Join(dir, "color"), []byte(c.Colore+"\n")); err != nil {
		return err
	}
	b, _ := json.MarshalIndent(metaFile{c.Account, c.Remoto, c.SolaLettura, c.Componenti, c.Nascosto, c.ColoreScelto}, "", "  ")
	return scriviAtomico(filepath.Join(dir, ".corewm.json"), b)
}

// IDLibero: un id nuovo da un nome ("Lavoro CNR" → "lavoro-cnr", "lavoro-cnr-2"…).
func IDLibero(nome string) string {
	b := strings.Builder{}
	for _, r := range strings.ToLower(senzaAccentiSemplice(nome)) {
		switch {
		case (r >= 'a' && r <= 'z') || (r >= '0' && r <= '9'):
			b.WriteRune(r)
		case b.Len() > 0 && !strings.HasSuffix(b.String(), "-"):
			b.WriteByte('-')
		}
	}
	id := strings.Trim(b.String(), "-")
	if id == "" {
		id = "calendario"
	}
	if len(id) > 40 {
		id = id[:40]
	}
	base, n := id, 2
	for {
		if _, err := os.Stat(filepath.Join(Base(), id)); errors.Is(err, os.ErrNotExist) {
			return id
		}
		id = base + "-" + itoa(n)
		n++
	}
}

func itoa(n int) string {
	if n == 0 {
		return "0"
	}
	s := ""
	for n > 0 {
		s = string(rune('0'+n%10)) + s
		n /= 10
	}
	return s
}

func senzaAccentiSemplice(s string) string {
	return strings.NewReplacer("à", "a", "á", "a", "è", "e", "é", "e", "ì", "i", "ò", "o", "ó", "o", "ù", "u", "ç", "c", "ñ", "n", "ä", "a", "ö", "o", "ü", "u", "ß", "ss").Replace(s)
}

// EliminaCalendario toglie la cartella (solo l'archivio locale).
func EliminaCalendario(id string) error {
	c, err := LeggiCalendario(id)
	if err != nil {
		return err
	}
	return os.RemoveAll(c.Dir)
}

// ---------------------------------------------------------------- blocco

// Blocca: un solo processo alla volta scrive in un calendario.
func blocca(dir string, nome ...string) (func(), error) {
	n := ".corewm.lock"
	if len(nome) > 0 {
		n = nome[0]
	}
	f, err := os.OpenFile(filepath.Join(dir, n), os.O_CREATE|os.O_RDWR, 0o644)
	if err != nil {
		return nil, err
	}
	if err := syscall.Flock(int(f.Fd()), syscall.LOCK_EX); err != nil {
		f.Close()
		return nil, err
	}
	return func() { syscall.Flock(int(f.Fd()), syscall.LOCK_UN); f.Close() }, nil
}

// ---------------------------------------------------------------- sync

func (c Calendario) fileSync() string { return filepath.Join(c.Dir, ".corewm-sync.json") }

// LeggiSync: lo stato della sincronia (vuoto se non c'è).
func (c Calendario) LeggiSync() StatoSync {
	s := StatoSync{}
	if b, err := os.ReadFile(c.fileSync()); err == nil {
		json.Unmarshal(b, &s)
	}
	if s.Voci == nil {
		s.Voci = map[string]VoceSync{}
	}
	if s.Cambiati == nil {
		s.Cambiati = map[string]bool{}
	}
	if s.Cancellati == nil {
		s.Cancellati = map[string]string{}
	}
	return s
}

func (c Calendario) ScriviSync(s StatoSync) error {
	b, _ := json.MarshalIndent(s, "", "  ")
	return scriviAtomico(c.fileSync(), b)
}

// ---------------------------------------------------------------- elementi

// Oggetto: un file .ics (un UID: l'elemento principale e le sue eccezioni).
type Oggetto struct {
	File string
	UID  string
	Cal  *ical.Calendar
	tz   map[string]*time.Location
	mod  time.Time
}

// principale: il componente senza RECURRENCE-ID
func (o *Oggetto) principale() *ical.Component {
	for _, c := range o.Cal.Children {
		if (c.Name == ical.CompEvent || c.Name == ical.CompToDo) && c.Props.Get(ical.PropRecurrenceID) == nil {
			return c
		}
	}
	return nil
}

// eccezioni: i componenti con RECURRENCE-ID (per istante UTC)
func (o *Oggetto) eccezioni() map[int64]*ical.Component {
	m := map[int64]*ical.Component{}
	for _, c := range o.Cal.Children {
		if c.Name != ical.CompEvent && c.Name != ical.CompToDo {
			continue
		}
		if p := c.Props.Get(ical.PropRecurrenceID); p != nil {
			if t, err := leggiTempo(p, o.tz); err == nil {
				m[t.T.Unix()] = c
			}
		}
	}
	return m
}

func leggiOggetto(p string) (*Oggetto, error) {
	f, err := os.Open(p)
	if err != nil {
		return nil, err
	}
	defer f.Close()
	cal, err := ical.NewDecoder(f).Decode()
	if err != nil {
		return nil, err
	}
	st, _ := f.Stat()
	o := &Oggetto{File: filepath.Base(p), Cal: cal, tz: fusiDelFile(cal)}
	if st != nil {
		o.mod = st.ModTime()
	}
	for _, c := range cal.Children {
		if c.Name == ical.CompEvent || c.Name == ical.CompToDo {
			o.UID = testo(c, ical.PropUID)
			break
		}
	}
	if o.UID == "" {
		return nil, i18n.Errorf("%s: no event or task", p)
	}
	return o, nil
}

// cache degli oggetti letti (per data di modifica): il servizio e l'app non
// rileggono i file che non cambiano
var cache = map[string]*Oggetto{}

// Oggetti legge tutti gli elementi di un calendario.
func (c Calendario) Oggetti() []*Oggetto {
	voci, err := os.ReadDir(c.Dir)
	if err != nil {
		return nil
	}
	var l []*Oggetto
	for _, v := range voci {
		n := v.Name()
		if v.IsDir() || strings.HasPrefix(n, ".") || !strings.HasSuffix(strings.ToLower(n), ".ics") {
			continue
		}
		p := filepath.Join(c.Dir, n)
		info, err := v.Info()
		if err != nil {
			continue
		}
		if o := cache[p]; o != nil && o.mod.Equal(info.ModTime()) {
			l = append(l, o)
			continue
		}
		o, err := leggiOggetto(p)
		if err != nil {
			continue // un file rotto non ferma il calendario
		}
		// più UID in un file (copiato a mano): vdir vuole un file per
		// elemento; nei calendari locali si divide
		if c.Account == "" {
			if parti := dividi(o); len(parti) > 1 {
				for _, x := range parti {
					if err := c.scrivi(x); err == nil {
						l = append(l, x)
					}
				}
				os.Remove(p)
				delete(cache, p)
				continue
			}
		}
		cache[p] = o
		l = append(l, o)
	}
	return l
}

// dividi un oggetto con più UID in oggetti di un UID (con i loro VTIMEZONE)
func dividi(o *Oggetto) []*Oggetto {
	per := map[string][]*ical.Component{}
	var ordine []string
	var fusi []*ical.Component
	for _, c := range o.Cal.Children {
		switch c.Name {
		case ical.CompTimezone:
			fusi = append(fusi, c)
		case ical.CompEvent, ical.CompToDo, ical.CompJournal:
			uid := testo(c, ical.PropUID)
			if _, ok := per[uid]; !ok {
				ordine = append(ordine, uid)
			}
			per[uid] = append(per[uid], c)
		}
	}
	if len(ordine) < 2 {
		return nil
	}
	var out []*Oggetto
	for _, uid := range ordine {
		cal := ical.NewCalendar()
		for k, v := range o.Cal.Props {
			cal.Props[k] = v
		}
		cal.Children = append(append([]*ical.Component{}, fusi...), per[uid]...)
		out = append(out, &Oggetto{File: nomeFile(uid), UID: uid, Cal: cal, tz: o.tz})
	}
	return out
}

// Trova un elemento per UID in un calendario.
func (c Calendario) Trova(uid string) *Oggetto {
	for _, o := range c.Oggetti() {
		if o.UID == uid {
			return o
		}
	}
	return nil
}

// nome del file per un UID nuovo (vdir: caratteri sicuri)
func nomeFile(uid string) string {
	b := strings.Builder{}
	for _, r := range uid {
		if (r >= 'a' && r <= 'z') || (r >= 'A' && r <= 'Z') || (r >= '0' && r <= '9') || r == '-' || r == '_' || r == '.' || r == '@' {
			b.WriteRune(r)
		} else {
			b.WriteByte('_')
		}
	}
	s := b.String()
	if len(s) > 120 {
		s = s[:120]
	}
	return s + ".ics"
}

// scrivi salva un oggetto (VTIMEZONE aggiornati) e lo segna da sincronizzare.
func (c Calendario) scrivi(o *Oggetto) error {
	aggiustaFusi(o.Cal)
	var b bytes.Buffer
	if err := ical.NewEncoder(&b).Encode(o.Cal); err != nil {
		return err
	}
	p := filepath.Join(c.Dir, o.File)
	if err := scriviAtomico(p, b.Bytes()); err != nil {
		return err
	}
	delete(cache, p)
	if c.Account != "" {
		s := c.LeggiSync()
		s.Cambiati[o.File] = true
		return c.ScriviSync(s)
	}
	return nil
}

// aggiustaFusi: un VTIMEZONE per ogni TZID usato (e niente di inutile)
func aggiustaFusi(cal *ical.Calendar) {
	usati := map[string]bool{}
	var segna func(*ical.Component)
	segna = func(c *ical.Component) {
		for _, ps := range c.Props {
			for _, p := range ps {
				if id := p.Params.Get(ical.PropTimezoneID); id != "" {
					usati[id] = true
				}
			}
		}
		for _, f := range c.Children {
			if f.Name != ical.CompTimezone {
				segna(f)
			}
		}
	}
	segna(cal.Component)
	// DTSTAMP obbligatorio (alcuni file non ce l'hanno: lo vuole l'encoder)
	for _, f := range cal.Children {
		if (f.Name == ical.CompEvent || f.Name == ical.CompToDo) && f.Props.Get(ical.PropDateTimeStamp) == nil {
			p := ical.NewProp(ical.PropDateTimeStamp)
			p.SetDateTime(time.Now().UTC())
			f.Props.Set(p)
		}
	}
	presenti := map[string]bool{}
	var figli []*ical.Component
	for _, f := range cal.Children {
		if f.Name == ical.CompTimezone {
			id := testo(f, ical.PropTimezoneID)
			if !usati[id] || presenti[id] {
				continue
			}
			presenti[id] = true
		}
		figli = append(figli, f)
	}
	var fusi []*ical.Component
	for id := range usati {
		if presenti[id] {
			continue
		}
		if l := fusoDi(id); l != nil && l.String() == id {
			fusi = append(fusi, VTimezone(l, time.Now().Year()))
		}
	}
	// i VTIMEZONE prima degli eventi
	cal.Children = append(fusi, figli...)
	if cal.Props.Get(ical.PropProductID) == nil {
		cal.Props.SetText(ical.PropProductID, "-//Core:WM//Core:Cal//IT")
	}
	if cal.Props.Get(ical.PropVersion) == nil {
		cal.Props.SetText(ical.PropVersion, "2.0")
	}
}

// eliminaFile toglie il file e lo segna come cancellato per il server.
func (c Calendario) eliminaFile(o *Oggetto) error {
	p := filepath.Join(c.Dir, o.File)
	if err := os.Remove(p); err != nil && !errors.Is(err, os.ErrNotExist) {
		return err
	}
	delete(cache, p)
	if c.Account != "" {
		s := c.LeggiSync()
		if v, ok := s.Voci[o.File]; ok {
			s.Cancellati[v.Href] = v.ETag
			delete(s.Voci, o.File)
		}
		delete(s.Cambiati, o.File)
		return c.ScriviSync(s)
	}
	return nil
}

// flockNB: blocco esclusivo senza attesa (errore se lo tiene un altro)
func flockNB(f *os.File) error { return syscall.Flock(int(f.Fd()), syscall.LOCK_EX|syscall.LOCK_NB) }

// tavolozza dei calendari nuovi (gli stessi colori dell'app)
var tavolozza = []string{"#19f0ff", "#ff2bd6", "#ffb020", "#3ddc84", "#8f7bff", "#ff5c5c", "#4aa8ff", "#e0e060"}

// ColoreLibero: il primo colore della tavolozza che nessun calendario usa
// (se li usano tutti, a giro)
func ColoreLibero() string {
	cs, _ := Calendari()
	usati := map[string]bool{}
	for _, c := range cs {
		usati[strings.ToLower(c.Colore)] = true
	}
	for _, x := range tavolozza {
		if !usati[x] {
			return x
		}
	}
	return tavolozza[len(cs)%len(tavolozza)]
}
