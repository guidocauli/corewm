// Core:WM — Guido Cauli <guido.cauli@gmail.com>
package comp

import (
	"bufio"
	"encoding/json"
	"net"
	"path/filepath"
	"testing"
)

// finto compositore: risponde come corewm-ion
func fake(t *testing.T) string {
	t.Helper()
	p := filepath.Join(t.TempDir(), "corewm.sock")
	l, err := net.Listen("unix", p)
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { l.Close() })
	go func() {
		for {
			c, err := l.Accept()
			if err != nil {
				return
			}
			go func(c net.Conn) {
				defer c.Close()
				r := bufio.NewReader(c)
				for {
					row, err := r.ReadBytes('\n')
					if err != nil {
						return
					}
					var req map[string]any
					json.Unmarshal(row, &req)
					switch req["cmd"] {
					case "workspaces":
						c.Write([]byte(`{"ok":true,"workspaces":[{"number":1,"name":"1","active":true,"visible":true,"urgent":false,"windows":2},{"number":4,"name":"4","active":false,"visible":false,"urgent":true,"windows":1}]}` + "\n"))
					case "go":
						if req["number"].(float64) > 99 {
							c.Write([]byte(`{"ok":false,"error":"numero di spazio non valido"}` + "\n"))
						} else {
							c.Write([]byte(`{"ok":true}` + "\n"))
						}
					case "subscribe":
						c.Write([]byte(`{"event":"state","workspaces":[{"number":2,"active":true}],"windows":[]}` + "\n"))
						return
					}
				}
			}(c)
		}
	}()
	return p
}

func TestIPC(t *testing.T) {
	t.Setenv("COREWM_SOCK", fake(t))
	if !Active() {
		t.Fatal("il socket c'è")
	}
	s, err := Workspaces()
	if err != nil || len(s) != 2 || !s[0].Active || !s[1].Urgent {
		t.Fatalf("%v %+v", err, s)
	}
	if err := Command("go", map[string]any{"number": 3}); err != nil {
		t.Fatal(err)
	}
	if err := Command("go", map[string]any{"number": 300}); err == nil || err.Error() != "numero di spazio non valido" {
		t.Fatalf("errore atteso, ho %v", err)
	}
	var seenOne State
	if err := Follow(func(s State) { seenOne = s }); err != nil {
		t.Fatal(err)
	}
	if len(seenOne.Workspaces) != 1 || seenOne.Workspaces[0].Number != 2 {
		t.Fatalf("%+v", seenOne)
	}
}

func TestWithoutCompositor(t *testing.T) {
	t.Setenv("COREWM_SOCK", "")
	if Active() {
		t.Fatal("senza socket non è attivo")
	}
	if _, err := Workspaces(); err == nil {
		t.Fatal("errore atteso")
	}
}
