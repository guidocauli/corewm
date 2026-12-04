// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
package seraph

import (
	"bufio"
	"encoding/binary"
	"encoding/json"
	"errors"
	"io"
	"net"
	"os"
	"sync"

	"corewm/internal/i18n"
)

// Ponte con greetd per il greeter: una richiesta JSON per riga su in (come
// il protocollo IPC di greetd: create_session, post_auth_message_response,
// start_session, cancel_session), ogni risposta di greetd come una riga JSON
// su out. Il protocollo di greetd vuole una lunghezza a 32 bit (ordine dei
// byte della macchina) prima di ogni messaggio: qui le letture sono
// complete anche quando il messaggio arriva a pezzi.
func Bridge(sock string, in io.Reader, out io.Writer) error {
	if sock == "" {
		sock = os.Getenv("GREETD_SOCK")
	}
	if sock == "" {
		return i18n.Errorf("GREETD_SOCK is not set: Seraph must be started by greetd")
	}
	c, err := net.Dial("unix", sock)
	if err != nil {
		return err
	}
	defer c.Close()

	var scrivi sync.Mutex
	riga := func(b []byte) {
		scrivi.Lock()
		defer scrivi.Unlock()
		_, _ = out.Write(append(b, '\n'))
	}
	fine := make(chan error, 2)
	// da greetd al greeter
	go func() {
		for {
			var n uint32
			if err := binary.Read(c, binary.NativeEndian, &n); err != nil {
				fine <- err
				return
			}
			if n > 1<<20 {
				fine <- errors.New("greetd: message too long")
				return
			}
			b := make([]byte, n)
			if _, err := io.ReadFull(c, b); err != nil {
				fine <- err
				return
			}
			if !json.Valid(b) {
				continue
			}
			riga(b)
		}
	}()
	// dal greeter a greetd: solo i tipi del protocollo, una riga alla volta
	go func() {
		sc := bufio.NewScanner(in)
		sc.Buffer(make([]byte, 64*1024), 1<<20)
		for sc.Scan() {
			var m map[string]any
			if json.Unmarshal(sc.Bytes(), &m) != nil {
				continue
			}
			switch m["type"] {
			case "create_session", "post_auth_message_response", "start_session", "cancel_session":
			default:
				continue
			}
			b, _ := json.Marshal(m)
			buf := make([]byte, 4, 4+len(b))
			binary.NativeEndian.PutUint32(buf, uint32(len(b)))
			if _, err := c.Write(append(buf, b...)); err != nil {
				fine <- err
				return
			}
		}
		fine <- sc.Err()
	}()
	err = <-fine
	if errors.Is(err, io.EOF) {
		return nil
	}
	return err
}
