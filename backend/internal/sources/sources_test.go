// fonti_test.go — Guido Cauli <guido.cauli@gmail.com>

package sources

import (
	"bytes"
	"context"
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"corewm/internal/config"
)

type buffer struct {
	ch chan Notify
}

func (b *buffer) Write(p []byte) (int, error) {
	for _, r := range bytes.Split(bytes.TrimSpace(p), []byte("\n")) {
		var n Notify
		if json.Unmarshal(r, &n) == nil {
			b.ch <- n
		}
	}
	return len(p), nil
}

func wait(t *testing.T, ch chan Notify) Notify {
	t.Helper()
	select {
	case n := <-ch:
		return n
	case <-time.After(8 * time.Second):
		t.Fatal("nessuna notifica")
	}
	return Notify{}
}

func TestCommandAndFile(t *testing.T) {
	dir := t.TempDir()
	log := filepath.Join(dir, "x.log")
	os.WriteFile(log, []byte("vecchia riga ERROR\n"), 0o644)
	b := &buffer{ch: make(chan Notify, 20)}
	u := NewOutput(b)
	ctx, stop := context.WithCancel(context.Background())
	defer stop()
	go Start(ctx, []config.Source{
		{Name: "disk", Kind: "command", Params: []string{"5", "echo '!disco pieno'"}},
		{Name: "log", Kind: "file", Params: []string{log, "ERROR"}},
	}, u)
	n := wait(t, b.ch)
	if n.Source != "disk" || n.Text != "disco pieno" || n.Urgency != "critical" {
		t.Fatalf("comando: %+v", n)
	}
	time.Sleep(2500 * time.Millisecond)
	f, _ := os.OpenFile(log, os.O_APPEND|os.O_WRONLY, 0)
	f.WriteString("info ignorata\nERROR nuovo guasto\n")
	f.Close()
	n = wait(t, b.ch)
	if n.Source != "log" || !strings.Contains(n.Text, "nuovo guasto") {
		t.Fatalf("file: %+v", n)
	}
}

func TestLimit(t *testing.T) {
	b := &buffer{ch: make(chan Notify, 100)}
	u := NewOutput(b)
	u.Limit = 3
	for i := 0; i < 10; i++ {
		u.Send(Notify{Source: "a", Text: "x"})
	}
	if len(b.ch) != 3 {
		t.Fatalf("limite: %d", len(b.ch))
	}
}

func TestLevelOf(t *testing.T) {
	cases := map[string]string{
		"2026-12-02 ERROR disk full":     "err",
		"[warn] temperatura alta":        "warning",
		"level=warning msg=x":            "warning",
		"kernel: CRITICAL battery":       "crit",
		"servizio partito":               "",
		"terrore nella notte":            "",
		"WARNING: error count increased": "err",
		"debug: dettagli":                "debug",
	}
	for r, expected := range cases {
		if g := LevelOf(r); g != expected {
			t.Errorf("LivelloDi(%q) = %q, atteso %q", r, g, expected)
		}
	}
}

func TestRigheInnocue(t *testing.T) {
	if !harmless("accounts-daemon", "couldn't list homed users: GDBus.Error:org.freedesktop.DBus.Error.NameHasNoOwner: …") {
		t.Error("homed")
	}
	if !harmless("accounts-daemon", "Unable to open /etc/tcb: File o directory non esistente") {
		t.Error("tcb")
	}
	if harmless("sshd", "Unable to open /etc/tcb") || harmless("accounts-daemon", "segfault") {
		t.Error("troppo largo")
	}
}
