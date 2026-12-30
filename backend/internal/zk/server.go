// Core:Zettel — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Il motore per l'app: una richiesta JSON per riga su stdin, una risposta
// JSON per riga su stdout. L'indice resta in memoria e si aggiorna da sé
// (inotify): quando cambia, arriva un evento {"event":"changed"}.
//   → {"id":3,"op":"read","note":"idee/grafo"}
//   ← {"re":3,"ok":true,"data":{…}}
//   ← {"re":4,"error":"…","conflict":true}
//   ← {"event":"changed","ids":[…],"version":12}

package zk

import (
	"bufio"
	"encoding/json"
	"errors"
	"io"
	"os"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"

	"corewm/internal/espr"
	"corewm/internal/i18n"
)

// Richiesta dall'app
type Richiesta struct {
	ID        int             `json:"id"`
	Op        string          `json:"op"`
	Nota      string          `json:"note"`
	Testo     string          `json:"text"`
	Mtime     int64           `json:"mtime,string"`
	Forza     bool            `json:"force"`
	Titolo    string          `json:"title"`
	Cartella  string          `json:"folder"`
	Query     string          `json:"query"`
	Max       int             `json:"max"`
	Centro    string          `json:"center"`
	Prof      int             `json:"depth"`
	Orfane    bool            `json:"orphans"`
	Tag       string          `json:"tag"`
	Offset    int             `json:"offset"`
	Parola    string          `json:"term"`
	Bersaglio string          `json:"target"`
	Dir       string          `json:"dir"`
	Valore    string          `json:"value"`
	Tags      []string        `json:"tags"`
	Trova     *espr.Richiesta `json:"find"` // op "find": cosa cercare in text
	Vivo      bool            `json:"live"` // …mentre si scrive: conta solo l'ultima
}

type risposta struct {
	Re        int    `json:"re"`
	Ok        bool   `json:"ok,omitempty"`
	Dati      any    `json:"data,omitempty"`
	Errore    string `json:"error,omitempty"`
	Conflitto bool   `json:"conflict,omitempty"`
	Mtime     int64  `json:"mtime,omitempty,string"`
}

type evento struct {
	Evento   string   `json:"event"`
	ID       []string `json:"ids,omitempty"`
	Versione int      `json:"version"`
	// solo il testo di una nota è cambiato (titolo, tag, alias e
	// collegamenti uguali): all'app basta rileggere quella voce
	Corpo bool `json:"body,omitempty"`
}

// firma: ciò che di una nota conta per le altre (elenco, grafo, backlink)
func (v *Vault) firma(id string) string {
	v.mu.RLock()
	defer v.mu.RUnlock()
	n := v.note[id]
	if n == nil {
		return ""
	}
	var b strings.Builder
	b.WriteString(n.Titolo)
	for _, l := range [][]string{n.Alias, n.Tag} {
		b.WriteByte(0)
		b.WriteString(strings.Join(l, "\x01"))
	}
	b.WriteByte(0)
	for _, c := range n.Link {
		b.WriteString(c.Risolto + "\x01" + c.Bersaglio + "\x02")
	}
	return b.String()
}

// Server: il vault aperto, il suo osservatore, l'uscita
type Server struct {
	Lingua string
	v      *Vault
	stop   chan struct{}
	outMu  sync.Mutex
	out    *json.Encoder

	// le ricerche nel testo aperto vanno in disparte: un'espressione lenta
	// non deve fermare i salvataggi
	trovaMu    sync.Mutex
	ultima     atomic.Int64
	inDisparte sync.WaitGroup
}

// trova cerca nel testo della richiesta. L'errore dell'espressione è un dato
// ({"error", "code"}), non un errore del motore.
func (s *Server) trova(r Richiesta, n int64) {
	defer s.inDisparte.Done()
	s.trovaMu.Lock()
	defer s.trovaMu.Unlock()
	if r.Vivo && s.ultima.Load() != n {
		s.scrivi(risposta{Re: r.ID, Ok: true, Dati: map[string]any{"error": "", "code": "superseded"}})
		return
	}
	s.scrivi(risposta{Re: r.ID, Ok: true, Dati: trovaNelTesto(r)})
}

