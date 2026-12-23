package registri

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"

	"corewm/internal/espr"
	"corewm/internal/i18n"
	"corewm/internal/remoto"
)

// Quante righe si tengono, quante se ne mandano alla finestra.
const (
	massimeTenute  = 30000
	massimeMandate = 2000
	lunghezzaMsg   = 600
)

// Richiesta dalla finestra, una riga JSON.
type Richiesta struct {
	Op string `json:"op"` // open, filter, pause, resume, clear, details, export, password

	// open
	Host     []string `json:"hosts"`    // "" = questa macchina
	Gravita  int      `json:"priority"` // fino a questa (7: tutto)
	Unita    string   `json:"unit"`
	Da       string   `json:"since"` // "" = le ultime Righe; "1 hour ago", "today"…
	Righe    int      `json:"lines"` // l'arretrato per host
	File     string   `json:"file"`  // un file invece del journal
	Root     bool     `json:"root"`
	NomeHost string   `json:"host"` // password
	Password string   `json:"password"`

	// filter
	Modello   string `json:"pattern"`
	Regex     bool   `json:"regex"`
	Maiuscole bool   `json:"case"`
	Escludi   bool   `json:"exclude"` // le righe che NON corrispondono

	N    int64  `json:"n"`    // details
	Path string `json:"path"` // export
}

// Apri dà l'host di un nome (nil per "").
type Apri func(nome string) (*remoto.Host, error)

type evento struct {
	giro  int
	host  string
	voci  []Voce
	stato string // connecting, live, limited, password, badpassword, error
	err   string
	fine  bool // l'arretrato è arrivato
}

// Servizio tiene i log aperti e risponde alla finestra.
type Servizio struct {
	apri Apri
	out  *json.Encoder

	giro     int
	ferma    context.CancelFunc
	eventi   chan evento
	tenute   []Voce
	nuove    []Voce
	prossimo int64
	inAttesa map[string]bool // host di cui manca l'arretrato
	finoA    time.Time
	pausa    bool
	password map[string]string
	cambio   map[string]chan string // password nuova a chi l'aspetta
	filtro   Richiesta
	comp     *espr.Compilata
	corrisp  int // quante delle tenute corrispondono
}

// Servi risponde alle richieste finché l'ingresso è aperto.
func Servi(ctx context.Context, in io.Reader, out io.Writer, apri Apri) error {
	ctx, chiudi := context.WithCancel(ctx)
	defer chiudi()
	enc := json.NewEncoder(out)
	enc.SetEscapeHTML(false)
	s := &Servizio{apri: apri, out: enc, eventi: make(chan evento, 64), password: map[string]string{}, inAttesa: map[string]bool{}}
	defer func() {
		if s.ferma != nil {
			s.ferma()
		}
	}()
	richieste := make(chan Richiesta)
	go func() {
		defer close(richieste)
		sc := bufio.NewScanner(in)
		sc.Buffer(make([]byte, 0, 1<<16), 1<<20)
		for sc.Scan() {
			var r Richiesta
			if json.Unmarshal(sc.Bytes(), &r) != nil {
				continue
			}
			select {
			case richieste <- r:
			case <-ctx.Done():
				return
			}
		}
	}()
	// a riposo niente orologio: si accende solo quando c'è qualcosa da mandare
	var sveglia <-chan time.Time
	accendi := func() {
		if sveglia == nil {
			sveglia = time.After(150 * time.Millisecond)
		}
	}
	for {
		select {
		case r, ok := <-richieste:
			if !ok {
				return nil
			}
			if err := s.richiesta(ctx, r); err != nil {
				return err
			}
			if len(s.nuove) > 0 {
				accendi()
			}
		case e := <-s.eventi:
			if e.giro != s.giro {
				continue
			}
			s.nuove = append(s.nuove, e.voci...)
			if len(s.nuove) > massimeTenute*2 {
				s.nuove = append([]Voce(nil), s.nuove[len(s.nuove)-massimeTenute:]...)
			}
			if e.fine {
				delete(s.inAttesa, e.host)
			}
			if e.stato != "" {
				if err := s.manda(map[string]any{"ev": "host", "host": e.host, "state": e.stato, "error": e.err}); err != nil {
					return err
				}
			}
			accendi()
		case <-sveglia:
			sveglia = nil
			// all'inizio si aspettano gli arretrati di tutti, ma non troppo
			if len(s.inAttesa) > 0 && time.Now().Before(s.finoA) {
				accendi()
				continue
			}
			if err := s.versa(); err != nil {
				return err
			}
		}
	}
}

