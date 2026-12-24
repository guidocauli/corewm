// Test dei telefoni via Bluetooth — Core:File — Guido Cauli <guido.cauli@gmail.com>
//
// Con COREWM_CORELINK=CARTELLA_DELLE_CLASSI si monta davvero il server Java di
// Core:Link (android/) con sshfs, su una coppia di socket al posto del Bluetooth.

package fm

import (
	"bytes"
	"encoding/binary"
	"image"
	"image/color"
	"image/jpeg"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"testing"
	"time"

	"golang.org/x/sys/unix"

	"corewm/internal/bt"
)

func conTelefoniFinti(t *testing.T, l ...bt.Telefono) string {
	t.Helper()
	v := telefoniAbbinati
	telefoniAbbinati = func() []bt.Telefono { return l }
	t.Cleanup(func() { telefoniAbbinati = v })
	d := t.TempDir()
	t.Setenv("XDG_RUNTIME_DIR", d)
	t.Setenv("XDG_CACHE_HOME", filepath.Join(d, "cache"))
	return filepath.Join(d, "mounts.toml")
}

func TestTelefoniNellElenco(t *testing.T) {
	f := conTelefoniFinti(t, bt.Telefono{MAC: "AA:BB:CC:DD:EE:01", Nome: "Guido's Pixel 9 / casa", Connesso: true},
		bt.Telefono{MAC: "AA:BB:CC:DD:EE:02", Nome: "📱"}, bt.Telefono{MAC: "AA:BB:CC:DD:EE:03", Nome: "Tablet"}, bt.Telefono{MAC: "AA:BB:CC:DD:EE:04", Nome: "Tablet"})
	l, err := conTelefoni(f)
	if err != nil || len(l) != 4 || l[0].Name != "Guido s Pixel 9 casa" || l[1].Name != "Android DDEE02" || l[3].Name != "Tablet EE04" {
		t.Fatalf("%v %+v", err, l)
	}
	for _, m := range l {
		if err := m.Validate(); err != nil {
			t.Errorf("%+v: %v", m, err)
		}
	}
	// salvato con un altro nome: una volta sola
	s := l[2]
	s.Name, s.Auto = "Il tablet", "login"
	if err := s.Validate(); err != nil {
		t.Fatal(err)
	}
	if err := SaveMounts(f, []NetMount{s}); err != nil {
		t.Fatal(err)
	}
	if l, _ = conTelefoni(f); len(l) != 4 || l[0].Name != "Il tablet" || !TelefoniDaRicollegare(f) {
		t.Fatalf("%+v", l)
	}
	if m, err := TrovaMontaggio(f, "Android DDEE02"); err != nil || m.Address != "AA:BB:CC:DD:EE:02" || m.gvfs() {
		t.Fatal(m, err)
	}
	// nella barra solo quello connesso
	v, err := Volumi(f)
	if err != nil {
		t.Fatal(err)
	}
	n := 0
	for _, x := range v {
		if x.FS == "phone" {
			n++
			if x.Salvato != "Guido s Pixel 9 casa" || x.Montato || x.Tipo != "network" {
				t.Errorf("%+v", x)
			}
		}
	}
	if n != 1 {
		t.Fatalf("%d telefoni nella barra", n)
	}
	for _, m := range []NetMount{{Name: "x", Type: "phone", Address: "host"}, {Name: "x", Type: "phone", Address: "AA:BB:CC:DD:EE:01", Auto: "boot"}} {
		if m.Validate() == nil {
			t.Errorf("accettato %+v", m)
		}
	}
	// app chiusa sul telefono: lo si dice, e non resta la cartella
	va := apriTelefono
	defer func() { apriTelefono = va }()
	apriTelefono = func(string) (*os.File, error) { return nil, bt.ErrServizio }
	if _, err := l[1].DoMount(""); err == nil || !strings.Contains(err.Error(), "Core:Link") {
		t.Fatal(err)
	}
	if _, err := os.Stat(MountPoint(l[1].Name)); err == nil {
		t.Fatal("resta la cartella del montaggio")
	}
}

