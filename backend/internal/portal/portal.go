// Package portal — Core:WM — Guido Cauli
//
// Il backend dei file di xdg-desktop-portal: org.freedesktop.impl.portal.
// FileChooser sul bus della sessione con il nome
// org.freedesktop.impl.portal.desktop.corewm. xdg-desktop-portal lo usa se
// corewm-portals.conf lo indica (FileChooser=corewm;gtk) e lo avvia con
// l'attivazione D-Bus. Ogni richiesta apre il selettore comune; Close sulla
// richiesta lo chiude.
package portal

import (
	"context"
	"errors"
	"fmt"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"

	"github.com/godbus/dbus/v5"
	"github.com/godbus/dbus/v5/introspect"

	"corewm/internal/i18n"
)

const (
	BusName      = "org.freedesktop.impl.portal.desktop.corewm"
	objectPath   = "/org/freedesktop/portal/desktop"
	ifaceChooser = "org.freedesktop.impl.portal.FileChooser"
	ifaceRequest = "org.freedesktop.impl.portal.Request"
	gtkName      = "org.freedesktop.impl.portal.desktop.gtk"
	// versione dell'interfaccia FileChooser offerta
	chooserVersion = 3
)

// risposte del portale
const (
	respOK        = 0
	respCancelled = 1
	respOther     = 2
)

type server struct {
	conn   *dbus.Conn
	mu     sync.Mutex
	attive map[dbus.ObjectPath]context.CancelFunc
	// ultima attività: senza richieste per un po' il servizio esce (lo
	// riavvia l'attivazione D-Bus alla prossima)
	ultima  time.Time
	inCorso int
}

type chooser struct{ s *server }
type request struct {
	s *server
	h dbus.ObjectPath
}

type proprieta struct{}

// Get e GetAll: la proprietà version di FileChooser.
func (proprieta) Get(iface, nome string) (dbus.Variant, *dbus.Error) {
	if iface == ifaceChooser && nome == "version" {
		return dbus.MakeVariant(uint32(chooserVersion)), nil
	}
	return dbus.Variant{}, dbus.NewError("org.freedesktop.DBus.Error.UnknownProperty", []any{nome})
}
func (proprieta) GetAll(iface string) (map[string]dbus.Variant, *dbus.Error) {
	if iface == ifaceChooser {
		return map[string]dbus.Variant{"version": dbus.MakeVariant(uint32(chooserVersion))}, nil
	}
	return map[string]dbus.Variant{}, nil
}
func (proprieta) Set(iface, nome string, v dbus.Variant) *dbus.Error {
	return dbus.NewError("org.freedesktop.DBus.Error.PropertyReadOnly", []any{nome})
}

const introChooser = `<interface name="` + ifaceChooser + `">
  <method name="OpenFile"><arg type="o" name="handle" direction="in"/><arg type="s" name="app_id" direction="in"/><arg type="s" name="parent_window" direction="in"/><arg type="s" name="title" direction="in"/><arg type="a{sv}" name="options" direction="in"/><arg type="u" name="response" direction="out"/><arg type="a{sv}" name="results" direction="out"/></method>
  <method name="SaveFile"><arg type="o" name="handle" direction="in"/><arg type="s" name="app_id" direction="in"/><arg type="s" name="parent_window" direction="in"/><arg type="s" name="title" direction="in"/><arg type="a{sv}" name="options" direction="in"/><arg type="u" name="response" direction="out"/><arg type="a{sv}" name="results" direction="out"/></method>
  <method name="SaveFiles"><arg type="o" name="handle" direction="in"/><arg type="s" name="app_id" direction="in"/><arg type="s" name="parent_window" direction="in"/><arg type="s" name="title" direction="in"/><arg type="a{sv}" name="options" direction="in"/><arg type="u" name="response" direction="out"/><arg type="a{sv}" name="results" direction="out"/></method>
  <property name="version" type="u" access="read"/>
</interface>`