func (s *Servizio) manda(v any) error { return s.out.Encode(v) }

func (s *Servizio) richiesta(ctx context.Context, r Richiesta) error {
	switch r.Op {
	case "open":
		s.apriTutti(ctx, r)
		return s.rimanda()
	case "password":
		s.password[r.NomeHost] = r.Password
		if c := s.cambio[r.NomeHost]; c != nil {
			select {
			case c <- r.Password:
			default:
			}
		}
	case "filter":
		s.filtro, s.comp = r, nil
		if r.Modello != "" {
			c, err := espr.Compila(espr.Richiesta{Modello: r.Modello, Regex: r.Regex, Maiuscole: r.Maiuscole})
			if err != nil {
				return s.manda(map[string]any{"ev": "filter", "error": err.Error()})
			}
			s.comp = c
		}
		if err := s.manda(map[string]any{"ev": "filter", "error": ""}); err != nil {
			return err
		}
		return s.rimanda()
	case "pause":
		s.pausa = true
	case "resume":
		s.pausa = false
		return s.rimanda()
	case "clear":
		s.tenute, s.nuove = nil, nil
		return s.rimanda()
	case "details":
		for i := len(s.tenute) - 1; i >= 0; i-- {
			if s.tenute[i].N == r.N {
				return s.manda(map[string]any{"ev": "details", "n": r.N, "m": s.tenute[i].Msg})
			}
		}
	case "export":
		n, err := s.esporta(r.Path)
		e := ""
		if err != nil {
			e = err.Error()
		}
		return s.manda(map[string]any{"ev": "export", "path": r.Path, "count": n, "error": e})
	}
	return nil
}

// corrisponde al filtro? con i pezzi trovati nel messaggio
func (s *Servizio) corrisponde(v *Voce) (bool, error) {
	v.Trovato = nil
	if s.comp == nil {
		return true, nil
	}
	// si cerca anche nel programma e nell'unità, ma si evidenzia il messaggio
	e, err := s.comp.Cerca(v.Msg)
	if err != nil {
		return false, err
	}
	si := len(e.Trovate) > 0
	if si && !s.filtro.Escludi {
		for i, t := range e.Trovate {
			if i == 40 || t.Da >= lunghezzaMsg {
				break
			}
			v.Trovato = append(v.Trovato, [2]int{t.Da, min(t.A, lunghezzaMsg)})
		}
	}
	if !si {
		x, err := s.comp.Cerca(v.ID + " " + v.Unit)
		if err != nil {
			return false, err
		}
		si = len(x.Trovate) > 0
	}
	return si != s.filtro.Escludi, nil
}

// versa mette in ordine le righe arrivate e le manda
func (s *Servizio) versa() error {
	if len(s.nuove) == 0 {
		return nil
	}
	l := s.nuove
	s.nuove = nil
	sort.SliceStable(l, func(i, j int) bool { return l[i].T < l[j].T })
	for i := range l {
		s.prossimo++
		l[i].N = s.prossimo
	}
	// l'arretrato di un host arrivato tardi va al suo posto; le righe dal
	// vivo in fondo, nell'ordine in cui arrivano: un orologio indietro non
	// deve far saltare l'elenco di continuo
	tardi := false
	if n := len(s.tenute); n > 0 {
		for _, v := range l {
			if v.vecchia && v.T < s.tenute[n-1].T {
				tardi = true
				break
			}
		}
	}
	s.tenute = append(s.tenute, l...)
	if tardi {
		sort.SliceStable(s.tenute, func(i, j int) bool { return s.tenute[i].T < s.tenute[j].T })
	}
	tolte := len(s.tenute) - massimeTenute
	if tolte > 0 {
		s.tenute = append([]Voce(nil), s.tenute[tolte:]...)
	}
	if s.pausa {
		return s.manda(map[string]any{"ev": "held", "count": len(s.tenute)})
	}
	if tardi || len(l) > massimeMandate {
		return s.rimanda()
	}
	out := []Voce{}
	for i := range l {
		ok, err := s.corrisponde(&l[i])
		if err != nil {
			return s.lento(err)
		}
		if ok {
			out = append(out, accorciata(l[i]))
		}
	}
	s.corrisp = min(s.corrisp+len(out), len(s.tenute))
	return s.manda(map[string]any{"ev": "lines", "l": out, "total": len(s.tenute), "hits": s.corrisp})
}

