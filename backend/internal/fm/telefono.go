// telefono.go — Core:File, Guido Cauli <guido.cauli@gmail.com>
//
// I file di un telefono Android via Bluetooth. L'app Core:Link sul telefono
// offre un server SFTP su un canale RFCOMM (cifrato dall'abbinamento); qui
// il canale si apre e si passa a sshfs -o passive, che lo monta come ogni
// altra cartella: nessun ssh, nessuna rete.
//
// I telefoni abbinati compaiono da soli fra i volumi, anche se non salvati;
// salvarli serve a ricollegarli da soli quando il telefono si connette.

package fm

import (
	"bytes"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"regexp"
	"strings"
	"sync"
	"syscall"
	"time"

	"golang.org/x/sys/unix"

	"corewm/internal/bt"
	"corewm/internal/i18n"
)

// l'inizio della sorgente del montaggio in /proc/self/mounts: dice che il
// volume è un telefono via Bluetooth
const fontePhone = "corelink-"

// nei test se ne mettono di finti
var (
	telefoniAbbinati = bt.Telefoni
	apriTelefono     = func(mac string) (*os.File, error) { return bt.ApriServizio(mac, bt.UUIDLink, 20*time.Second) }
	// quanto si aspetta che chi ha il telefono in mano confermi
	attesaConferma = 75 * time.Second
)

// come sshfs dice che dall'altra parte hanno chiuso
var canaleChiuso = regexp.MustCompile(`(?i)has disconnected|reset by peer|broken pipe|connection (abort|timed)|not connected`)

var nonNome = regexp.MustCompile(`[^\p{L}\p{N} ._@-]+`)

// nomeTelefono: il nome del telefono come nome di un montaggio
func nomeTelefono(t bt.Telefono) string {
	n := strings.TrimLeft(strings.TrimSpace(nonNome.ReplaceAllString(t.Nome, " ")), " ._@-")
	n = strings.Join(strings.Fields(n), " ")
	if r := []rune(n); len(r) > 60 {
		n = strings.TrimSpace(string(r[:60]))
	}
	if !mountName.MatchString(n) {
		n = "Android " + strings.ReplaceAll(t.MAC[9:], ":", "")
	}
	return n
}

// telefoniNuovi: i telefoni abbinati che non sono fra i montaggi salvati
func telefoniNuovi(salvati []NetMount) []NetMount {
	noti, nomi := map[string]bool{}, map[string]bool{}
	for _, m := range salvati {
		nomi[m.Name] = true
		if m.Type == "phone" {
			noti[strings.ToUpper(m.Address)] = true
		}
	}
	var r []NetMount
	for _, t := range telefoniAbbinati() {
		if noti[t.MAC] {
			continue
		}
		n := nomeTelefono(t)
		if nomi[n] {
			n += " " + strings.ReplaceAll(t.MAC[12:], ":", "")
		}
		nomi[n] = true
		r = append(r, NetMount{Name: n, Type: "phone", Address: t.MAC})
	}
	return r
}

// conTelefoni: i montaggi salvati e i telefoni abbinati
func conTelefoni(file string) ([]NetMount, error) {
	l, err := LoadMounts(file)
	if err != nil {
		return nil, err
	}
	return append(l, telefoniNuovi(l)...), nil
}

// telefoniConnessi: i MAC dei telefoni connessi adesso
func telefoniConnessi() map[string]bool {
	r := map[string]bool{}
	for _, t := range telefoniAbbinati() {
		r[t.MAC] = t.Connesso
	}
	return r
}

