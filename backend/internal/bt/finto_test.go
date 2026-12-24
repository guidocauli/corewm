// Un BlueZ finto su un bus vero (dbus-daemon privato): adattatore, ricerca,
// abbinamenti con tutte le domande dell'agente. Con COREWM_BLUEZ_FINTO=1
// resta in ascolto sul bus di sistema, per provare la shell a mano.
//
// Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
package bt

import (
	"bufio"
	"os"
	"os/exec"
	"strings"
	"sync"
	"testing"
	"time"

	"github.com/godbus/dbus/v5"
)

type bluezFinto struct {
	c        *dbus.Conn
	mu       sync.Mutex
	o        oggetti
	agenti   map[string]dbus.ObjectPath
	default_ string
	chiamate []string
	ricerca  map[string]bool // chi ha una ricerca in corso
	busy     int             // quante volte Pairable è occupata
	effimero bool            // le chiavi non si conservano
}

const hci = dbus.ObjectPath("/org/bluez/hci0")

func dev(mac string) dbus.ObjectPath {
	return hci + dbus.ObjectPath("/dev_"+strings.ReplaceAll(mac, ":", "_"))
}

const (
	macTel   = "AA:BB:CC:DD:EE:01"
	macTast  = "AA:BB:CC:DD:EE:02"
	macVecch = "AA:BB:CC:DD:EE:03"
	macCuff  = "AA:BB:CC:DD:EE:04"
	macNo    = "AA:BB:CC:DD:EE:05"
)

func nuovoDisp(mac, nome, icona string, classe uint32) interfacce {
	v := dbus.MakeVariant
	return interfacce{iDispositivo: {"Address": v(mac), "Alias": v(nome), "Icon": v(icona), "Class": v(classe), "Paired": v(false),
		"Trusted": v(false), "Bonded": v(false), "Connected": v(false), "UUIDs": v([]string{})}}
}

func avviaFinto(c *dbus.Conn) (*bluezFinto, error) {
	v := dbus.MakeVariant
	f := &bluezFinto{c: c, ricerca: map[string]bool{}, agenti: map[string]dbus.ObjectPath{}, o: oggetti{hci: {iAdattatore: {"Address": v("00:1A:7D:DA:71:13"), "Alias": v("guido-pc"),
		"Powered": v(true), "Discoverable": v(false), "Pairable": v(false), "Discovering": v(false), "PowerState": v("on")}}}}
	gia := nuovoDisp(macCuff, "Cuffie Guido", "audio-headset", 0x240404)
	gia[iDispositivo]["Paired"], gia[iDispositivo]["Trusted"], gia[iDispositivo]["Connected"] = v(true), v(true), v(true)
	gia[iBatteria] = map[string]dbus.Variant{"Percentage": v(byte(70))}
	f.o[dev(macCuff)] = gia
	c.ExportMethodTable(map[string]any{"GetManagedObjects": func() (map[dbus.ObjectPath]map[string]map[string]dbus.Variant, *dbus.Error) {
		f.mu.Lock()
		defer f.mu.Unlock()
		r := map[dbus.ObjectPath]map[string]map[string]dbus.Variant{}
		for p, i := range f.o {
			r[p] = map[string]map[string]dbus.Variant{}
			for n, m := range i {
				r[p][n] = map[string]dbus.Variant{}
				for k, x := range m {
					r[p][n][k] = x
				}
			}
		}
		return r, nil
	}}, "/", "org.freedesktop.DBus.ObjectManager")
	c.ExportMethodTable(map[string]any{
		"RegisterAgent": func(s dbus.Sender, p dbus.ObjectPath, cap string) *dbus.Error {
			f.mu.Lock()
			defer f.mu.Unlock()
			if f.agenti[string(s)] != "" {
				return dbus.NewError("org.bluez.Error.AlreadyExists", nil)
			}
			f.agenti[string(s)] = p
			return nil
		},
		"RequestDefaultAgent": func(s dbus.Sender, p dbus.ObjectPath) *dbus.Error {
			f.mu.Lock()
			f.default_ = string(s)
			f.mu.Unlock()
			f.metti(hci, iAdattatore, "Pairable", true) // come adapter_set_io_capability
			return nil
		},
	}, "/org/bluez", iGestore)
	c.ExportMethodTable(map[string]any{
		"StartDiscovery": func(s dbus.Sender) *dbus.Error {
			f.mu.Lock()
			f.ricerca[string(s)] = true
			f.mu.Unlock()
			f.metti(hci, iAdattatore, "Discovering", true)
			f.vicini()
			return nil
		},
		"StopDiscovery": func(s dbus.Sender) *dbus.Error {
			f.mu.Lock()
			c := f.ricerca[string(s)]
			delete(f.ricerca, string(s))
			f.mu.Unlock()
			if !c {
				return dbus.NewError("org.bluez.Error.Failed", []any{"No discovery started"})
			}
			f.metti(hci, iAdattatore, "Discovering", false)
			return nil
		},
		"RemoveDevice": func(p dbus.ObjectPath) *dbus.Error { f.mu.Lock(); delete(f.o, p); f.mu.Unlock(); return nil },
	}, hci, iAdattatore)
	f.proprieta(hci)
	f.esponi(dev(macCuff))
	r, err := c.RequestName(bluez, dbus.NameFlagDoNotQueue)
	if err != nil || r != dbus.RequestNameReplyPrimaryOwner {
		return nil, err
	}
	return f, nil
}