func (s *Servizio) lento(err error) error {
	s.comp = nil
	if e := s.manda(map[string]any{"ev": "filter", "error": i18n.Msg(err.Error())}); e != nil {
		return e
	}
	return s.rimanda()
}

// rimanda le ultime che corrispondono, da capo
func (s *Servizio) rimanda() error {
	out := []Voce{}
	s.corrisp = 0
	fine := time.Now().Add(espr.Attesa)
	for i := len(s.tenute) - 1; i >= 0; i-- {
		v := s.tenute[i]
		ok, err := s.corrisponde(&v)
		if err == nil && i%256 == 0 && time.Now().After(fine) {
			err = espr.ErrLento
		}
		if err != nil {
			return s.lento(err)
		}
		if ok {
			s.corrisp++
			if len(out) < massimeMandate {
				out = append(out, accorciata(v))
			}
		}
	}
	for i, j := 0, len(out)-1; i < j; i, j = i+1, j-1 {
		out[i], out[j] = out[j], out[i]
	}
	return s.manda(map[string]any{"ev": "lines", "reset": true, "l": out, "total": len(s.tenute), "hits": s.corrisp})
}

func accorciata(v Voce) Voce {
	if len(v.Msg) > lunghezzaMsg {
		n := lunghezzaMsg
		for n > 0 && v.Msg[n]&0xC0 == 0x80 {
			n--
		}
		v.Msg, v.Tagliata = v.Msg[:n], true
	}
	return v
}

func (s *Servizio) esporta(p string) (int, error) {
	if p == "" {
		return 0, errors.New("path")
	}
	var b bytes.Buffer
	n := 0
	for _, v := range s.tenute {
		ok, err := s.corrisponde(&v)
		if err != nil {
			return 0, err
		}
		if !ok {
			continue
		}
		n++
		b.WriteString(Testo(v) + "\n")
	}
	// un log può contenere cose riservate: solo per chi lo salva
	return n, os.WriteFile(p, b.Bytes(), 0o600)
}

// Testo di una riga, come nei file di log.
func Testo(v Voce) string {
	h := v.Host
	if h == "" {
		h, _ = os.Hostname()
	}
	pid := ""
	if v.PID != "" {
		pid = "[" + v.PID + "]"
	}
	return fmt.Sprintf("%s %s %s%s: %s", time.UnixMicro(v.T).Format("2006-01-02T15:04:05.000-07:00"), h, v.ID, pid, v.Msg)
}

// --- gli host -------------------------------------------------------------------

func (s *Servizio) apriTutti(ctx context.Context, r Richiesta) {
	if s.ferma != nil {
		s.ferma()
	}
	s.giro++
	s.tenute, s.nuove, s.pausa = nil, nil, false
	s.inAttesa = map[string]bool{}
	s.cambio = map[string]chan string{}
	s.finoA = time.Now().Add(4 * time.Second)
	c, ferma := context.WithCancel(ctx)
	s.ferma = ferma
	if r.Righe <= 0 {
		r.Righe = 200
	}
	r.Righe = min(r.Righe, 10000)
	var visti = map[string]bool{}
	for _, h := range r.Host {
		if visti[h] {
			continue
		}
		visti[h] = true
		s.inAttesa[h] = true
		pw := make(chan string, 1)
		s.cambio[h] = pw
		go segui(c, s.apri, h, r, s.password[h], pw, s.giro, s.eventi)
	}
}

