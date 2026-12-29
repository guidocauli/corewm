package clip

// Prove che girano ovunque: percorsi temporanei e strumenti finti, più un
// compositore finto che parla data-control.

import (
	"bufio"
	"bytes"
	"encoding/base64"
	"encoding/binary"
	"errors"
	"fmt"
	"io"
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"syscall"
	"testing"
	"time"
)

// il binario di prova fa anche da processo staccato
func TestMain(m *testing.M) {
	if len(os.Args) > 1 && os.Args[1] == "clip" {
		os.Exit(Main(os.Args[2:], "prova", os.Args[0], "clip"))
	}
	os.Exit(m.Run())
}

func TestArgomenti(t *testing.T) {
	for _, p := range []struct {
		riga  string
		vuole opzioni
	}{
		{"", opzioni{via: "auto"}},
		{"-s -t text/html", opzioni{via: "auto", taglia: true, tipo: "text/html"}},
		{"-st text/html", opzioni{via: "auto", taglia: true, tipo: "text/html"}},
		{"-ttext/html", opzioni{via: "auto", tipo: "text/html"}},
		{"--type=image/png foto.png", opzioni{via: "auto", tipo: "image/png", file: "foto.png"}},
		{"--secret", opzioni{via: "auto", segreto: segretoDefault}},
		{"--secret=10 -p", opzioni{via: "auto", segreto: 10 * time.Second, primaria: true}},
		{"--paste --via x11", opzioni{via: "x11", incolla: true}},
		{"-- -strano", opzioni{via: "auto", file: "-strano"}},
		{"-", opzioni{via: "auto", file: "-"}},
	} {
		o, err := leggiArgomenti(strings.Fields(p.riga))
		if err != nil || o != p.vuole {
			t.Errorf("%q: %+v %v", p.riga, o, err)
		}
	}
	for _, r := range []string{"-t", "--type", "--type=", "--bogus", "-x", "--trim=si", "--secret=0", "--secret=boh", "--via fumo",
		"a b", "-o -l", "-o file", "-c --secret"} {
		_, err := leggiArgomenti(strings.Fields(r))
		var u errUso
		if !errors.As(err, &u) {
			t.Errorf("%q accettato: %v", r, err)
		}
	}
}

func TestRiconosci(t *testing.T) {
	for _, p := range [][2]string{
		{"", testoSemplice}, {"ciao però 日本 🎉\n", testoSemplice}, {"\xe8 latin-1", testoSemplice},
		{"\x89PNG\r\n\x1a\nresto", "image/png"}, {"\xff\xd8\xff\xe0", "image/jpeg"}, {"RIFF1234WEBPVP8", "image/webp"},
		{"%PDF-1.7", "application/pdf"}, {"BM non è una bitmap, è solo testo", testoSemplice},
		{"a\x00b", "application/octet-stream"}, {"\xff\x01", "application/octet-stream"},
		{"\n <!DOCTYPE HTML><p>", "text/html"}, {"<html lang=it>", "text/html"}, {"<htmlx>", testoSemplice},
		{"<svg xmlns=''>", "image/svg+xml"}, {"<?xml version='1.0'?>\n<svg>", "image/svg+xml"}, {"<?xml version='1.0'?><a/>", testoSemplice},
		{"<p>un frammento", testoSemplice}, {"\x1b[31mrosso\x1b[0m", testoSemplice},
	} {
		if g := Riconosci([]byte(p[0])); g != p[1] {
			t.Errorf("%q: %s, non %s", p[0], g, p[1])
		}
	}
}

func TestScegliTipo(t *testing.T) {
	v := []string{"text/html", "image/png", "UTF8_STRING", testoSemplice}
	for _, p := range [][2]string{{"", testoSemplice}, {"image/png", "image/png"}, {"image", "image/png"}, {"video/mp4", ""}} {
		if g, _ := scegliTipo(v, p[0]); g != p[1] {
			t.Errorf("%q: %q", p[0], g)
		}
	}
	if g, _ := scegliTipo([]string{"SAVE", "image/png"}, ""); g != "image/png" {
		t.Error(g)
	}
}

