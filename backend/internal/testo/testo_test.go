// Core:Edit — Guido Cauli <guido.cauli@gmail.com>

package testo

import (
	"errors"
	"os"
	"path/filepath"
	"testing"
)

func TestDecodificaCodifica(t *testing.T) {
	casi := []struct {
		dati        string
		fine, codif string
		testo       string
	}{
		{"a\nb\n", "lf", "utf-8", "a\nb\n"},
		{"a\r\nb\r\n", "crlf", "utf-8", "a\nb\n"},
		{"a\r\nb\n", "lf", "utf-8", "a\r\nb\n"}, // misto: resta com'è
		{"caff\xe8\n", "lf", "latin1", "caffè\n"},
		{"", "lf", "utf-8", ""},
	}
	for _, c := range casi {
		f, err := Decodifica([]byte(c.dati))
		if err != nil || f.Testo != c.testo || f.Fine != c.fine || f.Codifica != c.codif {
			t.Fatalf("%q: %+v %v", c.dati, f, err)
		}
		b, err := Codifica(f.Testo, f.Fine, f.Codifica)
		if err != nil || string(b) != c.dati {
			t.Fatalf("%q: andata e ritorno %q %v", c.dati, b, err)
		}
	}
	if _, err := Decodifica([]byte("a\x00b")); !errors.Is(err, ErrNonTesto) {
		t.Fatal("NUL:", err)
	}
	if _, err := Codifica("€", "lf", "latin1"); err == nil {
		t.Fatal("€ in Latin-1")
	}
}

func provaScrittura(t *testing.T, leggi func(string) (File, error), scrivi func(string, []byte, string) (string, error), dir string) {
	t.Helper()
	p := filepath.Join(dir, "nuovo.conf")
	f, err := leggi(p)
	if err != nil || f.Esiste || f.Impronta != Assente || !f.Scrivib {
		t.Fatalf("nuovo: %+v %v", f, err)
	}
	h, err := scrivi(p, []byte("uno\n"), Assente)
	if err != nil {
		t.Fatal(err)
	}
	if _, err := scrivi(p, []byte("x"), Assente); !errors.Is(err, ErrCambiato) {
		t.Fatal("deve rifiutare: c'è già", err)
	}
	// permessi e inode restano
	os.Chmod(p, 0o600)
	st1, _ := os.Stat(p)
	f, err = leggi(p)
	if err != nil || f.Testo != "uno\n" || f.Impronta != h || f.Modo != "600" {
		t.Fatalf("lettura: %+v %v", f, err)
	}
	h2, err := scrivi(p, []byte("due\n"), h)
	if err != nil {
		t.Fatal(err)
	}
	st2, _ := os.Stat(p)
	if !os.SameFile(st1, st2) || st2.Mode().Perm() != 0o600 {
		t.Fatal("il file non è più lo stesso o ha cambiato permessi")
	}
	b, _ := os.ReadFile(p)
	if string(b) != "due\n" {
		t.Fatalf("contenuto %q", b)
	}
	// cambiato da fuori: rifiuto, il file resta
	os.WriteFile(p, []byte("altro\n"), 0o600)
	if _, err := scrivi(p, []byte("tre\n"), h2); !errors.Is(err, ErrCambiato) {
		t.Fatal("cambiato:", err)
	}
	if b, _ := os.ReadFile(p); string(b) != "altro\n" {
		t.Fatalf("sovrascritto: %q", b)
	}
	// senza controllo si scrive
	if _, err := scrivi(p, []byte("tre\n"), ""); err != nil {
		t.Fatal(err)
	}
	// un collegamento simbolico resta collegamento
	l := filepath.Join(dir, "link.conf")
	os.Symlink(p, l)
	if _, err := scrivi(l, []byte("quattro\n"), ""); err != nil {
		t.Fatal(err)
	}
	if fi, _ := os.Lstat(l); fi.Mode()&os.ModeSymlink == 0 {
		t.Fatal("il collegamento è diventato un file")
	}
	if b, _ := os.ReadFile(p); string(b) != "quattro\n" {
		t.Fatalf("collegamento: %q", b)
	}
	// nessun file temporaneo resta
	if m, _ := filepath.Glob(filepath.Join(dir, ".corewm-edit-*")); len(m) > 0 {
		t.Fatal("temporanei rimasti:", m)
	}
	// cartella e cartella che manca
	if _, err := leggi(dir); err == nil {
		t.Fatal("una cartella si apre")
	}
	if _, err := leggi(filepath.Join(dir, "no", "x")); err == nil {
		t.Fatal("cartella che manca")
	}
	if _, err := leggi(filepath.Join(dir, "bin")); err == nil {
		os.WriteFile(filepath.Join(dir, "bin"), []byte{1, 0, 2}, 0o644)
	}
	if _, err := leggi(filepath.Join(dir, "bin")); !errors.Is(err, ErrNonTesto) {
		t.Fatal("binario:", err)
	}
	// nomi strani: spazi, apici, $
	s := filepath.Join(dir, "a b'c $d.txt")
	if _, err := scrivi(s, []byte("ok"), Assente); err != nil {
		t.Fatal(err)
	}
	if f, err := leggi(s); err != nil || f.Testo != "ok" {
		t.Fatalf("nome strano: %+v %v", f, err)
	}
}

