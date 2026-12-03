// apri_test.go — corewmctl, Guido Cauli <guido.cauli@gmail.com>

package main

import (
	"os"
	"path/filepath"
	"testing"
)

func TestKindOf(t *testing.T) {
	if tp, b := kindOf("https://example.org/a"); tp != "x-scheme-handler/https" || b != "https://example.org/a" {
		t.Fatalf("https: %q %q", tp, b)
	}
	if tp, _ := kindOf("mailto:a@b.it"); tp != "x-scheme-handler/mailto" {
		t.Fatalf("mailto: %q", tp)
	}
	d := t.TempDir()
	f := filepath.Join(d, "doc.pdf")
	os.WriteFile(f, []byte("%PDF-1.4"), 0o644)
	if tp, b := kindOf("file://" + f); tp != "application/pdf" || b != f {
		t.Fatalf("file://: %q %q", tp, b)
	}
	weird := filepath.Join(d, "note:lunedì.txt")
	os.WriteFile(weird, []byte("x"), 0o644)
	old, _ := os.Getwd()
	os.Chdir(d)
	defer os.Chdir(old)
	if tp, b := kindOf("note:lunedì.txt"); tp != "text/plain" || b != weird {
		t.Fatalf("file con i due punti: %q %q", tp, b)
	}
	if tp, _ := kindOf(d); tp != "inode/directory" {
		t.Fatalf("cartella: %q", tp)
	}
}

func TestSystemXdgOpen(t *testing.T) {
	isOurs, truth := t.TempDir(), t.TempDir()
	os.WriteFile(filepath.Join(isOurs, "xdg-open"), []byte("#!/bin/sh\nexec /x/core-open \"$@\"\n"), 0o755)
	os.WriteFile(filepath.Join(truth, "xdg-open"), []byte("#!/bin/sh\n# xdg-open di sistema\n"), 0o755)
	t.Setenv("PATH", isOurs+string(os.PathListSeparator)+truth)
	if p := systemXdgOpen(); p != filepath.Join(truth, "xdg-open") {
		t.Fatalf("trovato %q", p)
	}
}