func TestSequenza(t *testing.T) {
	b := bytes.Repeat([]byte("però "), 1000)
	v := "\x1b]52;c;" + base64.StdEncoding.EncodeToString(b) + "\a"
	if string(sequenza(b, false, "xterm")) != v {
		t.Error("sequenza")
	}
	// tolti gli involucri di screen, è la stessa
	s := string(sequenza(b, false, "screen.xterm"))
	for _, p := range strings.Split(strings.TrimSuffix(s, "\x1b\\"), "\x1b\\") {
		if len(p) > 766 || !strings.HasPrefix(p, "\x1bP") {
			t.Fatal("pezzo sbagliato")
		}
	}
	if strings.ReplaceAll(strings.ReplaceAll(s, "\x1b\\", ""), "\x1bP", "") != v {
		t.Error("pezzi")
	}
}

func TestStrade(t *testing.T) {
	t.Setenv("TMUX", "")
	for _, p := range []struct{ term, ssh, wl, x, vuole string }{
		{"linux", "", "wayland-1", ":0", "wayland x11 console"}, {"linux", "", "", "", "console"},
		{"linux", "1.2.3.4", "", "", "console"}, {"linux", "1.2.3.4", "", ":10", "x11 console"},
	} {
		t.Setenv("TERM", p.term)
		t.Setenv("SSH_CONNECTION", p.ssh)
		t.Setenv("SSH_TTY", "")
		t.Setenv("WAYLAND_DISPLAY", p.wl)
		t.Setenv("DISPLAY", p.x)
		if g := strings.Join(strade(opzioni{via: "auto"}), " "); g != p.vuole {
			t.Errorf("%+v: %s", p, g)
		}
	}
}

// strumento mette nel PATH un programma finto che registra argomenti e stdin.
func strumento(t *testing.T, nome, corpo string) string {
	d := t.TempDir()
	if err := os.WriteFile(filepath.Join(d, nome), []byte("#!/bin/sh\ncd "+d+"\n"+corpo+"\n"), 0o755); err != nil {
		t.Fatal(err)
	}
	t.Setenv("PATH", d+":/usr/bin:/bin")
	return d
}

// serverX avvia un Xvfb, se c'è.
func serverX(t *testing.T) {
	if _, err := exec.LookPath("Xvfb"); err != nil {
		t.Skip("Xvfb non c'è")
	}
	r, w, _ := os.Pipe()
	c := exec.Command("Xvfb", "-displayfd", "3", "-screen", "0", "100x100x24", "-nolisten", "tcp")
	c.ExtraFiles = []*os.File{w}
	if err := c.Start(); err != nil {
		t.Skip(err)
	}
	w.Close()
	t.Cleanup(func() { _ = c.Process.Kill(); _ = c.Wait() })
	_ = r.SetReadDeadline(time.Now().Add(10 * time.Second))
	n, err := bufio.NewReader(r).ReadString('\n')
	if err != nil {
		t.Skip("Xvfb non parte")
	}
	t.Setenv("DISPLAY", ":"+strings.TrimSpace(n))
	t.Setenv("PATH", t.TempDir())
}

func leggiX(t *testing.T, tipo string, primaria bool) (string, bool) {
	t.Helper()
	x, err := apriX11(primaria)
	if err != nil {
		t.Fatal(err)
	}
	defer x.chiudi()
	var b bytes.Buffer
	c, err := x.ricevi(tipo, &b)
	if err != nil {
		t.Fatal(err)
	}
	return b.String(), c
}

