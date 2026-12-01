// ponte_test.go — Guido Cauli <guido.cauli@gmail.com>

package ponte

import (
	"bytes"
	"encoding/binary"
	"os"
	"os/exec"
	"path/filepath"
	"testing"
	"time"
)

func TestSerializzazione(t *testing.T) {
	c := (&corpo{}).s("ciao").u(7)
	for _, o := range []ordine{binary.LittleEndian, binary.BigEndian} {
		m := &messaggio{ordine: o, tipo: tipoErrore, flag: 1, serial: 42, path: "/a/b",
			iface: "x.y", membro: "Z", errore: "x.Err", risposta: 9, dest: ":1.5",
			firma: c.firma, corpo: c.b}
		r, err := leggi(bytes.NewReader(m.bytes()))
		if err != nil {
			t.Fatal(err)
		}
		if r.serial != 42 || r.path != "/a/b" || r.iface != "x.y" || r.membro != "Z" ||
			r.errore != "x.Err" || r.risposta != 9 || r.dest != ":1.5" || r.firma != "su" ||
			!bytes.Equal(r.corpo, c.b) || r.flag != 1 || r.tipo != tipoErrore {
			t.Fatalf("diverso: %+v", r)
		}
	}
	// stringhe "as"
	b := binary.LittleEndian.AppendUint32(nil, 0)
	b = append(b, (&corpo{}).s("uno").s("due").b...)
	binary.LittleEndian.PutUint32(b, uint32(len(b)-4))
	if l := (&messaggio{ordine: binary.LittleEndian, corpo: b}).stringhe(); len(l) != 2 || l[1] != "due" {
		t.Fatalf("stringhe: %v", l)
	}
	// intestazione troncata
	if _, err := leggi(bytes.NewReader([]byte("l\x01\x00\x01"))); err == nil {
		t.Fatal("atteso errore")
	}
}

func avviaBus(t *testing.T, dir, nome string) string {
	t.Helper()
	sock := filepath.Join(dir, nome)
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

func TestPonte(t *testing.T) {
	if _, err := exec.LookPath("dbus-daemon"); err != nil {
		t.Skip("manca dbus-daemon")
	}
	dir := t.TempDir()
	ute := avviaBus(t, dir, "utente")
	tty := avviaBus(t, dir, "tty")
	const nome = "org.example.Prova"

	// servizio finto sul bus dell'utente
	s, err := Apri(ute)
	if err != nil {
		t.Fatal(err)
	}
	defer s.Chiudi()
	if _, err := s.bus("RequestName", (&corpo{}).s(nome).u(4)); err != nil {
		t.Fatal(err)
	}
	go func() {
		for m := range s.in {
			if m.tipo != tipoChiamata {
				continue
			}
			switch m.membro {
			case "Eco":
				_ = s.invia(&messaggio{ordine: m.ordine, tipo: tipoRisposta, risposta: m.serial,
					dest: m.mitt, firma: m.firma, corpo: m.corpo}, nil)
			case "Segnala":
				_ = s.invia(&messaggio{ordine: m.ordine, tipo: tipoRisposta, risposta: m.serial, dest: m.mitt}, nil)
				_ = s.invia(&messaggio{ordine: m.ordine, tipo: tipoSegnale, path: "/p",
					iface: "org.example.Prova", membro: "Fatto", firma: m.firma, corpo: m.corpo}, nil)
			default:
				_ = s.invia(errore(m, "org.example.Error.Ignoto", "metodo ignoto"), nil)
			}
		}
	}()

	if _, err := Prepara("org.example.Assente", tty, ute); err != ErrAssente {
		t.Fatalf("atteso ErrAssente, %v", err)
	}
	p, err := Prepara(nome, tty, ute)
	if err != nil {
		t.Fatal(err)
	}
	go p.Servi()
	defer p.Chiudi()
	if _, err := Prepara(nome, tty, ute); err != ErrOccupato {
		t.Fatalf("atteso ErrOccupato, %v", err)
	}

	// client sulla console
	c, err := Apri(tty)
	if err != nil {
		t.Fatal(err)
	}
	defer c.Chiudi()
	if _, err := c.bus("AddMatch", (&corpo{}).s("type='signal',sender='"+nome+"'")); err != nil {
		t.Fatal(err)
	}
	arg := (&corpo{}).s("segreto").u(1234)
	chiamata := func(membro string) *messaggio {
		r, err := c.chiama(&messaggio{ordine: binary.LittleEndian, tipo: tipoChiamata, path: "/p",
			iface: "org.example.Prova", membro: membro, dest: nome, firma: arg.firma, corpo: arg.b}, 5*time.Second)
		if err != nil {
			t.Fatal(err)
		}
		return r
	}
	r := chiamata("Eco")
	if r.tipo != tipoRisposta || r.firma != "su" || !bytes.Equal(r.corpo, arg.b) {
		t.Fatalf("eco: %+v", r)
	}
	r = chiamata("Boh")
	if r.tipo != tipoErrore || r.errore != "org.example.Error.Ignoto" {
		t.Fatalf("errore: %+v", r)
	}
	chiamata("Segnala")
	select {
	case m := <-c.in:
		for m != nil && (m.tipo != tipoSegnale || m.membro != "Fatto") {
			m = <-c.in
		}
		if m == nil || m.path != "/p" || !bytes.Equal(m.corpo, arg.b) {
			t.Fatalf("segnale: %+v", m)
		}
	case <-time.After(3 * time.Second):
		t.Fatal("nessun segnale")
	}
}
