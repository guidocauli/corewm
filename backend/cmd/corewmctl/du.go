// du.go — corewmctl, Guido Cauli <guido.cauli@gmail.com>
//
// corewmctl monarch du-serve: l'analisi dello spazio di Monarch. Richieste a
// righe JSON su stdin ({"id", "op", "path", "n"}), risposte e avanzamento a
// righe JSON su stdout:
//   scan PATH      analizza (un'analisi alla volta; una nuova ferma la vecchia)
//   cancel         ferma l'analisi in corso
//   list PATH [n]  contenuto di una cartella analizzata, dal più grande
//   top PATH [n]   i file più grandi sotto PATH
//   delete PATH    cancella e aggiorna l'albero
// Eventi: {"event":"progress", ...}, {"event":"scanned", ...}. Licenza GPL-3.0

package main

import (
	"bufio"
	"context"
	"encoding/json"
	"os"
	"sync"

	"corewm/internal/monarch"
)

type duRequest struct {
	ID   int    `json:"id"`
	Op   string `json:"op"`
	Path string `json:"path"`
	N    int    `json:"n"`
}

func duServe() error {
	// l'analisi legge tutto il disco: priorità bassa per CPU e I/O, così il
	// resto della sessione resta fluido mentre scansiona
	monarch.LowPriority()
	var du monarch.DU
	var muOut sync.Mutex
	enc := json.NewEncoder(os.Stdout)
	scrivi := func(v any) {
		muOut.Lock()
		defer muOut.Unlock()
		_ = enc.Encode(v)
	}
	rispondi := func(id int, payload any, err error) {
		if err != nil {
			scrivi(map[string]any{"id": id, "ok": false, "error": err.Error()})
			return
		}
		scrivi(map[string]any{"id": id, "ok": true, "payload": payload})
	}
	var muScan sync.Mutex
	var ferma context.CancelFunc
	var fatto chan struct{}
	annulla := func() {
		muScan.Lock()
		f, c := ferma, fatto
		muScan.Unlock()
		if f != nil {
			f()
			<-c
		}
	}
	in := bufio.NewScanner(os.Stdin)
	in.Buffer(make([]byte, 64*1024), 1<<20)
	for in.Scan() {
		var r duRequest
		if err := json.Unmarshal(in.Bytes(), &r); err != nil {
			continue
		}
		switch r.Op {
		case "scan":
			annulla()
			ctx, stop := context.WithCancel(context.Background())
			c := make(chan struct{})
			muScan.Lock()
			ferma, fatto = stop, c
			muScan.Unlock()
			go func(r duRequest) {
				defer close(c)
				err := du.Scan(ctx, r.Path, func(p monarch.DUProgress) {
					scrivi(map[string]any{"event": "progress", "progress": p})
				})
				if monarch.IsCancelled(err) {
					scrivi(map[string]any{"event": "cancelled", "path": r.Path})
					rispondi(r.ID, nil, err)
					return
				}
				if err == nil {
					scrivi(map[string]any{"event": "scanned", "progress": du.Progress(r.Path)})
				}
				rispondi(r.ID, du.Progress(r.Path), err)
			}(r)
		case "cancel":
			annulla()
			rispondi(r.ID, nil, nil)
		case "list":
			l, err := du.List(r.Path, r.N)
			rispondi(r.ID, l, err)
		case "top":
			l, err := du.Largest(r.Path, r.N)
			rispondi(r.ID, l, err)
		case "delete":
			rispondi(r.ID, nil, du.Delete(r.Path))
		default:
			rispondi(r.ID, nil, nil)
		}
	}
	annulla()
	return nil
}