func TestX11(t *testing.T) {
	serverX(t)
	me := []string{os.Args[0], "clip"}
	// vuoto, piccolo, sul confine e a pezzi
	for _, n := range []int{0, 5, pezzo, pezzo + 1, 3*pezzo + 7, 5 << 20} {
		b := bytes.Repeat([]byte("a\x00\xc3\xa8\n"), n/5+1)[:n]
		if err := copiaX11(b, "image/png", opzioni{}, me); err != nil {
			t.Fatal(err)
		}
		if g, c := leggiX(t, "image/png", false); !c || g != string(b) {
			t.Errorf("%d byte: ne arrivano %d (%v)", n, len(g), c)
		}
	}
	if err := copiaX11([]byte("però"), testoSemplice, opzioni{primaria: true}, me); err != nil {
		t.Fatal(err)
	}
	x, err := apriX11(true)
	if err != nil {
		t.Fatal(err)
	}
	if v, _ := x.tipi(); strings.Join(v, " ") != testoSemplice+" text/plain UTF8_STRING STRING TEXT" {
		t.Errorf("%q", v)
	}
	if err := x.svuota(); err != nil {
		t.Error(err)
	}
	x.chiudi()
	if _, c := leggiX(t, "UTF8_STRING", true); c {
		t.Error("la primaria non è vuota")
	}
	if g, _ := leggiX(t, "image/png", false); len(g) != 5<<20 {
		t.Error("gli appunti non dovevano cambiare")
	}
	if err := copiaX11([]byte("pw"), testoSemplice, opzioni{segreto: time.Second}, me); err != nil {
		t.Fatal(err)
	}
	if g, _ := leggiX(t, indizioSegreto, false); g != "secret" {
		t.Errorf("%q", g)
	}
	time.Sleep(1300 * time.Millisecond)
	if _, c := leggiX(t, "UTF8_STRING", false); c {
		t.Error("il segreto c'è ancora")
	}
}

func TestConsole(t *testing.T) {
	d := t.TempDir()
	t.Setenv("XDG_RUNTIME_DIR", d)
	b := []byte("riga\n\x00però\n\n")
	if err := copiaConsole(b, "image/png", false); err != nil {
		t.Fatal(err)
	}
	if tipo, g, err := leggiConsole(false); err != nil || tipo != "image/png" || !bytes.Equal(g, b) {
		t.Errorf("%q %q %v", tipo, g, err)
	}
	if _, _, err := leggiConsole(true); err != errVuoti {
		t.Error(err)
	}
	for p, m := range map[string]os.FileMode{"clipin": 0o700, "clipin/clipboard": 0o600} {
		if i, err := os.Stat(filepath.Join(d, p)); err != nil || i.Mode().Perm() != m {
			t.Errorf("%s: %v %v", p, i.Mode(), err)
		}
	}
	scadiConsole([]byte("altro"), false)
	if _, _, err := leggiConsole(false); err != nil {
		t.Error("tolto il contenuto di un altro")
	}
	scadiConsole(b, false)
	if _, _, err := leggiConsole(false); err != errVuoti {
		t.Error("il segreto c'è ancora")
	}
	// un collegamento al posto della cartella non si segue
	altrove := t.TempDir()
	_ = os.RemoveAll(filepath.Join(d, "clipin"))
	_ = os.Symlink(altrove, filepath.Join(d, "clipin"))
	if c, _ := cartellaConsole(); c == filepath.Join(d, "clipin") {
		t.Error("seguito il collegamento")
	}
}

// --- compositore finto -----------------------------------------------------------

type finto struct {
	t       *testing.T
	dir     string
	gestore string // interfaccia offerta ("" nessuna)
	eventi  chan string
	conn    chan collegato
}

func nuovoFinto(t *testing.T, gestore string) *finto {
	f := &finto{t: t, dir: t.TempDir(), gestore: gestore, eventi: make(chan string, 64), conn: make(chan collegato, 8)}
	l, err := net.Listen("unix", filepath.Join(f.dir, "w"))
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { l.Close() })
	t.Setenv("WAYLAND_DISPLAY", filepath.Join(f.dir, "w"))
	t.Setenv("SSH_CONNECTION", "")
	t.Setenv("SSH_TTY", "")
	t.Setenv("DISPLAY", "")
	go func() {
		for {
			c, err := l.Accept()
			if err != nil {
				return
			}
			go f.servi(c.(*net.UnixConn))
		}
	}()
	return f
}

