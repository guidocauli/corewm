// L'agente Bluetooth: riceve da BlueZ le domande degli abbinamenti (confronto
// di un codice, codice da digitare, PIN, consenso) e le passa a chi le mostra:
// la shell di Core:WM (Agente, una riga JSON per domanda) o il terminale.
//
// Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
package bt

import (
	"bufio"
	"encoding/json"
	"errors"
	"io"
	"strconv"
	"strings"
	"sync"
	"time"

	"github.com/godbus/dbus/v5"

	"corewm/internal/i18n"
)

const (
	iAgente      = "org.bluez.Agent1"
	iGestore     = "org.bluez.AgentManager1"
	viaAgente    = dbus.ObjectPath("/it/guidocauli/corewm/bluetooth")
	viaGestore   = dbus.ObjectPath("/org/bluez")
	durataAvviso = 90 * time.Second // BlueZ rinuncia prima, dopo 60, e chiama Cancel
)

// Tipi di domanda
const (
	Conferma  = "confirm"   // lo stesso codice sui due dispositivi?
	Mostra    = "display"   // codice da digitare sull'altro dispositivo: nessuna risposta
	ChiediPIN = "pin"       // un PIN (1-16 caratteri)
	ChiediNum = "passkey"   // il numero mostrato dall'altro dispositivo
	Consenti  = "authorize" // un dispositivo vuole abbinarsi, senza codice
	Servizio  = "service"   // un dispositivo abbinato ma non fidato vuole un servizio
	Fine      = "cancel"    // la domanda ID non serve più
)

type Domanda struct {
	Tipo     string `json:"type"`
	ID       int    `json:"id"`
	MAC      string `json:"address,omitempty"`
	Nome     string `json:"name,omitempty"`
	Icona    string `json:"icon,omitempty"`
	Codice   string `json:"code,omitempty"`
	Servizio string `json:"service,omitempty"`
}

type Risposta struct {
	ID     int    `json:"id"`
	Si     bool   `json:"ok"`
	Valore string `json:"value"`
}

// Chiede mostra una domanda (o la sua Fine); le risposte tornano con
// agente.rispondi. Non deve bloccare.
type Chiede func(d Domanda, rispondi func(Risposta))

type agente struct {
	b      *bus
	chiede Chiede
	mu     sync.Mutex
	ultimo int
	attese map[int]chan Risposta
	// codici mostrati e ancora da digitare: dispositivo → domanda
	mostrati map[dbus.ObjectPath]Domanda
	// accettati dall'utente: a cose fatte diventano fidati
	accettati map[dbus.ObjectPath]bool
}

func nuovoAgente(b *bus, chiede Chiede) *agente {
	return &agente{b: b, chiede: chiede, attese: map[int]chan Risposta{}, mostrati: map[dbus.ObjectPath]Domanda{}, accettati: map[dbus.ObjectPath]bool{}}
}

var (
	rifiutato = dbus.NewError("org.bluez.Error.Rejected", []any{"Rejected"})
	annullato = dbus.NewError("org.bluez.Error.Canceled", []any{"Canceled"})
)

// registra l'agente; predefinito: anche per gli abbinamenti chiesti da altri
func (a *agente) registra(predefinito bool) error {
	if err := a.b.c.ExportMethodTable(map[string]any{
		"Release":              func() *dbus.Error { a.annulla(); return nil },
		"Cancel":               func() *dbus.Error { a.annulla(); return nil },
		"RequestPinCode":       a.requestPinCode,
		"DisplayPinCode":       func(d dbus.ObjectPath, pin string) *dbus.Error { a.mostra(d, pin); return nil },
		"RequestPasskey":       a.requestPasskey,
		"DisplayPasskey":       func(d dbus.ObjectPath, n uint32, _ uint16) *dbus.Error { a.mostra(d, seiCifre(n)); return nil },
		"RequestConfirmation":  a.requestConfirmation,
		"RequestAuthorization": a.requestAuthorization,
		"AuthorizeService":     a.authorizeService,
	}, viaAgente, iAgente); err != nil {
		return err
	}
	// il codice digitato o la rinuncia: si vede dal dispositivo
	if err := a.b.c.AddMatchSignal(dbus.WithMatchSender(bluez), dbus.WithMatchInterface(iProprieta),
		dbus.WithMatchMember("PropertiesChanged"), dbus.WithMatchArg(0, iDispositivo)); err != nil {
		return err
	}
	ch := make(chan *dbus.Signal, 64)
	a.b.c.Signal(ch)
	go func() {
		for s := range ch {
			a.cambiato(s)
		}
	}()
	return a.presenta(predefinito)
}

// presenta l'agente a BlueZ (di nuovo, se BlueZ è ripartito)
func (a *agente) presenta(predefinito bool) error {
	if err := a.b.chiama(viaGestore, iGestore+".RegisterAgent", 10*time.Second, viaAgente, "KeyboardDisplay").Err; err != nil &&
		!nomeErrore(err, "org.bluez.Error.AlreadyExists") {
		return err
	}
	if !predefinito {
		return nil
	}
	return a.b.chiama(viaGestore, iGestore+".RequestDefaultAgent", 10*time.Second, viaAgente).Err
}

