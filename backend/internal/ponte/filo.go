// Package ponte — Guido Cauli <guido.cauli@gmail.com>
//
// Ponte D-Bus di Core:WM: un nome (per esempio org.freedesktop.secrets) che vive
// sul bus dell'utente viene servito anche sul bus della console. Il ponte lavora
// sul protocollo grezzo: i corpi dei messaggi passano byte per byte, senza essere
// decodificati, quindi qualunque firma arriva intatta.
package ponte

import (
	"bufio"
	"encoding/binary"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"net"
	"os"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"time"
)

const (
	tipoChiamata = 1
	tipoRisposta = 2
	tipoErrore   = 3
	tipoSegnale  = 4

	flagSenzaRisposta = 1

	campoPath     = 1
	campoIface    = 2
	campoMembro   = 3
	campoErrore   = 4
	campoRisposta = 5
	campoDest     = 6
	campoMittente = 7
	campoFirma    = 8
	campoFds      = 9
)

var errFormato = errors.New("messaggio D-Bus non valido")

type ordine interface {
	binary.ByteOrder
	binary.AppendByteOrder
}

// messaggio è un messaggio D-Bus con l'intestazione decodificata e il corpo grezzo.
type messaggio struct {
	ordine                                         ordine
	tipo, flag                                     byte
	serial                                         uint32
	path, iface, membro, errore, dest, mitt, firma string
	risposta, fds                                  uint32
	corpo                                          []byte
}

func allinea(n, a int) int { return (n + a - 1) / a * a }

func riempi(b []byte, a int) []byte {
	for len(b)%a != 0 {
		b = append(b, 0)
	}
	return b
}

// leggi legge un messaggio intero; un errore di formato nelle intestazioni lascia il
// flusso coerente (il messaggio è già stato consumato) e si può proseguire.
func leggi(r io.Reader) (*messaggio, error) {
	var h [16]byte
	if _, err := io.ReadFull(r, h[:]); err != nil {
		return nil, err
	}
	m := &messaggio{}
	switch h[0] {
	case 'l':
		m.ordine = binary.LittleEndian
	case 'B':
		m.ordine = binary.BigEndian
	default:
		return nil, io.ErrUnexpectedEOF // flusso perso: non si può proseguire
	}
	m.tipo, m.flag = h[1], h[2]
	lc := m.ordine.Uint32(h[4:])
	m.serial = m.ordine.Uint32(h[8:])
	lf := m.ordine.Uint32(h[12:])
	if lf > 1<<26 || lc > 1<<27 {
		return nil, io.ErrUnexpectedEOF
	}
	pad := allinea(16+int(lf), 8) - 16 - int(lf)
	buf := make([]byte, int(lf)+pad+int(lc))
	if _, err := io.ReadFull(r, buf); err != nil {
		return nil, err
	}
	m.corpo = buf[int(lf)+pad:]
	if h[3] != 1 {
		return m, errFormato
	}
	return m, m.campi(buf[:lf])
}

func (m *messaggio) campi(b []byte) error {
	i := 0
	for i < len(b) {
		i = allinea(i, 8)
		if i+3 > len(b) {
			return errFormato
		}
		codice, ls := b[i], int(b[i+1])
		if i+2+ls+1 > len(b) {
			return errFormato
		}
		sig := string(b[i+2 : i+2+ls])
		i += 3 + ls
		switch sig {
		case "s", "o":
			i = allinea(i, 4)
			if i+4 > len(b) {
				return errFormato
			}
			n := int(m.ordine.Uint32(b[i:]))
			i += 4
			if n < 0 || i+n+1 > len(b) {
				return errFormato
			}
			v := string(b[i : i+n])
			i += n + 1
			switch codice {
			case campoPath:
				m.path = v
			case campoIface:
				m.iface = v
			case campoMembro:
				m.membro = v
			case campoErrore:
				m.errore = v
			case campoDest:
				m.dest = v
			case campoMittente:
				m.mitt = v
			}
		case "g":
			if i >= len(b) {
				return errFormato
			}
			n := int(b[i])
			i++
			if i+n+1 > len(b) {
				return errFormato
			}
			if codice == campoFirma {
				m.firma = string(b[i : i+n])
			}
			i += n + 1
		case "u":
			i = allinea(i, 4)
			if i+4 > len(b) {
				return errFormato
			}
			v := m.ordine.Uint32(b[i:])
			i += 4
			switch codice {
			case campoRisposta:
				m.risposta = v
			case campoFds:
				m.fds = v
			}
		default:
			return errFormato
		}
	}
	return nil
}

