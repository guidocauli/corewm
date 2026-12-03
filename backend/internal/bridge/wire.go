// Package ponte — Guido Cauli <guido.cauli@gmail.com>
//
// Ponte D-Bus di Core:WM: un nome (per esempio org.freedesktop.secrets) che vive
// sul bus dell'utente viene servito anche sul bus della console. Il ponte lavora
// sul protocollo grezzo: i corpi dei messaggi passano byte per byte, senza essere
// decodificati, quindi qualunque firma arriva intatta.
package bridge

import (
	"bufio"
	"encoding/binary"
	"encoding/hex"
	"fmt"
	"io"
	"net"
	"os"
	"strconv"
	"strings"
	"sync"
	"sync/atomic"
	"time"

	"corewm/internal/i18n"
)

const (
	msgCall   = 1
	msgReply  = 2
	msgError  = 3
	msgSignal = 4

	flagNoReply = 1

	fieldPath      = 1
	fieldIface     = 2
	fieldMember    = 3
	fieldError     = 4
	fieldReply     = 5
	fieldDest      = 6
	fieldSender    = 7
	fieldSignature = 8
	fieldFds       = 9
)

var errFormat = i18n.Errorf("invalid D-Bus message")

type order interface {
	binary.ByteOrder
	binary.AppendByteOrder
}

// messaggio è un messaggio D-Bus con l'intestazione decodificata e il corpo grezzo.
type message struct {
	order                                                order
	kind, flag                                           byte
	serial                                               uint32
	path, iface, member, errMsg, dest, sender, signature string
	response, fds                                        uint32
	body                                                 []byte
}

func align(n, a int) int { return (n + a - 1) / a * a }

func fill(b []byte, a int) []byte {
	for len(b)%a != 0 {
		b = append(b, 0)
	}
	return b
}

// leggi legge un messaggio intero; un errore di formato nelle intestazioni lascia il
// flusso coerente (il messaggio è già stato consumato) e si può proseguire.
func read(r io.Reader) (*message, error) {
	var h [16]byte
	if _, err := io.ReadFull(r, h[:]); err != nil {
		return nil, err
	}
	m := &message{}
	switch h[0] {
	case 'l':
		m.order = binary.LittleEndian
	case 'B':
		m.order = binary.BigEndian
	default:
		return nil, io.ErrUnexpectedEOF // flusso perso: non si può proseguire
	}
	m.kind, m.flag = h[1], h[2]
	lc := m.order.Uint32(h[4:])
	m.serial = m.order.Uint32(h[8:])
	lf := m.order.Uint32(h[12:])
	if lf > 1<<26 || lc > 1<<27 {
		return nil, io.ErrUnexpectedEOF
	}
	pad := align(16+int(lf), 8) - 16 - int(lf)
	buf := make([]byte, int(lf)+pad+int(lc))
	if _, err := io.ReadFull(r, buf); err != nil {
		return nil, err
	}
	m.body = buf[int(lf)+pad:]
	if h[3] != 1 {
		return m, errFormat
	}
	return m, m.fields(buf[:lf])
}

func (m *message) fields(b []byte) error {
	i := 0
	for i < len(b) {
		i = align(i, 8)
		if i+3 > len(b) {
			return errFormat
		}
		code, ls := b[i], int(b[i+1])
		if i+2+ls+1 > len(b) {
			return errFormat
		}
		sig := string(b[i+2 : i+2+ls])
		i += 3 + ls
		switch sig {
		case "s", "o":
			i = align(i, 4)
			if i+4 > len(b) {
				return errFormat
			}
			n := int(m.order.Uint32(b[i:]))
			i += 4
			if n < 0 || i+n+1 > len(b) {
				return errFormat
			}
			v := string(b[i : i+n])
			i += n + 1
			switch code {
			case fieldPath:
				m.path = v
			case fieldIface:
				m.iface = v
			case fieldMember:
				m.member = v
			case fieldError:
				m.errMsg = v
			case fieldDest:
				m.dest = v
			case fieldSender:
				m.sender = v
			}
		case "g":
			if i >= len(b) {
				return errFormat
			}
			n := int(b[i])
			i++
			if i+n+1 > len(b) {
				return errFormat
			}
			if code == fieldSignature {
				m.signature = string(b[i : i+n])
			}
			i += n + 1
		case "u":
			i = align(i, 4)
			if i+4 > len(b) {
				return errFormat
			}
			v := m.order.Uint32(b[i:])
			i += 4
			switch code {
			case fieldReply:
				m.response = v
			case fieldFds:
				m.fds = v
			}
		default:
			return errFormat
		}
	}
	return nil
}