func (m NetMount) montaTelefono() (string, error) {
	point := MountPoint(m.Name)
	if _, err := exec.LookPath("sshfs"); err != nil {
		return "", i18n.Errorf("sshfs is not installed (package sshfs)")
	}
	// uno alla volta: la connessione aspetta la conferma sul telefono
	blocco := BloccoUnico("corewm-phone-" + strings.ReplaceAll(m.Address, ":", "") + ".lock")
	if blocco == nil {
		return "", i18n.Errorf("connection to %s already in progress: confirm on the phone", m.Name)
	}
	defer blocco.Close()
	if mounted(point) {
		return point, nil
	}
	if err := os.MkdirAll(point, 0o700); err != nil {
		return "", err
	}
	fatto := false
	defer func() {
		if !fatto {
			_ = os.Remove(point)
		}
	}()
	canale, err := apriTelefono(m.Address)
	if errors.Is(err, bt.ErrServizio) {
		return "", i18n.Errorf("%s does not offer its files: open Core:Link on the phone and press Start", m.Name)
	}
	if err != nil {
		return "", err
	}
	defer canale.Close()
	log, err := os.CreateTemp("", "corewm-phone-*.log")
	if err != nil {
		return "", err
	}
	defer os.Remove(log.Name())
	defer log.Close()
	// in primo piano: andando in sottofondo sshfs chiuderebbe proprio stdin e
	// stdout. Resta vivo da solo, in una sua sessione, finché dura il canale;
	// caduto quello esce e il volume si smonta. Le informazioni sui file si
	// tengono a lungo: ogni domanda al telefono costa decine di millisecondi.
	c := exec.Command("sshfs", "-f", fontePhone+strings.ReplaceAll(strings.ToUpper(m.Address), ":", "")+":"+m.radiceTelefono(), point, "-o",
		fmt.Sprintf("passive,uid=%d,gid=%d,max_conns=1,dcache_timeout=30,entry_timeout=20,attr_timeout=20,negative_timeout=5", os.Getuid(), os.Getgid()))
	c.Stdin, c.Stdout, c.Stderr = canale, canale, log
	c.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	if err := c.Start(); err != nil {
		return "", err
	}
	finito := make(chan error, 1)
	go func() { finito <- c.Wait() }()
	// sshfs monta la cartella prima di parlare con il telefono: è pronta
	// quando risponde alla prima domanda
	pronto := make(chan error, 1)
	chiesto := false
	tick := time.NewTicker(100 * time.Millisecond)
	defer tick.Stop()
	fine := time.After(attesaConferma)
	for {
		select {
		case <-finito:
			b, _ := os.ReadFile(log.Name())
			if t := strings.TrimSpace(string(b)); t != "" && !canaleChiuso.MatchString(t) {
				return "", errors.New(t)
			}
			// il telefono ha chiuso il canale
			return "", i18n.Errorf("%s refused the connection: allow this computer in Core:Link", m.Name)
		case <-tick.C:
			if !chiesto && mounted(point) {
				chiesto = true
				go func() { _, err := os.Stat(point); pronto <- err }()
			}
		case err := <-pronto:
			if err == nil && mounted(point) {
				fatto = true
				return point, nil
			}
			// sshfs sta uscendo: lo dirà "finito", o scade il tempo
		case <-fine:
			_ = c.Process.Kill()
			<-finito
			_ = exec.Command("fusermount3", "-uz", point).Run()
			return "", i18n.Errorf("no confirmation on %s: allow this computer in Core:Link and try again", m.Name)
		}
	}
}

func (m NetMount) radiceTelefono() string {
	if m.Path == "" {
		return "/"
	}
	return m.Path
}

// Lento: il file sta su un telefono via Bluetooth (circa 200 KB al secondo):
// niente letture intere per miniature e anteprime.
func Lento(p string) bool {
	b, err := os.ReadFile("/proc/self/mounts")
	if err != nil || !bytes.Contains(b, []byte("\n"+fontePhone)) && !bytes.HasPrefix(b, []byte(fontePhone)) {
		return false
	}
	return lentoIn(string(b), p)
}

