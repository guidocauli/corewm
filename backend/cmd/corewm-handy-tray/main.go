// corewm-handy-tray — Core:handy nell'area di notifica
// Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Un'icona StatusNotifierItem (la barra di Core:WM, KDE, waybar e le altre
// che la ospitano) con il menu per accendere e spegnere il motore, scegliere
// i gesti attivi, cambiare le regolazioni più usate e aprire l'interfaccia.
// Clic: apre Core:handy; clic centrale: accende o spegne il motore.
// Indipendente da Core:WM: usa solo corewm-handy e la configurazione.
//   corewm-handy-tray                 l'icona (una sola per sessione)
//   corewm-handy-tray --quit          chiude l'icona aperta
//   corewm-handy-tray --autostart on|off   l'icona all'avvio della sessione
//   corewm-handy-tray --status        on/off: parte con la sessione

package main

import (
	"fmt"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"reflect"
	"strconv"
	"sync"
	"syscall"
	"time"

	"github.com/godbus/dbus/v5"
	"github.com/godbus/dbus/v5/introspect"
	"github.com/godbus/dbus/v5/prop"

	"corewm/internal/config"
	"corewm/internal/i18n"
)

var (
	versione = "dev"
	// corewm-handy installato (make: -X main.handyBin=...); vuoto: dal PATH
	handyBin = ""
	// la cartella delle icone installate (make: -X main.cartellaIcone=...)
	cartellaIcone = ""
)

const (
	nomeUnico = "org.corewm.HandyTray"
	sniIface  = "org.kde.StatusNotifierItem"
	sniPath   = dbus.ObjectPath("/StatusNotifierItem")
	menuPath  = dbus.ObjectPath("/MenuBar")
	watcher   = "org.kde.StatusNotifierWatcher"
)

func intestazione() string {
	return "corewm-handy-tray " + versione + " — Core:handy — Guido Cauli <guido.cauli@gmail.com>"
}

func handy() string {
	if b := os.Getenv("COREWM_HANDY_BIN"); b != "" {
		return b
	}
	if handyBin != "" {
		if _, err := os.Stat(handyBin); err == nil {
			return handyBin
		}
	}
	return "corewm-handy"
}

// l'eseguibile di questa icona, per l'avvio con la sessione
func seStesso() string {
	if p, err := os.Executable(); err == nil {
		if r, err := filepath.EvalSymlinks(p); err == nil {
			return r
		}
		return p
	}
	return "corewm-handy-tray"
}

// lancia corewm-handy senza aspettarlo (raccoglie il processo alla fine)
func lancia(args ...string) {
	c := exec.Command(handy(), args...)
	c.Stdin, c.Stdout, c.Stderr = nil, nil, nil
	if err := c.Start(); err != nil {
		fmt.Fprintln(os.Stderr, "corewm-handy-tray:", err)
		return
	}
	go c.Wait()
}

// --- l'icona ----------------------------------------------------------------

type tray struct {
	conn   *dbus.Conn
	props  *prop.Properties
	menu   *menu
	mu     sync.Mutex
	s      stato
	primo  bool
	agg    chan struct{}
	fine   chan struct{}
	chiusa sync.Once
}

type pixmap struct {
	W, H int32
	Dati []byte
}

type suggerimento struct {
	Icona  string
	Pixmap []pixmap
	Titolo string
	Testo  string
}

func (t *tray) nomeIcona(s stato) string {
	switch {
	case !s.acceso:
		return "corewm-handy-off"
	case s.errore:
		return "corewm-handy-error"
	case s.ascolto:
		return "corewm-handy-listening"
	}
	return "corewm-handy-on"
}

func nomeGesto(id string) string {
	for _, g := range gesti {
		if g.id == id {
			return i18n.T(g.chiave)
		}
	}
	return id
}

func (t *tray) riga(s stato) string {
	switch {
	case !s.pronto && !s.acceso:
		return i18n.T("ui.hd_tray_da_preparare")
	case !s.acceso:
		return i18n.T("ui.hd_tray_spento")
	case s.errore && s.fallita != "":
		return i18n.T("ui.hd_tray_errore", s.fallita)
	case s.ascolto:
		return i18n.T("ui.hd_tray_ascolto")
	}
	return i18n.T("ui.hd_tray_acceso")
}

func (t *tray) suggerimento(s stato) suggerimento {
	testo := t.riga(s)
	if s.acceso && s.ultimo != "" {
		testo += "\n" + i18n.T("ui.hd_tray_ultimo", nomeGesto(s.ultimo))
	}
	return suggerimento{Icona: t.nomeIcona(s), Pixmap: []pixmap{}, Titolo: "Core:handy", Testo: testo}
}

