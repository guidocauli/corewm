// pkg_test.go — corewmctl, Guido Cauli <guido.cauli@gmail.com>

package main

import (
	"os"
	"path/filepath"
	"syscall"
	"testing"
	"time"
)

// Chi guarda l'uscita sparisce (pipe chiusa) e arriva un SIGTERM: il
// comando arriva comunque in fondo.
func TestPassaFinoInFondo(t *testing.T) {
	fatto := filepath.Join(t.TempDir(), "fatto")
	r, w, err := os.Pipe()
	if err != nil {
		t.Fatal(err)
	}
	prima := os.Stdout
	os.Stdout = w
	defer func() { os.Stdout = prima; w.Close() }()
	r.Close()
	go func() {
		time.Sleep(200 * time.Millisecond)
		syscall.Kill(os.Getpid(), syscall.SIGTERM)
	}()
	err = passa([]string{"sh", "-c", "for i in 1 2 3 4 5; do echo riga; sleep 0.1; done; touch " + fatto}, nil)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(fatto); err != nil {
		t.Fatal("comando interrotto")
	}
}
