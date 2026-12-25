package fm

import (
	"context"
	"errors"
	"io"
	"os"
	"path/filepath"
	"testing"
)

// rotto: un disco che si interrompe leggendo, dopo i primi byte
type disco = Local

type rotto struct{ disco }

type lettoreRotto struct{ dati []byte }

func (l *lettoreRotto) Read(b []byte) (int, error) {
	if len(l.dati) == 0 {
		return 0, errors.New("volume caduto")
	}
	n := copy(b, l.dati)
	l.dati = l.dati[n:]
	return n, nil
}
func (l *lettoreRotto) Close() error { return nil }

func (rotto) Open(p string) (io.ReadCloser, error) { return &lettoreRotto{dati: []byte("metà")}, nil }

func soloFile(t *testing.T, dir string, attesi ...string) {
	t.Helper()
	l, _ := os.ReadDir(dir)
	var nomi []string
	for _, v := range l {
		nomi = append(nomi, v.Name())
	}
	if len(nomi) != len(attesi) {
		t.Fatalf("%s: %v, attesi %v", dir, nomi, attesi)
	}
}

func TestSostituisciFallito(t *testing.T) {
	d := t.TempDir()
	da, a := filepath.Join(d, "da"), filepath.Join(d, "a")
	os.Mkdir(da, 0o755)
	os.Mkdir(a, 0o755)
	os.WriteFile(filepath.Join(da, "f.odt"), []byte("contenuto nuovo"), 0o644)
	os.WriteFile(filepath.Join(a, "f.odt"), []byte("originale"), 0o600)
	tr := &Transfer{From: rotto{}, A: Local{}, Paths: []string{filepath.Join(da, "f.odt")}, Folder: a, Conflict: Replace}
	if _, err := tr.Run(context.Background()); err == nil {
		t.Fatal("nessun errore")
	}
	if b, _ := os.ReadFile(filepath.Join(a, "f.odt")); string(b) != "originale" {
		t.Fatalf("originale perso: %q", b)
	}
	soloFile(t, a, "f.odt")
	// un nome nuovo copiato a metà non resta
	os.Remove(filepath.Join(a, "f.odt"))
	if _, err := tr.Run(context.Background()); err == nil {
		t.Fatal("nessun errore")
	}
	soloFile(t, a)
	// riuscita: più corto dell'originale, niente code del vecchio
	os.WriteFile(filepath.Join(a, "f.odt"), make([]byte, 100000), 0o644)
	tr = &Transfer{From: Local{}, A: Local{}, Paths: []string{filepath.Join(da, "f.odt")}, Folder: a, Conflict: Replace}
	if _, err := tr.Run(context.Background()); err != nil {
		t.Fatal(err)
	}
	if b, _ := os.ReadFile(filepath.Join(a, "f.odt")); string(b) != "contenuto nuovo" {
		t.Fatalf("%d byte", len(b))
	}
	soloFile(t, a, "f.odt")
}

// lo stesso file da una cartella collegata: non si perde
func TestSostituisciStessoFile(t *testing.T) {
	d := t.TempDir()
	vera, link := filepath.Join(d, "vera"), filepath.Join(d, "link")
	os.Mkdir(vera, 0o755)
	os.Symlink(vera, link)
	os.WriteFile(filepath.Join(vera, "f"), []byte("dati"), 0o644)
	for _, sposta := range []bool{false, true} {
		tr := &Transfer{From: Local{}, A: Local{}, Paths: []string{filepath.Join(link, "f")}, Folder: vera, Conflict: Replace, Move: sposta}
		if _, err := tr.Run(context.Background()); err == nil {
			t.Fatal("nessun errore")
		}
		if b, _ := os.ReadFile(filepath.Join(vera, "f")); string(b) != "dati" {
			t.Fatal("file perso")
		}
	}
	soloFile(t, vera, "f")
}
