package clip

// Gli appunti di Wayland senza wl-clipboard: il protocollo data-control
// (ext-data-control-v1, o wlr-data-control-v1 nei compositori che hanno solo
// quello, come ION) parlato direttamente sul socket. GNOME non lo offre: lì
// si passa a wl-copy, se c'è.

import (
	"encoding/binary"
	"errors"
	"io"
	"net"
	"os"
	"path/filepath"
	"sync"
	"syscall"
	"time"

	"corewm/internal/i18n"
)

// raggiunto: il compositore c'è, anche se gli appunti così non si possono
// usare (e allora vale la pena di provare wl-copy).
func raggiunto(err error) bool {
	var n *net.OpError
	return !errors.As(err, &n) || n.Op != "dial"
}

// errSenzaControllo: il compositore non dà gli appunti a chi non ha finestre.
var errSenzaControllo = errors.New("no data-control protocol")

const attesaCompositore = 5 * time.Second

const idDisplay = 1

type wl struct {
	c      *net.UnixConn
	buf    []byte
	fd     []int
	ultimo uint32 // il numero dell'ultimo oggetto: devono essere consecutivi

	registro, idPosto, idGestore, dispositivo, sorgente uint32

	posto, gestore uint32 // nomi nel registro
	interfaccia    string
	versione       uint32

	offerte   map[uint32][]string // offerta → tipi
	appunti   uint32              // offerta corrente (0: vuoti)
	primaria  uint32
	annullata bool
	invia     func(tipo string, f *os.File)
	invii     sync.WaitGroup // incollature in corso
	fine      uint32         // callback di sync atteso
	arrivata  bool
}

func presaWayland() string {
	d := os.Getenv("WAYLAND_DISPLAY")
	if d == "" || filepath.IsAbs(d) {
		return d
	}
	return filepath.Join(os.Getenv("XDG_RUNTIME_DIR"), d)
}

// apriWayland si collega e prende il dispositivo degli appunti.
func apriWayland() (*wl, error) {
	c, err := net.DialTimeout("unix", presaWayland(), attesaCompositore)
	if err != nil {
		return nil, err
	}
	w := &wl{c: c.(*net.UnixConn), ultimo: idDisplay, offerte: map[uint32][]string{}}
	if err := w.richiesta(idDisplay, 1, u32(w.nuovo(&w.registro))); err != nil { // get_registry
		w.chiudi()
		return nil, err
	}
	if err := w.giro(); err != nil {
		w.chiudi()
		return nil, err
	}
	if w.posto == 0 || w.gestore == 0 {
		w.chiudi()
		return nil, errSenzaControllo
	}
	lega := func(nome uint32, interfaccia string, versione, id uint32) error {
		return w.richiesta(w.registro, 0, u32(nome), stringa(interfaccia), u32(versione), u32(id))
	}
	for _, f := range []func() error{
		func() error { return lega(w.posto, "wl_seat", 1, w.nuovo(&w.idPosto)) },
		func() error { return lega(w.gestore, w.interfaccia, w.versione, w.nuovo(&w.idGestore)) },
		func() error { return w.richiesta(w.idGestore, 1, u32(w.nuovo(&w.dispositivo)), u32(w.idPosto)) }, // get_data_device
	} {
		if err := f(); err != nil {
			w.chiudi()
			return nil, err
		}
	}
	if err := w.giro(); err != nil {
		w.chiudi()
		return nil, err
	}
	return w, nil
}

// nuovo dà il numero a un oggetto creato da noi e lo segna in dove.
func (w *wl) nuovo(dove *uint32) uint32 {
	w.ultimo++
	*dove = w.ultimo
	return w.ultimo
}

func (w *wl) chiudi() {
	for _, f := range w.fd {
		syscall.Close(f)
	}
	w.c.Close()
}

// haPrimaria: la selezione primaria c'è dalla versione 2 di wlr.
func (w *wl) haPrimaria() bool {
	return w.interfaccia == "ext_data_control_manager_v1" || w.versione >= 2
}