func evento(c *net.UnixConn, fd []int, ogg uint32, op uint16, arg ...[]byte) {
	w := wl{c: c}
	_ = w.manda(ogg, op, fd, arg...)
}

func (f *finto) servi(c *net.UnixConn) {
	defer c.Close()
	var buf []byte
	ogg2tipo := []string{"display"}
	b := make([]byte, 65536)
	for {
		n, err := c.Read(b)
		if err != nil {
			f.eventi <- "chiuso"
			return
		}
		buf = append(buf, b[:n]...)
		for len(buf) >= 8 {
			ogg, v := binary.NativeEndian.Uint32(buf), binary.NativeEndian.Uint32(buf[4:])
			lung := int(v >> 16)
			if len(buf) < lung {
				break
			}
			a := argomenti(append([]byte(nil), buf[8:lung]...))
			buf = buf[lung:]
			// come i compositori veri: i numeri nuovi sono consecutivi
			crea := func(tipo string) uint32 {
				n := a.num()
				if n != uint32(len(ogg2tipo))+1 {
					evento(c, nil, 1, 0, u32(1), u32(0), stringa(fmt.Sprintf("Invalid new_id: %d.", n)))
				}
				ogg2tipo = append(ogg2tipo, tipo)
				return n
			}
			if ogg == 0 || int(ogg) > len(ogg2tipo) {
				f.eventi <- "oggetto sconosciuto"
				return
			}
			switch fmt.Sprintf("%s/%d", ogg2tipo[ogg-1], uint16(v)) {
			case "display/0":
				evento(c, nil, crea("callback"), 0, u32(0))
			case "display/1":
				n := crea("registro")
				evento(c, nil, n, 0, u32(1), stringa("wl_compositor"), u32(6))
				evento(c, nil, n, 0, u32(7), stringa("wl_seat"), u32(9))
				if f.gestore != "" {
					evento(c, nil, n, 0, u32(9), stringa(f.gestore), u32(1))
				}
			case "registro/0":
				a.num()
				i := a.testo()
				a.num()
				crea(map[bool]string{true: "posto", false: "gestore"}[i == "wl_seat"])
			case "gestore/0":
				crea("sorgente")
			case "gestore/1":
				crea("dispositivo")
			case "sorgente/0":
				f.eventi <- "offre " + a.testo()
			case "dispositivo/0":
				if n := a.num(); n == 0 {
					f.eventi <- "svuota"
				} else {
					f.eventi <- "copia"
					f.conn <- collegato{c, n}
				}
			}
		}
	}
}

// collegato: chi ha gli appunti, e il numero della sua sorgente.
type collegato struct {
	*net.UnixConn
	sorgente uint32
}

func (f *finto) aspetta(cosa string) {
	f.t.Helper()
	fine := time.After(8 * time.Second)
	for {
		select {
		case e := <-f.eventi:
			if e == cosa {
				return
			}
		case <-fine:
			f.t.Fatalf("non è arrivato %q", cosa)
		}
	}
}

func (f *finto) incolla(c collegato, tipo string) []byte {
	r, w, err := os.Pipe()
	if err != nil {
		f.t.Fatal(err)
	}
	evento(c.UnixConn, []int{int(w.Fd())}, c.sorgente, 0, stringa(tipo))
	w.Close()
	defer r.Close()
	_ = r.SetReadDeadline(time.Now().Add(8 * time.Second))
	b, err := io.ReadAll(r)
	if err != nil {
		f.t.Fatal(err)
	}
	return b
}