func seiCifre(n uint32) string {
	s := strconv.FormatUint(uint64(n), 10)
	if len(s) < 6 {
		s = strings.Repeat("0", 6-len(s)) + s
	}
	return s
}

// domanda nuova con i dati del dispositivo
func (a *agente) domanda(tipo string, p dbus.ObjectPath) Domanda {
	d := Domanda{Tipo: tipo}
	if o, err := a.b.oggetti(); err == nil && o[p][iDispositivo] != nil {
		x := descrivi(o[p])
		d.MAC, d.Nome, d.Icona = x.MAC, x.Nome, x.Icona
	} else {
		// dev_AA_BB_CC_DD_EE_FF
		s := string(p)
		d.MAC = strings.ReplaceAll(strings.TrimPrefix(s[strings.LastIndexByte(s, '/')+1:], "dev_"), "_", ":")
		d.Nome = d.MAC
	}
	a.mu.Lock()
	a.ultimo++
	d.ID = a.ultimo
	a.mu.Unlock()
	return d
}

// chiedi e aspetta la risposta; falso: rifiutata, errore: annullata
func (a *agente) chiedi(d Domanda) (Risposta, *dbus.Error) {
	ch := make(chan Risposta, 1)
	a.mu.Lock()
	a.attese[d.ID] = ch
	a.mu.Unlock()
	a.chiede(d, a.rispondi)
	defer func() {
		a.mu.Lock()
		delete(a.attese, d.ID)
		a.mu.Unlock()
	}()
	t := time.NewTimer(durataAvviso)
	defer t.Stop()
	select {
	case r, ok := <-ch:
		if !ok {
			return Risposta{}, annullato
		}
		if !r.Si {
			return r, rifiutato
		}
		return r, nil
	case <-t.C:
		a.chiede(Domanda{Tipo: Fine, ID: d.ID}, nil)
		return Risposta{}, annullato
	}
}

func (a *agente) rispondi(r Risposta) {
	a.mu.Lock()
	ch := a.attese[r.ID]
	delete(a.attese, r.ID)
	var rinuncia dbus.ObjectPath
	for p, d := range a.mostrati {
		if d.ID == r.ID {
			delete(a.mostrati, p)
			if !r.Si {
				rinuncia = p
			}
		}
	}
	a.mu.Unlock()
	if ch != nil {
		ch <- r
	}
	if rinuncia != "" {
		go func() { _ = a.b.chiama(rinuncia, iDispositivo+".CancelPairing", 10*time.Second).Err }()
	}
}

// annulla: BlueZ non aspetta più nessuna risposta
func (a *agente) annulla() {
	a.mu.Lock()
	var via []int
	for id, ch := range a.attese {
		close(ch)
		delete(a.attese, id)
		via = append(via, id)
	}
	for p, d := range a.mostrati {
		delete(a.mostrati, p)
		via = append(via, d.ID)
	}
	a.mu.Unlock()
	for _, id := range via {
		a.chiede(Domanda{Tipo: Fine, ID: id}, nil)
	}
}

// mostra un codice da digitare sull'altro dispositivo (BlueZ lo ripete a
// ogni tasto premuto: si mostra una volta)
func (a *agente) mostra(p dbus.ObjectPath, codice string) {
	a.mu.Lock()
	v, c := a.mostrati[p]
	a.mu.Unlock()
	if c && v.Codice == codice {
		return
	}
	a.togliMostrato(p, 0)
	d := a.domanda(Mostra, p)
	d.Codice = codice
	a.mu.Lock()
	a.mostrati[p] = d
	a.accettati[p] = true
	a.mu.Unlock()
	a.chiede(d, a.rispondi)
	time.AfterFunc(durataAvviso, func() { a.togliMostrato(p, d.ID) })
}

// togliMostrato: il codice di quel dispositivo non serve più (id 0: qualunque)
func (a *agente) togliMostrato(p dbus.ObjectPath, id int) {
	a.mu.Lock()
	d, c := a.mostrati[p]
	c = c && (id == 0 || d.ID == id)
	if c {
		delete(a.mostrati, p)
	}
	a.mu.Unlock()
	if c {
		a.chiede(Domanda{Tipo: Fine, ID: d.ID}, nil)
	}
}

func (a *agente) accetta(p dbus.ObjectPath) {
	a.mu.Lock()
	a.accettati[p] = true
	a.mu.Unlock()
}

