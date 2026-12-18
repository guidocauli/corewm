// Core:Project — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Viste: l'albero WBS di un progetto (numerazione 1, 1.1, 1.2…, avanzamento
// e ore sommati dalle sotto-attività), la raccolta (attività senza progetto),
// oggi, settimana, in ritardo, la bacheca per stato, la ricerca. E le
// ricorrenze ("daily", "weekly", "monthly", "yearly", con passo: "weekly:2").

package proj

import (
	"sort"
	"strconv"
	"strings"
	"time"

	"corewm/internal/i18n"
)

// --- ricorrenze ---------------------------------------------------------------

func leggiRipeti(s string) (string, int, error) {
	unita, passo, _ := strings.Cut(strings.TrimSpace(s), ":")
	n := 1
	if passo != "" {
		v, err := strconv.Atoi(passo)
		if err != nil || v < 1 || v > 366 {
			return "", 0, i18n.Errorf("invalid repeat: %s", s)
		}
		n = v
	}
	switch unita {
	case "daily", "weekly", "monthly", "yearly":
		return unita, n, nil
	}
	return "", 0, i18n.Errorf("invalid repeat: %s", s)
}

func avanza(t time.Time, unita string, n int) time.Time {
	switch unita {
	case "daily":
		return t.AddDate(0, 0, n)
	case "weekly":
		return t.AddDate(0, 0, 7*n)
	case "monthly":
		// il 31 gennaio + 1 mese = 28/29 febbraio, non il 3 marzo
		g := t.Day()
		p := time.Date(t.Year(), t.Month()+time.Month(n), 1, 0, 0, 0, 0, time.UTC)
		ultimo := p.AddDate(0, 1, -1).Day()
		if g > ultimo {
			g = ultimo
		}
		return time.Date(p.Year(), p.Month(), g, 0, 0, 0, 0, time.UTC)
	default:
		return avanza(t, "monthly", 12*n)
	}
}

// prossima: le date della prossima volta. La scadenza avanza finché non
// supera oggi (una ricorrenza saltata non si accumula); l'inizio la segue
// con lo stesso distacco. Senza scadenza conta l'inizio, senza date oggi.
func prossima(ripeti, inizio, scadenza, oggi string) (string, string) {
	unita, n, err := leggiRipeti(ripeti)
	if err != nil {
		return inizio, scadenza
	}
	rif := scadenza
	if rif == "" {
		rif = inizio
	}
	if rif == "" {
		rif = oggi
	}
	r, err := time.Parse("2006-01-02", rif)
	if err != nil {
		return inizio, scadenza
	}
	o, _ := time.Parse("2006-01-02", oggi)
	nuova := avanza(r, unita, n)
	for i := 0; !nuova.After(o) && i < 10000; i++ {
		nuova = avanza(nuova, unita, n)
	}
	giorni := int(nuova.Sub(r).Hours() / 24)
	sposta := func(s string) string {
		if s == "" {
			return ""
		}
		t, err := time.Parse("2006-01-02", s)
		if err != nil {
			return s
		}
		return t.AddDate(0, 0, giorni).Format("2006-01-02")
	}
	if scadenza == "" && inizio == "" {
		return "", nuova.Format("2006-01-02")
	}
	return sposta(inizio), sposta(scadenza)
}

// --- albero ----------------------------------------------------------------------

