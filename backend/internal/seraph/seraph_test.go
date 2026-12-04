// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
package seraph

import (
	"bufio"
	"encoding/binary"
	"io"
	"net"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func scrivi(t *testing.T, p, testo string) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(p, []byte(testo), 0o644); err != nil {
		t.Fatal(err)
	}
}

func TestUtentiESessioni(t *testing.T) {
	d := t.TempDir()
	scrivi(t, filepath.Join(d, "passwd"), "root:x:0:0:root:/root:/bin/bash\n"+
		"guido:x:1000:1000:Guido Cauli,,,:/home/guido:/bin/bash\n"+
		"servizio:x:1001:1001::/var/lib/s:/usr/sbin/nologin\n"+
		"anna:x:1002:1002::/home/anna:/bin/zsh\n"+
		"greeter:x:964:964::/var/lib/greeter:/bin/bash\n"+
		"strano;rm:x:1003:1003::/tmp:/bin/bash\n")
	scrivi(t, filepath.Join(d, "login.defs"), "UID_MIN 1000\nUID_MAX 60000\n")
	scrivi(t, filepath.Join(d, "shells"), "/bin/bash\n")
	t.Setenv("COREWM_SERAPH_PASSWD", filepath.Join(d, "passwd"))
	t.Setenv("COREWM_SERAPH_LOGIN_DEFS", filepath.Join(d, "login.defs"))
	t.Setenv("COREWM_SERAPH_SHELLS", filepath.Join(d, "shells"))
	t.Setenv("COREWM_SERAPH_CONFIG", filepath.Join(d, "seraph.toml"))
	t.Setenv("COREWM_SERAPH_STATE", filepath.Join(d, "state.json"))
	u, err := Users()
	if err != nil {
		t.Fatal(err)
	}
	// anna ha zsh, che non è in /etc/shells; root e greeter sono fuori intervallo
	if len(u) != 1 || u[0].Name != "guido" || u[0].Full != "Guido Cauli" {
		t.Fatalf("utenti: %+v", u)
	}

	t.Setenv("XDG_DATA_DIRS", d)
	scrivi(t, filepath.Join(d, "wayland-sessions", "corewm.desktop"),
		"[Desktop Entry]\nName=Core:WM\nExec=corewm-session --x \"a b\"\nDesktopNames=CoreWM;\nType=Application\n")
	scrivi(t, filepath.Join(d, "wayland-sessions", "nascosta.desktop"), "[Desktop Entry]\nName=N\nExec=n\nHidden=true\n")
	scrivi(t, filepath.Join(d, "wayland-sessions", "manca.desktop"), "[Desktop Entry]\nName=M\nExec=m\nTryExec=/non/esiste\n")
	s := Sessions()
	if len(s) != 1 || s[0].ID != "corewm" || len(s[0].Argv) != 3 || s[0].Argv[2] != "a b" {
		t.Fatalf("sessioni: %+v", s)
	}
	if s[0].Env[1] != "XDG_CURRENT_DESKTOP=CoreWM" {
		t.Fatalf("ambiente: %v", s[0].Env)
	}

	if err := Remember("guido", "corewm"); err != nil {
		t.Fatal(err)
	}
	if l := LoadLast(); l.User != "guido" || l.Session != "corewm" {
		t.Fatalf("ultima: %+v", l)
	}
	if Remember("guido", "altra") == nil || Remember("x;y", "corewm") == nil {
		t.Fatal("valori non validi accettati")
	}
	// utenti nascosti: niente elenco né ultimo utente
	scrivi(t, filepath.Join(d, "seraph.toml"), "hide_users = true\n")
	info, err := Load()
	if err != nil || len(info.Users) != 0 || info.Last.User != "" || info.Last.Session != "corewm" {
		t.Fatalf("nascosti: %+v %v", info, err)
	}
}

// il ponte con greetd: richieste in righe, risposte anche spezzate in più pezzi
func TestPonteGreetd(t *testing.T) {
	d := t.TempDir()
	sock := filepath.Join(d, "greetd.sock")
	l, err := net.Listen("unix", sock)
	if err != nil {
		t.Fatal(err)
	}
	defer l.Close()
	ricevuto := make(chan string, 1)
	go func() {
		c, err := l.Accept()
		if err != nil {
			return
		}
		defer c.Close()
		var n uint32
		_ = binary.Read(c, binary.NativeEndian, &n)
		b := make([]byte, n)
		_, _ = io.ReadFull(c, b)
		ricevuto <- string(b)
		r := []byte(`{"type":"auth_message","auth_message_type":"secret","auth_message":"Password: "}`)
		h := make([]byte, 4)
		binary.NativeEndian.PutUint32(h, uint32(len(r)))
		// a pezzi: la lunghezza, metà messaggio, il resto
		_, _ = c.Write(h)
		time.Sleep(30 * time.Millisecond)
		_, _ = c.Write(r[:10])
		time.Sleep(30 * time.Millisecond)
		_, _ = c.Write(r[10:])
	}()
	in, scriviIn := io.Pipe()
	esci, out := io.Pipe()
	go func() { _ = Bridge(sock, in, out); out.Close() }()
	// un tipo sconosciuto non passa
	_, _ = scriviIn.Write([]byte("{\"type\":\"rm -rf\"}\n{\"type\":\"create_session\",\"username\":\"guido\"}\n"))
	if r := <-ricevuto; !strings.Contains(r, `"create_session"`) || !strings.Contains(r, `"guido"`) {
		t.Fatalf("richiesta: %s", r)
	}
	riga, err := bufio.NewReader(esci).ReadString('\n')
	if err != nil || !strings.Contains(riga, `"auth_message_type":"secret"`) {
		t.Fatalf("risposta: %q %v", riga, err)
	}
	scriviIn.Close()
}
