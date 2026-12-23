// corewmctl — Guido Cauli <guido.cauli@gmail.com>
package main

import (
	"os"
	"path/filepath"
	"strings"
	"testing"

	"corewm/internal/config"
)

func TestPtyMerge(t *testing.T) {
	t.Setenv("XDG_STATE_HOME", t.TempDir())
	// cw-a: collegata dalla finestra del pid 4242 (il collegamento è questo
	// processo, vivo); cw-b: senza client; cw-c: un client ma senza finestra
	// di Core:WM; altro: non è di Core:WM; stato orfano di cw-z: si toglie
	writePtyState("cw-a", ptyState{Terminal: 4242, Wrapper: os.Getpid()})
	writePtyState("cw-b", ptyState{Detached: true})
	writePtyState("cw-z", ptyState{Terminal: 1, Wrapper: 999999})
	out := []byte(`{"sessions":[
	 {"name":"cw-a","attached":1,"created":"2026-12-21T10:00:00Z","cmd":"/bin/bash","cwd":"/home/guido"},
	 {"name":"cw-b","attached":0,"created":"2026-12-21T09:00:00Z","cmd":"/bin/bash"},
	 {"name":"cw-c","attached":1,"created":"2026-12-21T11:00:00Z","cmd":"env -u XAUTHORITY DISPLAY=:0 /bin/zsh"},
	 {"name":"lavoro","attached":0,"created":"2026-12-21T08:00:00Z","cmd":"/bin/bash"}],"jobs":[]}`)
	l, err := ptyMerge(out)
	if err != nil {
		t.Fatal(err)
	}
	if len(l) != 3 || l[0].Name != "cw-b" || l[1].Name != "cw-a" || l[2].Name != "cw-c" {
		t.Fatalf("%+v", l)
	}
	if l[1].Cmd != "/bin/bash" || l[2].Cmd != "/bin/zsh" {
		t.Fatalf("comandi: %+v", l)
	}
	if !l[0].Detached || l[1].Detached || l[1].Terminal != 4242 || l[2].Detached || l[2].Terminal != 0 {
		t.Fatalf("%+v", l)
	}
	if _, err := os.Stat(filepath.Join(ptyStateDir(), "cw-z.json")); err == nil {
		t.Fatal("stato orfano non tolto")
	}
	if _, ok := readPtyState("cw-b"); !ok {
		t.Fatal("stato di una sessione viva tolto")
	}
}

func TestPtyName(t *testing.T) {
	for _, n := range []string{"cw-1221-094229-c758f1", "cw-a"} {
		if !ptyName.MatchString(n) {
			t.Error(n)
		}
	}
	for _, n := range []string{"lavoro", "cw-", "cw-a b", "cw-../x", "-cw-a"} {
		if ptyName.MatchString(n) {
			t.Error(n)
		}
	}
	if !ptyName.MatchString(newPtyName()) {
		t.Fatal(newPtyName())
	}
}

func TestPtyModeOff(t *testing.T) {
	g := config.General{Services: map[string]string{"detachable_terminals": "off"}}
	if ptyMode(g) != "off" {
		t.Fatal("off")
	}
	t.Setenv("PATH", t.TempDir())
	if ptyMode(config.General{}) != "off" {
		t.Fatal("senza ptscry")
	}
}

func TestPtyShell(t *testing.T) {
	env := map[string]string{"SHELL": "/bin/zsh", "WAYLAND_DISPLAY": "wayland-1", "DISPLAY": ":0", "PATH": "/a b:/c", "XAUTHORITY": ""}
	c := ptyShell(func(k string) (string, bool) { v, ok := env[k]; return v, ok })
	if c[0] != "env" || c[len(c)-1] != "/bin/zsh" {
		t.Fatal(c)
	}
	j := "|" + strings.Join(c, "|") + "|"
	for _, x := range []string{"|WAYLAND_DISPLAY=wayland-1|", "|DISPLAY=:0|", "|PATH=/a b:/c|", "|-u|XAUTHORITY|", "|-u|COREWM_SOCK|"} {
		if !strings.Contains(j, x) {
			t.Errorf("manca %s in %s", x, j)
		}
	}
	if strings.Contains(j, "-u|XDG_RUNTIME_DIR") {
		t.Error(j)
	}
	if c = ptyShell(func(string) (string, bool) { return "", false }); c[len(c)-1] != "/bin/sh" {
		t.Error(c)
	}
}

func TestPtyEnvScript(t *testing.T) {
	r := ptyEnvScript([]byte("DISPLAY=:1\x00WAYLAND_DISPLAY=wayland-1\x00PATH=/a'b:/c\x00ALTRO=x\x00"))
	for _, x := range []string{"export DISPLAY=':1'\n", "export WAYLAND_DISPLAY='wayland-1'\n", `export PATH='/a'\''b:/c'` + "\n", "unset XAUTHORITY\n"} {
		if !strings.Contains(r, x) {
			t.Errorf("manca %q in %q", x, r)
		}
	}
	if strings.Contains(r, "ALTRO") || strings.Contains(r, "unset XDG_RUNTIME_DIR") {
		t.Error(r)
	}
}