func TestWayland(t *testing.T) {
	for _, g := range []string{"ext_data_control_manager_v1", "zwlr_data_control_manager_v1"} {
		f := nuovoFinto(t, g)
		b := bytes.Repeat([]byte("riga però\x00\n"), 300000) // 3 MB, più di una pipe
		if err := copiaWayland(b, "image/png", opzioni{}, []string{os.Args[0], "clip"}); err != nil {
			t.Fatal(g, err)
		}
		f.aspetta("offre image/png")
		c := <-f.conn
		// due volte: chi serve gli appunti risponde a tutti
		for range 2 {
			if !bytes.Equal(f.incolla(c, "image/png"), b) {
				t.Fatal("contenuto diverso")
			}
		}
		evento(c.UnixConn, nil, c.sorgente, 1) // cancelled: il processo se ne va
		f.aspetta("chiuso")
	}
}

func TestWaylandSegreto(t *testing.T) {
	strumento(t, "nessuno", "")
	f := nuovoFinto(t, "ext_data_control_manager_v1")
	inizio := time.Now()
	if err := copiaWayland([]byte("pw"), testoSemplice, opzioni{segreto: time.Second}, []string{os.Args[0], "clip"}); err != nil {
		t.Fatal(err)
	}
	f.aspetta("offre " + indizioSegreto)
	c := <-f.conn
	if g := f.incolla(c, indizioSegreto); string(g) != "secret" {
		t.Errorf("%q", g)
	}
	if g := f.incolla(c, "UTF8_STRING"); string(g) != "pw" {
		t.Errorf("%q", g)
	}
	f.aspetta("chiuso")
	if d := time.Since(inizio); d < 900*time.Millisecond || d > 5*time.Second {
		t.Errorf("cancellato dopo %v", d)
	}
}

func TestWaylandSenzaControllo(t *testing.T) {
	nuovoFinto(t, "")
	d := strumento(t, "wl-copy", `echo "$@" > arg; cat > dati`)
	if err := copiaWayland([]byte("x"), "text/html", opzioni{primaria: true}, []string{os.Args[0], "clip"}); err != nil {
		t.Fatal(err)
	}
	if a, _ := os.ReadFile(filepath.Join(d, "arg")); strings.TrimSpace(string(a)) != "--type text/html --primary" {
		t.Errorf("%q", a)
	}
	t.Setenv("PATH", t.TempDir())
	if err := copiaWayland([]byte("x"), "text/html", opzioni{}, []string{os.Args[0], "clip"}); err == nil || !strings.Contains(err.Error(), "wl-copy") {
		t.Errorf("%v", err)
	}
	t.Setenv("WAYLAND_DISPLAY", "/non/esiste")
	if err := copiaWayland(nil, "", opzioni{}, nil); !errors.Is(err, syscall.ENOENT) {
		t.Errorf("%v", err)
	}
}

func TestMessaggiRotti(t *testing.T) {
	for _, m := range [][]byte{{1, 2, 3, 4, 5, 6, 7, 8}, make([]byte, 64)} {
		a, b := coppia(t)
		_, _ = b.Write(m)
		w := &wl{c: a, offerte: map[uint32][]string{}}
		if err := w.leggi(); err == nil {
			t.Errorf("%v accettato", m)
		}
	}
	a := argomenti(append(u32(4000), "corto"...))
	if a.testo() != "" || a.num() != 0 {
		t.Error("letto fuori dal messaggio")
	}
	a = argomenti(u32(0xffffffff))
	if a.testo() != "" {
		t.Error("lunghezza enorme")
	}
}

func coppia(t *testing.T) (*net.UnixConn, *net.UnixConn) {
	p := filepath.Join(t.TempDir(), "s")
	l, err := net.Listen("unix", p)
	if err != nil {
		t.Fatal(err)
	}
	defer l.Close()
	a, err := net.Dial("unix", p)
	if err != nil {
		t.Fatal(err)
	}
	b, err := l.Accept()
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { a.Close(); b.Close() })
	return a.(*net.UnixConn), b.(*net.UnixConn)
}