func (a *agente) cambiato(s *dbus.Signal) {
	if len(s.Body) < 2 {
		return
	}
	m, _ := s.Body[1].(map[string]dbus.Variant)
	abbinato, c1 := m["Paired"].Value().(bool)
	connesso, c2 := m["Connected"].Value().(bool)
	if c1 && abbinato || c2 && !connesso {
		a.togliMostrato(s.Path, 0)
	}
	if c1 && abbinato {
		a.mu.Lock()
		fida := a.accettati[s.Path]
		a.mu.Unlock()
		if fida {
			_ = a.b.imposta(s.Path, iDispositivo, "Trusted", true)
		}
	}
	if c2 && !connesso {
		a.mu.Lock()
		delete(a.accettati, s.Path)
		a.mu.Unlock()
	}
}

func (a *agente) requestPinCode(p dbus.ObjectPath) (string, *dbus.Error) {
	r, err := a.chiedi(a.domanda(ChiediPIN, p))
	if err != nil {
		return "", err
	}
	if len(r.Valore) < 1 || len(r.Valore) > 16 {
		return "", rifiutato
	}
	a.accetta(p)
	return r.Valore, nil
}

func (a *agente) requestPasskey(p dbus.ObjectPath) (uint32, *dbus.Error) {
	r, err := a.chiedi(a.domanda(ChiediNum, p))
	if err != nil {
		return 0, err
	}
	n, e := strconv.ParseUint(strings.ReplaceAll(r.Valore, " ", ""), 10, 32)
	if e != nil || n > 999999 {
		return 0, rifiutato
	}
	a.accetta(p)
	return uint32(n), nil
}

func (a *agente) requestConfirmation(p dbus.ObjectPath, n uint32) *dbus.Error {
	d := a.domanda(Conferma, p)
	d.Codice = seiCifre(n)
	_, err := a.chiedi(d)
	if err == nil {
		a.accetta(p)
	}
	return err
}

func (a *agente) requestAuthorization(p dbus.ObjectPath) *dbus.Error {
	_, err := a.chiedi(a.domanda(Consenti, p))
	if err == nil {
		a.accetta(p)
	}
	return err
}

// servizi che un dispositivo può chiedere, per nome (i prefissi degli UUID)
var servizi = map[string]string{
	"0000110a": "audio", "0000110b": "audio", "0000110d": "audio", "0000110c": "media", "0000110e": "media", "0000110f": "media",
	"0000111e": "calls", "0000111f": "calls", "00001108": "calls", "00001112": "calls",
	"00001124": "input", "00001812": "input", "00001105": "files", "00001106": "files", "00001115": "network", "00001116": "network", "00001117": "network",
	"00001101": "serial",
}

func (a *agente) authorizeService(p dbus.ObjectPath, uuid string) *dbus.Error {
	a.mu.Lock()
	gia := a.accettati[p]
	a.mu.Unlock()
	if gia {
		return nil // l'ha appena abbinato l'utente
	}
	d := a.domanda(Servizio, p)
	d.Servizio = servizi[strings.ToLower(strings.SplitN(uuid, "-", 2)[0])]
	_, err := a.chiedi(d)
	if err == nil {
		a.accetta(p)
	}
	return err
}

// Agente resta in ascolto per la shell: domande su out e risposte da in, una
// riga JSON ciascuna, finché in si chiude. Se BlueZ parte o riparte dopo, si
// ripresenta. Fermo non consuma niente.
func Agente(in io.Reader, out io.Writer) error {
	b, err := apri()
	if err != nil {
		return err
	}
	defer b.chiudi()
	if err := b.c.AddMatchSignal(dbus.WithMatchSender("org.freedesktop.DBus"), dbus.WithMatchInterface("org.freedesktop.DBus"),
		dbus.WithMatchMember("NameOwnerChanged"), dbus.WithMatchArg(0, bluez)); err != nil {
		return err
	}
	nomi := make(chan *dbus.Signal, 64)
	b.c.Signal(nomi)

	var mu sync.Mutex
	enc := json.NewEncoder(out)
	a := nuovoAgente(b, func(d Domanda, _ func(Risposta)) {
		mu.Lock()
		defer mu.Unlock()
		_ = enc.Encode(d)
	})
	// senza BlueZ si aspetta che arrivi
	if err := a.registra(true); err != nil {
		var e dbus.Error
		if !errors.As(err, &e) {
			return err
		}
	}
	finito := make(chan struct{})
	go func() {
		defer close(finito)
		sc := bufio.NewScanner(in)
		for sc.Scan() {
			var r Risposta
			if json.Unmarshal(sc.Bytes(), &r) == nil {
				a.rispondi(r)
			}
		}
	}()
	for {
		select {
		case <-finito:
			a.annulla()
			return nil
		case s, ok := <-nomi:
			if !ok {
				return i18n.Errorf("the system bus closed the connection")
			}
			if s.Name != "org.freedesktop.DBus.NameOwnerChanged" || len(s.Body) < 3 {
				continue
			}
			a.annulla()
			if n, _ := s.Body[2].(string); n != "" {
				// BlueZ prende il nome prima di aver pubblicato tutto
				for range 10 {
					if a.presenta(true) == nil {
						break
					}
					time.Sleep(300 * time.Millisecond)
				}
			}
		}
	}
}