func TestLento(t *testing.T) {
	m := "tmpfs /tmp tmpfs rw 0 0\ncorelink-AABB:/ /run/user/0/corewm/mounts/Il\\040mio fuse.sshfs rw 0 0\n"
	if !lentoIn(m, "/run/user/0/corewm/mounts/Il mio/DCIM/a.jpg") || lentoIn(m, "/run/user/0/corewm/mounts/Il miox") || lentoIn(m, "/tmp/a") {
		t.Fatal("volume lento riconosciuto male")
	}
}

// una foto con la sua miniatura EXIF e l'orientamento
func fotoEXIF(t *testing.T, orient int) []byte {
	t.Helper()
	fai := func(w, h int) []byte {
		m := image.NewRGBA(image.Rect(0, 0, w, h))
		for y := range h {
			for x := range w {
				c := color.RGBA{0, 0, 255, 255}
				if x < w/2 {
					c = color.RGBA{255, 0, 0, 255}
				}
				m.Set(x, y, c)
			}
		}
		var b bytes.Buffer
		if err := jpeg.Encode(&b, m, nil); err != nil {
			t.Fatal(err)
		}
		return b.Bytes()
	}
	mini, foto := fai(160, 120), fai(800, 600)
	le := binary.LittleEndian
	x := []byte("II*\x00\x08\x00\x00\x00")
	campo := func(tag, tipo uint16, v uint32) {
		x = le.AppendUint16(x, tag)
		x = le.AppendUint16(x, tipo)
		x = le.AppendUint32(x, 1)
		x = le.AppendUint32(x, v)
	}
	x = le.AppendUint16(x, 1)
	campo(0x0112, 3, uint32(orient))
	x = le.AppendUint32(x, 26)
	x = le.AppendUint16(x, 2)
	campo(0x0201, 4, 56)
	campo(0x0202, 4, uint32(len(mini)))
	x = le.AppendUint32(x, 0)
	x = append(x, mini...)
	x = append([]byte("Exif\x00\x00"), x...)
	r := []byte{0xFF, 0xD8, 0xFF, 0xE1}
	r = binary.BigEndian.AppendUint16(r, uint16(len(x)+2))
	return append(append(r, x...), foto[2:]...)
}

func TestMiniaturaEXIF(t *testing.T) {
	f := fotoEXIF(t, 6)
	j, o := miniaturaEXIF(f)
	if o != 6 || len(j) == 0 {
		t.Fatal(o, len(j))
	}
	c, err := jpeg.DecodeConfig(bytes.NewReader(j))
	if err != nil || c.Width != 160 {
		t.Fatal(c, err)
	}
	// rovinate: mai un panico
	for i := range 700 {
		miniaturaEXIF(f[:i])
		b := bytes.Clone(f)
		b[i] ^= 0xFF
		miniaturaEXIF(b)
	}
	// girata di 90° in senso orario: il rosso, a sinistra, va in alto
	conTelefoniFinti(t)
	p := filepath.Join(t.TempDir(), "a.jpg")
	if err := os.WriteFile(p, f, 0o600); err != nil {
		t.Fatal(err)
	}
	out, err := MakeThumb(p, 128)
	if err != nil {
		t.Fatal(err)
	}
	g, _ := os.Open(out)
	defer g.Close()
	m, _, err := image.Decode(g)
	if err != nil || m.Bounds().Dx() != 96 || m.Bounds().Dy() != 128 {
		t.Fatal(m.Bounds(), err)
	}
	if r, _, b, _ := m.At(48, 10).RGBA(); r < b {
		t.Fatal("non è girata")
	}
}