// componiAlbero: le attività di un progetto in ordine di albero (padre, poi i
// figli), con numerazione, livello, ore e avanzamento sommati, bloccate e in
// ritardo. Un'attività con un padre che non c'è più va in cima.
func (a *Archivio) componiAlbero(l []Attivita, oggi string) []*attivitaInt {
	per := map[string]*attivitaInt{}
	figli := map[string][]*attivitaInt{}
	for i := range l {
		x := &attivitaInt{Attivita: l[i]}
		per[x.ID] = x
	}
	for _, x := range per {
		p := x.Padre
		if _, ok := per[p]; !ok {
			p = ""
		}
		figli[p] = append(figli[p], x)
	}
	for _, f := range figli {
		sort.SliceStable(f, func(i, j int) bool {
			if f[i].Pos != f[j].Pos {
				return f[i].Pos < f[j].Pos
			}
			return f[i].Creato < f[j].Creato
		})
	}
	// ore proprie in una sola query
	ids := make([]any, 0, len(per))
	for id := range per {
		ids = append(ids, id)
	}
	if len(ids) > 0 {
		for i := 0; i < len(ids); i += 500 {
			j := min(i+500, len(ids))
			q := `SELECT task_id, SUM(hours) FROM time_entries WHERE task_id IN (?` + strings.Repeat(",?", j-i-1) + `) GROUP BY task_id`
			if r, err := a.DB.Query(q, ids[i:j]...); err == nil {
				for r.Next() {
					var id string
					var h float64
					r.Scan(&id, &h)
					if x := per[id]; x != nil {
						x.oreProprie = h
					}
				}
				r.Close()
			}
		}
	}
	// bloccate: una dipendenza FS/SS non soddisfatta (FS: l'altra non è
	// chiusa; SS: l'altra non è cominciata)
	bloccate := map[string]bool{}
	if len(ids) > 0 {
		if r, err := a.DB.Query(`SELECT d.task_id, d.kind, t.status FROM deps d JOIN tasks t ON t.id = d.depends_on`); err == nil {
			for r.Next() {
				var id, tipo, stato string
				r.Scan(&id, &tipo, &stato)
				if per[id] == nil {
					continue
				}
				switch tipo {
				case "FS", "FF":
					if stato != "done" && stato != "cancelled" {
						bloccate[id] = true
					}
				case "SS", "SF":
					if stato == "todo" || stato == "waiting" {
						bloccate[id] = true
					}
				}
			}
			r.Close()
		}
	}
	out := make([]*attivitaInt, 0, len(per))
	var visita func(p string, pref string, liv int) (float64, float64, float64)
	// ritorna: ore totali, peso (stima o 1) × avanzamento, peso
	visita = func(p, pref string, liv int) (float64, float64, float64) {
		var ore, av, peso float64
		for i, x := range figli[p] {
			x.WBS = pref + strconv.Itoa(i+1)
			x.Livello = liv
			x.Figli = len(figli[x.ID])
			x.Bloccata = bloccate[x.ID] && x.Aperta()
			x.Ritardo = x.Aperta() && x.Scadenza != "" && x.Scadenza < oggi
			out = append(out, x)
			fo, fav, fpeso := visita(x.ID, x.WBS+".", liv+1)
			x.Ore = x.oreProprie + fo
			// avanzamento: delle sotto-attività (pesato con la stima), se ce ne
			// sono; altrimenti il proprio (chiusa = 100)
			pr := float64(x.Avanzamento)
			if x.Stato == "done" {
				pr = 100
			}
			if fpeso > 0 && x.Stato != "done" {
				pr = fav / fpeso
			}
			x.AvCalcolato = int(pr + 0.5)
			ore += x.Ore
			if x.Stato != "cancelled" {
				w := x.Stima
				if w <= 0 {
					w = 1
				}
				av += w * pr
				peso += w
			}
		}
		return ore, av, peso
	}
	visita("", "", 0)
	return out
}

// Albero: le attività di un progetto in ordine WBS (chiuse comprese con chiuse)
func (a *Archivio) Albero(progetto string, chiuse bool) ([]Attivita, error) {
	if progetto != "" {
		if _, err := a.Progetto(progetto); err != nil {
			return nil, err
		}
	}
	l, err := a.attivitaDove(`project_id = ?`, progetto)
	if err != nil {
		return nil, err
	}
	albero := a.componiAlbero(l, a.oggi())
	out := make([]Attivita, 0, len(albero))
	// una chiusa si nasconde con tutto ciò che ha sotto
	nascosti := map[string]bool{}
	for _, x := range albero {
		if nascosti[x.Padre] || (!chiuse && !x.Aperta()) {
			nascosti[x.ID] = true
			continue
		}
		out = append(out, x.Attivita)
	}
	return out, nil
}

// Filtro di una vista
type Filtro struct {
	Vista    string `json:"view"` // inbox, today, week, overdue, all, board
	Progetto string `json:"project"`
	Tag      string `json:"tag"`
	Query    string `json:"query"`
	Chiuse   bool   `json:"closed"`
}

