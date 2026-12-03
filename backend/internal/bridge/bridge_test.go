// ponte_test.go — Guido Cauli <guido.cauli@gmail.com>

package bridge

import (
	"bytes"
	"encoding/binary"
	"os"
	"os/exec"
	"path/filepath"
	"testing"
	"time"
)

func TestSerialization(t *testing.T) {
	c := (&body{}).s("ciao").u(7)
	for _, o := range []order{binary.LittleEndian, binary.BigEndian} {
		m := &message{order: o, kind: msgError, flag: 1, serial: 42, path: "/a/b",
			iface: "x.y", member: "Z", errMsg: "x.Err", response: 9, dest: ":1.5",
			signature: c.signature, body: c.b}
		r, err := read(bytes.NewReader(m.bytes()))
		if err != nil {
			t.Fatal(err)
		}
		if r.serial != 42 || r.path != "/a/b" || r.iface != "x.y" || r.member != "Z" ||
			r.errMsg != "x.Err" || r.response != 9 || r.dest != ":1.5" || r.signature != "su" ||
			!bytes.Equal(r.body, c.b) || r.flag != 1 || r.kind != msgError {
			t.Fatalf("diverso: %+v", r)
		}
	}
	// stringhe "as"
	b := binary.LittleEndian.AppendUint32(nil, 0)
	b = append(b, (&body{}).s("uno").s("due").b...)
	binary.LittleEndian.PutUint32(b, uint32(len(b)-4))
	if l := (&message{order: binary.LittleEndian, body: b}).strs(); len(l) != 2 || l[1] != "due" {
		t.Fatalf("stringhe: %v", l)
	}
	// intestazione troncata
	if _, err := read(bytes.NewReader([]byte("l\x01\x00\x01"))); err == nil {
		t.Fatal("atteso errore")
	}
}

func startBus(t *testing.T, dir, name string) string {
	t.Helper()
	sock := filepath.Join(dir, name)
	cmd := exec.Command("dbus-daemon", "--session", "--nofork", "--nopidfile", "--address=unix:path="+sock)
	if err := cmd.Start(); err != nil {
		t.Skip("dbus-daemon non avviabile:", err)
	}
	t.Cleanup(func() { cmd.Process.Kill(); cmd.Wait() })
	for i := 0; i < 100; i++ {
		if _, err := os.Stat(sock); err == nil {
			return "unix:path=" + sock
		}
		time.Sleep(20 * time.Millisecond)
	}
	t.Fatal("bus non pronto")
	return ""
}

func TestBridge(t *testing.T) {
	if _, err := exec.LookPath("dbus-daemon"); err != nil {
		t.Skip("manca dbus-daemon")
	}
	dir := t.TempDir()
	usr := startBus(t, dir, "utente")
	tty := startBus(t, dir, "tty")
	const name = "org.example.Prova"

	// servizio finto sul bus dell'utente
	s, err := Open(usr)
	if err != nil {
		t.Fatal(err)
	}
	defer s.Close()
	if _, err := s.bus("RequestName", (&body{}).s(name).u(4)); err != nil {
		t.Fatal(err)
	}
	go func() {
		for m := range s.in {
			if m.kind != msgCall {
				continue
			}
			switch m.member {
			case "Eco":
				_ = s.send(&message{order: m.order, kind: msgReply, response: m.serial,
					dest: m.sender, signature: m.signature, body: m.body}, nil)
			case "Segnala":
				_ = s.send(&message{order: m.order, kind: msgReply, response: m.serial, dest: m.sender}, nil)
				_ = s.send(&message{order: m.order, kind: msgSignal, path: "/p",
					iface: "org.example.Prova", member: "Fatto", signature: m.signature, body: m.body}, nil)
			default:
				_ = s.send(errMsg(m, "org.example.Error.Ignoto", "metodo ignoto"), nil)
			}
		}
	}()

	if _, err := Prepare("org.example.Assente", tty, usr); err != ErrMissing {
		t.Fatalf("atteso ErrAssente, %v", err)
	}
	p, err := Prepare(name, tty, usr)
	if err != nil {
		t.Fatal(err)
	}
	go p.Serve()
	defer p.Close()
	if _, err := Prepare(name, tty, usr); err != ErrBusy {
		t.Fatalf("atteso ErrOccupato, %v", err)
	}

	// client sulla console
	c, err := Open(tty)
	if err != nil {
		t.Fatal(err)
	}
	defer c.Close()
	if _, err := c.bus("AddMatch", (&body{}).s("type='signal',sender='"+name+"'")); err != nil {
		t.Fatal(err)
	}
	arg := (&body{}).s("segreto").u(1234)
	callMsg := func(member string) *message {
		r, err := c.call(&message{order: binary.LittleEndian, kind: msgCall, path: "/p",
			iface: "org.example.Prova", member: member, dest: name, signature: arg.signature, body: arg.b}, 5*time.Second)
		if err != nil {
			t.Fatal(err)
		}
		return r
	}
	r := callMsg("Eco")
	if r.kind != msgReply || r.signature != "su" || !bytes.Equal(r.body, arg.b) {
		t.Fatalf("eco: %+v", r)
	}
	r = callMsg("Boh")
	if r.kind != msgError || r.errMsg != "org.example.Error.Ignoto" {
		t.Fatalf("errore: %+v", r)
	}
	callMsg("Segnala")
	select {
	case m := <-c.in:
		for m != nil && (m.kind != msgSignal || m.member != "Fatto") {
			m = <-c.in
		}
		if m == nil || m.path != "/p" || !bytes.Equal(m.body, arg.b) {
			t.Fatalf("segnale: %+v", m)
		}
	case <-time.After(3 * time.Second):
		t.Fatal("nessun segnale")
	}
}
