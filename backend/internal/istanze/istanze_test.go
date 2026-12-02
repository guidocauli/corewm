// istanze_test.go — Guido Cauli <guido.cauli@gmail.com>

package istanze

import (
	"os"
	"path/filepath"
	"reflect"
	"strconv"
	"strings"
	"syscall"
	"testing"
	"time"
)

// un processo finto in /proc
func finto(t *testing.T, radice string, pid, ppid int, comm, exe string, env map[string]string) {
	t.Helper()
	d := filepath.Join(radice, strconv.Itoa(pid))
	if err := os.MkdirAll(d, 0o755); err != nil {
		t.Fatal(err)
	}
	os.WriteFile(filepath.Join(d, "comm"), []byte(comm+"\n"), 0o644)
	os.WriteFile(filepath.Join(d, "stat"), []byte(strconv.Itoa(pid)+" ("+comm+") S "+strconv.Itoa(ppid)+" 1 1"), 0o644)
	os.Symlink(exe, filepath.Join(d, "exe"))
	var b strings.Builder
	for k, v := range env {
		b.WriteString(k + "=" + v + "\x00")
	}
	os.WriteFile(filepath.Join(d, "environ"), []byte(b.String()), 0o644)
}

func init() { consoleDi = func(string) string { return "" } }

func TestStessaSessione(t *testing.T) {
	qui := map[string]string{"WAYLAND_DISPLAY": "wayland-1", "XDG_SESSION_ID": "5"}
	// avviato da systemd --user: senza sessione logind ma sul nostro display
	if !stessaSessione(map[string]string{"WAYLAND_DISPLAY": "wayland-1"}, qui) {
		t.Fatal("stesso display: stessa sessione")
	}
	if stessaSessione(map[string]string{"WAYLAND_DISPLAY": "wayland-0", "XDG_SESSION_ID": "5"}, qui) {
		t.Fatal("display diverso: sessione diversa")
	}
	if !stessaSessione(map[string]string{}, qui) {
		t.Fatal("senza indizi non si segnala")
	}
	if n, _ := Programma([]string{"env", "-u", "GTK_THEME", "firefox"}); n != "firefox" {
		t.Fatalf("env -u: %q", n)
	}
}

func TestProgramma(t *testing.T) {
	casi := []struct {
		argv []string
		nome string
		fp   bool
	}{
		{[]string{"/usr/bin/firefox", "%u"}, "firefox", false},
		{[]string{"env", "MOZ_ENABLE_WAYLAND=1", "firefox"}, "firefox", false},
		{[]string{"flatpak", "run", "--branch=stable", "org.mozilla.firefox"}, "firefox", true},
		{[]string{"code", "--new-window"}, "code", false},
	}
	for _, c := range casi {
		n, fp := Programma(c.argv)
		if n != c.nome || fp != c.fp {
			t.Errorf("%v: %q %v", c.argv, n, fp)
		}
	}
	got := Inserisci([]string{"env", "A=1", "firefox", "url"}, []string{"--profile", "/p"})
	if !reflect.DeepEqual(got, []string{"env", "A=1", "firefox", "--profile", "/p", "url"}) {
		t.Errorf("Inserisci: %v", got)
	}
}

func TestCerca(t *testing.T) {
	radice := t.TempDir()
	vecchio := proc
	proc = radice
	t.Cleanup(func() { proc = vecchio })
	t.Setenv("XDG_SESSION_ID", "5")
	t.Setenv("XDG_VTNR", "3")
	t.Setenv("WAYLAND_DISPLAY", "")
	t.Setenv("DISPLAY", "")
	// firefox nella sessione 2 (tty2), con un figlio; e uno nostro
	finto(t, radice, 100, 1, "firefox", "/usr/lib/firefox/firefox", map[string]string{"XDG_SESSION_ID": "2", "XDG_VTNR": "2"})
	finto(t, radice, 101, 100, "Isolated Web Co", "/usr/lib/firefox/firefox", map[string]string{"XDG_SESSION_ID": "2"})
	finto(t, radice, 200, 1, "chrome", "/opt/google/chrome/chrome", map[string]string{"XDG_SESSION_ID": "5"})
	c := Cerca("firefox")
	if c == nil || len(c.Processi) != 1 || c.Processi[0].PID != 100 || c.Processi[0].Sessione != "tty2" || !c.Separabile {
		t.Fatalf("firefox: %+v", c)
	}
	// chrome è aperto solo qui: nessun conflitto
	if c := Cerca("google-chrome-stable"); c != nil {
		t.Fatalf("chrome qui segnalato: %+v", c)
	}
	if Cerca("thunderbird") != nil {
		t.Fatal("thunderbird non c'è")
	}
}

func TestChiudi(t *testing.T) {
	vs, vv := segnala, vivo
	t.Cleanup(func() { segnala, vivo = vs, vv })
	morto := map[int]bool{}
	var segnali []int
	segnala = func(pid int, s syscall.Signal) error { segnali = append(segnali, pid); morto[pid] = true; return nil }
	vivo = func(pid int) bool { return !morto[pid] }
	c := &Conflitto{Programma: "firefox", Processi: []Processo{{PID: 100}, {PID: 300}}}
	if err := Chiudi(c, time.Second); err != nil {
		t.Fatal(err)
	}
	if len(segnali) != 2 {
		t.Fatalf("segnali: %v", segnali)
	}
	// uno che non esce
	segnala = func(pid int, s syscall.Signal) error { return nil }
	vivo = func(int) bool { return true }
	if Chiudi(c, 300*time.Millisecond) == nil {
		t.Fatal("doveva scadere")
	}
}

func TestProfilo(t *testing.T) {
	t.Setenv("XDG_DATA_HOME", t.TempDir())
	t.Setenv("XDG_VTNR", "3")
	a, err := ArgomentiProfilo("firefox")
	if err != nil || a[0] != "--profile" || !strings.HasSuffix(a[1], "profili/firefox-tty3") {
		t.Fatalf("%v %v", a, err)
	}
	if st, err := os.Stat(a[1]); err != nil || !st.IsDir() {
		t.Fatal("cartella del profilo assente")
	}
	a, _ = ArgomentiProfilo("chromium")
	if !strings.HasPrefix(a[0], "--user-data-dir=") {
		t.Fatalf("%v", a)
	}
	if _, err := ArgomentiProfilo("gimp"); err == nil {
		t.Fatal("gimp non è separabile")
	}
}

func TestSoloQuelliAUnaIstanza(t *testing.T) {
	radice := t.TempDir()
	vecchio := proc
	proc = radice
	t.Cleanup(func() { proc = vecchio })
	t.Setenv("XDG_SESSION_ID", "5")
	t.Setenv("WAYLAND_DISPLAY", "")
	t.Setenv("DISPLAY", "")
	// un terminale aperto in un'altra sessione non è un conflitto
	finto(t, radice, 300, 1, "foot", "/usr/bin/foot", map[string]string{"XDG_SESSION_ID": "2"})
	if c := Cerca("foot"); c != nil {
		t.Fatalf("foot segnalato: %+v", c)
	}
	finto(t, radice, 400, 1, "soffice.bin", "/usr/lib/libreoffice/program/soffice.bin", map[string]string{"XDG_SESSION_ID": "2"})
	if c := Cerca("libreoffice"); c == nil || !c.Separabile {
		t.Fatalf("libreoffice: %+v", c)
	}
}
