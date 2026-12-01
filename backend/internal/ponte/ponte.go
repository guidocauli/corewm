// ponte.go — Guido Cauli <guido.cauli@gmail.com>

package ponte

import (
	"encoding/binary"
	"errors"
	"fmt"
	"slices"
	"sync"
)

// Predefiniti sono i nomi inoltrati se non se ne scelgono altri: i portachiavi, che
// devono restare uno solo per utente.
var Predefiniti = []string{"org.freedesktop.secrets", "org.kde.kwalletd5", "org.kde.kwalletd6"}

// ErrAssente: il nome non c'è sul bus dell'utente (né avviato né avviabile).
var ErrAssente = errors.New("non presente sul bus dell'utente")

// ErrOccupato: sul bus della console il nome ha già un proprietario.
var ErrOccupato = errors.New("già servito sul bus della console")

// Ponte inoltra un nome dal bus dell'utente al bus della console.
type Ponte struct {
	Nome     string
	tty, ute *Conn
	mu       sync.Mutex
	inAttesa map[uint32]*messaggio // serial sul bus utente → chiamata originale
}

// Prepara si collega ai due bus, verifica il nome e lo prende sul bus della console.
func Prepara(nome, indirizzoTTY, indirizzoUtente string) (*Ponte, error) {
	if indirizzoTTY == indirizzoUtente {
		return nil, errors.New("i due bus coincidono")
	}
	u, err := Apri(indirizzoUtente)
	if err != nil {
		return nil, fmt.Errorf("bus dell'utente: %w", err)
	}
	ok, err := presente(u, nome)
	if err != nil || !ok {
		u.Chiudi()
		if err == nil {
			err = ErrAssente
		}
		return nil, err
	}
	t, err := Apri(indirizzoTTY)
	if err != nil {
		u.Chiudi()
		return nil, fmt.Errorf("bus della console: %w", err)
	}
	chiudi := func(e error) (*Ponte, error) { t.Chiudi(); u.Chiudi(); return nil, e }
	// 4 = DBUS_NAME_FLAG_DO_NOT_QUEUE; 1 = proprietario principale
	r, err := t.bus("RequestName", (&corpo{}).s(nome).u(4))
	if err != nil {
		return chiudi(err)
	}
	if r.primoU32() != 1 {
		return chiudi(ErrOccupato)
	}
	if _, err := u.bus("AddMatch", (&corpo{}).s("type='signal',sender='"+nome+"'")); err != nil {
		return chiudi(err)
	}
	return &Ponte{Nome: nome, tty: t, ute: u, inAttesa: map[uint32]*messaggio{}}, nil
}

func presente(u *Conn, nome string) (bool, error) {
	r, err := u.bus("NameHasOwner", (&corpo{}).s(nome))
	if err != nil {
		return false, err
	}
	if r.primoU32() != 0 {
		return true, nil
	}
	r, err = u.bus("ListActivatableNames", nil)
	if err != nil {
		return false, err
	}
	return slices.Contains(r.stringhe(), nome), nil
}

// Chiudi chiude le due connessioni (e Servi ritorna).
func (p *Ponte) Chiudi() { p.tty.Chiudi(); p.ute.Chiudi() }

// Servi inoltra finché uno dei due bus non si chiude.
func (p *Ponte) Servi() error {
	fatto := make(chan error, 2)
	go func() { p.daConsole(); fatto <- fmt.Errorf("bus della console chiuso: %v", p.tty.err) }()
	go func() { p.dallUtente(); fatto <- fmt.Errorf("bus dell'utente chiuso: %v", p.ute.err) }()
	err := <-fatto
	p.Chiudi()
	return err
}

func errore(per *messaggio, nome, testo string) *messaggio {
	c := (&corpo{}).s(testo)
	return &messaggio{ordine: binary.LittleEndian, tipo: tipoErrore, errore: nome,
		risposta: per.serial, dest: per.mitt, firma: c.firma, corpo: c.b}
}

// daConsole: le chiamate dei client della console vanno al servizio sul bus utente.
func (p *Ponte) daConsole() {
	for m := range p.tty.in {
		if m.tipo != tipoChiamata || (m.dest != p.Nome && m.dest != p.tty.Unico) {
			continue
		}
		muta := m.flag&flagSenzaRisposta != 0
		if m.fds > 0 {
			if !muta {
				_ = p.tty.invia(errore(m, "org.freedesktop.DBus.Error.NotSupported",
					"il ponte di Core:WM non inoltra descrittori di file"), nil)
			}
			continue
		}
		f := &messaggio{ordine: m.ordine, tipo: tipoChiamata, flag: m.flag, path: m.path,
			iface: m.iface, membro: m.membro, dest: p.Nome, firma: m.firma, corpo: m.corpo}
		var segna func(uint32)
		if !muta {
			segna = func(s uint32) {
				p.mu.Lock()
				p.inAttesa[s] = m
				p.mu.Unlock()
			}
		}
		if err := p.ute.invia(f, segna); err != nil && !muta {
			p.mu.Lock()
			delete(p.inAttesa, f.serial)
			p.mu.Unlock()
			_ = p.tty.invia(errore(m, "org.freedesktop.DBus.Error.Disconnected", err.Error()), nil)
		}
	}
}

// dallUtente: risposte e segnali del servizio tornano sulla console, nello stesso
// ordine in cui arrivano (una risposta e il segnale che la segue non si scambiano).
func (p *Ponte) dallUtente() {
	for m := range p.ute.in {
		switch m.tipo {
		case tipoRisposta, tipoErrore:
			p.mu.Lock()
			orig, ok := p.inAttesa[m.risposta]
			delete(p.inAttesa, m.risposta)
			p.mu.Unlock()
			if !ok {
				continue
			}
			_ = p.tty.invia(&messaggio{ordine: m.ordine, tipo: m.tipo, errore: m.errore,
				risposta: orig.serial, dest: orig.mitt, firma: m.firma, corpo: m.corpo}, nil)
		case tipoSegnale:
			// solo i segnali del servizio diffusi a tutti; non quelli del bus a noi
			if m.dest != "" || m.mitt == "org.freedesktop.DBus" {
				continue
			}
			_ = p.tty.invia(&messaggio{ordine: m.ordine, tipo: tipoSegnale, path: m.path,
				iface: m.iface, membro: m.membro, firma: m.firma, corpo: m.corpo}, nil)
		case tipoChiamata:
			// nessuno dovrebbe chiamare il ponte sul bus utente
			if m.flag&flagSenzaRisposta == 0 {
				_ = p.ute.invia(errore(m, "org.freedesktop.DBus.Error.UnknownMethod",
					"ponte di Core:WM"), nil)
			}
		}
	}
	// le chiamate rimaste senza risposta ricevono un errore
	p.mu.Lock()
	for s, orig := range p.inAttesa {
		_ = p.tty.invia(errore(orig, "org.freedesktop.DBus.Error.Disconnected", "bus dell'utente chiuso"), nil)
		delete(p.inAttesa, s)
	}
	p.mu.Unlock()
}