// Activate: clic sull'icona, apre l'interfaccia
func (t *tray) Activate(x, y int32) *dbus.Error {
	lancia()
	return nil
}

// SecondaryActivate: clic centrale, accende o spegne il motore
func (t *tray) SecondaryActivate(x, y int32) *dbus.Error {
	t.accendi(!t.stato().acceso)
	return nil
}

func (t *tray) ContextMenu(x, y int32) *dbus.Error   { return nil }
func (t *tray) Scroll(d int32, o string) *dbus.Error { return nil }

// Quit: corewm-handy-tray --quit
func (t *tray) Quit() *dbus.Error {
	t.chiusa.Do(func() { close(t.fine) })
	return nil
}

func (t *tray) stato() stato {
	t.mu.Lock()
	defer t.mu.Unlock()
	return t.s
}

func (t *tray) accendi(si bool) {
	s := t.stato()
	if si && !s.pronto {
		lancia("--section", "status") // da preparare: lo fa l'interfaccia
		return
	}
	if si {
		lancia("start")
	} else {
		lancia("stop")
	}
	t.presto()
}

// presto: rilegge lo stato fra poco (il motore parte o si ferma)
func (t *tray) presto() {
	go func() {
		for _, d := range []time.Duration{400 * time.Millisecond, 1500 * time.Millisecond, 4 * time.Second} {
			time.Sleep(d)
			select {
			case t.agg <- struct{}{}:
			default:
			}
		}
	}()
}

// inverte un interruttore, dal valore che c'è ora nel file (l'interfaccia
// può averlo cambiato dopo l'ultima lettura)
func (t *tray) inverti(sez, chiave string, serie bool) {
	v := !valoreBool(leggiConfig(fileConfig()), sez, chiave, serie)
	if err := impostaBool(fileConfig(), sez, chiave, v); err != nil {
		fmt.Fprintln(os.Stderr, "corewm-handy-tray:", err)
	}
	select {
	case t.agg <- struct{}{}:
	default:
	}
}

func spunta(b bool) int {
	if b {
		return 2
	}
	return 1
}

func (t *tray) voci(s stato) []*voce {
	sep := func() *voce { return &voce{separa: true, attiva: true} }
	v := []*voce{
		{testo: "Core:handy — " + t.riga(s), icona: t.nomeIcona(s), attiva: false},
		sep(),
		{testo: i18n.T("ui.hd_tray_motore"), attiva: true, spunta: spunta(s.acceso),
			alClic: func() { t.accendi(!t.stato().acceso) }},
	}
	// i gesti attivi
	g := &voce{testo: i18n.T("ui.hd_tray_gesti"), attiva: true}
	for _, x := range gesti {
		if x.id == "" {
			g.figli = append(g.figli, sep())
			continue
		}
		id := x.id
		on := valoreBool(s.conf, "abilitati", id, true)
		g.figli = append(g.figli, &voce{testo: i18n.T(x.chiave), attiva: true, spunta: spunta(on),
			alClic: func() { t.inverti("abilitati", id, true) }})
	}
	v = append(v, g)
	r := &voce{testo: i18n.T("ui.hd_tray_regolazioni"), attiva: true}
	for _, x := range regolazioni {
		k, serie := x.chiave, x.serie
		on := valoreBool(s.conf, "gesti", k, serie)
		r.figli = append(r.figli, &voce{testo: i18n.T(x.testo), attiva: true, spunta: spunta(on),
			alClic: func() { t.inverti("gesti", k, serie) }})
	}
	v = append(v, r, sep())
	for _, x := range []struct{ sez, chiave string }{
		{"status", "ui.hd_sez_stato"}, {"gestures", "ui.hd_sez_gesti"},
		{"tuning", "ui.hd_sez_regolazioni"}, {"calibration", "ui.hd_sez_taratura"},
	} {
		sez := x.sez
		v = append(v, &voce{testo: i18n.T(x.chiave) + "…", attiva: true, alClic: func() { lancia("--section", sez) }})
	}
	v = append(v, sep(),
		&voce{testo: i18n.T("ui.hd_tray_sessione"), attiva: true, spunta: spunta(s.avvio),
			alClic: func() {
				if err := impostaAvvio(!t.stato().avvio, seStesso()); err != nil {
					fmt.Fprintln(os.Stderr, "corewm-handy-tray:", err)
				}
				select {
				case t.agg <- struct{}{}:
				default:
				}
			}},
		&voce{testo: i18n.T("ui.hd_tray_chiudi"), attiva: true, alClic: func() { t.Quit() }},
	)
	return v
}