func lentoIn(mounts, p string) bool {
	for _, r := range strings.Split(mounts, "\n") {
		if c := strings.Fields(r); len(c) > 2 && strings.HasPrefix(c[0], fontePhone) {
			d := strings.NewReplacer(`\040`, " ", `\011`, "\t", `\012`, "\n", `\134`, `\`).Replace(c[1])
			if p == d || strings.HasPrefix(p, d+"/") {
				return true
			}
		}
	}
	return false
}

// SorvegliaTelefoni ricollega i telefoni salvati "da soli" ogni volta che si
// connettono al computer, finché dura la sessione.
func SorvegliaTelefoni(file string, ancora func() bool, avviso func(m NetMount, err error)) error {
	voluto := func(mac string) (NetMount, bool) {
		l, _ := LoadMounts(file)
		for _, m := range l {
			if m.Type == "phone" && m.Auto == "login" && strings.EqualFold(m.Address, mac) {
				return m, true
			}
		}
		return NetMount{}, false
	}
	var mu sync.Mutex
	incorso := map[string]bool{}
	prova := func(mac string, attesa time.Duration) {
		m, ok := voluto(mac)
		if !ok {
			return
		}
		mu.Lock()
		gia := incorso[mac]
		incorso[mac] = true
		mu.Unlock()
		if gia {
			return
		}
		go func() {
			defer func() { mu.Lock(); delete(incorso, mac); mu.Unlock() }()
			// il telefono sta ancora trattando gli altri servizi (audio…)
			time.Sleep(attesa)
			if su, _ := m.Mounted(nil); su || !ancora() {
				return
			}
			// app ferma o telefono già lontano: si riproverà alla prossima
			// connessione, senza disturbare
			if _, err := m.DoMount(""); err != nil {
				avviso(m, err)
			}
		}()
	}
	for mac, su := range telefoniConnessi() {
		if su {
			prova(mac, 0)
		}
	}
	return bt.SegueConnessioni(ancora, func(mac string) { prova(mac, 4*time.Second) })
}

// TelefoniDaRicollegare: c'è almeno un telefono salvato "da ricollegare".
func TelefoniDaRicollegare(file string) bool {
	l, _ := LoadMounts(file)
	for _, m := range l {
		if m.Type == "phone" && m.Auto == "login" {
			return true
		}
	}
	return false
}

// AvviaSorveglianza lancia "corewmctl mounts phones" per conto suo (se c'è già,
// il nuovo esce subito).
func AvviaSorveglianza() {
	exe, err := os.Executable()
	if err != nil {
		return
	}
	c := exec.Command(exe, "mounts", "phones")
	c.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	if c.Start() == nil {
		go func() { _ = c.Wait() }()
	}
}

// --- foto: la miniatura che la fotocamera mette nell'EXIF ---------------------------

// inizio: i primi byte di un file (EXIF e miniatura stanno nei primi 64 KB)
func inizio(p string) ([]byte, error) {
	f, err := os.Open(p)
	if err != nil {
		return nil, err
	}
	defer f.Close()
	// senza lettura anticipata: via Bluetooth ogni foto costerebbe 200 KB
	_ = unix.Fadvise(int(f.Fd()), 0, 0, unix.FADV_RANDOM)
	b := make([]byte, 4096)
	n, err := io.ReadFull(f, b)
	if err == io.EOF || err == io.ErrUnexpectedEOF {
		return b[:n], nil
	}
	if err != nil {
		return nil, err
	}
	fine := fineEXIF(b)
	if fine <= n {
		return b, nil
	}
	b = append(b, make([]byte, fine-n)...)
	k, err := io.ReadFull(f, b[n:])
	if err != nil && err != io.EOF && err != io.ErrUnexpectedEOF {
		return nil, err
	}
	return b[:n+k], nil
}

// fineEXIF: dove finisce il segmento EXIF di un JPEG (0 se nei primi byte non c'è)
func fineEXIF(b []byte) int {
	if len(b) < 4 || b[0] != 0xFF || b[1] != 0xD8 {
		return 0
	}
	for i := 2; i+10 <= len(b) && b[i] == 0xFF; {
		fine := i + 2 + int(b[i+2])<<8 + int(b[i+3])
		if b[i+1] == 0xE1 && string(b[i+4:i+8]) == "Exif" {
			return fine
		}
		if b[i+1] < 0xE0 || b[i+1] > 0xEF {
			return 0
		}
		i = fine
	}
	return 0
}

// miniaturaEXIF: la miniatura JPEG dentro l'EXIF di una foto (nil se non c'è) e
// l'orientamento (1-8, 1 = dritta).
func miniaturaEXIF(b []byte) (jpg []byte, orient int) {
	orient = 1
	if len(b) < 4 || b[0] != 0xFF || b[1] != 0xD8 {
		return
	}
	for i := 2; i+4 <= len(b) && b[i] == 0xFF; {
		t, n := b[i+1], int(b[i+2])<<8|int(b[i+3])
		if t == 0xDA || n < 2 {
			return
		}
		fine := min(i+2+n, len(b))
		if s := b[i+4 : max(i+4, fine)]; t == 0xE1 && bytes.HasPrefix(s, []byte("Exif\x00\x00")) {
			return leggiTIFF(s[6:])
		}
		i += 2 + n
	}
	return
}

func leggiTIFF(t []byte) (jpg []byte, orient int) {
	orient = 1
	if len(t) < 8 {
		return
	}
	piccolo := t[0] == 'I'
	num := func(o, n int) int {
		if o < 0 || o+n > len(t) {
			return -1
		}
		v := 0
		for k := range n {
			if piccolo {
				v |= int(t[o+k]) << (8 * k)
			} else {
				v = v<<8 | int(t[o+k])
			}
		}
		return v
	}
	// un IFD: i valori interi dei suoi campi e dove comincia il prossimo
	ifd := func(o int) (map[int]int, int) {
		r := map[int]int{}
		n := num(o, 2)
		if o < 8 || n < 0 || n > 500 {
			return r, 0
		}
		for i := range n {
			c := o + 2 + 12*i
			l := 4
			if num(c+2, 2) == 3 {
				l = 2 // SHORT
			}
			r[num(c, 2)] = num(c+8, l)
		}
		return r, num(o+2+12*n, 4)
	}
	zero, poi := ifd(num(4, 4))
	if o := zero[0x0112]; o >= 1 && o <= 8 {
		orient = o
	}
	uno, _ := ifd(poi)
	da, n := uno[0x0201], uno[0x0202]
	if da > 0 && n > 100 && da+n <= len(t) && t[da] == 0xFF && t[da+1] == 0xD8 {
		jpg = t[da : da+n]
	}
	return
}
