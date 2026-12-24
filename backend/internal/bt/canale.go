// Un canale seriale (RFCOMM) verso un servizio di un dispositivo abbinato:
// il numero del canale si chiede all'SDP del dispositivo, cercando l'UUID del
// servizio. Da utente, senza bluetoothd in mezzo: il collegamento usa la
// chiave dell'abbinamento, che bluetoothd ha già dato al kernel.
//
// Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
package bt

import (
	"encoding/binary"
	"encoding/hex"
	"errors"
	"os"
	"strings"
	"time"

	"golang.org/x/sys/unix"

	"corewm/internal/i18n"
)

// ErrServizio: il dispositivo risponde ma non offre il servizio.
var ErrServizio = errors.New("the device does not offer the service")

const (
	solBluetooth = 274 // SOL_BLUETOOTH
	btSecurity   = 4   // BT_SECURITY
	psmSDP       = 1
)

// indirizzo: i sei byte di un MAC, dal più significativo
func indirizzo(mac string) (a [6]byte, err error) {
	if err = MACValido(mac); err != nil {
		return
	}
	b, err := hex.DecodeString(strings.ReplaceAll(mac, ":", ""))
	copy(a[:], b)
	return
}

func uuid16(u string) ([]byte, error) {
	b, err := hex.DecodeString(strings.ReplaceAll(u, "-", ""))
	if err != nil || len(b) != 16 {
		return nil, errors.New("invalid UUID: " + u)
	}
	return b, nil
}

// connetti un socket entro un tempo massimo.
func connetti(s int, sa unix.Sockaddr, entro time.Duration) error {
	if err := unix.SetNonblock(s, true); err != nil {
		return err
	}
	err := unix.Connect(s, sa)
	if err == unix.EINPROGRESS || err == unix.EINTR || err == unix.EAGAIN {
		if err = attendi(s, unix.POLLOUT, time.Now().Add(entro)); err == nil {
			var e int
			if e, err = unix.GetsockoptInt(s, unix.SOL_SOCKET, unix.SO_ERROR); err == nil && e != 0 {
				err = unix.Errno(e)
			}
		}
	}
	if err != nil {
		return err
	}
	return unix.SetNonblock(s, false)
}

func attendi(s int, ev int16, fine time.Time) error {
	for {
		ms := int(time.Until(fine).Milliseconds())
		if ms <= 0 {
			return unix.ETIMEDOUT
		}
		f := []unix.PollFd{{Fd: int32(s), Events: ev}}
		n, err := unix.Poll(f, ms)
		if err == unix.EINTR {
			continue
		}
		if err != nil {
			return err
		}
		if n > 0 {
			return nil
		}
	}
}

// ApriServizio apre il canale del servizio uuid. Errori: ErrServizio se il
// dispositivo non lo offre; gli altri con il motivo in parole.
func ApriServizio(mac, uuid string, entro time.Duration) (*os.File, error) {
	a, err := indirizzo(mac)
	if err != nil {
		return nil, err
	}
	u, err := uuid16(uuid)
	if err != nil {
		return nil, err
	}
	canale, err := cercaCanale(a, u, entro)
	if err != nil {
		return nil, motivo(err)
	}
	s, err := unix.Socket(unix.AF_BLUETOOTH, unix.SOCK_STREAM|unix.SOCK_CLOEXEC, unix.BTPROTO_RFCOMM)
	if err != nil {
		return nil, motivo(err)
	}
	// struct bt_security {level, key_size}: BT_SECURITY_MEDIUM, cioè
	// autenticato con la chiave dell'abbinamento e cifrato
	if err := unix.SetsockoptString(s, solBluetooth, btSecurity, "\x02\x00"); err != nil {
		unix.Close(s)
		return nil, motivo(err)
	}
	// RFCOMM vuole l'indirizzo al contrario (bdaddr_t)
	var r [6]byte
	for i := range a {
		r[i] = a[5-i]
	}
	if err := connetti(s, &unix.SockaddrRFCOMM{Addr: r, Channel: canale}, entro); err != nil {
		unix.Close(s)
		return nil, motivo(err)
	}
	return os.NewFile(uintptr(s), "rfcomm"), nil
}

// motivo: gli errori del kernel in parole
func motivo(err error) error {
	switch {
	case errors.Is(err, unix.EAFNOSUPPORT), errors.Is(err, unix.EPROTONOSUPPORT), errors.Is(err, unix.ENODEV), errors.Is(err, unix.ENETDOWN):
		return i18n.Errorf("no Bluetooth adapter, or it is off")
	case errors.Is(err, unix.EHOSTDOWN), errors.Is(err, unix.ETIMEDOUT), errors.Is(err, unix.EHOSTUNREACH):
		return i18n.Errorf("the device does not answer: is it on and nearby?")
	case errors.Is(err, unix.EACCES), errors.Is(err, unix.EPERM), errors.Is(err, unix.EBADE):
		return i18n.Errorf("the device refused the connection: remove the pairing on both sides and pair again")
	case errors.Is(err, unix.ECONNREFUSED):
		return ErrServizio
	case errors.Is(err, unix.EBUSY):
		return i18n.Errorf("the device is busy: try again shortly")
	}
	return err
}