// aggiorna rilegge lo stato; se è cambiato rifà icona, suggerimento e menu
func (t *tray) aggiorna() {
	s := leggiStato()
	t.mu.Lock()
	prima := t.s
	t.s = s
	primo := t.primo
	t.primo = false
	t.mu.Unlock()
	if !primo && reflect.DeepEqual(prima, s) {
		return
	}
	if primo || t.nomeIcona(prima) != t.nomeIcona(s) {
		t.props.SetMust(sniIface, "IconName", t.nomeIcona(s))
		t.conn.Emit(sniPath, sniIface+".NewIcon")
	}
	if primo || t.riga(prima) != t.riga(s) || prima.ultimo != s.ultimo {
		t.props.SetMust(sniIface, "ToolTip", t.suggerimento(s))
		t.conn.Emit(sniPath, sniIface+".NewToolTip")
	}
	t.menu.imposta(t.voci(s))
}

func (t *tray) registra() {
	err := t.conn.Object(watcher, "/StatusNotifierWatcher").
		Call(watcher+".RegisterStatusNotifierItem", 0, nomeUnico).Err
	if err != nil {
		fmt.Fprintln(os.Stderr, "corewm-handy-tray:", i18n.T("ui.hd_tray_senza_host"))
	}
}

const sniIntrospezione = `<interface name="org.kde.StatusNotifierItem">
  <property name="Category" type="s" access="read"/>
  <property name="Id" type="s" access="read"/>
  <property name="Title" type="s" access="read"/>
  <property name="Status" type="s" access="read"/>
  <property name="WindowId" type="u" access="read"/>
  <property name="IconName" type="s" access="read"/>
  <property name="IconPixmap" type="a(iiay)" access="read"/>
  <property name="IconThemePath" type="s" access="read"/>
  <property name="OverlayIconName" type="s" access="read"/>
  <property name="AttentionIconName" type="s" access="read"/>
  <property name="ToolTip" type="(sa(iiay)ss)" access="read"/>
  <property name="ItemIsMenu" type="b" access="read"/>
  <property name="Menu" type="o" access="read"/>
  <method name="Activate"><arg name="x" type="i" direction="in"/><arg name="y" type="i" direction="in"/></method>
  <method name="SecondaryActivate"><arg name="x" type="i" direction="in"/><arg name="y" type="i" direction="in"/></method>
  <method name="ContextMenu"><arg name="x" type="i" direction="in"/><arg name="y" type="i" direction="in"/></method>
  <method name="Scroll"><arg name="delta" type="i" direction="in"/><arg name="orientation" type="s" direction="in"/></method>
  <signal name="NewTitle"/>
  <signal name="NewIcon"/>
  <signal name="NewAttentionIcon"/>
  <signal name="NewOverlayIcon"/>
  <signal name="NewToolTip"/>
  <signal name="NewStatus"><arg name="status" type="s"/></signal>
</interface>`

// la cartella delle icone: quella installata, o accanto all'eseguibile
func temaIcone() string {
	if d := os.Getenv("COREWM_HANDY_ICONS"); d != "" {
		return d
	}
	// nei pacchetti può esserci quella della macchina che ha compilato
	if fi, err := os.Stat(cartellaIcone); err == nil && fi.IsDir() {
		return cartellaIcone
	}
	return filepath.Join(filepath.Dir(seStesso()), "..", "share", "icons")
}

