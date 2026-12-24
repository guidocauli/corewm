// Package segreti conserva password nel portachiavi della sessione
// (org.freedesktop.secrets: gnome-keyring, KeePassXC, KWallet)
// — Guido Cauli <guido.cauli@gmail.com>
//
// Le password dei montaggi di Core:File stanno qui, mai nei file di
// configurazione.
package segreti

import (
	"errors"
	"time"

	"github.com/godbus/dbus/v5"

	"corewm/internal/i18n"
)

const (
	nome  = "org.freedesktop.secrets"
	radix = dbus.ObjectPath("/org/freedesktop/secrets")
	serv  = "org.freedesktop.Secret.Service"
	coll  = "org.freedesktop.Secret.Collection"
)

// ErrBloccato: il portachiavi è chiuso e non si può chiedere di aprirlo adesso
var ErrBloccato = errors.New("the keyring is locked")

type segreto struct {
	Sessione dbus.ObjectPath
	Param    []byte
	Valore   []byte
	Tipo     string
}

type portachiavi struct {
	c    *dbus.Conn
	s    dbus.BusObject
	sess dbus.ObjectPath
}

func apri() (*portachiavi, error) {
	c, err := dbus.ConnectSessionBus()
	if err != nil {
		return nil, i18n.Errorf("no keyring in this session (gnome-keyring, KeePassXC or KWallet): %v", err)
	}
	p := &portachiavi{c: c, s: c.Object(nome, radix)}
	var v dbus.Variant
	if err := p.s.Call(serv+".OpenSession", 0, "plain", dbus.MakeVariant("")).Store(&v, &p.sess); err != nil {
		c.Close()
		return nil, i18n.Errorf("no keyring in this session (gnome-keyring, KeePassXC or KWallet): %v", err)
	}
	return p, nil
}

func attributi(montaggio string) map[string]string {
	return map[string]string{"application": "corewm", "mount": montaggio}
}

// aspetta la risposta di una richiesta all'utente ("/" = nessuna)
func (p *portachiavi) richiesta(o dbus.ObjectPath) (dbus.Variant, error) {
	if o == "/" || o == "" {
		return dbus.Variant{}, nil
	}
	ch := make(chan *dbus.Signal, 4)
	p.c.Signal(ch)
	defer p.c.RemoveSignal(ch)
	if err := p.c.AddMatchSignal(dbus.WithMatchObjectPath(o), dbus.WithMatchInterface("org.freedesktop.Secret.Prompt")); err != nil {
		return dbus.Variant{}, err
	}
	if err := p.c.Object(nome, o).Call("org.freedesktop.Secret.Prompt.Prompt", 0, "").Err; err != nil {
		return dbus.Variant{}, err
	}
	fine := time.After(3 * time.Minute)
	for {
		select {
		case s := <-ch:
			if s == nil {
				return dbus.Variant{}, ErrBloccato
			}
			if s.Path != o || len(s.Body) < 2 {
				continue
			}
			if annullata, _ := s.Body[0].(bool); annullata {
				return dbus.Variant{}, ErrBloccato
			}
			v, _ := s.Body[1].(dbus.Variant)
			return v, nil
		case <-fine:
			return dbus.Variant{}, ErrBloccato
		}
	}
}

func (p *portachiavi) sblocca(l []dbus.ObjectPath, chiedi bool) error {
	var fatti []dbus.ObjectPath
	var r dbus.ObjectPath
	if err := p.s.Call(serv+".Unlock", 0, l).Store(&fatti, &r); err != nil {
		return err
	}
	if r == "/" || len(fatti) >= len(l) {
		return nil
	}
	if !chiedi {
		return ErrBloccato
	}
	_, err := p.richiesta(r)
	return err
}

// Metti salva (o sostituisce) la password di un montaggio.
func Metti(montaggio, password string) error {
	p, err := apri()
	if err != nil {
		return err
	}
	defer p.c.Close()
	var col dbus.ObjectPath
	if err := p.s.Call(serv+".ReadAlias", 0, "default").Store(&col); err != nil {
		return err
	}
	if col == "/" {
		return i18n.Errorf("the keyring has no default collection: create it first (Settings → Keyring)")
	}
	if err := p.sblocca([]dbus.ObjectPath{col}, true); err != nil {
		return err
	}
	var o, r dbus.ObjectPath
	prop := map[string]dbus.Variant{
		"org.freedesktop.Secret.Item.Label":      dbus.MakeVariant("Core:WM — " + montaggio),
		"org.freedesktop.Secret.Item.Attributes": dbus.MakeVariant(attributi(montaggio)),
	}
	err = p.c.Object(nome, col).Call(coll+".CreateItem", 0, prop, segreto{p.sess, []byte{}, []byte(password), "text/plain"}, true).Store(&o, &r)
	if err != nil {
		return err
	}
	_, err = p.richiesta(r)
	return err
}

// Leggi la password di un montaggio ("" = non c'è). chiedi: se il
// portachiavi è chiuso si può chiedere all'utente di aprirlo.
func Leggi(montaggio string, chiedi bool) (string, error) {
	p, err := apri()
	if err != nil {
		return "", err
	}
	defer p.c.Close()
	var aperti, chiusi []dbus.ObjectPath
	if err := p.s.Call(serv+".SearchItems", 0, attributi(montaggio)).Store(&aperti, &chiusi); err != nil {
		return "", err
	}
	if len(aperti) == 0 {
		if len(chiusi) == 0 {
			return "", nil
		}
		if err := p.sblocca(chiusi[:1], chiedi); err != nil {
			return "", err
		}
		aperti = chiusi
	}
	var s segreto
	if err := p.c.Object(nome, aperti[0]).Call("org.freedesktop.Secret.Item.GetSecret", 0, p.sess).Store(&s); err != nil {
		return "", err
	}
	return string(s.Valore), nil
}

// Togli la password di un montaggio, se c'è.
func Togli(montaggio string) error {
	p, err := apri()
	if err != nil {
		return err
	}
	defer p.c.Close()
	var aperti, chiusi []dbus.ObjectPath
	if err := p.s.Call(serv+".SearchItems", 0, attributi(montaggio)).Store(&aperti, &chiusi); err != nil {
		return err
	}
	for _, o := range append(aperti, chiusi...) {
		var r dbus.ObjectPath
		if err := p.c.Object(nome, o).Call("org.freedesktop.Secret.Item.Delete", 0).Store(&r); err != nil {
			return err
		}
		if _, err := p.richiesta(r); err != nil {
			return err
		}
	}
	return nil
}