// byte serializza il messaggio; il corpo resta nell'ordine di byte d'origine.
func (m *messaggio) bytes() []byte {
	o := m.ordine
	if o == nil {
		o = binary.LittleEndian
	}
	var f []byte
	str := func(codice, tipo byte, s string) {
		if s == "" {
			return
		}
		f = riempi(f, 8)
		f = append(f, codice, 1, tipo, 0)
		f = o.AppendUint32(f, uint32(len(s)))
		f = append(f, s...)
		f = append(f, 0)
	}
	u32 := func(codice byte, v uint32) {
		f = riempi(f, 8)
		f = append(f, codice, 1, 'u', 0)
		f = o.AppendUint32(f, v)
	}
	str(campoPath, 'o', m.path)
	str(campoIface, 's', m.iface)
	str(campoMembro, 's', m.membro)
	str(campoErrore, 's', m.errore)
	if m.tipo == tipoRisposta || m.tipo == tipoErrore {
		u32(campoRisposta, m.risposta)
	}
	str(campoDest, 's', m.dest)
	if m.firma != "" {
		f = riempi(f, 8)
		f = append(f, campoFirma, 1, 'g', 0, byte(len(m.firma)))
		f = append(f, m.firma...)
		f = append(f, 0)
	}
	e := byte('l')
	if o == binary.BigEndian {
		e = 'B'
	}
	out := make([]byte, 0, 16+len(f)+8+len(m.corpo))
	out = append(out, e, m.tipo, m.flag, 1)
	out = o.AppendUint32(out, uint32(len(m.corpo)))
	out = o.AppendUint32(out, m.serial)
	out = o.AppendUint32(out, uint32(len(f)))
	out = append(out, f...)
	out = riempi(out, 8)
	return append(out, m.corpo...)
}

// --- corpi semplici per le chiamate al bus ---------------------------------------

type corpo struct {
	b     []byte
	firma string
}

func (c *corpo) s(v string) *corpo {
	c.b = riempi(c.b, 4)
	c.b = binary.LittleEndian.AppendUint32(c.b, uint32(len(v)))
	c.b = append(append(c.b, v...), 0)
	c.firma += "s"
	return c
}

func (c *corpo) u(v uint32) *corpo {
	c.b = riempi(c.b, 4)
	c.b = binary.LittleEndian.AppendUint32(c.b, v)
	c.firma += "u"
	return c
}

// primaStringa e primoU32 leggono il primo argomento di una risposta.
func (m *messaggio) primaStringa() string {
	if len(m.corpo) < 4 {
		return ""
	}
	n := int(m.ordine.Uint32(m.corpo))
	if n < 0 || 4+n > len(m.corpo) {
		return ""
	}
	return string(m.corpo[4 : 4+n])
}

func (m *messaggio) primoU32() uint32 {
	if len(m.corpo) < 4 {
		return 0
	}
	return m.ordine.Uint32(m.corpo)
}

// stringhe legge un corpo "as".
func (m *messaggio) stringhe() []string {
	b := m.corpo
	if len(b) < 4 {
		return nil
	}
	fine := 4 + int(m.ordine.Uint32(b))
	if fine > len(b) {
		fine = len(b)
	}
	var l []string
	for i := 4; i+4 <= fine; {
		i = allinea(i, 4)
		if i+4 > fine {
			break
		}
		n := int(m.ordine.Uint32(b[i:]))
		i += 4
		if n < 0 || i+n > fine {
			break
		}
		l = append(l, string(b[i:i+n]))
		i += n + 1
	}
	return l
}

// --- connessione -------------------------------------------------------------------

// Conn è una connessione grezza a un bus D-Bus.
type Conn struct {
	c      net.Conn
	r      *bufio.Reader
	wmu    sync.Mutex
	serial atomic.Uint32
	mu     sync.Mutex
	attese map[uint32]chan *messaggio
	in     chan *messaggio
	chiusa chan struct{}
	Unico  string
	err    error
}

// apriSocket interpreta un indirizzo D-Bus ("unix:path=…;unix:abstract=…").
func apriSocket(indirizzo string) (net.Conn, error) {
	var ultimo error = fmt.Errorf("indirizzo D-Bus non supportato: %q", indirizzo)
	for _, voce := range strings.Split(indirizzo, ";") {
		tr, resto, ok := strings.Cut(voce, ":")
		if !ok || tr != "unix" {
			continue
		}
		chiavi := map[string]string{}
		for _, kv := range strings.Split(resto, ",") {
			k, v, _ := strings.Cut(kv, "=")
			chiavi[k] = sfuggi(v)
		}
		var dove string
		switch {
		case chiavi["path"] != "":
			dove = chiavi["path"]
		case chiavi["abstract"] != "":
			dove = "@" + chiavi["abstract"]
		default:
			continue
		}
		c, err := net.DialTimeout("unix", dove, 5*time.Second)
		if err == nil {
			return c, nil
		}
		ultimo = err
	}
	return nil, ultimo
}

