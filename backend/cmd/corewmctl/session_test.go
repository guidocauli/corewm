// corewmctl — Guido Cauli <guido.cauli@gmail.com>
package main

import (
	"os"
	"path/filepath"
	"testing"
)

// la scelta del dialogo di fine sessione vale una volta e precede [servizi]
func TestRestoreDecision(t *testing.T) {
	t.Setenv("XDG_STATE_HOME", t.TempDir())
	os.MkdirAll(filepath.Dir(sessionFile()), 0o700)
	scrivi := func(s string) {
		if err := os.WriteFile(nextLoginFile(), []byte(s), 0o600); err != nil {
			t.Fatal(err)
		}
	}
	if restoreDecision("off", false) || !restoreDecision("restore", false) {
		t.Fatal("senza scelta vale la configurazione")
	}
	scrivi("restore\n")
	if !restoreDecision("off", false) {
		t.Fatal("restore")
	}
	// consumata: si torna alla configurazione
	if restoreDecision("off", false) {
		t.Fatal("la scelta vale una volta")
	}
	scrivi("skip\n")
	if restoreDecision("restore", false) {
		t.Fatal("skip")
	}
	scrivi("skip\n")
	if !restoreDecision("off", true) {
		t.Fatal("--force")
	}
	if _, err := os.Stat(nextLoginFile()); err == nil {
		t.Fatal("anche --force consuma la scelta")
	}
}