// lo script sull'host: $1 file, $2 gravità, $3 unità, $4 da quando, $5 righe
const scriptLog = `f=$1 p=$2 u=$3 s=$4 n=$5
if [ -n "$f" ]; then
  [ -e "$f" ] || { echo "the file does not exist: $f" >&2; exit 4; }
  [ -r "$f" ] || { echo "permission denied: $f" >&2; exit 5; }
  echo "@T"; exec tail -n "$n" -F -- "$f" 2>/dev/null
fi
if command -v journalctl >/dev/null 2>&1; then
  [ "$(id -u)" = 0 ] || id -nG 2>/dev/null | grep -qwE 'adm|systemd-journal|wheel' || echo "@L"
  set -- -o json --no-pager -q -f
  journalctl --output-fields=MESSAGE -n 0 >/dev/null 2>&1 && set -- "$@" --output-fields=MESSAGE,PRIORITY,UNIT,_SYSTEMD_UNIT,SYSLOG_IDENTIFIER,_COMM,_PID
  [ "$p" -lt 7 ] && set -- "$@" -p "$p"
  [ -n "$u" ] && set -- "$@" -u "$u"
  [ -n "$s" ] && set -- "$@" --since "$s"
  echo "@J"; exec journalctl "$@" -n "$n"
fi
for f in /var/log/syslog /var/log/messages; do
  [ -r "$f" ] && { echo "@T"; exec tail -n "$n" -F -- "$f" 2>/dev/null; }
done
echo "no journal and no readable /var/log/syslog or /var/log/messages" >&2; exit 6`

func segui(ctx context.Context, apri Apri, nome string, r Richiesta, password string, nuovaPw <-chan string, giro int, out chan<- evento) {
	manda := func(e evento) bool {
		e.giro, e.host = giro, nome
		select {
		case out <- e:
			return true
		case <-ctx.Done():
			return false
		}
	}
	attesa := 5 * time.Second
	da, ultimo := r.Da, int64(0)
	for ctx.Err() == nil {
		h, err := apri(nome)
		if err != nil {
			manda(evento{stato: "error", err: err.Error(), fine: true})
			return
		}
		if !manda(evento{stato: "connecting"}) {
			return
		}
		inizio := time.Now()
		arrivate, err := segiro(ctx, h, r, da, ultimo, password, manda)
		if arrivate > 0 {
			ultimo = arrivate
			// alla ripresa da dove si era rimasti
			da = "@" + strconv.FormatInt(ultimo/1e6, 10)
		}
		if ctx.Err() != nil {
			return
		}
		if errors.Is(err, remoto.ErrServePassword) || errors.Is(err, remoto.ErrPassword) {
			st := "password"
			if errors.Is(err, remoto.ErrPassword) {
				st = "badpassword"
			}
			if !manda(evento{stato: st, err: i18n.Msg(err.Error()), fine: true}) {
				return
			}
			select {
			case password = <-nuovaPw:
				continue
			case <-ctx.Done():
				return
			}
		}
		msg := i18n.Msg("the log ended")
		if err != nil {
			msg = err.Error()
		}
		if !manda(evento{stato: "error", err: msg, fine: true}) {
			return
		}
		if time.Since(inizio) > time.Minute {
			attesa = 5 * time.Second
		}
		select {
		case <-time.After(attesa):
		case <-ctx.Done():
			return
		}
		attesa = min(attesa*2, time.Minute)
	}
}