// Serve registra il backend sul bus della sessione e risponde finché il bus
// resta aperto; con inattivo > 0 esce dopo quel tempo senza richieste.
func Serve(inattivo time.Duration) error {
	conn, err := dbus.ConnectSessionBus()
	if err != nil {
		return err
	}
	defer conn.Close()
	s := &server{conn: conn, attive: map[dbus.ObjectPath]context.CancelFunc{}, ultima: time.Now()}
	if err := conn.Export(chooser{s}, objectPath, ifaceChooser); err != nil {
		return err
	}
	if err := conn.Export(proprieta{}, objectPath, "org.freedesktop.DBus.Properties"); err != nil {
		return err
	}
	intro := "<node>" + introChooser + introspect.IntrospectDataString + "</node>"
	if err := conn.Export(introspect.Introspectable(intro), objectPath, "org.freedesktop.DBus.Introspectable"); err != nil {
		return err
	}
	r, err := conn.RequestName(BusName, dbus.NameFlagDoNotQueue)
	if err != nil {
		return err
	}
	if r != dbus.RequestNameReplyPrimaryOwner {
		return i18n.Errorf("%s is already served by another process", BusName)
	}
	if inattivo <= 0 {
		select {} // fino alla chiusura del bus (il processo finisce con la sessione)
	}
	for {
		time.Sleep(inattivo / 4)
		s.mu.Lock()
		fermo := s.inCorso == 0 && time.Since(s.ultima) > inattivo
		s.mu.Unlock()
		if fermo {
			return nil
		}
	}
}

func (c chooser) OpenFile(h dbus.ObjectPath, app, parent, title string, opt map[string]dbus.Variant) (uint32, map[string]dbus.Variant, *dbus.Error) {
	if r, ris, ok := c.s.inoltra("OpenFile", h, app, parent, title, opt); ok {
		return r, ris, nil
	}
	r := Request{Mode: ModeOpen, Title: title, Parent: parent}
	if b, ok := opt["directory"].Value().(bool); ok && b {
		r.Mode = ModeFolder
	}
	if b, ok := opt["multiple"].Value().(bool); ok {
		r.Multiple = b
	}
	r.Folder = percorsoBytes(opt["current_folder"])
	c.filtri(&r, opt)
	return c.s.esegui(h, r, func(p []string) map[string]dbus.Variant { return risultati(p, r) })
}

func (c chooser) SaveFile(h dbus.ObjectPath, app, parent, title string, opt map[string]dbus.Variant) (uint32, map[string]dbus.Variant, *dbus.Error) {
	if r, ris, ok := c.s.inoltra("SaveFile", h, app, parent, title, opt); ok {
		return r, ris, nil
	}
	r := Request{Mode: ModeSave, Title: title, Parent: parent}
	if n, ok := opt["current_name"].Value().(string); ok {
		r.Name = n
	}
	r.Folder = percorsoBytes(opt["current_folder"])
	if f := percorsoBytes(opt["current_file"]); f != "" {
		r.Folder, r.Name = filepath.Dir(f), filepath.Base(f)
	}
	c.filtri(&r, opt)
	return c.s.esegui(h, r, func(p []string) map[string]dbus.Variant { return risultati(p, r) })
}

// SaveFiles: si sceglie la cartella, i file vi vanno con i loro nomi.
func (c chooser) SaveFiles(h dbus.ObjectPath, app, parent, title string, opt map[string]dbus.Variant) (uint32, map[string]dbus.Variant, *dbus.Error) {
	if r, ris, ok := c.s.inoltra("SaveFiles", h, app, parent, title, opt); ok {
		return r, ris, nil
	}
	r := Request{Mode: ModeFolder, Title: title, Parent: parent}
	r.Folder = percorsoBytes(opt["current_folder"])
	var nomi []string
	if v, ok := opt["files"].Value().([][]byte); ok {
		for _, b := range v {
			nomi = append(nomi, filepath.Base(strings.TrimRight(string(b), "\x00")))
		}
	}
	return c.s.esegui(h, r, func(p []string) map[string]dbus.Variant {
		var uris []string
		for _, n := range nomi {
			uris = append(uris, uriDi(filepath.Join(p[0], n)))
		}
		return map[string]dbus.Variant{"uris": dbus.MakeVariant(uris)}
	})
}

