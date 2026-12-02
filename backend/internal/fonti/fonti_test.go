// fonti_test.go — Guido Cauli <guido.cauli@gmail.com>

package fonti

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
	ch chan Notifica
}

func (b *buffer) Write(p []byte) (int, error) {
	for _, r := range bytes.Split(bytes.TrimSpace(p), []byte("\n")) {
		var n Notifica
		if json.Unmarshal(r, &n) == nil {
			b.ch <- n
		}
	}
	return len(p), nil
}

func aspetta(t *testing.T, ch chan Notifica) Notifica {
	t.Helper()
	select {
	case n := <-ch:
		return n
	case <-time.After(8 * time.Second):
		t.Fatal("nessuna notifica")
	}
	return Notifica{}
}

func TestComandoEFile(t *testing.T) {
	dir := t.TempDir()
	log := filepath.Join(dir, "x.log")
	os.WriteFile(log, []byte("vecchia riga ERROR\n"), 0o644)
	b := &buffer{ch: make(chan Notifica, 20)}
	u := NuovaUscita(b)
	ctx, ferma := context.WithCancel(context.Background())
	defer ferma()
	go Avvia(ctx, []config.Fonte{
		{Nome: "disco", Tipo: "comando", Parametri: []string{"5", "echo '!disco pieno'"}},
		{Nome: "log", Tipo: "file", Parametri: []string{log, "ERROR"}},
	}, u)
	n := aspetta(t, b.ch)
	if n.Fonte != "disco" || n.Testo != "disco pieno" || n.Urgenza != "critica" {
		t.Fatalf("comando: %+v", n)
	}
	time.Sleep(2500 * time.Millisecond)
	f, _ := os.OpenFile(log, os.O_APPEND|os.O_WRONLY, 0)
	f.WriteString("info ignorata\nERROR nuovo guasto\n")
	f.Close()
	n = aspetta(t, b.ch)
	if n.Fonte != "log" || !strings.Contains(n.Testo, "nuovo guasto") {
		t.Fatalf("file: %+v", n)
	}
}

func TestLimite(t *testing.T) {
	b := &buffer{ch: make(chan Notifica, 100)}
	u := NuovaUscita(b)
	u.Limite = 3
	for i := 0; i < 10; i++ {
		u.Invia(Notifica{Fonte: "a", Testo: "x"})
	}
	if len(b.ch) != 3 {
		t.Fatalf("limite: %d", len(b.ch))
	}
}

func TestLivelloDi(t *testing.T) {
	casi := map[string]string{
		"2026-12-02 ERROR disk full":     "err",
		"[warn] temperatura alta":        "warning",
		"level=warning msg=x":            "warning",
		"kernel: CRITICAL battery":       "crit",
		"servizio partito":               "",
		"terrore nella notte":            "",
		"WARNING: error count increased": "err",
		"debug: dettagli":                "debug",
	}
	for r, atteso := range casi {
		if g := LivelloDi(r); g != atteso {
			t.Errorf("LivelloDi(%q) = %q, atteso %q", r, g, atteso)
		}
	}
}
