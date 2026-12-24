// Package stampa — Core:WM — Guido Cauli <guido.cauli@gmail.com>
//
// Stampanti e scanner per Impostazioni → Stampanti: CUPS con i suoi
// programmi (lpstat, lp, cancel, lpoptions, lpinfo, lpadmin, cupsenable,
// cupsdisable) e SANE (scanimage). Da utente: stato, code, annullare i
// propri lavori, stampante e opzioni di default (lpoptions), pagina di
// prova, driver, scanner. Da root (il chiamante usa pkexec): cercare i
// dispositivi, aggiungere, togliere, sospendere e riprendere le stampanti.
package stampa

import (
	"bufio"
	"bytes"
	"compress/gzip"
	"context"
	"errors"
	"io"
	"os"
	"os/exec"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"

	"corewm/internal/i18n"
)

// Stampante: una coda di CUPS.
type Stampante struct {
	Nome        string `json:"name"`
	Descrizione string `json:"description"`
	Luogo       string `json:"location"`
	URI         string `json:"uri"`
	Stato       string `json:"state"` // idle, printing, disabled
	Motivo      string `json:"reason,omitempty"`
	Accetta     bool   `json:"accepting"`
	Default     bool   `json:"default"`
	Lavori      int    `json:"jobs"`
	// SenzaFiltro: al driver manca un programma (cups-missing-filter): non stampa
	SenzaFiltro bool `json:"missing_filter"`
}

// Lavoro: un lavoro in coda.
type Lavoro struct {
	ID        string `json:"id"` // STAMPANTE-N
	Stampante string `json:"printer"`
	Utente    string `json:"user"`
	Titolo    string `json:"title"`
	Byte      int64  `json:"bytes"`
	Data      string `json:"date"`
	Attivo    bool   `json:"active"`
}

// Opzione: un'opzione del driver (lpoptions -l).
type Opzione struct {
	Chiave    string   `json:"key"`
	Etichetta string   `json:"label"`
	Scelte    []string `json:"choices"`
	Valore    string   `json:"value"`
}

// Dispositivo: una stampante trovata da lpinfo.
type Dispositivo struct {
	URI     string `json:"uri"`
	Classe  string `json:"class"` // network, direct, file, serial
	Info    string `json:"info"`
	Modello string `json:"model"`
	Luogo   string `json:"location,omitempty"`
	// dall'IEEE 1284 device-id: marca e modello, per cercare il driver
	Marca     string `json:"make,omitempty"`
	ModelloID string `json:"model_id,omitempty"`
	DeviceID  string `json:"device_id,omitempty"`
}

// Driver: un driver o PPD (lpinfo -m).
type Driver struct {
	Nome        string `json:"name"`
	Descrizione string `json:"description"`
	// Tipo: driverless, model (proprio il modello), similar (stessa serie),
	// generic; "" nelle ricerche per testo
	Tipo        string `json:"kind,omitempty"`
	Consigliato bool   `json:"recommended,omitempty"`
}

var trova = exec.LookPath

// Presente: CUPS installato (lpstat)
func Presente() bool { _, err := trova("lpstat"); return err == nil }

// programma: il percorso, anche fuori dal PATH degli utenti (Debian mette
// lpinfo, lpadmin, cupsenable in /usr/sbin)
func programma(nome string) string {
	if p, err := trova(nome); err == nil {
		return p
	}
	for _, d := range []string{"/usr/sbin", "/sbin"} {
		if st, err := os.Stat(d + "/" + nome); err == nil && !st.IsDir() {
			return d + "/" + nome
		}
	}
	return nome
}

// esegui un programma di CUPS o SANE in C (le uscite si leggono in inglese)
func esegui(ctx context.Context, nome string, arg ...string) (string, error) {
	c := exec.CommandContext(ctx, programma(nome), arg...)
	c.Env = append(os.Environ(), "LC_ALL=C", "LANG=C", "LANGUAGE=")
	var out, errb bytes.Buffer
	c.Stdout, c.Stderr = &out, &errb
	if err := c.Run(); err != nil {
		var ee *exec.ExitError
		if errors.As(err, &ee) {
			msg := strings.TrimSpace(errb.String())
			if msg == "" {
				msg = strings.TrimSpace(out.String())
			}
			if msg == "" {
				msg = ee.String()
			}
			return out.String(), errors.New(msg)
		}
		return out.String(), err
	}
	return out.String(), nil
}