func trovaNelTesto(r Richiesta) any {
	errore := func(err error, c string) any { return map[string]any{"error": i18n.Msg(err.Error()), "code": c} }
	if r.Trova == nil {
		return errore(errors.New("nothing to search for"), "pattern")
	}
	c, err := espr.Compila(*r.Trova)
	if err != nil {
		return errore(err, "pattern")
	}
	e, err := c.Cerca(r.Testo)
	if err != nil {
		return errore(err, "slow")
	}
	return e
}

func (s *Server) scrivi(x any) {
	s.outMu.Lock()
	s.out.Encode(x)
	s.outMu.Unlock()
}

func (s *Server) apri(dir string) error {
	v, err := Apri(dir)
	if err != nil {
		return err
	}
	v.StileNomi = LeggiImpostazioni().Nomi
	if s.stop != nil {
		close(s.stop)
	}
	s.v = v
	s.stop = make(chan struct{})
	stop := s.stop
	go v.Osserva(stop, func(c []string) {
		select {
		case <-stop:
			return
		default:
		}
		s.scrivi(evento{Evento: "changed", ID: c, Versione: v.Versione()})
	})
	return nil
}

// Servi: legge le richieste finché stdin non si chiude
func (s *Server) Servi(dir string, in io.Reader, out io.Writer) error {
	s.out = json.NewEncoder(out)
	s.out.SetEscapeHTML(false)
	errApri := s.apri(dir)
	sc := bufio.NewScanner(in)
	sc.Buffer(make([]byte, 1<<20), 64<<20)
	for sc.Scan() {
		riga := strings.TrimSpace(sc.Text())
		if riga == "" {
			continue
		}
		var r Richiesta
		if err := json.Unmarshal([]byte(riga), &r); err != nil {
			s.scrivi(risposta{Re: 0, Errore: err.Error()})
			continue
		}
		if r.Op == "find" {
			n := s.ultima.Load()
			if r.Vivo {
				n = s.ultima.Add(1)
			}
			s.inDisparte.Add(1)
			go s.trova(r, n)
			continue
		}
		if s.v == nil && r.Op != "open" && r.Op != "texts" && r.Op != "info" {
			msg := i18n.Msg("no notes folder")
			if errApri != nil {
				msg = errApri.Error()
			}
			s.scrivi(risposta{Re: r.ID, Errore: msg})
			continue
		}
		prima := 0
		firma := ""
		if s.v != nil {
			prima = s.v.Versione()
			if r.Op == "save" {
				firma = s.v.firma(r.Nota)
			}
		}
		dati, err := s.esegui(r)
		ris := risposta{Re: r.ID, Ok: err == nil, Dati: dati}
		if err != nil {
			ris.Errore = err.Error()
			if errors.Is(err, ErrConflitto) {
				ris.Conflitto = true
				ris.Errore = i18n.Msg("the note was changed by another program")
				if m, ok := dati.(int64); ok {
					ris.Mtime = m
					ris.Dati = nil
				}
			}
		}
		s.scrivi(ris)
		if r.Op == "open" && err == nil {
			s.scrivi(evento{Evento: "changed", Versione: s.v.Versione()})
		} else if s.v != nil && s.v.Versione() != prima {
			corpo := r.Op == "save" && firma != "" && firma == s.v.firma(r.Nota)
			s.scrivi(evento{Evento: "changed", ID: []string{r.Nota}, Versione: s.v.Versione(), Corpo: corpo})
		}
	}
	s.inDisparte.Wait()
	if s.stop != nil {
		close(s.stop)
	}
	return sc.Err()
}

// Info: la cartella e le impostazioni
type Info struct {
	Dir        string   `json:"dir"`
	Nomi       string   `json:"filenames"`
	Recenti    []string `json:"recent"`
	Note       int      `json:"count"`
	Versione   int      `json:"version"`
	Zettelnote string   `json:"zettelnote_dir,omitempty"`
	Default    string   `json:"default_dir"`
}

