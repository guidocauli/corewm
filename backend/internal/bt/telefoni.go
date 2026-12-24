// I telefoni abbinati, da BlueZ su D-Bus: per l'elenco di Core:File, che si
// aggiorna spesso (bluetoothctl, un processo per dispositivo, peserebbe).
//
// Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
package bt

import (
	"context"
	"sort"
	"strings"
	"time"

	"github.com/godbus/dbus/v5"
)

// UUIDLink: il servizio di Core:Link, l'app che offre i file del telefono
// (lo stesso in android/src/…/Servizio.java).
const UUIDLink = "c0de11a4-7e1e-4c0f-9b1e-5f7f1c0a57e1"

// Telefono abbinato
type Telefono struct {
	MAC      string `json:"address"`
	Nome     string `json:"name"`
	Connesso bool   `json:"connected"`
}

const bluez = "org.bluez"

// Telefoni abbinati. Senza BlueZ attivo l'elenco è vuoto: non lo si avvia.
func Telefoni() []Telefono {
	c, err := dbus.SystemBus()
	if err != nil {
		return nil
	}
	ctx, fine := context.WithTimeout(context.Background(), time.Second)
	defer fine()
	var ogg map[dbus.ObjectPath]map[string]map[string]dbus.Variant
	if c.Object(bluez, "/").CallWithContext(ctx, "org.freedesktop.DBus.ObjectManager.GetManagedObjects", dbus.FlagNoAutoStart).Store(&ogg) != nil {
		return nil
	}
	return telefoniDa(ogg)
}

func telefoniDa(ogg map[dbus.ObjectPath]map[string]map[string]dbus.Variant) []Telefono {
	var r []Telefono
	visti := map[string]int{}
	for _, i := range ogg {
		d, ok := i["org.bluez.Device1"]
		if !ok {
			continue
		}
		s := func(k string) string { v, _ := d[k].Value().(string); return v }
		b := func(k string) bool { v, _ := d[k].Value().(bool); return v }
		if !b("Paired") || MACValido(s("Address")) != nil {
			continue
		}
		cl, _ := d["Class"].Value().(uint32)
		uu, _ := d["UUIDs"].Value().([]string)
		// classe maggiore 2: telefoni; i tablet si dicono computer, ma se
		// l'app è stata vista fra i servizi contano lo stesso
		tel := s("Icon") == "phone" || cl>>8&0x1F == 2
		for _, u := range uu {
			tel = tel || strings.EqualFold(u, UUIDLink)
		}
		if !tel {
			continue
		}
		t := Telefono{MAC: strings.ToUpper(s("Address")), Nome: s("Alias"), Connesso: b("Connected")}
		if t.Nome == "" {
			t.Nome = t.MAC
		}
		// lo stesso telefono abbinato a due adattatori
		if k, c := visti[t.MAC]; c {
			r[k].Connesso = r[k].Connesso || t.Connesso
			continue
		}
		visti[t.MAC] = len(r)
		r = append(r, t)
	}
	sort.Slice(r, func(i, j int) bool {
		if r[i].Nome != r[j].Nome {
			return r[i].Nome < r[j].Nome
		}
		return r[i].MAC < r[j].MAC
	})
	return r
}

// SegueConnessioni chiama f con il MAC di ogni dispositivo che si connette,
// finché ancora() è vero (lo si chiede ogni minuto). Senza bus di sistema
// torna subito.
func SegueConnessioni(ancora func() bool, f func(mac string)) error {
	c, err := dbus.ConnectSystemBus()
	if err != nil {
		return err
	}
	defer c.Close()
	if err := c.AddMatchSignal(dbus.WithMatchSender(bluez), dbus.WithMatchInterface("org.freedesktop.DBus.Properties"),
		dbus.WithMatchMember("PropertiesChanged"), dbus.WithMatchArg(0, "org.bluez.Device1")); err != nil {
		return err
	}
	ch := make(chan *dbus.Signal, 32)
	c.Signal(ch)
	t := time.NewTicker(time.Minute)
	defer t.Stop()
	for ancora() {
		select {
		case s, ok := <-ch:
			if !ok {
				return nil
			}
			if m := connessoDa(s); m != "" {
				f(m)
			}
		case <-t.C:
		}
	}
	return nil
}

// connessoDa: il MAC se il segnale dice Connected = true
func connessoDa(s *dbus.Signal) string {
	if len(s.Body) < 2 {
		return ""
	}
	p, _ := s.Body[1].(map[string]dbus.Variant)
	if v, _ := p["Connected"].Value().(bool); !v {
		return ""
	}
	// /org/bluez/hci0/dev_AA_BB_CC_DD_EE_FF
	_, m, ok := strings.Cut(string(s.Path), "/dev_")
	m = strings.ReplaceAll(m, "_", ":")
	if !ok || MACValido(m) != nil {
		return ""
	}
	return strings.ToUpper(m)
}
