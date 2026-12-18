// Core:Project — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Il motore per l'app: una richiesta JSON per riga su stdin, una risposta
// JSON per riga su stdout. Dopo ogni modifica (anche fatta da un altro
// processo, per esempio corewm-proj dal terminale) arriva un evento
// {"event":"changed"}; le scadenze si ripubblicano in Core:Cal poco dopo.
//   → {"id":3,"op":"tree","project":"…"}
//   ← {"re":3,"ok":true,"data":[…]}

package proj

import (
	"bufio"
	"encoding/json"
	"io"
	"os"
	"sync"
	"time"

	"corewm/internal/i18n"
)

// Richiesta dall'app
type Richiesta struct {
	ID       int                        `json:"id"`
	Op       string                     `json:"op"`
	Progetto json.RawMessage            `json:"project"`
	Task     json.RawMessage            `json:"task"`
	Campi    map[string]json.RawMessage `json:"fields"`
	Filtro   Filtro                     `json:"filter"`
	Chiave   string                     `json:"key"`
	Padre    string                     `json:"parent"`
	Prima    string                     `json:"before"`
	Da       string                     `json:"depends_on"`
	Tipo     string                     `json:"kind"`
	Lag      int                        `json:"lag"`
	Ore      Ore                        `json:"entry"`
	Testo    string                     `json:"text"`
	File     string                     `json:"file"`
	Tutti    bool                       `json:"all"`
	Max      int                        `json:"max"`
}

type risposta struct {
	Re     int    `json:"re"`
	Ok     bool   `json:"ok,omitempty"`
	Dati   any    `json:"data,omitempty"`
	Errore string `json:"error,omitempty"`
}

type evento struct {
	Evento string `json:"event"`
}

// idOppure: "project" può essere un ID (stringa) o un oggetto progetto
func idOppure(r json.RawMessage) string {
	var s string
	if json.Unmarshal(r, &s) == nil {
		return s
	}
	var p struct {
		ID string `json:"id"`
	}
	json.Unmarshal(r, &p)
	return p.ID
}

// Servi: il ciclo del motore (finisce con la fine di stdin)
func (a *Archivio) Servi(in io.Reader, out io.Writer) error {
	var mu sync.Mutex
	enc := json.NewEncoder(out)
	enc.SetEscapeHTML(false)
	invia := func(v any) {
		mu.Lock()
		enc.Encode(v)
		mu.Unlock()
	}

	// pubblicazione in Core:Cal: al più una ogni 2 secondi, dopo le modifiche
	pubblica := make(chan struct{}, 1)
	fine := make(chan struct{})
	defer close(fine)
	chiedi := func() {
		select {
		case pubblica <- struct{}{}:
		default:
		}
	}
	go func() {
		for {
			select {
			case <-fine:
				return
			case <-pubblica:
				select {
				case <-fine:
					return
				case <-time.After(2 * time.Second):
				}
				a.PubblicaCal()
			}
		}
	}()
	// modifiche da altri processi: PRAGMA data_version cambia solo per i
	// commit di altre connessioni (una query ogni 3 s, niente di più)
	go func() {
		var prima int64
		a.DB.QueryRow(`PRAGMA data_version`).Scan(&prima)
		t := time.NewTicker(3 * time.Second)
		defer t.Stop()
		for {
			select {
			case <-fine:
				return
			case <-t.C:
				var v int64
				if a.DB.QueryRow(`PRAGMA data_version`).Scan(&v) == nil && v != prima {
					prima = v
					invia(evento{Evento: "changed"})
					chiedi()
				}
			}
		}
	}()
	chiedi()

	sc := bufio.NewScanner(in)
	sc.Buffer(make([]byte, 1<<20), 64<<20)
	for sc.Scan() {
		var r Richiesta
		if err := json.Unmarshal(sc.Bytes(), &r); err != nil {
			invia(risposta{Errore: err.Error()})
			continue
		}
		dati, cambia, err := a.esegui(r)
		if err != nil {
			invia(risposta{Re: r.ID, Errore: err.Error()})
			continue
		}
		invia(risposta{Re: r.ID, Ok: true, Dati: dati})
		if cambia {
			invia(evento{Evento: "changed"})
			chiedi()
		}
	}
	return sc.Err()
}

