// Test di SDP e telefoni — Core:WM — Guido Cauli <guido.cauli@gmail.com>
package bt

import (
	"bytes"
	"encoding/binary"
	"testing"
	"time"

	"github.com/godbus/dbus/v5"
	"golang.org/x/sys/unix"
)

// gli attributi come li manda Android: L2CAP e RFCOMM canale 7, e il secondo
// protocollo (OBEX) da ignorare
var listaSDP = []byte{0x35, 0x13, 0x35, 0x11, 0x09, 0x00, 0x04, 0x35, 0x0C,
	0x35, 0x03, 0x19, 0x01, 0x00, 0x35, 0x05, 0x19, 0x00, 0x03, 0x08, 0x07}

func risposta(n uint16, dati, continua []byte) []byte {
	p := binary.BigEndian.AppendUint16(nil, uint16(len(dati)))
	p = append(p, dati...)
	p = append(p, byte(len(continua)))
	p = append(p, continua...)
	r := binary.BigEndian.AppendUint16([]byte{0x07}, n)
	r = binary.BigEndian.AppendUint16(r, uint16(len(p)))
	return append(r, p...)
}

func TestSDP(t *testing.T) {
	if c := canaleRFCOMM(listaSDP, 0); c != 7 {
		t.Fatalf("canale %d", c)
	}
	if c := canaleRFCOMM([]byte{0x35, 0x00}, 0); c != 0 {
		t.Fatalf("canale %d da un elenco vuoto", c)
	}
	// troncata o rovinata: mai un panico
	for i := range listaSDP {
		canaleRFCOMM(listaSDP[:i], 0)
		for _, x := range []byte{0, 0x36, 0x37, 0xFF} {
			b := bytes.Clone(listaSDP)
			b[i] = x
			canaleRFCOMM(b, 0)
		}
	}
	r := risposta(3, listaSDP, nil)
	for i := range r {
		if _, _, err := rispostaSDP(r[:i], 3); err == nil {
			t.Fatalf("accettata una risposta di %d byte", i)
		}
	}
	// la risposta in due parti, su una coppia di socket
	u, err := uuid16(UUIDLink)
	if err != nil {
		t.Fatal(err)
	}
	f, err := unix.Socketpair(unix.AF_UNIX, unix.SOCK_SEQPACKET, 0)
	if err != nil {
		t.Fatal(err)
	}
	defer unix.Close(f[0])
	defer unix.Close(f[1])
	go func() {
		b := make([]byte, 1000)
		n, _ := unix.Read(f[1], b)
		if !bytes.Contains(b[:n], u) || b[0] != 6 {
			return
		}
		_, _ = unix.Write(f[1], risposta(1, listaSDP[:9], []byte{1, 2}))
		n, _ = unix.Read(f[1], b)
		if !bytes.HasSuffix(b[:n], []byte{2, 1, 2}) {
			return
		}
		_, _ = unix.Write(f[1], risposta(2, listaSDP[9:], nil))
		_, _ = unix.Read(f[1], b)
		_, _ = unix.Write(f[1], risposta(1, []byte{0x35, 0}, nil))
	}()
	fine := time.Now().Add(3 * time.Second)
	if c, err := chiediCanale(f[0], u, fine); c != 7 || err != nil {
		t.Fatal(c, err)
	}
	if _, err := chiediCanale(f[0], u, fine); err != ErrServizio {
		t.Fatal(err)
	}
	if _, err := chiediCanale(f[0], u, time.Now().Add(100*time.Millisecond)); err != unix.ETIMEDOUT {
		t.Fatal(err)
	}
}

func TestTelefoni(t *testing.T) {
	v := dbus.MakeVariant
	dev := func(mac, alias, icona string, classe uint32, abbinato, connesso bool, uuid ...string) map[string]map[string]dbus.Variant {
		return map[string]map[string]dbus.Variant{"org.bluez.Device1": {"Address": v(mac), "Alias": v(alias), "Icon": v(icona), "Class": v(classe), "Paired": v(abbinato), "Connected": v(connesso), "UUIDs": v(uuid)}}
	}
	l := telefoniDa(map[dbus.ObjectPath]map[string]map[string]dbus.Variant{
		"/org/bluez/hci0": {"org.bluez.Adapter1": {}},
		"/a":              dev("AA:BB:CC:DD:EE:01", "Pixel", "phone", 0x5a020c, true, false),
		"/b":              dev("AA:BB:CC:DD:EE:01", "Pixel", "phone", 0x5a020c, true, true),
		"/c":              dev("AA:BB:CC:DD:EE:02", "Cuffie", "audio-headset", 0x240404, true, true),
		"/d":              dev("AA:BB:CC:DD:EE:03", "Altrui", "phone", 0x5a020c, false, false),
		"/e":              dev("AA:BB:CC:DD:EE:04", "Tablet", "computer", 0x1a0110, true, false, UUIDLink),
		"/f":              dev("rotto", "X", "phone", 0, true, false),
	})
	if len(l) != 2 || l[0].Nome != "Pixel" || !l[0].Connesso || l[1].Nome != "Tablet" {
		t.Fatalf("%+v", l)
	}
	s := &dbus.Signal{Path: "/org/bluez/hci0/dev_AA_BB_CC_DD_EE_01", Body: []any{"org.bluez.Device1", map[string]dbus.Variant{"Connected": v(true)}, []string{}}}
	if m := connessoDa(s); m != "AA:BB:CC:DD:EE:01" {
		t.Fatal(m)
	}
	s.Body[1] = map[string]dbus.Variant{"Connected": v(false)}
	if connessoDa(s) != "" || connessoDa(&dbus.Signal{}) != "" {
		t.Fatal("connesso?")
	}
}