// byte serializza il messaggio; il corpo resta nell'ordine di byte d'origine.
func (m *message) bytes() []byte {
	o := m.order
	if o == nil {
		o = binary.LittleEndian
	}
	var f []byte
	str := func(code, kind byte, s string) {
		if s == "" {
			return
		}
		f = fill(f, 8)
		f = append(f, code, 1, kind, 0)
		f = o.AppendUint32(f, uint32(len(s)))
		f = append(f, s...)
		f = append(f, 0)
	}
	u32 := func(code byte, v uint32) {
		f = fill(f, 8)
		f = append(f, code, 1, 'u', 0)
		f = o.AppendUint32(f, v)
	}
	str(fieldPath, 'o', m.path)
	str(fieldIface, 's', m.iface)
	str(fieldMember, 's', m.member)
	str(fieldError, 's', m.errMsg)
	if m.kind == msgReply || m.kind == msgError {
		u32(fieldReply, m.response)
	}
	str(fieldDest, 's', m.dest)
	if m.signature != "" {
		f = fill(f, 8)
		f = append(f, fieldSignature, 1, 'g', 0, byte(len(m.signature)))
		f = append(f, m.signature...)
		f = append(f, 0)
	}
	e := byte('l')
	if o == binary.BigEndian {
		e = 'B'
	}
	out := make([]byte, 0, 16+len(f)+8+len(m.body))
	out = append(out, e, m.kind, m.flag, 1)
	out = o.AppendUint32(out, uint32(len(m.body)))
	out = o.AppendUint32(out, m.serial)
	out = o.AppendUint32(out, uint32(len(f)))
	out = append(out, f...)
	out = fill(out, 8)
	return append(out, m.body...)
}

// --- corpi semplici per le chiamate al bus ---------------------------------------

type body struct {
	b         []byte
	signature string
}

func (c *body) s(v string) *body {
	c.b = fill(c.b, 4)
	c.b = binary.LittleEndian.AppendUint32(c.b, uint32(len(v)))
	c.b = append(append(c.b, v...), 0)
	c.signature += "s"
	return c
}

func (c *body) u(v uint32) *body {
	c.b = fill(c.b, 4)
	c.b = binary.LittleEndian.AppendUint32(c.b, v)
	c.signature += "u"
	return c
}

// primaStringa e primoU32 leggono il primo argomento di una risposta.
func (m *message) firstString() string {
	if len(m.body) < 4 {
		return ""
	}
	n := int(m.order.Uint32(m.body))
	if n < 0 || 4+n > len(m.body) {
		return ""
	}
	return string(m.body[4 : 4+n])
}

func (m *message) firstU32() uint32 {
	if len(m.body) < 4 {
		return 0
	}
	return m.order.Uint32(m.body)
}