func (a *Archivio) esegui(r Richiesta) (dati any, cambia bool, err error) {
	defer func() {
		if p := recover(); p != nil {
			err = i18n.Errorf("internal error: %v", p)
		}
	}()
	switch r.Op {
	case "texts":
		l := i18n.Activate()
		return map[string]any{"language": l, "texts": i18n.All(l)}, false, nil
	case "info":
		return map[string]any{"file": a.File, "calendar": IDCalendario}, false, nil
	case "projects":
		dati, err = a.Progetti(r.Tutti)
	case "project":
		dati, err = a.Progetto(idOppure(r.Progetto))
	case "save-project":
		var p Progetto
		if err = json.Unmarshal(r.Progetto, &p); err == nil {
			dati, err = a.SalvaProgetto(p)
		}
		cambia = true
	case "delete-project":
		err = a.EliminaProgetto(idOppure(r.Progetto))
		cambia = true
	case "tree":
		dati, err = a.Albero(idOppure(r.Progetto), r.Tutti)
	case "view":
		dati, err = a.Vista(r.Filtro)
	case "counts":
		dati, err = a.Conteggi()
	case "tags":
		dati, err = a.Tag()
	case "task":
		var t Attivita
		if t, err = a.Attivita(r.Chiave); err == nil {
			prima, dopo, e := a.Dipendenze(t.ID)
			ore, e2 := a.OreDi(t.ID, true)
			if e == nil {
				e = e2
			}
			figli := []Attivita{}
			if e == nil && t.Figli > 0 {
				var albero []Attivita
				albero, e = a.Albero(t.Progetto, true)
				for _, x := range albero {
					if x.Padre == t.ID {
						figli = append(figli, x)
					}
				}
			}
			dati, err = map[string]any{"task": t, "before": prima, "after": dopo, "time": ore, "children": figli}, e
		}
	case "save-task":
		var t Attivita
		if err = json.Unmarshal(r.Task, &t); err == nil {
			dati, err = a.SalvaAttivita(t)
		}
		cambia = true
	case "patch":
		dati, err = a.Patch(r.Chiave, r.Campi)
		cambia = true
	case "delete-task":
		err = a.EliminaAttivita(r.Chiave)
		cambia = true
	case "move":
		dati, err = a.Sposta(r.Chiave, r.Padre, r.Prima)
		cambia = true
	case "capture":
		dati, err = a.Cattura(r.Testo, idOppure(r.Progetto))
		cambia = true
	case "add-dep":
		err = a.AggiungiDipendenza(r.Chiave, r.Da, r.Tipo, r.Lag)
		cambia = true
	case "remove-dep":
		err = a.TogliDipendenza(r.Chiave, r.Da)
		cambia = true
	case "add-time":
		dati, err = a.AggiungiOre(r.Ore)
		cambia = true
	case "remove-time":
		err = a.TogliOre(r.Chiave)
		cambia = true
	case "log":
		dati, err = a.Registro(r.Chiave, r.Max)
	case "export":
		dati, err = a.esportaFile(r.File, idOppure(r.Progetto))
	case "import":
		dati, err = a.importaFile(r.File)
		cambia = true
	case "publish":
		dati, err = a.PubblicaCal()
	default:
		err = i18n.Errorf("unknown operation: %s", r.Op)
	}
	if err != nil {
		cambia = false
	}
	return
}

// esportaFile: .json (tutto l'archivio) o .csv (le attività)
func (a *Archivio) esportaFile(file, progetto string) (string, error) {
	if file == "" {
		return "", i18n.Errorf("no file given")
	}
	tmp := file + ".corewm-tmp"
	f, err := os.Create(tmp)
	if err != nil {
		return "", err
	}
	if estensione(file) == ".csv" {
		err = a.EsportaCSV(f, progetto)
	} else {
		err = a.EsportaJSON(f)
	}
	if e := f.Close(); err == nil {
		err = e
	}
	if err != nil {
		os.Remove(tmp)
		return "", err
	}
	return file, os.Rename(tmp, file)
}

func (a *Archivio) importaFile(file string) (Esito, error) {
	f, err := os.Open(file)
	if err != nil {
		return Esito{}, err
	}
	defer f.Close()
	if estensione(file) == ".csv" {
		return a.ImportaCSV(f)
	}
	return a.ImportaJSON(f)
}

func estensione(f string) string {
	for i := len(f) - 1; i >= 0 && f[i] != '/'; i-- {
		if f[i] == '.' {
			e := f[i:]
			b := []byte(e)
			for j := range b {
				if b[j] >= 'A' && b[j] <= 'Z' {
					b[j] += 32
				}
			}
			return string(b)
		}
	}
	return ""
}