// filtri: a(sa(us)) — (nome, [(0 glob | 1 mime, modello)]); current_filter
// (sa(us)) il tipo scelto all'inizio.
func (c chooser) filtri(r *Request, opt map[string]dbus.Variant) {
	conv := func(v any) (Filter, bool) {
		var f Filter
		s, ok := v.([]any)
		if !ok || len(s) != 2 {
			return f, false
		}
		f.Name, _ = s[0].(string)
		lista, _ := s[1].([][]any)
		for _, e := range lista {
			if len(e) != 2 {
				continue
			}
			t, _ := e[0].(uint32)
			m, _ := e[1].(string)
			if t == 0 && m != "" {
				f.Patterns = append(f.Patterns, m)
			} else if t == 1 {
				f.Patterns = append(f.Patterns, globDiMime(m)...)
			}
		}
		return f, f.Name != "" && len(f.Patterns) > 0
	}
	if v, ok := opt["filters"]; ok {
		grezzi, _ := v.Value().([][]any)
		for _, g := range grezzi {
			if f, ok := conv(g); ok {
				r.Filters = append(r.Filters, f)
			}
		}
	}
	if v, ok := opt["current_filter"]; ok {
		if g, ok := v.Value().([]any); ok {
			if f, ok := conv(g); ok {
				r.Filter = -1
				for i, x := range r.Filters {
					if x.Name == f.Name {
						r.Filter = i
					}
				}
				if r.Filter < 0 {
					r.Filters = append([]Filter{f}, r.Filters...)
					r.Filter = 0
				}
			}
		}
	}
}

// inoltra: senza il selettore di Core:WM (scegli/ o qs assenti) la richiesta
// passa al backend GTK, se c'è.
func (s *server) inoltra(metodo string, h dbus.ObjectPath, app, parent, title string, opt map[string]dbus.Variant) (uint32, map[string]dbus.Variant, bool) {
	if Ready() {
		return 0, nil, false
	}
	var resp uint32
	ris := map[string]dbus.Variant{}
	s.mu.Lock()
	s.inCorso++
	s.mu.Unlock()
	_ = s.conn.Export(request{s, h}, h, ifaceRequest)
	ctx, stop := context.WithCancel(context.Background())
	s.mu.Lock()
	s.attive[h] = stop
	s.mu.Unlock()
	defer func() {
		stop()
		_ = s.conn.Export(nil, h, ifaceRequest)
		s.mu.Lock()
		delete(s.attive, h)
		s.inCorso--
		s.ultima = time.Now()
		s.mu.Unlock()
	}()
	gtk := s.conn.Object(gtkName, objectPath)
	// Close sulla richiesta arriva a noi: la si passa al GTK
	go func() {
		<-ctx.Done()
		s.conn.Object(gtkName, h).Call(ifaceRequest+".Close", dbus.FlagNoReplyExpected)
	}()
	if err := gtk.Call(ifaceChooser+"."+metodo, 0, h, app, parent, title, opt).Store(&resp, &ris); err != nil {
		fmt.Fprintf(os.Stderr, "corewmctl portal: %v\n", err)
		return respOther, map[string]dbus.Variant{}, true
	}
	return resp, ris, true
}

// esegui apre il selettore per la richiesta h: Close su h lo chiude.
func (s *server) esegui(h dbus.ObjectPath, r Request, fine func([]string) map[string]dbus.Variant) (uint32, map[string]dbus.Variant, *dbus.Error) {
	ctx, stop := context.WithCancel(context.Background())
	defer stop()
	s.mu.Lock()
	s.attive[h] = stop
	s.inCorso++
	s.mu.Unlock()
	_ = s.conn.Export(request{s, h}, h, ifaceRequest)
	defer func() {
		_ = s.conn.Export(nil, h, ifaceRequest)
		s.mu.Lock()
		delete(s.attive, h)
		s.inCorso--
		s.ultima = time.Now()
		s.mu.Unlock()
	}()
	p, err := Choose(ctx, r)
	switch {
	case errors.Is(err, ErrCancelled):
		return respCancelled, map[string]dbus.Variant{}, nil
	case err != nil:
		fmt.Fprintf(os.Stderr, "corewmctl portal: %v\n", err)
		return respOther, map[string]dbus.Variant{}, nil
	}
	return respOK, fine(p), nil
}

// Close chiude il selettore della richiesta.
func (q request) Close() *dbus.Error {
	q.s.mu.Lock()
	stop := q.s.attive[q.h]
	q.s.mu.Unlock()
	if stop != nil {
		stop()
	}
	return nil
}

func risultati(p []string, r Request) map[string]dbus.Variant {
	uris := make([]string, 0, len(p))
	for _, x := range p {
		uris = append(uris, uriDi(x))
	}
	return map[string]dbus.Variant{"uris": dbus.MakeVariant(uris)}
}

func uriDi(p string) string {
	return (&url.URL{Scheme: "file", Path: p}).String()
}

// percorsoBytes: un percorso ay terminato da zero.
func percorsoBytes(v dbus.Variant) string {
	b, ok := v.Value().([]byte)
	if !ok {
		return ""
	}
	return strings.TrimRight(string(b), "\x00")
}
