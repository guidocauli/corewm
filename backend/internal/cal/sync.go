// sync.go — Core:Cal — Guido Cauli
//
// Sincronia offline-first, uguale per tutti i servizi: un "remoto" sa
// elencare i calendari, gli elementi con il loro etag, leggerli, scriverli e
// cancellarli (CalDAV, Microsoft Graph, Google Tasks, abbonamenti .ics).
// Per ogni calendario: prima le cancellazioni e le modifiche locali in coda
// (con If-Match: non si sovrascrive una modifica fatta altrove), poi si
// scarica solo quello che ha un etag nuovo e si toglie quello sparito dal
// server. In caso di conflitto vince il server e la copia locale resta in
// .conflitti/.

package cal

import (
	"bytes"
	"context"
	"errors"
	"fmt"
	"os"
	"path"
	"path/filepath"
	"strings"
	"time"

	"github.com/emersion/go-ical"

	"corewm/internal/i18n"
)

// calRemoto: un calendario sul server.
type calRemoto struct {
	ID          string // percorso (CalDAV), id (Graph, Tasks), URL (ics)
	Nome        string
	Colore      string
	SolaLettura bool
	Componenti  []string
}

// oggRemoto: un elemento letto dal server.
type oggRemoto struct {
	ETag string
	Cal  *ical.Calendar
}

type remoto interface {
	calendari(ctx context.Context) ([]calRemoto, error)
	elenco(ctx context.Context, c calRemoto) (map[string]string, error) // href → etag
	leggi(ctx context.Context, c calRemoto, hrefs []string) (map[string]oggRemoto, error)
	// scrivi: href "" = nuovo; restituisce href ed etag (etag "" se il server non lo dice)
	scrivi(ctx context.Context, c calRemoto, href, etag string, cal *ical.Calendar) (string, string, error)
	elimina(ctx context.Context, c calRemoto, href, etag string) error
}

var (
	errConflitto  = errors.New("conflict")
	errNonTrovato = errors.New("not found")
)

// EsitoSync di un account.
type EsitoSync struct {
	Account   string   `json:"account"`
	Calendari int      `json:"calendars"`
	Scaricati int      `json:"downloaded"`
	Inviati   int      `json:"uploaded"`
	Tolti     int      `json:"removed"`
	Conflitti int      `json:"conflicts"`
	Errori    []string `json:"errors,omitempty"`
}

// apriRemoto: il servizio di un account.
func apriRemoto(ctx context.Context, a Account) (remoto, error) {
	switch a.Tipo {
	case TipoCalDAV:
		return nuovoCalDAV(ctx, a)
	case TipoGoogle:
		return nuovoGoogle(ctx, a)
	case TipoMicrosoft:
		return nuovoGraph(ctx, a)
	case TipoICS:
		return nuovoICS(a), nil
	}
	return nil, i18n.Errorf("%s: unknown account type", a.Tipo)
}

// Sincronizza tutti gli account (o uno solo).
func Sincronizza(ctx context.Context, solo string) []EsitoSync {
	var out []EsitoSync
	for _, a := range Accounts() {
		if solo != "" && a.ID != solo {
			continue
		}
		out = append(out, SincronizzaAccount(ctx, a))
	}
	return out
}

// SincronizzaAccount allinea i calendari locali di un account con il server.
func SincronizzaAccount(ctx context.Context, a Account) EsitoSync {
	e := EsitoSync{Account: a.ID}
	// un processo alla volta per account (servizio e "sincronizza ora")
	os.MkdirAll(Base(), 0o755)
	if sblocca, err := blocca(Base(), ".sync-"+a.ID+".lock"); err == nil {
		defer sblocca()
	}
	sbaglio := func(err error) EsitoSync {
		e.Errori = append(e.Errori, err.Error())
		// l'errore resta visibile nei calendari dell'account
		cs, _ := Calendari()
		for _, c := range cs {
			if c.Account == a.ID {
				s := c.LeggiSync()
				s.Errore = err.Error()
				c.ScriviSync(s)
			}
		}
		return e
	}
	r, err := apriRemoto(ctx, a)
	if err != nil {
		return sbaglio(err)
	}
	rcs, err := r.calendari(ctx)
	if err != nil {
		return sbaglio(err)
	}
	locali := map[string]Calendario{}
	cs, _ := Calendari()
	for _, c := range cs {
		if c.Account == a.ID {
			locali[c.Remoto] = c
		}
	}
	visti := map[string]bool{}
	for _, rc := range rcs {
		visti[rc.ID] = true
		c, ok := locali[rc.ID]
		if !ok {
			c = Calendario{ID: IDLibero(a.Nome + " " + rc.Nome), Account: a.ID, Remoto: rc.ID}
		}
		c.Nome, c.SolaLettura, c.Componenti = rc.Nome, rc.SolaLettura, rc.Componenti
		if rc.Colore != "" && !c.ColoreScelto {
			c.Colore = normalizzaColore(rc.Colore)
		} else if !ok && rc.Colore == "" {
			c.Colore = firstNonEmpty(a.Colore, ColoreLibero())
		}
		if err := SalvaCalendario(c); err != nil {
			e.Errori = append(e.Errori, err.Error())
			continue
		}
		c, _ = LeggiCalendario(c.ID)
		e.Calendari++
		if err := sincronizzaCalendario(ctx, r, rc, c, &e); err != nil {
			e.Errori = append(e.Errori, c.Nome+": "+err.Error())
			s := c.LeggiSync()
			s.Errore = err.Error()
			c.ScriviSync(s)
		}
	}
	// calendari spariti dal server
	for id, c := range locali {
		if !visti[id] {
			os.RemoveAll(c.Dir)
		}
	}
	return e
}

