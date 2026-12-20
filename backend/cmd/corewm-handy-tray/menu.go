// corewm-handy-tray — il menu dell'icona (com.canonical.dbusmenu)
// Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Il menu si ricostruisce da capo a ogni cambio di stato (è piccolo): ogni
// ricostruzione alza la revisione e manda LayoutUpdated. Gli id restano
// stabili tra una ricostruzione e l'altra perché seguono l'ordine delle voci,
// che non cambia.

package main

import (
	"strings"
	"sync"

	"github.com/godbus/dbus/v5"
)

const menuIface = "com.canonical.dbusmenu"

// voce del menu: testo, interruttore, separatore o sottomenu
type voce struct {
	id     int32
	testo  string
	icona  string
	attiva bool // false: grigia, non si può scegliere
	spunta int  // 0 nessuna, 1 spenta, 2 accesa (toggle-type checkmark)
	separa bool
	figli  []*voce
	alClic func()
}

// struttura che DBusMenu vuole: (ia{sv}av)
type layout struct {
	ID       int32
	Props    map[string]dbus.Variant
	Children []dbus.Variant
}

type gruppoProps struct {
	ID    int32
	Props map[string]dbus.Variant
}

type evento struct {
	ID        int32
	EventID   string
	Data      dbus.Variant
	Timestamp uint32
}

type menu struct {
	mu        sync.Mutex
	conn      *dbus.Conn
	path      dbus.ObjectPath
	radice    *voce
	perID     map[int32]*voce
	revisione uint32
}

// testo per DBusMenu: il trattino basso segna la scorciatoia, quindi va
// raddoppiato
func etichetta(s string) string { return strings.ReplaceAll(s, "_", "__") }

func (v *voce) props() map[string]dbus.Variant {
	p := map[string]dbus.Variant{}
	if v.separa {
		p["type"] = dbus.MakeVariant("separator")
		return p
	}
	p["label"] = dbus.MakeVariant(etichetta(v.testo))
	if !v.attiva {
		p["enabled"] = dbus.MakeVariant(false)
	}
	if v.icona != "" {
		p["icon-name"] = dbus.MakeVariant(v.icona)
	}
	if v.spunta > 0 {
		p["toggle-type"] = dbus.MakeVariant("checkmark")
		stato := int32(0)
		if v.spunta == 2 {
			stato = 1
		}
		p["toggle-state"] = dbus.MakeVariant(stato)
	}
	if len(v.figli) > 0 {
		p["children-display"] = dbus.MakeVariant("submenu")
	}
	return p
}

// filtra le proprietà chieste (vuoto: tutte)
func scegli(p map[string]dbus.Variant, nomi []string) map[string]dbus.Variant {
	if len(nomi) == 0 {
		return p
	}
	r := map[string]dbus.Variant{}
	for _, n := range nomi {
		if x, ok := p[n]; ok {
			r[n] = x
		}
	}
	return r
}

func (v *voce) layout(prof int32, nomi []string) layout {
	l := layout{ID: v.id, Props: scegli(v.props(), nomi), Children: []dbus.Variant{}}
	if v.id == 0 {
		l.Props = map[string]dbus.Variant{"children-display": dbus.MakeVariant("submenu")}
	}
	if prof == 0 {
		return l
	}
	for _, f := range v.figli {
		l.Children = append(l.Children, dbus.MakeVariant(f.layout(prof-1, nomi)))
	}
	return l
}

// imposta sostituisce l'albero: id nell'ordine delle voci, 0 la radice
func (m *menu) imposta(figli []*voce) {
	m.mu.Lock()
	radice := &voce{id: 0, attiva: true, figli: figli}
	perID := map[int32]*voce{0: radice}
	var n int32
	var numera func(v *voce)
	numera = func(v *voce) {
		for _, f := range v.figli {
			n++
			f.id = n
			perID[n] = f
			numera(f)
		}
	}
	numera(radice)
	m.radice, m.perID = radice, perID
	m.revisione++
	rev := m.revisione
	m.mu.Unlock()
	if m.conn != nil {
		m.conn.Emit(m.path, menuIface+".LayoutUpdated", rev, int32(0))
	}
}

func (m *menu) GetLayout(parentID int32, recursionDepth int32, propertyNames []string) (uint32, layout, *dbus.Error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	v, ok := m.perID[parentID]
	if !ok {
		return 0, layout{}, dbus.MakeFailedError(errNoItem)
	}
	if recursionDepth < 0 {
		recursionDepth = 1 << 20
	}
	return m.revisione, v.layout(recursionDepth, propertyNames), nil
}

