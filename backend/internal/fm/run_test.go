// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
package fm

import (
	"os"
	"path/filepath"
	"testing"
)

func TestRunArgs(t *testing.T) {
	d := t.TempDir()
	scr := func(n, testo string, modo os.FileMode) string {
		p := filepath.Join(d, n)
		if err := os.WriteFile(p, []byte(testo), modo); err != nil {
			t.Fatal(err)
		}
		return p
	}
	e := scr("prog", "#!/bin/sh\n", 0o755)
	if a, err := RunArgs(e); err != nil || len(a) != 1 || a[0] != e {
		t.Fatalf("eseguibile: %v %v", a, err)
	}
	b := scr("b.sh", "#!/usr/bin/env bash\necho\n", 0o644)
	if a, err := RunArgs(b); err != nil || len(a) != 3 || a[0] != "/usr/bin/env" || a[1] != "bash" || a[2] != b {
		t.Fatalf("script con #!: %v %v", a, err)
	}
	s := scr("s.SH", "echo\n", 0o644)
	if a, err := RunArgs(s); err != nil || a[0] != "sh" || a[1] != s {
		t.Fatalf("script senza #!: %v %v", a, err)
	}
	if _, err := RunArgs(scr("t.txt", "x", 0o644)); err == nil {
		t.Fatal("un .txt non eseguibile si esegue")
	}
	if _, err := RunArgs(d); err == nil {
		t.Fatal("una cartella si esegue")
	}
}
