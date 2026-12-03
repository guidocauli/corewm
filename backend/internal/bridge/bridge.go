// ponte.go — Guido Cauli <guido.cauli@gmail.com>

package bridge

import (
	"encoding/binary"
	"slices"
	"sync"

	"corewm/internal/i18n"
)

// Predefiniti sono i nomi inoltrati se non se ne scelgono altri: i portachiavi, che
// devono restare uno solo per utente.
var Defaults = []string{"org.freedesktop.secrets", "org.kde.kwalletd5", "org.kde.kwalletd6"}

// ErrAssente: il nome non c'è sul bus dell'utente (né avviato né avviabile).
var ErrMissing = i18n.Errorf("not present on the user bus")

// ErrOccupato: sul bus della console il nome ha già un proprietario.
var ErrBusy = i18n.Errorf("already served on the console bus")

// Ponte inoltra un nome dal bus dell'utente al bus della console.
type Bridge struct {
	Name     string
	tty, usr *Conn
	mu       sync.Mutex
	pending  map[uint32]*message // serial sul bus utente → chiamata originale
}

// Prepara si collega ai due bus, verifica il nome e lo prende sul bus della console.
func Prepare(name, ttyAddress, userAddress string) (*Bridge, error) {
	if ttyAddress == userAddress {
		return nil, i18n.Errorf("the two buses are the same")
	}
	u, err := Open(userAddress)
	if err != nil {
		return nil, i18n.Errorf("user bus: %w", err)
	}
	ok, err := present(u, name)
	if err != nil || !ok {
		u.Close()
		if err == nil {
			err = ErrMissing
		}
		return nil, err
	}
	t, err := Open(ttyAddress)
	if err != nil {
		u.Close()
		return nil, i18n.Errorf("console bus: %w", err)
	}
	closeFn := func(e error) (*Bridge, error) { t.Close(); u.Close(); return nil, e }
	// 4 = DBUS_NAME_FLAG_DO_NOT_QUEUE; 1 = proprietario principale
	r, err := t.bus("RequestName", (&body{}).s(name).u(4))
	if err != nil {
		return closeFn(err)
	}
	if r.firstU32() != 1 {
		return closeFn(ErrBusy)
	}
	if _, err := u.bus("AddMatch", (&body{}).s("type='signal',sender='"+name+"'")); err != nil {
		return closeFn(err)
	}
	return &Bridge{Name: name, tty: t, usr: u, pending: map[uint32]*message{}}, nil
}

func present(u *Conn, name string) (bool, error) {
	r, err := u.bus("NameHasOwner", (&body{}).s(name))
	if err != nil {
		return false, err
	}
	if r.firstU32() != 0 {
		return true, nil
	}
	r, err = u.bus("ListActivatableNames", nil)
	if err != nil {
		return false, err
	}
	return slices.Contains(r.strs(), name), nil
}

// Chiudi chiude le due connessioni (e Servi ritorna).
func (p *Bridge) Close() { p.tty.Close(); p.usr.Close() }

// Servi inoltra finché uno dei due bus non si chiude.
func (p *Bridge) Serve() error {
	doneOne := make(chan error, 2)
	go func() { p.fromConsole(); doneOne <- i18n.Errorf("console bus closed: %v", p.tty.err) }()
	go func() { p.fromUser(); doneOne <- i18n.Errorf("user bus closed: %v", p.usr.err) }()
	err := <-doneOne
	p.Close()
	return err
}

func errMsg(isPercent *message, name, text string) *message {
	c := (&body{}).s(text)
	return &message{order: binary.LittleEndian, kind: msgError, errMsg: name,
		response: isPercent.serial, dest: isPercent.sender, signature: c.signature, body: c.b}
}

// daConsole: le chiamate dei client della console vanno al servizio sul bus utente.
func (p *Bridge) fromConsole() {
	for m := range p.tty.in {
		if m.kind != msgCall || (m.dest != p.Name && m.dest != p.tty.Unique) {
			continue
		}
		mute := m.flag&flagNoReply != 0
		if m.fds > 0 {
			if !mute {
				_ = p.tty.send(errMsg(m, "org.freedesktop.DBus.Error.NotSupported",
					"the Core:WM bridge does not forward file descriptors"), nil)
			}
			continue
		}
		f := &message{order: m.order, kind: msgCall, flag: m.flag, path: m.path,
			iface: m.iface, member: m.member, dest: p.Name, signature: m.signature, body: m.body}
		var mark func(uint32)
		if !mute {
			mark = func(s uint32) {
				p.mu.Lock()
				p.pending[s] = m
				p.mu.Unlock()
			}
		}
		if err := p.usr.send(f, mark); err != nil && !mute {
			p.mu.Lock()
			delete(p.pending, f.serial)
			p.mu.Unlock()
			_ = p.tty.send(errMsg(m, "org.freedesktop.DBus.Error.Disconnected", err.Error()), nil)
		}
	}
}

// dallUtente: risposte e segnali del servizio tornano sulla console, nello stesso
// ordine in cui arrivano (una risposta e il segnale che la segue non si scambiano).
func (p *Bridge) fromUser() {
	for m := range p.usr.in {
		switch m.kind {
		case msgReply, msgError:
			p.mu.Lock()
			origValue, ok := p.pending[m.response]
			delete(p.pending, m.response)
			p.mu.Unlock()
			if !ok {
				continue
			}
			_ = p.tty.send(&message{order: m.order, kind: m.kind, errMsg: m.errMsg,
				response: origValue.serial, dest: origValue.sender, signature: m.signature, body: m.body}, nil)
		case msgSignal:
			// solo i segnali del servizio diffusi a tutti; non quelli del bus a noi
			if m.dest != "" || m.sender == "org.freedesktop.DBus" {
				continue
			}
			_ = p.tty.send(&message{order: m.order, kind: msgSignal, path: m.path,
				iface: m.iface, member: m.member, signature: m.signature, body: m.body}, nil)
		case msgCall:
			// nessuno dovrebbe chiamare il ponte sul bus utente
			if m.flag&flagNoReply == 0 {
				_ = p.usr.send(errMsg(m, "org.freedesktop.DBus.Error.UnknownMethod",
					"Core:WM bridge"), nil)
			}
		}
	}
	// le chiamate rimaste senza risposta ricevono un errore
	p.mu.Lock()
	for s, origValue := range p.pending {
		_ = p.tty.send(errMsg(origValue, "org.freedesktop.DBus.Error.Disconnected", "bus dell'utente chiuso"), nil)
		delete(p.pending, s)
	}
	p.mu.Unlock()
}
