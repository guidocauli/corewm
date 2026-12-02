// apri_test.go — corewmctl, Guido Cauli <guido.cauli@gmail.com>

package main

import (
	"os"
	"path/filepath"
	"testing"
)

func TestTipoDi(t *testing.T) {
	if tp, b := tipoDi("https://example.org/a"); tp != "x-scheme-handler/https" || b != "https://example.org/a" {
		t.Fatalf("https: %q %q", tp, b)
	}
	if tp, _ := tipoDi("mailto:a@b.it"); tp != "x-scheme-handler/mailto" {
		t.Fatalf("mailto: %q", tp)
	}
	d := t.TempDir()
	f := filepath.Join(d, "doc.pdf")
	os.WriteFile(f, []byte("%PDF-1.4"), 0o644)
	if tp, b := tipoDi("file://" + f); tp != "application/pdf" || b != f {
		t.Fatalf("file://: %q %q", tp, b)
	}
	strano := filepath.Join(d, "note:lunedì.txt")
	os.WriteFile(strano, []byte("x"), 0o644)
	vecchia, _ := os.Getwd()
	os.Chdir(d)
	defer os.Chdir(vecchia)
	if tp, b := tipoDi("note:lunedì.txt"); tp != "text/plain" || b != strano {
		t.Fatalf("file con i due punti: %q %q", tp, b)
	}
	if tp, _ := tipoDi(d); tp != "inode/directory" {
		t.Fatalf("cartella: %q", tp)
	}
}

func TestXdgOpenDiSistema(t *testing.T) {
	nostro, vero := t.TempDir(), t.TempDir()
	os.WriteFile(filepath.Join(nostro, "xdg-open"), []byte("#!/bin/sh\nexec /x/core-open \"$@\"\n"), 0o755)
	os.WriteFile(filepath.Join(vero, "xdg-open"), []byte("#!/bin/sh\n# xdg-open di sistema\n"), 0o755)
	t.Setenv("PATH", nostro+string(os.PathListSeparator)+vero)
	if p := xdgOpenDiSistema(); p != filepath.Join(vero, "xdg-open") {
		t.Fatalf("trovato %q", p)
	}
}