// --- stampanti e code --------------------------------------------------------------

// Stampanti: le code con stato, descrizione, luogo, indirizzo e lavori.
func Stampanti(ctx context.Context) ([]Stampante, error) {
	out, err := esegui(ctx, "lpstat", "-l", "-p")
	if err != nil && !strings.Contains(err.Error(), "No destinations") {
		return nil, err
	}
	s := leggiStampanti(out)
	if len(s) == 0 {
		return []Stampante{}, nil
	}
	// insieme: con Avahi ogni lpstat cerca anche le stampanti in rete, circa
	// un secondo ciascuno
	var v, a, d, o string
	var wg sync.WaitGroup
	for arg, esito := range map[string]*string{"-v": &v, "-a": &a, "-d": &d, "-o": &o} {
		wg.Add(1)
		go func() {
			defer wg.Done()
			*esito, _ = esegui(ctx, "lpstat", arg)
		}()
	}
	wg.Wait()
	uri, accetta, def := leggiURI(v), leggiAccetta(a), leggiDefault(d)
	lavori := map[string]int{}
	for _, l := range leggiLavori(o, "") {
		lavori[l.Stampante]++
	}
	for i := range s {
		s[i].URI = uri[s[i].Nome]
		s[i].Accetta = accetta[s[i].Nome]
		s[i].Default = s[i].Nome == def
		s[i].Lavori = lavori[s[i].Nome]
	}
	return s, nil
}

func leggiStampanti(out string) []Stampante {
	var r []Stampante
	var cur *Stampante
	primaRiga := false
	for _, riga := range strings.Split(out, "\n") {
		if strings.HasPrefix(riga, "printer ") {
			c := strings.Fields(riga)
			if len(c) < 3 {
				continue
			}
			r = append(r, Stampante{Nome: c[1], Descrizione: c[1]})
			cur = &r[len(r)-1]
			switch {
			case strings.Contains(riga, " disabled since"):
				cur.Stato = "disabled"
			case strings.Contains(riga, " now printing"):
				cur.Stato = "printing"
			default:
				cur.Stato = "idle"
			}
			primaRiga = true
			continue
		}
		if cur == nil {
			continue
		}
		t := strings.TrimSpace(riga)
		if primaRiga {
			primaRiga = false
			// la riga subito sotto una stampante sospesa: il motivo
			if cur.Stato == "disabled" && t != "" && !strings.HasSuffix(t, ":") && !strings.HasPrefix(t, "Form mounted") {
				cur.Motivo = t
				continue
			}
		}
		if v, ok := strings.CutPrefix(t, "Description: "); ok {
			cur.Descrizione = strings.TrimSpace(v)
		} else if v, ok := strings.CutPrefix(t, "Location: "); ok {
			cur.Luogo = strings.TrimSpace(v)
		} else if v, ok := strings.CutPrefix(t, "Alerts: "); ok {
			cur.SenzaFiltro = strings.Contains(v, "cups-missing-filter")
		} else if t == "Location:" {
			cur.Luogo = ""
		}
	}
	return r
}

func leggiURI(out string) map[string]string {
	m := map[string]string{}
	for _, riga := range strings.Split(out, "\n") {
		if v, ok := strings.CutPrefix(riga, "device for "); ok {
			if n, u, ok := strings.Cut(v, ": "); ok {
				m[n] = strings.TrimSpace(u)
			}
		}
	}
	return m
}

func leggiAccetta(out string) map[string]bool {
	m := map[string]bool{}
	for _, riga := range strings.Split(out, "\n") {
		c := strings.Fields(riga)
		if len(c) >= 2 {
			m[c[0]] = c[1] == "accepting"
		}
	}
	return m
}

func leggiDefault(out string) string {
	for _, riga := range strings.Split(out, "\n") {
		if _, v, ok := strings.Cut(riga, "default destination: "); ok {
			return strings.TrimSpace(v)
		}
	}
	return ""
}