func (f *bluezFinto) vicini() {
	for _, d := range []interfacce{nuovoDisp(macTel, "Pixel di Guido", "phone", 0x5a020c), nuovoDisp(macTast, "Tastiera K380", "input-keyboard", 0x540),
		nuovoDisp(macVecch, "Vivavoce auto", "audio-card", 0x240408), nuovoDisp(macNo, "Rifiuta tutto", "computer", 0x10c)} {
		p := dev(testo(d[iDispositivo], "Address"))
		f.mu.Lock()
		_, c := f.o[p]
		if !c {
			f.o[p] = d
		}
		f.mu.Unlock()
		if !c {
			f.esponi(p)
		}
	}
}

func (f *bluezFinto) metti(p dbus.ObjectPath, i, k string, v any) {
	f.mu.Lock()
	if f.o[p] != nil {
		f.o[p][i][k] = dbus.MakeVariant(v)
	}
	f.mu.Unlock()
	f.c.Emit(p, iProprieta+".PropertiesChanged", i, map[string]dbus.Variant{k: dbus.MakeVariant(v)}, []string{})
}

func (f *bluezFinto) prop(p dbus.ObjectPath, i, k string) bool {
	f.mu.Lock()
	defer f.mu.Unlock()
	return vero(f.o[p][i], k)
}

func (f *bluezFinto) segna(s string) { f.mu.Lock(); f.chiamate = append(f.chiamate, s); f.mu.Unlock() }

func (f *bluezFinto) proprieta(p dbus.ObjectPath) {
	f.c.ExportMethodTable(map[string]any{"Set": func(i, k string, v dbus.Variant) *dbus.Error {
		f.mu.Lock()
		occupata := k == "Pairable" && f.busy > 0
		if occupata {
			f.busy--
		}
		f.mu.Unlock()
		if occupata {
			return dbus.NewError("org.bluez.Error.Busy", nil)
		}
		f.segna("set " + k + "=" + v.String())
		f.metti(p, i, k, v.Value())
		return nil
	}}, p, iProprieta)
}

// agente a cui fare le domande: di chi chiede o quello predefinito
func (f *bluezFinto) agente(s string) dbus.BusObject {
	f.mu.Lock()
	defer f.mu.Unlock()
	if p := f.agenti[s]; p != "" {
		return f.c.Object(s, p)
	}
	if p := f.agenti[f.default_]; p != "" {
		return f.c.Object(f.default_, p)
	}
	return nil
}