// --- SDP ---------------------------------------------------------------------------

// richiestaSDP: ServiceSearchAttribute, gli attributi 4 (ProtocolDescriptorList)
// dei servizi con l'UUID dato.
func richiestaSDP(n uint16, uuid, continua []byte) []byte {
	p := []byte{0x35, 17, 0x1C} // sequenza di un UUID a 128 bit
	p = append(p, uuid...)
	p = append(p, 0xFF, 0xFF)                // tutti i byte che vuole
	p = append(p, 0x35, 3, 0x09, 0x00, 0x04) // sequenza: attributo 0x0004
	p = append(p, byte(len(continua)))
	p = append(p, continua...)
	r := []byte{0x06}
	r = binary.BigEndian.AppendUint16(r, n)
	r = binary.BigEndian.AppendUint16(r, uint16(len(p)))
	return append(r, p...)
}

var errSDP = errors.New("invalid SDP answer")

// rispostaSDP: i byte degli attributi e lo stato di continuazione.
func rispostaSDP(b []byte, n uint16) (dati, continua []byte, err error) {
	if len(b) < 5 || b[0] != 0x07 || binary.BigEndian.Uint16(b[1:]) != n {
		return nil, nil, errSDP
	}
	l := int(binary.BigEndian.Uint16(b[3:]))
	b = b[5:]
	if l > len(b) || l < 3 {
		return nil, nil, errSDP
	}
	b = b[:l]
	k := int(binary.BigEndian.Uint16(b))
	if 2+k+1 > len(b) {
		return nil, nil, errSDP
	}
	dati, b = b[2:2+k], b[2+k:]
	c := int(b[0])
	if c > 16 || 1+c > len(b) {
		return nil, nil, errSDP
	}
	return dati, b[1 : 1+c], nil
}

// elemento SDP: tipo, contenuto e quello che segue
func elemento(b []byte) (tipo byte, v, resto []byte, ok bool) {
	if len(b) == 0 {
		return
	}
	tipo = b[0] >> 3
	i := int(b[0] & 7)
	b = b[1:]
	n := 0
	switch {
	case tipo == 0:
	case i < 5:
		n = 1 << i
	default:
		k := 1 << (i - 5) // 1, 2, 4 byte di lunghezza
		if len(b) < k {
			return
		}
		for _, x := range b[:k] {
			n = n<<8 | int(x)
		}
		b = b[k:]
	}
	if n < 0 || n > len(b) {
		return
	}
	return tipo, b[:n], b[n:], true
}

// canaleRFCOMM cerca {UUID 0x0003, uint8 canale} nelle liste annidate.
func canaleRFCOMM(b []byte, giu int) byte {
	if giu > 8 {
		return 0
	}
	rfcomm := false
	for len(b) > 0 {
		t, v, r, ok := elemento(b)
		if !ok {
			return 0
		}
		switch {
		case t == 6 || t == 7: // sequenza, alternativa
			if c := canaleRFCOMM(v, giu+1); c != 0 {
				return c
			}
		case t == 3: // UUID a 16, 32 o 128 bit
			switch len(v) {
			case 2:
				rfcomm = v[0] == 0 && v[1] == 3
			case 4, 16:
				rfcomm = v[0] == 0 && v[1] == 0 && v[2] == 0 && v[3] == 3 && (len(v) == 4 || hex.EncodeToString(v[4:]) == "00001000800000805f9b34fb")
			}
		case t == 1 && len(v) == 1 && rfcomm:
			if v[0] >= 1 && v[0] <= 30 {
				return v[0]
			}
		}
		b = r
	}
	return 0
}

func cercaCanale(a [6]byte, uuid []byte, entro time.Duration) (byte, error) {
	fine := time.Now().Add(entro)
	s, err := unix.Socket(unix.AF_BLUETOOTH, unix.SOCK_SEQPACKET|unix.SOCK_CLOEXEC, unix.BTPROTO_L2CAP)
	if err != nil {
		return 0, err
	}
	defer unix.Close(s)
	if err := connetti(s, &unix.SockaddrL2{PSM: psmSDP, Addr: a}, entro); err != nil {
		return 0, err
	}
	return chiediCanale(s, uuid, fine)
}

func chiediCanale(s int, uuid []byte, fine time.Time) (byte, error) {
	var tutto, continua []byte
	buf := make([]byte, 65535)
	for n := uint16(1); n < 64; n++ {
		if _, err := unix.Write(s, richiestaSDP(n, uuid, continua)); err != nil {
			return 0, err
		}
		if err := attendi(s, unix.POLLIN, fine); err != nil {
			return 0, err
		}
		k, err := unix.Read(s, buf)
		if err != nil {
			return 0, err
		}
		d, c, err := rispostaSDP(buf[:k], n)
		if err != nil {
			return 0, err
		}
		tutto = append(tutto, d...)
		if len(c) == 0 {
			if x := canaleRFCOMM(tutto, 0); x != 0 {
				return x, nil
			}
			return 0, ErrServizio
		}
		continua = append([]byte{}, c...)
	}
	return 0, errSDP
}