func TestTelefonoVero(t *testing.T) {
	cl := os.Getenv("COREWM_CORELINK")
	if cl == "" {
		t.Skip("COREWM_CORELINK non impostata")
	}
	f := conTelefoniFinti(t, bt.Telefono{MAC: "AA:BB:CC:DD:EE:01", Nome: "Pixel", Connesso: true})
	tel := t.TempDir()
	for n, b := range map[string][]byte{"DCIM/foto.jpg": fotoEXIF(t, 1), "DCIM/senza.png": []byte("\x89PNG"), "nota.txt": []byte("ciao\n")} {
		p := filepath.Join(tel, n)
		_ = os.MkdirAll(filepath.Dir(p), 0o700)
		if err := os.WriteFile(p, b, 0o600); err != nil {
			t.Fatal(err)
		}
	}
	var java *exec.Cmd
	va, vc := apriTelefono, attesaConferma
	defer func() { apriTelefono, attesaConferma = va, vc }()
	apriTelefono = func(string) (*os.File, error) {
		s, err := unix.Socketpair(unix.AF_UNIX, unix.SOCK_STREAM|unix.SOCK_CLOEXEC, 0)
		if err != nil {
			return nil, err
		}
		b := os.NewFile(uintptr(s[1]), "telefono")
		defer b.Close()
		java = exec.Command("java", "-cp", cl, "it.guidocauli.corelink.ProvaServer", tel)
		java.Stdin, java.Stdout = b, b
		return os.NewFile(uintptr(s[0]), "canale"), java.Start()
	}
	m, err := TrovaMontaggio(f, "Pixel")
	if err != nil {
		t.Fatal(err)
	}
	p, err := m.DoMount("")
	if err != nil {
		t.Fatal(err)
	}
	if b, err := os.ReadFile(p + "/nota.txt"); err != nil || string(b) != "ciao\n" {
		t.Fatal(string(b), err)
	}
	if !Lento(p+"/DCIM/foto.jpg") || Lento(tel) {
		t.Fatal("volume non riconosciuto come lento")
	}
	if _, err := MakeThumb(p+"/DCIM/foto.jpg", 128); err != nil {
		t.Fatal(err)
	}
	if _, err := MakeThumb(p+"/DCIM/senza.png", 128); err == nil {
		t.Fatal("letta un'immagine intera")
	}
	v, _ := Volumi(f)
	su := false
	for _, x := range v {
		su = su || x.FS == "phone" && x.Montato && x.Punto == p && x.Totale > 0
	}
	if !su {
		t.Fatalf("%+v", v)
	}
	if err := m.Scollega(f); err != nil {
		t.Fatal(err)
	}
	if err := java.Wait(); err != nil {
		t.Fatal(err)
	}
	// Core:File sta leggendo la cartella: si smonta lo stesso, e il
	// collegamento si chiude con l'ultima lettura
	if p, err = m.DoMount(""); err != nil {
		t.Fatal(err)
	}
	letta, err := os.Open(p + "/DCIM")
	if err != nil {
		t.Fatal(err)
	}
	if err := m.Scollega(f); err != nil || mounted(p) {
		t.Fatal("occupato da noi, e non si smonta:", err)
	}
	letta.Close()
	if err := java.Wait(); err != nil {
		t.Fatal(err)
	}
	// un altro programma, o una scrittura: no
	if p, err = m.DoMount(""); err != nil {
		t.Fatal(err)
	}
	s := exec.Command("sleep", "30")
	s.Dir = p
	if err := s.Start(); err != nil {
		t.Fatal(err)
	}
	if err := m.Scollega(f); err == nil || !strings.Contains(err.Error(), "sleep") {
		t.Fatal("occupato da sleep:", err)
	}
	_ = s.Process.Kill()
	_ = s.Wait()
	w, err := os.Create(p + "/nuovo")
	if err != nil {
		t.Fatal(err)
	}
	if err := m.Scollega(f); err == nil {
		t.Fatal("smontato durante una scrittura")
	}
	w.Close()
	if err := m.Scollega(f); err != nil {
		t.Fatal(err)
	}
	_ = java.Wait()
	// di nuovo, e poi il telefono si allontana: il volume si smonta da sé
	if p, err = m.DoMount(""); err != nil {
		t.Fatal(err)
	}
	_ = java.Process.Kill()
	_ = java.Wait()
	for i := 0; i < 50 && mounted(p); i++ {
		time.Sleep(100 * time.Millisecond)
	}
	if mounted(p) {
		_ = m.DoUnmount()
		t.Fatal("resta montato senza telefono")
	}
	// nessuno conferma sul telefono; chi rifiuta
	attesaConferma = 700 * time.Millisecond
	muto := func(chiudi bool) func(string) (*os.File, error) {
		return func(string) (*os.File, error) {
			s, err := unix.Socketpair(unix.AF_UNIX, unix.SOCK_STREAM|unix.SOCK_CLOEXEC, 0)
			if err != nil {
				return nil, err
			}
			if chiudi {
				unix.Close(s[1])
			} else {
				t.Cleanup(func() { unix.Close(s[1]) })
			}
			return os.NewFile(uintptr(s[0]), "canale"), nil
		}
	}
	apriTelefono = muto(false)
	if _, err = m.DoMount(""); err == nil || !strings.Contains(err.Error(), "no confirmation") {
		t.Fatal(err)
	}
	apriTelefono = muto(true)
	if _, err = m.DoMount(""); err == nil || !strings.Contains(err.Error(), "refused") {
		t.Fatal(err)
	}
}