func (f *bluezFinto) abbina(s string, p dbus.ObjectPath) *dbus.Error {
	no := dbus.NewError("org.bluez.Error.AuthenticationFailed", []any{"Authentication Failed"})
	a := f.agente(s)
	if a == nil {
		return no
	}
	f.segna("pair pairable=" + map[bool]string{true: "si", false: "no"}[f.prop(hci, iAdattatore, "Pairable")])
	switch p {
	case dev(macTast):
		for n := range uint16(3) {
			if e := a.Call(iAgente+".DisplayPasskey", 0, p, uint32(2913), n).Err; e != nil {
				return no
			}
		}
		time.Sleep(attesaTasti)
	case dev(macVecch):
		var pin string
		if e := a.Call(iAgente+".RequestPinCode", 0, p).Store(&pin); e != nil || pin != "0000" {
			return no
		}
	case dev(macNo):
		time.Sleep(50 * time.Millisecond)
		return dbus.NewError("org.bluez.Error.AuthenticationRejected", []any{"Authentication Rejected"})
	default:
		if e := a.Call(iAgente+".RequestConfirmation", 0, p, uint32(42913)).Err; e != nil {
			return dbus.NewError("org.bluez.Error.AuthenticationCanceled", []any{"Authentication Canceled"})
		}
	}
	f.mu.Lock()
	conservate := !f.effimero
	f.mu.Unlock()
	f.metti(p, iDispositivo, "Bonded", conservate)
	f.metti(p, iDispositivo, "Paired", true)
	return nil
}

var attesaTasti = 300 * time.Millisecond

func (f *bluezFinto) esponi(p dbus.ObjectPath) {
	f.proprieta(p)
	f.c.ExportMethodTable(map[string]any{
		"Pair": func(s dbus.Sender) *dbus.Error { return f.abbina(string(s), p) },
		"Connect": func() *dbus.Error {
			f.segna("connect")
			if p == dev(macVecch) { // BlueZ recente
				return dbus.NewError("org.bluez.Error.BREDR.ProfileUnavailable", []any{"No more profiles to connect to"})
			}
			if p == dev(macCuff) && f.prop(p, iDispositivo, "Connected") {
				return dbus.NewError("org.bluez.Error.Failed", []any{"br-connection-already-connected"})
			}
			if p == dev(macTel) {
				return dbus.NewError("org.bluez.Error.Failed", []any{"br-connection-profile-unavailable"})
			}
			f.metti(p, iDispositivo, "Connected", true)
			return nil
		},
		"Disconnect":    func() *dbus.Error { f.metti(p, iDispositivo, "Connected", false); return nil },
		"CancelPairing": func() *dbus.Error { f.segna("cancelpairing"); return nil },
	}, p, iDispositivo)
}

// busFinto: un dbus-daemon privato che fa da bus di sistema
func busFinto(t *testing.T) {
	t.Helper()
	if _, err := exec.LookPath("dbus-daemon"); err != nil {
		t.Skip("dbus-daemon assente")
	}
	cmd := exec.Command("dbus-daemon", "--session", "--nofork", "--print-address")
	out, _ := cmd.StdoutPipe()
	if err := cmd.Start(); err != nil {
		t.Skip(err)
	}
	t.Cleanup(func() { cmd.Process.Kill(); cmd.Wait() })
	r, err := bufio.NewReader(out).ReadString('\n')
	if err != nil {
		t.Fatal(err)
	}
	t.Setenv("DBUS_SYSTEM_BUS_ADDRESS", strings.TrimSpace(r))
}

func conFinto(t *testing.T) *bluezFinto {
	t.Helper()
	busFinto(t)
	c, err := dbus.ConnectSystemBus()
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { c.Close() })
	f, err := avviaFinto(c)
	if err != nil {
		t.Fatal(err)
	}
	return f
}

// a mano: COREWM_BLUEZ_FINTO=1 go test -run TestFintoVivo -timeout 1h; il
// file /tmp/bluez-entra fa partire un abbinamento chiesto dal telefono
func TestFintoVivo(t *testing.T) {
	if os.Getenv("COREWM_BLUEZ_FINTO") == "" {
		t.Skip("solo a mano")
	}
	attesaTasti = 6 * time.Second
	c, err := dbus.ConnectSystemBus()
	if err != nil {
		t.Fatal(err)
	}
	f, err := avviaFinto(c)
	if err != nil || f == nil {
		t.Fatal("nome occupato", err)
	}
	for {
		time.Sleep(200 * time.Millisecond)
		if os.Remove("/tmp/bluez-entra") == nil {
			f.vicini()
			go f.abbina("", dev(macTel))
		}
	}
}