// offri diventa il proprietario degli appunti (o della primaria).
func (w *wl) offri(tipi []string, primaria bool, invia func(string, *os.File)) error {
	if primaria && !w.haPrimaria() {
		return i18n.Errorf("the compositor has no primary selection")
	}
	w.invia = invia
	if err := w.richiesta(w.idGestore, 0, u32(w.nuovo(&w.sorgente))); err != nil { // create_data_source
		return err
	}
	for _, t := range tipi {
		if err := w.richiesta(w.sorgente, 0, stringa(t)); err != nil {
			return err
		}
	}
	if err := w.scegli(w.sorgente, primaria); err != nil {
		return err
	}
	return w.giro()
}

// scegli: set_selection o set_primary_selection (0: svuota).
func (w *wl) scegli(sorgente uint32, primaria bool) error {
	op := uint16(0)
	if primaria {
		op = 2
	}
	return w.richiesta(w.dispositivo, op, u32(sorgente))
}

func (w *wl) svuota(primaria bool) error {
	if primaria && !w.haPrimaria() {
		return i18n.Errorf("the compositor has no primary selection")
	}
	if err := w.scegli(0, primaria); err != nil {
		return err
	}
	return w.giro()
}

// servi risponde a chi incolla finché un altro programma non prende gli
// appunti, il compositore non si chiude o non passa la scadenza (zero: mai).
func (w *wl) servi(scadenza time.Time) {
	for !w.annullata {
		if err := w.c.SetReadDeadline(scadenza); err != nil {
			return
		}
		if err := w.leggi(); err != nil {
			return
		}
	}
}

// aspettaInvii: un incolla cominciato si finisce anche se intanto gli appunti
// sono passati a un altro programma.
func (w *wl) aspettaInvii(al time.Duration) {
	fatto := make(chan struct{})
	go func() { w.invii.Wait(); close(fatto) }()
	select {
	case <-fatto:
	case <-time.After(al):
	}
}

func (w *wl) tipi(primaria bool) []string {
	if primaria {
		return w.offerte[w.primaria]
	}
	return w.offerte[w.appunti]
}

// ricevi scrive su dove gli appunti nel tipo chiesto.
func (w *wl) ricevi(tipo string, primaria bool, dove io.Writer) error {
	id := w.appunti
	if primaria {
		id = w.primaria
	}
	r, s, err := os.Pipe()
	if err != nil {
		return err
	}
	defer r.Close()
	err = w.manda(id, 0, []int{int(s.Fd())}, stringa(tipo)) // receive
	s.Close()
	if err != nil {
		return err
	}
	b := make([]byte, 64<<10)
	for {
		// chi ha copiato potrebbe non rispondere più
		_ = r.SetReadDeadline(time.Now().Add(10 * time.Second))
		n, err := r.Read(b)
		if n > 0 {
			if _, e := dove.Write(b[:n]); e != nil {
				return e
			}
		}
		if err == io.EOF {
			return nil
		}
		if err != nil {
			if os.IsTimeout(err) {
				return i18n.Errorf("the application that owns the clipboard does not answer")
			}
			return err
		}
	}
}

// --- messaggi ------------------------------------------------------------------

func u32(n uint32) []byte { return binary.NativeEndian.AppendUint32(nil, n) }

func stringa(s string) []byte {
	b := u32(uint32(len(s) + 1))
	b = append(b, s...)
	b = append(b, 0)
	for len(b)%4 != 0 {
		b = append(b, 0)
	}
	return b
}

func (w *wl) richiesta(ogg uint32, op uint16, arg ...[]byte) error {
	return w.manda(ogg, op, nil, arg...)
}

func (w *wl) manda(ogg uint32, op uint16, fd []int, arg ...[]byte) error {
	m := make([]byte, 8)
	for _, a := range arg {
		m = append(m, a...)
	}
	// la lunghezza di un messaggio sta in 16 bit; libwayland si ferma a 4096
	if len(m) > 4096 {
		return i18n.Errorf("type too long")
	}
	binary.NativeEndian.PutUint32(m, ogg)
	binary.NativeEndian.PutUint32(m[4:], uint32(len(m))<<16|uint32(op))
	var oob []byte
	if len(fd) > 0 {
		oob = syscall.UnixRights(fd...)
	}
	_ = w.c.SetWriteDeadline(time.Now().Add(attesaCompositore))
	_, _, err := w.c.WriteMsgUnix(m, oob, nil)
	return err
}