// l'inizio letto basta sempre alla miniatura, anche con altri segmenti prima
// dell'EXIF, e non va oltre il suo segmento
func TestInizioSoloEXIF(t *testing.T) {
	seg := func(m byte, d string) string {
		n := len(d) + 2
		return string([]byte{0xFF, m, byte(n >> 8), byte(n)}) + d
	}
	coda := strings.Repeat("x", 200000)
	esif := seg(0xE1, "Exif\x00\x00"+strings.Repeat("e", 40000))
	for _, c := range []struct {
		dentro string
		lungo  int
	}{
		{"\xFF\xD8" + esif + coda, 2 + len(esif)},
		{"\xFF\xD8" + seg(0xE0, "JFIF") + esif + coda, 2 + 8 + len(esif)},
		{"\xFF\xD8" + seg(0xDB, "q") + coda, 4096},
		{"\xFF\xD8" + esif[:30000], 30002},
		{"corto", 5},
		{"", 0},
		{"\xFF\xD8\xFF\xE1", 4},
		{coda, 4096},
	} {
		p := filepath.Join(t.TempDir(), "f")
		if err := os.WriteFile(p, []byte(c.dentro), 0o600); err != nil {
			t.Fatal(err)
		}
		b, err := inizio(p)
		if err != nil || len(b) != c.lungo || string(b) != c.dentro[:c.lungo] {
			t.Errorf("letti %d di %d: %v", len(b), c.lungo, err)
		}
	}
}

// la coda delle miniature: prima le ultime chieste, e si ferma per cartella
func TestCodaLenta(t *testing.T) {
	d := t.TempDir()
	var mu sync.Mutex
	visti := map[string]int{}
	c := &codaLenta{manda: func(_ int, p, _ string) { mu.Lock(); visti[p]++; mu.Unlock() }}
	var a, b []string
	for i := range 40 {
		a = append(a, filepath.Join(d, "a", strconv.Itoa(i)))
		b = append(b, filepath.Join(d, "b", strconv.Itoa(i)))
	}
	c.metti(1, a, 128)
	c.metti(2, b, 128)
	c.ferma(filepath.Join(d, "a"), false)
	c.metti(3, a[:3], 128)
	c.ferma(d, true)
	for i := 0; ; i++ {
		c.mu.Lock()
		fine := c.attivi == 0 && len(c.pila) == 0
		c.mu.Unlock()
		if fine {
			break
		}
		if i > 200 {
			t.Fatal("la coda non finisce")
		}
		time.Sleep(10 * time.Millisecond)
	}
	mu.Lock()
	defer mu.Unlock()
	// ognuna ha una risposta, fatta o lasciata perdere
	for i, p := range append(a, b...) {
		if n := visti[p]; n != 1 && !(i < 3 && n == 2) {
			t.Errorf("%s: %d risposte", p, n)
		}
	}
}

func TestLetturaDiServizio(t *testing.T) {
	d := t.TempDir()
	p := filepath.Join(d, "f")
	if err := os.WriteFile(p, make([]byte, 1<<20), 0o600); err != nil {
		t.Fatal(err)
	}
	if soloCoreFile(d) {
		t.Error("libero, ma risulta occupato da noi")
	}
	dir, _ := os.Open(d)
	defer dir.Close()
	f, _ := os.Open(p)
	defer f.Close()
	_, _ = f.Read(make([]byte, 60000))
	if !soloCoreFile(d) {
		t.Error("cartella e inizio di un file: letture di servizio")
	}
	_, _ = f.Seek(500000, 0)
	if soloCoreFile(d) {
		t.Error("copia in corso, ma non conta")
	}
	_, _ = f.Seek(0, 0)
	w, _ := os.OpenFile(p, os.O_WRONLY, 0)
	defer w.Close()
	if soloCoreFile(d) {
		t.Error("scrittura in corso, ma non conta")
	}
}