// segiro segue un host una volta; restituisce il tempo dell'ultima riga.
func segiro(ctx context.Context, h *remoto.Host, r Richiesta, da string, dopo int64, password string, manda func(evento) bool) (int64, error) {
	ctx, ferma := context.WithCancel(ctx)
	defer ferma()
	if dopo > 0 && r.File != "" {
		r.Righe = 0 // riprendendo un file: solo le nuove
	}
	arg := []string{"sh", "-c", scriptLog, "sh", r.File, strconv.Itoa(r.Gravita), r.Unita, da, strconv.Itoa(r.Righe)}
	c := h.Comando(ctx, arg...)
	if r.Root {
		c = h.ComandoRoot(ctx, password, arg...)
	}
	var e limitato
	c.Stderr = &e
	p, err := c.StdoutPipe()
	if err != nil {
		return 0, err
	}
	if err := c.Start(); err != nil {
		return 0, err
	}
	righe := make(chan []byte, 256)
	go func() {
		defer close(righe)
		b := bufio.NewReaderSize(p, 1<<16)
		for {
			l, err := leggiRiga(b)
			if len(l) > 0 {
				select {
				case righe <- l:
				case <-ctx.Done():
					return
				}
			}
			if err != nil {
				return
			}
		}
	}()
	ultimo, testo, vivo, arretrato := int64(0), false, false, true
	n, inizio := 0, time.Now().UnixMicro()
	var lotto []Voce
	const quiete = 400 * time.Millisecond
	calma := time.NewTimer(time.Hour)
	defer calma.Stop()
	versa := func(e evento) bool {
		e.voci, lotto = lotto, nil
		if len(e.voci) == 0 && e.stato == "" && !e.fine {
			return true
		}
		return manda(e)
	}
	for aperto := true; aperto; {
		select {
		case l, ok := <-righe:
			if !ok {
				aperto = false
				break
			}
			if l[0] == '@' && len(l) == 2 {
				switch l[1] {
				case 'L':
					vivo = manda(evento{stato: "limited"})
				case 'T', 'J':
					testo = l[1] == 'T'
					if !vivo {
						manda(evento{stato: "live"})
					}
					calma.Reset(2 * time.Second) // nessuna riga: l'arretrato è vuoto
				}
				continue
			}
			var v Voce
			if testo {
				v = daTesto(string(l), time.Now())
			} else if v, ok = daJournal(l); !ok {
				continue
			}
			if testo && v.P > r.Gravita {
				continue
			}
			// alla ripresa le righe già viste
			if dopo > 0 && !testo && v.T <= dopo {
				continue
			}
			v.vecchia = arretrato
			v.Host = hNome(h)
			ultimo = max(ultimo, v.T)
			lotto = append(lotto, v)
			if len(lotto) >= 500 {
				versa(evento{})
			}
			n++
			switch {
			case arretrato && (n >= r.Righe || v.T >= inizio):
				// l'arretrato è finito, anche se le righe non smettono mai
				arretrato = false
				versa(evento{fine: true})
			case arretrato:
				calma.Reset(quiete)
			case len(lotto) == 1:
				calma.Reset(50 * time.Millisecond)
			}
		case <-calma.C:
			fine := arretrato
			arretrato = false
			versa(evento{fine: fine})
		case <-ctx.Done():
			aperto = false
		}
	}
	versa(evento{})
	err = c.Wait()
	if ctx.Err() != nil {
		return ultimo, ctx.Err()
	}
	if x := remoto.Errore(err, e.String()); x != nil {
		return ultimo, x
	}
	return ultimo, err
}

func hNome(h *remoto.Host) string {
	if h == nil {
		return ""
	}
	return h.Nome
}

// leggiRiga legge una riga, scartando il di più di quelle enormi
func leggiRiga(b *bufio.Reader) ([]byte, error) {
	var out []byte
	for {
		x, err := b.ReadSlice('\n')
		if len(out) < 1<<20 {
			out = append(out, x...)
		}
		if err == bufio.ErrBufferFull {
			continue
		}
		return bytes.TrimRight(out, "\n"), err
	}
}

// limitato tiene gli ultimi 4 KB di stderr
type limitato struct {
	mu sync.Mutex
	b  []byte
}

func (l *limitato) Write(p []byte) (int, error) {
	l.mu.Lock()
	defer l.mu.Unlock()
	l.b = append(l.b, p...)
	if n := len(l.b) - 4096; n > 0 {
		l.b = append([]byte(nil), l.b[n:]...)
	}
	return len(p), nil
}

func (l *limitato) String() string {
	l.mu.Lock()
	defer l.mu.Unlock()
	return strings.ToValidUTF8(string(l.b), "")
}