// Lavori in coda (di tutte le stampanti), con i titoli di lpq.
func Lavori(ctx context.Context) ([]Lavoro, error) {
	out, err := esegui(ctx, "lpstat", "-o")
	if err != nil && !strings.Contains(err.Error(), "No destinations") {
		return nil, err
	}
	q, _ := esegui(ctx, "lpq", "-a")
	l := leggiLavori(out, q)
	if l == nil {
		l = []Lavoro{}
	}
	return l, nil
}

// lpstat -o: "STAMPANTE-N  utente  byte  data"; lpq -a: titoli e lavoro attivo
func leggiLavori(out, lpq string) []Lavoro {
	titoli, attivi := leggiLpq(lpq)
	var r []Lavoro
	for _, riga := range strings.Split(out, "\n") {
		c := strings.Fields(riga)
		if len(c) < 4 {
			continue
		}
		i := strings.LastIndex(c[0], "-")
		if i <= 0 {
			continue
		}
		n := c[0][i+1:]
		if _, err := strconv.Atoi(n); err != nil {
			continue
		}
		b, _ := strconv.ParseInt(c[2], 10, 64)
		r = append(r, Lavoro{ID: c[0], Stampante: c[0][:i], Utente: c[1], Byte: b, Data: strings.Join(c[3:], " "), Titolo: titoli[n], Attivo: attivi[n]})
	}
	return r
}

// lpq -a: "Rank Owner Job File(s) Total Size"
func leggiLpq(out string) (map[string]string, map[string]bool) {
	titoli, attivi := map[string]string{}, map[string]bool{}
	for _, riga := range strings.Split(out, "\n") {
		c := strings.Fields(riga)
		if len(c) < 6 || c[0] == "Rank" || c[len(c)-1] != "bytes" {
			continue
		}
		titoli[c[2]] = strings.Join(c[3:len(c)-2], " ")
		attivi[c[2]] = c[0] == "active"
	}
	return titoli, attivi
}

var (
	nomeStampante = regexp.MustCompile(`^[A-Za-z0-9_.@+][A-Za-z0-9_.@+-]{0,126}$`)
	idLavoro      = regexp.MustCompile(`^[A-Za-z0-9_.@+][A-Za-z0-9_.@+-]{0,126}-[0-9]+$`)
	chiaveOpz     = regexp.MustCompile(`^[A-Za-z0-9][A-Za-z0-9_.-]{0,63}$`)
)

// NomeValido: un nome di coda di CUPS (niente spazi, /, #, virgolette, né "-" all'inizio).
func NomeValido(n string) bool { return nomeStampante.MatchString(n) }

func controllaNome(n string) error {
	if !NomeValido(n) {
		return i18n.Errorf("invalid printer name: %s (letters, digits, _ . @ + -)", n)
	}
	return nil
}

// Annulla un lavoro (STAMPANTE-N): i propri da utente, gli altri da amministratore.
func Annulla(ctx context.Context, id string) error {
	if !idLavoro.MatchString(id) {
		return i18n.Errorf("invalid job: %s", id)
	}
	_, err := esegui(ctx, "cancel", id)
	return err
}

// ImpostaDefault: la stampante di default dell'utente (~/.cups/lpoptions).
func ImpostaDefault(ctx context.Context, nome string) error {
	if err := controllaNome(nome); err != nil {
		return err
	}
	_, err := esegui(ctx, "lpoptions", "-d", nome)
	return err
}

// Opzioni del driver con il valore in uso (quello con *).
func Opzioni(ctx context.Context, nome string) ([]Opzione, error) {
	if err := controllaNome(nome); err != nil {
		return nil, err
	}
	out, err := esegui(ctx, "lpoptions", "-p", nome, "-l")
	if err != nil {
		return nil, err
	}
	return leggiOpzioni(out), nil
}

// "Chiave/Etichetta: scelta *scelta scelta"
func leggiOpzioni(out string) []Opzione {
	r := []Opzione{}
	for _, riga := range strings.Split(out, "\n") {
		testa, scelte, ok := strings.Cut(riga, ": ")
		if !ok {
			continue
		}
		k, e, _ := strings.Cut(testa, "/")
		if e == "" {
			e = k
		}
		o := Opzione{Chiave: k, Etichetta: e}
		for _, s := range strings.Fields(scelte) {
			if v, ok := strings.CutPrefix(s, "*"); ok {
				s = v
				o.Valore = v
			}
			// Custom.WIDTHxHEIGHT: misura libera, non una scelta da menu
			if strings.HasPrefix(s, "Custom.") {
				continue
			}
			o.Scelte = append(o.Scelte, s)
		}
		if len(o.Scelte) > 0 {
			r = append(r, o)
		}
	}
	return r
}

