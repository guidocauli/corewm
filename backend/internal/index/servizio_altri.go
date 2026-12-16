//go:build !linux

// servizio_altri.go — Core:Index — Guido Cauli <guido.cauli@gmail.com>
//
// Senza inotify: una scansione all'avvio e poi ogni 30 minuti.

package index

import (
	"context"
	"log"
	"time"
)

func PrioritaBassa() {}

func (d *DB) Servizio(ctx context.Context, avanza func(Avanzamento)) error {
	blocco, ok, err := Blocca(d.path)
	if err != nil {
		return err
	}
	if !ok {
		return ErrOccupato
	}
	defer blocco.Libera()
	for {
		if _, err := d.Scansiona(ctx, Carica(), avanza); err != nil && ctx.Err() == nil {
			log.Printf("scan: %v", err)
		}
		select {
		case <-ctx.Done():
			return nil
		case <-time.After(30 * time.Minute):
		}
	}
}