func sfuggi(v string) string {
	if !strings.Contains(v, "%") {
		return v
	}
	var b strings.Builder
	for i := 0; i < len(v); i++ {
		if v[i] == '%' && i+2 < len(v) {
			if n, err := strconv.ParseUint(v[i+1:i+3], 16, 8); err == nil {
				b.WriteByte(byte(n))
				i += 2
				continue
			}
		}
		b.WriteByte(v[i])
	}
	return b.String()
}

// Apri si collega al bus, si autentica (EXTERNAL) e si presenta (Hello).
func Apri(indirizzo string) (*Conn, error) {
	c, err := apriSocket(indirizzo)
	if err != nil {
		return nil, err
	}
	k := &Conn{c: c, r: bufio.NewReader(c), attese: map[uint32]chan *messaggio{},
		in: make(chan *messaggio, 512), chiusa: make(chan struct{})}
	_ = c.SetDeadline(time.Now().Add(5 * time.Second))
	uid := hex.EncodeToString([]byte(strconv.Itoa(os.Getuid())))
	if _, err := c.Write([]byte("\x00AUTH EXTERNAL " + uid + "\r\n")); err != nil {
		c.Close()
		return nil, err
	}
	riga, err := k.r.ReadString('\n')
	if err != nil || !strings.HasPrefix(riga, "OK ") {
		c.Close()
		return nil, fmt.Errorf("autenticazione D-Bus rifiutata: %q %v", strings.TrimSpace(riga), err)
	}
	if _, err := c.Write([]byte("BEGIN\r\n")); err != nil {
		c.Close()
		return nil, err
	}
	_ = c.SetDeadline(time.Time{})
	go k.leggitore()
	r, err := k.bus("Hello", nil)
	if err != nil {
		k.Chiudi()
		return nil, err
	}
	k.Unico = r.primaStringa()
	return k, nil
}

// Chiudi chiude la connessione.
func (k *Conn) Chiudi() { k.c.Close() }

func (k *Conn) leggitore() {
	defer func() {
		k.mu.Lock()
		for s, ch := range k.attese {
			close(ch)
			delete(k.attese, s)
		}
		k.mu.Unlock()
		close(k.chiusa)
		close(k.in)
	}()
	for {
		m, err := leggi(k.r)
		if err == errFormato {
			continue
		}
		if err != nil {
			k.err = err
			return
		}
		if m.tipo == tipoRisposta || m.tipo == tipoErrore {
			k.mu.Lock()
			ch, ok := k.attese[m.risposta]
			delete(k.attese, m.risposta)
			k.mu.Unlock()
			if ok {
				ch <- m
				continue
			}
		}
		k.in <- m
	}
}

// invia spedisce un messaggio con un serial nuovo; prima chiama segna(serial), così
// chi aspetta la risposta è già registrato quando arriva.
func (k *Conn) invia(m *messaggio, segna func(uint32)) error {
	k.wmu.Lock()
	defer k.wmu.Unlock()
	m.serial = k.serial.Add(1)
	if segna != nil {
		segna(m.serial)
	}
	_, err := k.c.Write(m.bytes())
	return err
}

// chiama spedisce una chiamata e aspetta la risposta (anche d'errore).
func (k *Conn) chiama(m *messaggio, entro time.Duration) (*messaggio, error) {
	ch := make(chan *messaggio, 1)
	var s uint32
	err := k.invia(m, func(n uint32) {
		s = n
		k.mu.Lock()
		k.attese[n] = ch
		k.mu.Unlock()
	})
	if err != nil {
		return nil, err
	}
	select {
	case r, ok := <-ch:
		if !ok {
			return nil, errors.New("connessione D-Bus chiusa")
		}
		return r, nil
	case <-time.After(entro):
		k.mu.Lock()
		delete(k.attese, s)
		k.mu.Unlock()
		return nil, errors.New("nessuna risposta dal bus")
	}
}

// bus chiama un metodo di org.freedesktop.DBus.
func (k *Conn) bus(metodo string, c *corpo) (*messaggio, error) {
	m := &messaggio{ordine: binary.LittleEndian, tipo: tipoChiamata,
		path: "/org/freedesktop/DBus", iface: "org.freedesktop.DBus", membro: metodo,
		dest: "org.freedesktop.DBus"}
	if c != nil {
		m.firma, m.corpo = c.firma, c.b
	}
	r, err := k.chiama(m, 10*time.Second)
	if err != nil {
		return nil, err
	}
	if r.tipo == tipoErrore {
		return nil, fmt.Errorf("%s: %s", r.errore, r.primaStringa())
	}
	return r, nil
}