// ImpostaOpzione: il valore di default dell'utente per un'opzione.
func ImpostaOpzione(ctx context.Context, nome, chiave, valore string) error {
	if err := controllaNome(nome); err != nil {
		return err
	}
	if !chiaveOpz.MatchString(chiave) || valore == "" || strings.ContainsAny(valore, " \t\n'\"") {
		return i18n.Errorf("invalid option: %s=%s", chiave, valore)
	}
	_, err := esegui(ctx, "lpoptions", "-p", nome, "-o", chiave+"="+valore)
	return err
}

// la pagina di prova di CUPS (Debian, Fedora, Arch: la stessa)
var paginaProva = []string{"/usr/share/cups/data/testprint", "/usr/share/cups/data/testprint.ps"}

// PaginaDiProva stampa la pagina di prova di CUPS e dà l'id del lavoro.
func PaginaDiProva(ctx context.Context, nome string) (string, error) {
	if err := controllaNome(nome); err != nil {
		return "", err
	}
	for _, p := range paginaProva {
		if _, err := os.Stat(p); err == nil {
			out, err := esegui(ctx, "lp", "-d", nome, "-t", i18n.T("cli.test_page"), "--", p)
			if err != nil {
				return "", err
			}
			// "request id is NOME-3 (1 file(s))"
			if _, v, ok := strings.Cut(out, "request id is "); ok {
				return strings.Fields(v)[0], nil
			}
			return "", nil
		}
	}
	return "", i18n.Errorf("CUPS test page not found")
}

// --- amministrazione (root) -----------------------------------------------------------

// Dispositivi: le stampanti collegate o in rete (lpinfo -l -v, da root).
func Dispositivi(ctx context.Context) ([]Dispositivo, error) {
	out, err := esegui(ctx, "lpinfo", "-l", "-v")
	if err != nil {
		return nil, err
	}
	return leggiDispositivi(out), nil
}

func leggiDispositivi(out string) []Dispositivo {
	r := []Dispositivo{}
	var cur *Dispositivo
	for _, riga := range strings.Split(out, "\n") {
		t := strings.TrimSpace(riga)
		if v, ok := strings.CutPrefix(t, "Device: uri = "); ok {
			r = append(r, Dispositivo{URI: strings.TrimSpace(v)})
			cur = &r[len(r)-1]
			continue
		}
		if cur == nil {
			continue
		}
		k, v, ok := strings.Cut(t, " = ")
		if !ok {
			if k2, ok2 := strings.CutSuffix(t, " ="); ok2 {
				k, v = k2, ""
			} else {
				continue
			}
		}
		switch k {
		case "class":
			cur.Classe = v
		case "info":
			cur.Info = v
		case "make-and-model":
			if v != "Unknown" {
				cur.Modello = v
			}
		case "location":
			cur.Luogo = v
		case "device-id":
			cur.DeviceID = v
			for _, c := range strings.Split(v, ";") {
				k, x, _ := strings.Cut(c, ":")
				switch strings.ToUpper(strings.TrimSpace(k)) {
				case "MFG", "MANUFACTURER":
					cur.Marca = strings.TrimSpace(x)
				case "MDL", "MODEL":
					cur.ModelloID = strings.TrimSpace(x)
				}
			}
		}
	}
	// solo i dispositivi veri: i nomi dei backend da soli ("socket", "ipp") e
	// le porte seriali senza nulla attaccato no
	f := r[:0]
	for _, d := range r {
		if !strings.Contains(d.URI, ":") || (d.Classe == "serial" && d.Modello == "") {
			continue
		}
		f = append(f, d)
	}
	sort.SliceStable(f, func(i, j int) bool { return pesoClasse(f[i].Classe) < pesoClasse(f[j].Classe) })
	return f
}

func pesoClasse(c string) int {
	switch c {
	case "network":
		return 0
	case "direct":
		return 1
	case "file":
		return 2
	}
	return 3
}