func (s *Server) info() Info {
	imp := LeggiImpostazioni()
	i := Info{Nomi: imp.Nomi, Recenti: imp.Recenti, Zettelnote: CartellaZettelnote(), Default: CartellaDefault()}
	if s.v != nil {
		i.Dir = s.v.Dir
		i.Versione = s.v.Versione()
		s.v.mu.RLock()
		i.Note = len(s.v.note)
		s.v.mu.RUnlock()
	}
	return i
}

func (s *Server) esegui(r Richiesta) (any, error) {
	v := s.v
	switch r.Op {
	case "texts":
		return map[string]any{"language": s.Lingua, "texts": i18n.All(s.Lingua)}, nil
	case "info":
		return s.info(), nil
	case "open":
		d := Espandi(r.Dir)
		if d == "" {
			return nil, i18n.Errorf("no notes folder")
		}
		if fi, err := os.Stat(d); err == nil && !fi.IsDir() {
			return nil, i18n.Errorf("not a folder: %s", d)
		}
		if err := s.apri(d); err != nil {
			return nil, err
		}
		Ricorda(s.v.Dir)
		return s.info(), nil
	case "settings":
		imp := LeggiImpostazioni()
		if r.Valore == "slug" || r.Valore == "title" {
			imp.Nomi = r.Valore
			if v != nil {
				v.StileNomi = r.Valore
			}
		}
		if err := ScriviImpostazioni(imp); err != nil {
			return nil, err
		}
		return s.info(), nil
	case "list":
		return v.Elenco(), nil
	case "entry":
		for _, x := range v.Elenco() {
			if x.ID == r.Nota {
				return x, nil
			}
		}
		return nil, i18n.Errorf("note not found: %s", r.Nota)
	case "read":
		t, m, err := v.Leggi(r.Nota)
		if err != nil {
			return nil, err
		}
		n := v.Nota(r.Nota)
		p := v.percorso(r.Nota)
		if n != nil {
			p = n.Percorso
		}
		// la data in ns come testo: in JavaScript un numero così perde le ultime cifre
		return map[string]any{"id": r.Nota, "text": t, "mtime": strconv.FormatInt(m, 10), "path": p, "link": v.NomeLink(r.Nota)}, nil
	case "details":
		if v.Nota(r.Nota) == nil {
			return nil, i18n.Errorf("note not found: %s", r.Nota)
		}
		return map[string]any{"links": v.Uscenti(r.Nota), "backlinks": v.Entranti(r.Nota)}, nil
	case "mentions":
		max := r.Max
		if max <= 0 {
			max = 100
		}
		return v.Menzioni(r.Nota, max), nil
	case "save":
		m, err := v.Salva(r.Nota, r.Testo, r.Mtime, r.Forza)
		if err != nil {
			if errors.Is(err, ErrConflitto) {
				return m, err
			}
			return nil, err
		}
		return map[string]any{"mtime": strconv.FormatInt(m, 10)}, nil
	case "create":
		id, err := v.Crea(r.Titolo, r.Cartella, r.Testo, r.Tags...)
		if err != nil {
			return nil, err
		}
		return map[string]any{"id": id}, nil
	case "rename":
		return v.Rinomina(r.Nota, r.Titolo, r.Cartella)
	case "delete":
		d, err := v.Elimina(r.Nota)
		if err != nil {
			return nil, err
		}
		return map[string]any{"trash": d}, nil
	case "link":
		return nil, v.Collega(r.Nota, r.Offset, r.Parola, r.Bersaglio)
	case "search":
		return v.Cerca(r.Query, r.Max), nil
	case "tags":
		return v.Tags(), nil
	case "discover":
		return v.Scopri(), nil
	case "graph":
		return v.Grafo(r.Centro, r.Prof, r.Orfane, r.Tag), nil
	case "render":
		return v.Rendi(r.Nota, r.Testo), nil
	case "resolve":
		return map[string]any{"id": v.Risolvi(r.Nota, r.Bersaglio)}, nil
	}
	return nil, i18n.Errorf("unknown request: %s", r.Op)
}