// Vista: un elenco piatto di attività di tutti i progetti attivi
func (a *Archivio) Vista(f Filtro) ([]Attivita, error) {
	oggi := a.oggi()
	o, _ := time.Parse("2006-01-02", oggi)
	// la settimana: da oggi alla domenica (7 giorni se oggi è domenica)
	giorni := (7 - int(o.Weekday())) % 7
	if giorni == 0 {
		giorni = 7
	}
	fineSett := o.AddDate(0, 0, giorni).Format("2006-01-02")

	dove := `1=1`
	args := []any{}
	if f.Progetto != "" {
		dove += ` AND project_id = ?`
		args = append(args, f.Progetto)
	} else if f.Vista == "inbox" {
		dove += ` AND project_id = ''`
	} else {
		// niente progetti in pausa, chiusi o archiviati
		dove += ` AND (project_id = '' OR project_id IN (SELECT id FROM projects WHERE status = 'active'))`
	}
	l, err := a.attivitaDove(dove, args...)
	if err != nil {
		return nil, err
	}
	// i calcoli dell'albero, progetto per progetto
	perProg := map[string][]Attivita{}
	for _, t := range l {
		perProg[t.Progetto] = append(perProg[t.Progetto], t)
	}
	nomi := map[string][2]string{}
	var tutte []*attivitaInt
	for p, lp := range perProg {
		n, c := a.nomeProgetto(p)
		nomi[p] = [2]string{n, c}
		tutte = append(tutte, a.componiAlbero(lp, oggi)...)
	}
	q := strings.ToLower(strings.TrimSpace(f.Query))
	tag := strings.ToLower(strings.TrimPrefix(strings.TrimSpace(f.Tag), "#"))
	out := []Attivita{}
	for _, x := range tutte {
		t := x.Attivita
		t.NomeProgetto, t.ColProgetto = nomi[t.Progetto][0], nomi[t.Progetto][1]
		if !f.Chiuse && !t.Aperta() && f.Vista != "board" {
			continue
		}
		if tag != "" && !tra(tag, t.Tag) {
			continue
		}
		if q != "" && !strings.Contains(strings.ToLower(t.Titolo+"\n"+t.Note+"\n"+strings.Join(t.Tag, " ")), q) {
			continue
		}
		ok := true
		switch f.Vista {
		case "today":
			// scadute, in scadenza oggi, cominciate (con inizio) e in corso
			ok = t.Aperta() && ((t.Scadenza != "" && t.Scadenza <= oggi) || t.Stato == "doing" ||
				(t.Inizio != "" && t.Inizio <= oggi && (t.Scadenza == "" || t.Scadenza <= fineSett)))
		case "week":
			ok = t.Aperta() && ((t.Scadenza != "" && t.Scadenza <= fineSett) || (t.Inizio != "" && t.Inizio <= fineSett && t.Inizio >= oggi))
		case "overdue":
			ok = t.Ritardo
		case "board":
			// la bacheca: solo le foglie (le attività senza figli) e le chiuse
			// di recente (ultimi 14 giorni)
			ok = t.Figli == 0
			if ok && t.Stato == "done" && !f.Chiuse {
				ok = t.Fatta >= a.Ora().AddDate(0, 0, -14).UTC().Format(time.RFC3339)
			}
			if ok && t.Stato == "cancelled" && !f.Chiuse {
				ok = false
			}
		}
		if ok {
			out = append(out, t)
		}
	}
	// ordine: scadenza (le senza in fondo), priorità alta prima, titolo
	sort.SliceStable(out, func(i, j int) bool {
		x, y := out[i], out[j]
		if f.Vista == "" || f.Vista == "all" || f.Vista == "inbox" || f.Vista == "board" {
			if x.Progetto != y.Progetto && f.Vista != "board" {
				return x.NomeProgetto < y.NomeProgetto
			}
		}
		if (x.Scadenza == "") != (y.Scadenza == "") {
			return x.Scadenza != ""
		}
		if x.Scadenza != y.Scadenza {
			return x.Scadenza < y.Scadenza
		}
		if x.Priorita != y.Priorita {
			return x.Priorita > y.Priorita
		}
		return strings.ToLower(x.Titolo) < strings.ToLower(y.Titolo)
	})
	return out, nil
}

// Conteggi: per le voci del pannello laterale
type Conteggi struct {
	Inbox    int `json:"inbox"`
	Oggi     int `json:"today"`
	Sett     int `json:"week"`
	Ritardo  int `json:"overdue"`
	Aperte   int `json:"open"`
	Progetti int `json:"projects"`
}

func (a *Archivio) Conteggi() (Conteggi, error) {
	var c Conteggi
	for _, v := range []struct {
		vista string
		n     *int
	}{{"inbox", &c.Inbox}, {"today", &c.Oggi}, {"week", &c.Sett}, {"overdue", &c.Ritardo}, {"all", &c.Aperte}} {
		l, err := a.Vista(Filtro{Vista: v.vista})
		if err != nil {
			return c, err
		}
		*v.n = len(l)
	}
	a.DB.QueryRow(`SELECT COUNT(*) FROM projects WHERE status = 'active'`).Scan(&c.Progetti)
	return c, nil
}

// Tag: tutti i tag con quante attività aperte li usano
func (a *Archivio) Tag() (map[string]int, error) {
	l, err := a.attivitaDove(`status NOT IN ('done','cancelled')`)
	if err != nil {
		return nil, err
	}
	out := map[string]int{}
	for _, t := range l {
		for _, g := range t.Tag {
			out[g]++
		}
	}
	return out, nil
}