// Drivers: i driver che contengono il testo (tutte le parole, senza
// distinguere maiuscole).
func Drivers(ctx context.Context, testo string, max int) ([]Driver, error) {
	out, err := esegui(ctx, "lpinfo", "-m")
	if err != nil {
		return nil, err
	}
	return filtraDriver(out, testo, max), nil
}

func filtraDriver(out, testo string, max int) []Driver {
	parole := strings.Fields(strings.ToLower(testo))
	r := []Driver{}
	sc := bufio.NewScanner(strings.NewReader(out))
	sc.Buffer(make([]byte, 64*1024), 1024*1024)
	for sc.Scan() {
		n, d, ok := strings.Cut(sc.Text(), " ")
		if !ok || strings.HasPrefix(n, "driverless") {
			continue
		}
		l := strings.ToLower(n + " " + d)
		tutte := true
		for _, p := range parole {
			if !strings.Contains(l, p) {
				tutte = false
				break
			}
		}
		if tutte {
			r = append(r, Driver{Nome: n, Descrizione: d})
			if len(r) >= max {
				break
			}
		}
	}
	return r
}

var uriValido = regexp.MustCompile(`^[a-z][a-z0-9+.-]*:[^\s'"\\]+$`)

func testoValido(s string) bool {
	return len(s) <= 127 && !strings.ContainsAny(s, "\n\r\x00")
}

// Coda: una coda da creare o da cambiare. Il driver è un nome di lpinfo -m
// ("everywhere": nessun driver, solo con IPP) oppure il contenuto di un PPD.
type Coda struct {
	Nome, URI, Driver, Descrizione, Luogo string
	PPD                                   []byte
}

func (q *Coda) controlla() error {
	if err := controllaNome(q.Nome); err != nil {
		return err
	}
	if !uriValido.MatchString(q.URI) {
		return i18n.Errorf("invalid device address: %s", q.URI)
	}
	if strings.HasPrefix(q.Driver, "-") || strings.ContainsAny(q.Driver, " \n\t") {
		return i18n.Errorf("invalid driver: %s", q.Driver)
	}
	if q.Driver == "" && len(q.PPD) == 0 {
		if !ammetteSenzaDriver(q.URI) {
			return i18n.Errorf("this connection needs a driver: choose one, or use an IPP connection")
		}
		q.Driver = "everywhere"
	}
	if q.Driver == "everywhere" && !ammetteSenzaDriver(q.URI) {
		return i18n.Errorf("IPP Everywhere works only over IPP: with this connection choose a driver")
	}
	if !testoValido(q.Descrizione) || !testoValido(q.Luogo) {
		return i18n.Errorf("description and location: at most 127 characters, on one line")
	}
	return nil
}

const massimoPPD = 8 << 20

// LeggiPPD: un file PPD, anche compresso con gzip, controllato.
func LeggiPPD(r io.Reader) ([]byte, error) {
	b, err := io.ReadAll(io.LimitReader(r, massimoPPD+1))
	if err != nil {
		return nil, err
	}
	if len(b) > 2 && b[0] == 0x1f && b[1] == 0x8b {
		z, err := gzip.NewReader(bytes.NewReader(b))
		if err != nil {
			return nil, err
		}
		if b, err = io.ReadAll(io.LimitReader(z, massimoPPD+1)); err != nil {
			return nil, err
		}
	}
	if len(b) > massimoPPD || !bytes.HasPrefix(bytes.TrimPrefix(b, []byte("\xef\xbb\xbf")), []byte("*PPD-Adobe:")) {
		return nil, i18n.Errorf("not a PPD file")
	}
	return b, nil
}

// argDriver: -m DRIVER o -P FILE; togli cancella il file temporaneo.
func (q *Coda) argDriver() (arg []string, togli func(), err error) {
	if len(q.PPD) == 0 {
		return []string{"-m", q.Driver}, func() {}, nil
	}
	f, err := os.CreateTemp("", "corewm-*.ppd")
	if err != nil {
		return nil, nil, err
	}
	togli = func() { os.Remove(f.Name()) }
	_, err = f.Write(q.PPD)
	if e := f.Close(); err == nil {
		err = e
	}
	if err != nil {
		togli()
		return nil, nil, err
	}
	return []string{"-P", f.Name()}, togli, nil
}