func (m *menu) GetGroupProperties(ids []int32, propertyNames []string) ([]gruppoProps, *dbus.Error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	r := []gruppoProps{}
	if len(ids) == 0 {
		for id := range m.perID {
			ids = append(ids, id)
		}
	}
	for _, id := range ids {
		if v, ok := m.perID[id]; ok && id != 0 {
			r = append(r, gruppoProps{ID: id, Props: scegli(v.props(), propertyNames)})
		}
	}
	return r, nil
}

func (m *menu) GetProperty(id int32, name string) (dbus.Variant, *dbus.Error) {
	m.mu.Lock()
	defer m.mu.Unlock()
	v, ok := m.perID[id]
	if !ok {
		return dbus.MakeVariant(""), dbus.MakeFailedError(errNoItem)
	}
	p, ok := v.props()[name]
	if !ok {
		return dbus.MakeVariant(""), dbus.MakeFailedError(errNoProp)
	}
	return p, nil
}

// evento: un clic su una voce (le altre notifiche, opened/closed/hovered,
// non servono)
func (m *menu) evento(id int32, tipo string) bool {
	m.mu.Lock()
	v, ok := m.perID[id]
	m.mu.Unlock()
	if !ok {
		return false
	}
	if tipo == "clicked" && v.attiva && v.alClic != nil {
		go v.alClic()
	}
	return true
}

func (m *menu) Event(id int32, eventID string, data dbus.Variant, timestamp uint32) *dbus.Error {
	if !m.evento(id, eventID) {
		return dbus.MakeFailedError(errNoItem)
	}
	return nil
}

func (m *menu) EventGroup(eventi []evento) ([]int32, *dbus.Error) {
	errori := []int32{}
	for _, e := range eventi {
		if !m.evento(e.ID, e.EventID) {
			errori = append(errori, e.ID)
		}
	}
	return errori, nil
}

func (m *menu) AboutToShow(id int32) (bool, *dbus.Error) { return false, nil }

func (m *menu) AboutToShowGroup(ids []int32) ([]int32, []int32, *dbus.Error) {
	return []int32{}, []int32{}, nil
}

const menuIntrospezione = `<interface name="com.canonical.dbusmenu">
  <property name="Version" type="u" access="read"/>
  <property name="TextDirection" type="s" access="read"/>
  <property name="Status" type="s" access="read"/>
  <property name="IconThemePath" type="as" access="read"/>
  <method name="GetLayout">
    <arg type="i" name="parentId" direction="in"/>
    <arg type="i" name="recursionDepth" direction="in"/>
    <arg type="as" name="propertyNames" direction="in"/>
    <arg type="u" name="revision" direction="out"/>
    <arg type="(ia{sv}av)" name="layout" direction="out"/>
  </method>
  <method name="GetGroupProperties">
    <arg type="ai" name="ids" direction="in"/>
    <arg type="as" name="propertyNames" direction="in"/>
    <arg type="a(ia{sv})" name="properties" direction="out"/>
  </method>
  <method name="GetProperty">
    <arg type="i" name="id" direction="in"/>
    <arg type="s" name="name" direction="in"/>
    <arg type="v" name="value" direction="out"/>
  </method>
  <method name="Event">
    <arg type="i" name="id" direction="in"/>
    <arg type="s" name="eventId" direction="in"/>
    <arg type="v" name="data" direction="in"/>
    <arg type="u" name="timestamp" direction="in"/>
  </method>
  <method name="EventGroup">
    <arg type="a(isvu)" name="events" direction="in"/>
    <arg type="ai" name="idErrors" direction="out"/>
  </method>
  <method name="AboutToShow">
    <arg type="i" name="id" direction="in"/>
    <arg type="b" name="needUpdate" direction="out"/>
  </method>
  <method name="AboutToShowGroup">
    <arg type="ai" name="ids" direction="in"/>
    <arg type="ai" name="updatesNeeded" direction="out"/>
    <arg type="ai" name="idErrors" direction="out"/>
  </method>
  <signal name="ItemsPropertiesUpdated">
    <arg type="a(ia{sv})" name="updatedProps"/>
    <arg type="a(ias)" name="removedProps"/>
  </signal>
  <signal name="LayoutUpdated">
    <arg type="u" name="revision"/>
    <arg type="i" name="parent"/>
  </signal>
  <signal name="ItemActivationRequested">
    <arg type="i" name="id"/>
    <arg type="u" name="timestamp"/>
  </signal>
</interface>`