// "#rrggbbaa" (Apple) → "#rrggbb"
func normalizzaColore(c string) string {
	c = strings.TrimSpace(c)
	if len(c) == 9 && c[0] == '#' {
		return c[:7]
	}
	return c
}

// nome di file per un href del server
func fileDaHref(href string) string {
	b := path.Base(strings.TrimSuffix(href, "/"))
	n := nomeFile(strings.TrimSuffix(b, ".ics"))
	return n
}

func sincronizzaCalendario(ctx context.Context, r remoto, rc calRemoto, c Calendario, e *EsitoSync) error {
	sblocca, err := blocca(c.Dir)
	if err != nil {
		return err
	}
	defer sblocca()
	s := c.LeggiSync()
	if !rc.SolaLettura {
		// 1. cancellazioni locali
		for href, etag := range s.Cancellati {
			err := r.elimina(ctx, rc, href, etag)
			if errors.Is(err, errConflitto) {
				// cambiato sul server dopo la cancellazione qui: si cancella lo stesso
				err = r.elimina(ctx, rc, href, "")
			}
			if err != nil && !errors.Is(err, errNonTrovato) {
				return err
			}
			delete(s.Cancellati, href)
			e.Inviati++
		}
		// 2. modifiche locali
		for file := range s.Cambiati {
			p := filepath.Join(c.Dir, file)
			o, err := leggiOggetto(p)
			if err != nil {
				delete(s.Cambiati, file) // file sparito o rotto
				continue
			}
			v := s.Voci[file]
			href, etag, err := r.scrivi(ctx, rc, v.Href, v.ETag, o.Cal)
			if errors.Is(err, errConflitto) {
				// il server ha una versione più nuova: vince, la copia locale resta
				dir := filepath.Join(c.Dir, ".conflitti")
				os.MkdirAll(dir, 0o755)
				b, _ := os.ReadFile(p)
				os.WriteFile(filepath.Join(dir, time.Now().Format("20060102-150405-")+file), b, 0o644)
				delete(s.Cambiati, file)
				s.Voci[file] = VoceSync{Href: v.Href, ETag: "conflitto"}
				e.Conflitti++
				continue
			}
			if err != nil {
				return err
			}
			s.Voci[file] = VoceSync{Href: href, ETag: etag}
			delete(s.Cambiati, file)
			e.Inviati++
		}
	}
	// 3. dal server
	elenco, err := r.elenco(ctx, rc)
	if err != nil {
		return err
	}
	perHref := map[string]string{}
	for f, v := range s.Voci {
		perHref[v.Href] = f
	}
	var daLeggere []string
	for href, etag := range elenco {
		f, ok := perHref[href]
		if ok && etag != "" && s.Voci[f].ETag == etag {
			continue
		}
		daLeggere = append(daLeggere, href)
	}
	for i := 0; i < len(daLeggere); i += 50 {
		parte := daLeggere[i:min(i+50, len(daLeggere))]
		letti, err := r.leggi(ctx, rc, parte)
		if err != nil {
			return err
		}
		for href, og := range letti {
			if og.Cal == nil {
				continue
			}
			f, ok := perHref[href]
			if !ok {
				f = fileDaHref(href)
			}
			if s.Cambiati[f] {
				continue // cambiato qui nel frattempo: lo manda il prossimo giro
			}
			aggiustaFusi(og.Cal)
			var b bytes.Buffer
			if err := ical.NewEncoder(&b).Encode(og.Cal); err != nil {
				continue
			}
			if err := scriviAtomico(filepath.Join(c.Dir, f), b.Bytes()); err != nil {
				return err
			}
			delete(cache, filepath.Join(c.Dir, f))
			etag := og.ETag
			if etag == "" {
				etag = elenco[href]
			}
			s.Voci[f] = VoceSync{Href: href, ETag: etag}
			perHref[href] = f
			e.Scaricati++
		}
	}
	// 4. spariti dal server
	for f, v := range s.Voci {
		if _, ok := elenco[v.Href]; ok || s.Cambiati[f] {
			continue
		}
		p := filepath.Join(c.Dir, f)
		os.Remove(p)
		delete(cache, p)
		delete(s.Voci, f)
		e.Tolti++
	}
	s.Ultima, s.Errore = time.Now(), ""
	return c.ScriviSync(s)
}

// ---------------------------------------------------------------- stato

// StatoAccount: per l'app (ultima sincronia, errori, modifiche in attesa).
type StatoAccount struct {
	Account
	Ultima   time.Time `json:"last_sync,omitempty"`
	Errore   string    `json:"error,omitempty"`
	InAttesa int       `json:"pending"`
}

func StatiAccount() []StatoAccount {
	cs, _ := Calendari()
	var out []StatoAccount
	for _, a := range Accounts() {
		st := StatoAccount{Account: a}
		for _, c := range cs {
			if c.Account != a.ID {
				continue
			}
			s := c.LeggiSync()
			if s.Ultima.After(st.Ultima) {
				st.Ultima = s.Ultima
			}
			if s.Errore != "" {
				st.Errore = s.Errore
			}
			st.InAttesa += len(s.Cambiati) + len(s.Cancellati)
		}
		out = append(out, st)
	}
	return out
}

func errHTTP(err error, cosa string) error {
	if err == nil {
		return nil
	}
	m := err.Error()
	switch {
	case strings.Contains(m, "412"):
		return errConflitto
	case strings.Contains(m, "404") || strings.Contains(m, "410"):
		return errNonTrovato
	case strings.Contains(m, "401"):
		return i18n.Errorf("access denied (wrong user or password?)")
	}
	return fmt.Errorf("%s: %w", cosa, err)
}