// giro aspetta che il compositore abbia trattato tutte le richieste (sync).
func (w *wl) giro() error {
	w.arrivata = false
	if err := w.richiesta(idDisplay, 0, u32(w.nuovo(&w.fine))); err != nil {
		return err
	}
	limite := time.Now().Add(attesaCompositore)
	for !w.arrivata {
		_ = w.c.SetReadDeadline(limite)
		if err := w.leggi(); err != nil {
			return err
		}
	}
	return nil
}

// leggi legge dal socket e tratta gli eventi completi.
func (w *wl) leggi() error {
	b, oob := make([]byte, 64<<10), make([]byte, 1024)
	n, on, _, _, err := w.c.ReadMsgUnix(b, oob)
	if err != nil {
		return err
	}
	if n == 0 {
		return io.EOF
	}
	if on > 0 {
		if ms, err := syscall.ParseSocketControlMessage(oob[:on]); err == nil {
			for i := range ms {
				if f, err := syscall.ParseUnixRights(&ms[i]); err == nil {
					w.fd = append(w.fd, f...)
				}
			}
		}
	}
	w.buf = append(w.buf, b[:n]...)
	for len(w.buf) >= 8 {
		ogg := binary.NativeEndian.Uint32(w.buf)
		v := binary.NativeEndian.Uint32(w.buf[4:])
		lung := int(v >> 16)
		if lung < 8 || lung%4 != 0 {
			return errors.New("wayland: bad message")
		}
		if len(w.buf) < lung {
			break
		}
		err := w.evento(ogg, uint16(v), argomenti(w.buf[8:lung]))
		w.buf = w.buf[lung:]
		if err != nil {
			return err
		}
	}
	return nil
}

type argomenti []byte

func (a *argomenti) num() uint32 {
	if len(*a) < 4 {
		*a = nil
		return 0
	}
	n := binary.NativeEndian.Uint32(*a)
	*a = (*a)[4:]
	return n
}

func (a *argomenti) testo() string {
	n := int(a.num())
	pieno := (n + 3) &^ 3
	if n == 0 || pieno > len(*a) {
		*a = nil
		return ""
	}
	s := string((*a)[:n-1])
	*a = (*a)[pieno:]
	return s
}

func (w *wl) evento(ogg uint32, op uint16, a argomenti) error {
	switch {
	case ogg == idDisplay && op == 0: // error
		a.num()
		a.num()
		return errors.New("wayland: " + a.testo())
	case ogg == w.fine && w.fine != 0:
		w.arrivata = true
	case ogg == w.registro && op == 0: // global
		nome, i, v := a.num(), a.testo(), a.num()
		switch i {
		case "wl_seat":
			if w.posto == 0 {
				w.posto = nome
			}
		case "ext_data_control_manager_v1":
			w.gestore, w.interfaccia, w.versione = nome, i, 1
		case "zwlr_data_control_manager_v1":
			if w.interfaccia != "ext_data_control_manager_v1" {
				w.gestore, w.interfaccia, w.versione = nome, i, min(v, 2)
			}
		}
	case ogg == w.dispositivo && ogg != 0:
		switch op {
		case 0: // data_offer
			w.offerte[a.num()] = nil
		case 1:
			w.cambia(&w.appunti, a.num())
		case 2: // finished: il posto non c'è più
			return io.EOF
		case 3:
			w.cambia(&w.primaria, a.num())
		}
	case ogg == w.sorgente && ogg != 0:
		switch op {
		case 0: // send
			t := a.testo()
			if len(w.fd) == 0 {
				return errors.New("wayland: missing file descriptor")
			}
			f := os.NewFile(uintptr(w.fd[0]), "appunti")
			w.fd = w.fd[1:]
			// chi incolla può leggere piano: gli altri non aspettano
			w.invii.Add(1)
			go func() {
				defer w.invii.Done()
				w.invia(t, f)
			}()
		case 1: // cancelled
			w.annullata = true
		}
	default:
		if t, ok := w.offerte[ogg]; ok && op == 0 { // offer
			w.offerte[ogg] = append(t, a.testo())
		}
	}
	return nil
}

// cambia segna l'offerta corrente e libera quella di prima.
func (w *wl) cambia(quale *uint32, id uint32) {
	prima := *quale
	*quale = id
	if prima != 0 && prima != w.appunti && prima != w.primaria {
		delete(w.offerte, prima)
		_ = w.richiesta(prima, 1) // destroy
	}
}