// Aggiungi una stampante (da root): lpadmin -E con indirizzo e driver. Se
// lpadmin non riesce, la coda appena creata si toglie.
func Aggiungi(ctx context.Context, q Coda) error {
	if err := q.controlla(); err != nil {
		return err
	}
	if esiste(ctx, q.Nome) {
		return i18n.Errorf("a printer named %s already exists", q.Nome)
	}
	drv, togli, err := q.argDriver()
	if err != nil {
		return err
	}
	defer togli()
	arg := append([]string{"-p", q.Nome, "-E", "-v", q.URI}, drv...)
	if q.Descrizione != "" {
		arg = append(arg, "-D", q.Descrizione)
	}
	if q.Luogo != "" {
		arg = append(arg, "-L", q.Luogo)
	}
	if err := lpadmin(ctx, arg); err != nil {
		if esiste(ctx, q.Nome) {
			_, _ = esegui(ctx, "lpadmin", "-x", q.Nome)
		}
		return err
	}
	return nil
}

// Cambia connessione e driver di una stampante (da root): coda, lavori e
// descrizione restano. Se non riesce torna l'indirizzo di prima.
func Cambia(ctx context.Context, q Coda) error {
	if err := q.controlla(); err != nil {
		return err
	}
	if !esiste(ctx, q.Nome) {
		return i18n.Errorf("no printer named %s", q.Nome)
	}
	v, _ := esegui(ctx, "lpstat", "-v", q.Nome)
	prima := leggiURI(v)[q.Nome]
	drv, togli, err := q.argDriver()
	if err != nil {
		return err
	}
	defer togli()
	if err := lpadmin(ctx, append([]string{"-p", q.Nome, "-v", q.URI}, drv...)); err != nil {
		if prima != "" && prima != q.URI {
			_, _ = esegui(ctx, "lpadmin", "-p", q.Nome, "-v", prima)
		}
		return err
	}
	return nil
}

// lpadmin con un tempo massimo (con "everywhere" interroga la stampante) e
// senza l'avviso, che non è un errore, sui driver destinati a sparire.
func lpadmin(ctx context.Context, arg []string) error {
	ctx, fine := context.WithTimeout(ctx, 60*time.Second)
	defer fine()
	_, err := esegui(ctx, "lpadmin", arg...)
	if err != nil {
		if ctx.Err() != nil {
			return i18n.Errorf("the printer does not answer")
		}
		var righe []string
		for _, r := range strings.Split(err.Error(), "\n") {
			if !strings.Contains(r, "deprecated and will stop working") {
				righe = append(righe, r)
			}
		}
		if len(righe) > 0 {
			return errors.New(strings.Join(righe, "\n"))
		}
	}
	return err
}

func esiste(ctx context.Context, nome string) bool {
	_, err := esegui(ctx, "lpstat", "-p", nome)
	return err == nil
}

// Togli una stampante (da root).
func Togli(ctx context.Context, nome string) error {
	if err := controllaNome(nome); err != nil {
		return err
	}
	_, err := esegui(ctx, "lpadmin", "-x", nome)
	return err
}

// Abilita o sospende una stampante (da root): cupsenable, cupsdisable.
func Abilita(ctx context.Context, nome string, si bool) error {
	if err := controllaNome(nome); err != nil {
		return err
	}
	if si {
		// riprende la stampa e accetta di nuovo i lavori
		if _, err := esegui(ctx, "cupsenable", nome); err != nil {
			return err
		}
		_, err := esegui(ctx, "cupsaccept", nome)
		return err
	}
	_, err := esegui(ctx, "cupsdisable", nome)
	return err
}

// Rinomina la descrizione e il luogo (da root).
func Descrivi(ctx context.Context, nome, descrizione, luogo string) error {
	if err := controllaNome(nome); err != nil {
		return err
	}
	if !testoValido(descrizione) || !testoValido(luogo) {
		return i18n.Errorf("description and location: at most 127 characters, on one line")
	}
	_, err := esegui(ctx, "lpadmin", "-p", nome, "-D", descrizione, "-L", luogo)
	return err
}