func TestLocale(t *testing.T) {
	provaScrittura(t, Leggi, Scrivi, t.TempDir())
}

// ssh finto: esegue il comando in locale (come farebbe la shell remota)
func TestRemoto(t *testing.T) {
	bin := t.TempDir()
	finto := "#!/bin/sh\n# salta le opzioni fino a --, poi il comando alla shell\nwhile [ \"$1\" != -- ]; do shift; done; shift\nexec sh -c \"$*\"\n"
	if err := os.WriteFile(filepath.Join(bin, "ssh"), []byte(finto), 0o755); err != nil {
		t.Fatal(err)
	}
	base := []string{filepath.Join(bin, "ssh"), "-p", "2222", "utente@host"}
	provaScrittura(t,
		func(p string) (File, error) { return LeggiRemoto(base, p) },
		func(p string, d []byte, h string) (string, error) { return ScriviRemoto(base, p, d, h) },
		t.TempDir())
	// un nome che comincia con «-» (relativo alla cartella attuale)
	cwd, _ := os.Getwd()
	dir := t.TempDir()
	os.Chdir(dir)
	defer os.Chdir(cwd)
	if _, err := ScriviRemoto(base, "-n.txt", []byte("x"), Assente); err != nil {
		t.Fatal("nome con -:", err)
	}
	if b, _ := os.ReadFile(filepath.Join(dir, "-n.txt")); string(b) != "x" {
		t.Fatalf("nome con -: %q", b)
	}
	// host che non risponde
	falso := []string{"false", "host"}
	if _, err := LeggiRemoto(falso, "/x"); err == nil {
		t.Fatal("ssh fallito senza errore")
	}
}

// La connessione che cade a metà: lo script remoto vede la fine
// dell'ingresso, e il file sull'host non deve cambiare.
func TestRemotoInterrotto(t *testing.T) {
	bin, dir := t.TempDir(), t.TempDir()
	// arrivano solo i primi 3 byte
	finto := "#!/bin/sh\nwhile [ \"$1\" != -- ]; do shift; done; shift\nhead -c 3 | sh -c \"$*\"\n"
	os.WriteFile(filepath.Join(bin, "ssh"), []byte(finto), 0o755)
	p := filepath.Join(dir, "conf")
	os.WriteFile(p, []byte("contenuto di prima"), 0o640)
	if _, err := ScriviRemoto([]string{filepath.Join(bin, "ssh"), "u@h"}, p, []byte("contenuto nuovo"), ""); err == nil {
		t.Fatal("scrittura interrotta senza errore")
	}
	if b, _ := os.ReadFile(p); string(b) != "contenuto di prima" {
		t.Fatalf("il file è cambiato: %q", b)
	}
	if m, _ := filepath.Glob(filepath.Join(dir, ".corewm-edit-*")); len(m) > 0 {
		t.Fatal("temporanei rimasti:", m)
	}
}
