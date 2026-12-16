//go:build linux

// servizio_test.go — Core:Index — Guido Cauli <guido.cauli@gmail.com>

package index

import (
	"context"
	"os"
	"path/filepath"
	"testing"
	"time"
)

// attendi finché la ricerca non dà n risultati (il servizio aspetta 2 s)
func attendi(t *testing.T, db *DB, q string, n int, nome ...string) []Risultato {
	t.Helper()
	for i := 0; i < 50; i++ {
		if r, _ := db.Cerca(Interpreta(q, 20)); len(r) == n && (len(nome) == 0 || (n > 0 && r[0].Name == nome[0])) {
			return r
		}
		time.Sleep(200 * time.Millisecond)
	}
	r, _ := db.Cerca(Interpreta(q, 20))
	t.Fatalf("%s: %d risultati invece di %d: %s", q, len(r), n, nomi(r))
	return nil
}

func TestServizio(t *testing.T) {
	dir, _, db := ambienteIndice(t)
	docs := filepath.Join(dir, "Documenti")
	ctx, stop := context.WithCancel(context.Background())
	fatto := make(chan error)
	go func() { fatto <- db.Servizio(ctx, nil) }()
	attendi(t, db, "fattur", 2)
	// un secondo servizio sullo stesso indice non parte
	if _, ok, _ := Blocca(db.path); ok {
		t.Fatal("blocco libero con il servizio attivo")
	}
	scrivi(t, filepath.Join(docs, "nuovo.txt"), "Migrazione del cluster Ceph verso Reef")
	attendi(t, db, "reef", 1)
	db.CambiaTag(filepath.Join(docs, "nuovo.txt"), []string{"urgente"}, nil)
	os.Rename(filepath.Join(docs, "nuovo.txt"), filepath.Join(docs, "progetti", "ceph.txt"))
	attendi(t, db, "#urgente reef", 1, "ceph.txt")
	os.MkdirAll(filepath.Join(docs, "lavoro"), 0o755)
	scrivi(t, filepath.Join(docs, "lavoro", "verbale.txt"), "verbale firewall")
	attendi(t, db, "firewall", 1)
	os.Rename(filepath.Join(docs, "lavoro"), filepath.Join(docs, "archivio"))
	attendi(t, db, "firewall in:"+filepath.Join(docs, "archivio"), 1)
	// dentro la cartella spostata si osserva ancora
	scrivi(t, filepath.Join(docs, "archivio", "altro.txt"), "secondo verbale firewall")
	attendi(t, db, "firewall", 2)
	// fuori dalle cartelle
	os.Rename(filepath.Join(docs, "archivio"), filepath.Join(dir, "fuori"))
	attendi(t, db, "firewall", 0)
	os.Remove(filepath.Join(docs, "progetti", "ceph.txt"))
	attendi(t, db, "reef", 0)
	stop()
	if err := <-fatto; err != nil {
		t.Fatal(err)
	}
}
