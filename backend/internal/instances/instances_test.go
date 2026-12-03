// istanze_test.go — Guido Cauli <guido.cauli@gmail.com>

package instances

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
func fake(t *testing.T, rootDir string, pid, ppid int, comm, exe string, env map[string]string) {
	t.Helper()
	d := filepath.Join(rootDir, strconv.Itoa(pid))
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

func init() { consoleOf = func(string) string { return "" } }

func TestSameSession(t *testing.T) {
	here := map[string]string{"WAYLAND_DISPLAY": "wayland-1", "XDG_SESSION_ID": "5"}
	// avviato da systemd --user: senza sessione logind ma sul nostro display
	if !sameSession(map[string]string{"WAYLAND_DISPLAY": "wayland-1"}, here) {
		t.Fatal("stesso display: stessa sessione")
	}
	if sameSession(map[string]string{"WAYLAND_DISPLAY": "wayland-0", "XDG_SESSION_ID": "5"}, here) {
		t.Fatal("display diverso: sessione diversa")
	}
	if !sameSession(map[string]string{}, here) {
		t.Fatal("senza indizi non si segnala")
	}
	if n, _ := Program([]string{"env", "-u", "GTK_THEME", "firefox"}); n != "firefox" {
		t.Fatalf("env -u: %q", n)
	}
}

func TestProgram(t *testing.T) {
	cases := []struct {
		argv []string
		name string
		fp   bool
	}{
		{[]string{"/usr/bin/firefox", "%u"}, "firefox", false},
		{[]string{"env", "MOZ_ENABLE_WAYLAND=1", "firefox"}, "firefox", false},
		{[]string{"flatpak", "run", "--branch=stable", "org.mozilla.firefox"}, "firefox", true},
		{[]string{"code", "--new-window"}, "code", false},
	}
	for _, c := range cases {
		n, fp := Program(c.argv)
		if n != c.name || fp != c.fp {
			t.Errorf("%v: %q %v", c.argv, n, fp)
		}
	}
	got := Insert([]string{"env", "A=1", "firefox", "url"}, []string{"--profile", "/p"})
	if !reflect.DeepEqual(got, []string{"env", "A=1", "firefox", "--profile", "/p", "url"}) {
		t.Errorf("Inserisci: %v", got)
	}
}

func TestFind(t *testing.T) {
	rootDir := t.TempDir()
	oldOne := proc
	proc = rootDir
	t.Cleanup(func() { proc = oldOne })
	t.Setenv("XDG_SESSION_ID", "5")
	t.Setenv("XDG_VTNR", "3")
	t.Setenv("WAYLAND_DISPLAY", "")
	t.Setenv("DISPLAY", "")
	// firefox nella sessione 2 (tty2), con un figlio; e uno nostro
	fake(t, rootDir, 100, 1, "firefox", "/usr/lib/firefox/firefox", map[string]string{"XDG_SESSION_ID": "2", "XDG_VTNR": "2"})
	fake(t, rootDir, 101, 100, "Isolated Web Co", "/usr/lib/firefox/firefox", map[string]string{"XDG_SESSION_ID": "2"})
	fake(t, rootDir, 200, 1, "chrome", "/opt/google/chrome/chrome", map[string]string{"XDG_SESSION_ID": "5"})
	c := Find("firefox")
	if c == nil || len(c.Processes) != 1 || c.Processes[0].PID != 100 || c.Processes[0].Session != "tty2" || !c.Separable {
		t.Fatalf("firefox: %+v", c)
	}
	// chrome è aperto solo qui: nessun conflitto
	if c := Find("google-chrome-stable"); c != nil {
		t.Fatalf("chrome qui segnalato: %+v", c)
	}
	if Find("thunderbird") != nil {
		t.Fatal("thunderbird non c'è")
	}
}

func TestClose(t *testing.T) {
	vs, vv := report, alive
	t.Cleanup(func() { report, alive = vs, vv })
	dead := map[int]bool{}
	var signals []int
	report = func(pid int, s syscall.Signal) error { signals = append(signals, pid); dead[pid] = true; return nil }
	alive = func(pid int) bool { return !dead[pid] }
	c := &Conflict{Program: "firefox", Processes: []Process{{PID: 100}, {PID: 300}}}
	if err := Close(c, time.Second); err != nil {
		t.Fatal(err)
	}
	if len(signals) != 2 {
		t.Fatalf("segnali: %v", signals)
	}
	// uno che non esce
	report = func(pid int, s syscall.Signal) error { return nil }
	alive = func(int) bool { return true }
	if Close(c, 300*time.Millisecond) == nil {
		t.Fatal("doveva scadere")
	}
}

func TestProfile(t *testing.T) {
	t.Setenv("XDG_DATA_HOME", t.TempDir())
	t.Setenv("XDG_VTNR", "3")
	a, err := ProfileArgs("firefox")
	if err != nil || a[0] != "--profile" || !strings.HasSuffix(a[1], "profiles/firefox-tty3") {
		t.Fatalf("%v %v", a, err)
	}
	if st, err := os.Stat(a[1]); err != nil || !st.IsDir() {
		t.Fatal("cartella del profilo assente")
	}
	a, _ = ProfileArgs("chromium")
	if !strings.HasPrefix(a[0], "--user-data-dir=") {
		t.Fatalf("%v", a)
	}
	if _, err := ProfileArgs("gimp"); err == nil {
		t.Fatal("gimp non è separabile")
	}
}

func TestOnlySingleInstance(t *testing.T) {
	rootDir := t.TempDir()
	oldOne := proc
	proc = rootDir
	t.Cleanup(func() { proc = oldOne })
	t.Setenv("XDG_SESSION_ID", "5")
	t.Setenv("WAYLAND_DISPLAY", "")
	t.Setenv("DISPLAY", "")
	// un terminale aperto in un'altra sessione non è un conflitto
	fake(t, rootDir, 300, 1, "foot", "/usr/bin/foot", map[string]string{"XDG_SESSION_ID": "2"})
	if c := Find("foot"); c != nil {
		t.Fatalf("foot segnalato: %+v", c)
	}
	fake(t, rootDir, 400, 1, "soffice.bin", "/usr/lib/libreoffice/program/soffice.bin", map[string]string{"XDG_SESSION_ID": "2"})
	if c := Find("libreoffice"); c == nil || !c.Separable {
		t.Fatalf("libreoffice: %+v", c)
	}
}