// stringhe legge un corpo "as".
func (m *message) strs() []string {
	b := m.body
	if len(b) < 4 {
		return nil
	}
	end := 4 + int(m.order.Uint32(b))
	if end > len(b) {
		end = len(b)
	}
	var l []string
	for i := 4; i+4 <= end; {
		i = align(i, 4)
		if i+4 > end {
			break
		}
		n := int(m.order.Uint32(b[i:]))
		i += 4
		if n < 0 || i+n > end {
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
	c            net.Conn
	r            *bufio.Reader
	wmu          sync.Mutex
	serial       atomic.Uint32
	mu           sync.Mutex
	expectedList map[uint32]chan *message
	in           chan *message
	closed       chan struct{}
	Unique       string
	err          error
}

// apriSocket interpreta un indirizzo D-Bus ("unix:path=…;unix:abstract=…").
func openSocket(address string) (net.Conn, error) {
	var lastOne error = i18n.Errorf("unsupported D-Bus address: %q", address)
	for _, entry := range strings.Split(address, ";") {
		tr, rest, ok := strings.Cut(entry, ":")
		if !ok || tr != "unix" {
			continue
		}
		keys := map[string]string{}
		for _, kv := range strings.Split(rest, ",") {
			k, v, _ := strings.Cut(kv, "=")
			keys[k] = escape(v)
		}
		var where string
		switch {
		case keys["path"] != "":
			where = keys["path"]
		case keys["abstract"] != "":
			where = "@" + keys["abstract"]
		default:
			continue
		}
		c, err := net.DialTimeout("unix", where, 5*time.Second)
		if err == nil {
			return c, nil
		}
		lastOne = err
	}
	return nil, lastOne
}

func escape(v string) string {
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
func Open(address string) (*Conn, error) {
	c, err := openSocket(address)
	if err != nil {
		return nil, err
	}
	k := &Conn{c: c, r: bufio.NewReader(c), expectedList: map[uint32]chan *message{},
		in: make(chan *message, 512), closed: make(chan struct{})}
	_ = c.SetDeadline(time.Now().Add(5 * time.Second))
	uid := hex.EncodeToString([]byte(strconv.Itoa(os.Getuid())))
	if _, err := c.Write([]byte("\x00AUTH EXTERNAL " + uid + "\r\n")); err != nil {
		c.Close()
		return nil, err
	}
	row, err := k.r.ReadString('\n')
	if err != nil || !strings.HasPrefix(row, "OK ") {
		c.Close()
		return nil, i18n.Errorf("D-Bus authentication rejected: %q %v", strings.TrimSpace(row), err)
	}
	if _, err := c.Write([]byte("BEGIN\r\n")); err != nil {
		c.Close()
		return nil, err
	}
	_ = c.SetDeadline(time.Time{})
	go k.reader()
	r, err := k.bus("Hello", nil)
	if err != nil {
		k.Close()
		return nil, err
	}
	k.Unique = r.firstString()
	return k, nil
}

// Chiudi chiude la connessione.
func (k *Conn) Close() { k.c.Close() }

func (k *Conn) reader() {
	defer func() {
		k.mu.Lock()
		for s, ch := range k.expectedList {
			close(ch)
			delete(k.expectedList, s)
		}
		k.mu.Unlock()
		close(k.closed)
		close(k.in)
	}()
	for {
		m, err := read(k.r)
		if err == errFormat {
			continue
		}
		if err != nil {
			k.err = err
			return
		}
		if m.kind == msgReply || m.kind == msgError {
			k.mu.Lock()
			ch, ok := k.expectedList[m.response]
			delete(k.expectedList, m.response)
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
func (k *Conn) send(m *message, mark func(uint32)) error {
	k.wmu.Lock()
	defer k.wmu.Unlock()
	m.serial = k.serial.Add(1)
	if mark != nil {
		mark(m.serial)
	}
	_, err := k.c.Write(m.bytes())
	return err
}

// chiama spedisce una chiamata e aspetta la risposta (anche d'errore).
func (k *Conn) call(m *message, within time.Duration) (*message, error) {
	ch := make(chan *message, 1)
	var s uint32
	err := k.send(m, func(n uint32) {
		s = n
		k.mu.Lock()
		k.expectedList[n] = ch
		k.mu.Unlock()
	})
	if err != nil {
		return nil, err
	}
	select {
	case r, ok := <-ch:
		if !ok {
			return nil, i18n.Errorf("D-Bus connection closed")
		}
		return r, nil
	case <-time.After(within):
		k.mu.Lock()
		delete(k.expectedList, s)
		k.mu.Unlock()
		return nil, i18n.Errorf("no reply from the bus")
	}
}

// bus chiama un metodo di org.freedesktop.DBus.
func (k *Conn) bus(method string, c *body) (*message, error) {
	m := &message{order: binary.LittleEndian, kind: msgCall,
		path: "/org/freedesktop/DBus", iface: "org.freedesktop.DBus", member: method,
		dest: "org.freedesktop.DBus"}
	if c != nil {
		m.signature, m.body = c.signature, c.b
	}
	r, err := k.call(m, 10*time.Second)
	if err != nil {
		return nil, err
	}
	if r.kind == msgError {
		return nil, fmt.Errorf("%s: %s", r.errMsg, r.firstString())
	}
	return r, nil
}