func avvia() int {
	conn, err := dbus.ConnectSessionBus()
	if err != nil {
		fmt.Fprintln(os.Stderr, "corewm-handy-tray:", err)
		return 1
	}
	defer conn.Close()
	r, err := conn.RequestName(nomeUnico, dbus.NameFlagDoNotQueue)
	if err != nil {
		fmt.Fprintln(os.Stderr, "corewm-handy-tray:", err)
		return 1
	}
	if r != dbus.RequestNameReplyPrimaryOwner {
		return 0 // c'è già
	}
	t := &tray{conn: conn, primo: true, agg: make(chan struct{}, 1), fine: make(chan struct{})}
	t.menu = &menu{conn: conn, path: menuPath}
	t.s = leggiStato()
	iniziale := t.suggerimento(t.s)
	props, err := prop.Export(conn, sniPath, prop.Map{sniIface: {
		"Category":          {Value: "Hardware", Emit: prop.EmitFalse},
		"Id":                {Value: "corewm-handy", Emit: prop.EmitFalse},
		"Title":             {Value: "Core:handy", Emit: prop.EmitFalse},
		"Status":            {Value: "Active", Emit: prop.EmitFalse},
		"WindowId":          {Value: uint32(0), Emit: prop.EmitFalse},
		"IconName":          {Value: t.nomeIcona(t.s), Emit: prop.EmitFalse},
		"IconPixmap":        {Value: []pixmap{}, Emit: prop.EmitFalse},
		"IconThemePath":     {Value: temaIcone(), Emit: prop.EmitFalse},
		"OverlayIconName":   {Value: "", Emit: prop.EmitFalse},
		"AttentionIconName": {Value: "", Emit: prop.EmitFalse},
		"ToolTip":           {Value: iniziale, Emit: prop.EmitFalse},
		"ItemIsMenu":        {Value: false, Emit: prop.EmitFalse},
		"Menu":              {Value: menuPath, Emit: prop.EmitFalse},
	}})
	if err != nil {
		fmt.Fprintln(os.Stderr, "corewm-handy-tray:", err)
		return 1
	}
	t.props = props
	conn.Export(t, sniPath, sniIface)
	conn.ExportMethodTable(map[string]any{"Quit": t.Quit}, "/", nomeUnico)
	if _, err := prop.Export(conn, menuPath, prop.Map{menuIface: {
		"Version":       {Value: uint32(3), Emit: prop.EmitFalse},
		"TextDirection": {Value: "ltr", Emit: prop.EmitFalse},
		"Status":        {Value: "normal", Emit: prop.EmitFalse},
		"IconThemePath": {Value: []string{temaIcone()}, Emit: prop.EmitFalse},
	}}); err != nil {
		fmt.Fprintln(os.Stderr, "corewm-handy-tray:", err)
		return 1
	}
	conn.Export(t.menu, menuPath, menuIface)
	conn.Export(introspect.Introspectable(`<node>`+sniIntrospezione+prop.IntrospectDataString+introspect.IntrospectDataString+`</node>`),
		sniPath, "org.freedesktop.DBus.Introspectable")
	conn.Export(introspect.Introspectable(`<node>`+menuIntrospezione+prop.IntrospectDataString+introspect.IntrospectDataString+`</node>`),
		menuPath, "org.freedesktop.DBus.Introspectable")
	t.aggiorna()

	// la barra (il watcher) che riparte: ci si registra di nuovo
	conn.AddMatchSignal(dbus.WithMatchInterface("org.freedesktop.DBus"), dbus.WithMatchMember("NameOwnerChanged"),
		dbus.WithMatchArg(0, watcher))
	segnali := make(chan *dbus.Signal, 8)
	conn.Signal(segnali)
	t.registra()

	fermo := make(chan os.Signal, 1)
	signal.Notify(fermo, syscall.SIGINT, syscall.SIGTERM)
	// lo stato si guarda ogni 1,5 s: pochi file piccoli, niente ridisegni se
	// non cambia nulla
	tick := time.NewTicker(1500 * time.Millisecond)
	defer tick.Stop()
	for {
		select {
		case <-tick.C:
			t.aggiorna()
		case <-t.agg:
			t.aggiorna()
		case sg := <-segnali:
			if sg != nil && sg.Name == "org.freedesktop.DBus.NameOwnerChanged" && len(sg.Body) == 3 {
				if nuovo, _ := sg.Body[2].(string); nuovo != "" {
					t.registra()
				}
			}
		case <-fermo:
			return 0
		case <-t.fine:
			return 0
		}
	}
}

func main() {
	g, _ := config.Load()
	code := g.Language
	if code == "" {
		code = i18n.FromEnv()
	}
	i18n.Set(code, config.Path("lang"))
	i18n.Activate()

	args := os.Args[1:]
	if len(args) == 0 {
		os.Exit(avvia())
	}
	switch args[0] {
	case "-h", "--help", "help":
		fmt.Println(intestazione())
		fmt.Print(i18n.T("cli.handy_tray_usage"))
	case "-V", "--version", "version":
		fmt.Println(intestazione())
	case "--quit":
		conn, err := dbus.ConnectSessionBus()
		if err == nil {
			conn.Object(nomeUnico, "/").Call(nomeUnico+".Quit", 0)
			conn.Close()
		}
	case "--status":
		if avvioAttivo() {
			fmt.Println("on")
		} else {
			fmt.Println("off")
		}
	case "--autostart":
		if len(args) < 2 || (args[1] != "on" && args[1] != "off") {
			fmt.Fprint(os.Stderr, i18n.T("cli.handy_tray_usage"))
			os.Exit(2)
		}
		if err := impostaAvvio(args[1] == "on", seStesso()); err != nil {
			fmt.Fprintln(os.Stderr, "corewm-handy-tray:", err)
			os.Exit(1)
		}
	default:
		fmt.Fprintln(os.Stderr, "corewm-handy-tray: unknown option "+strconv.Quote(args[0]))
		fmt.Fprint(os.Stderr, i18n.T("cli.handy_tray_usage"))
		os.Exit(2)
	}
}
