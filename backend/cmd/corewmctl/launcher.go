// corewmctl — Guido Cauli <guido.cauli@gmail.com>
//
// launcher-entries --follow: avanzamento, contatori e richieste di
// attenzione che le app pubblicano per il loro tasto nella barra con
// com.canonical.Unity.LauncherEntry (Firefox, Thunderbird, Chromium e le app
// Electron, KDE e GTK che lo usano). Una riga JSON a ogni cambio:
//   {"firefox.desktop": {"count": 3, "progress": 0.42, "urgent": false}}
// (count e progress solo se l'app li rende visibili).

package main

import (
	"encoding/json"
	"os"
	"strings"
	"sync"
	"time"

	"github.com/godbus/dbus/v5"
)

// LauncherEntry: quello che un'app mostra sul suo tasto
type LauncherEntry struct {
	Count    *int64   `json:"count,omitempty"`
	Progress *float64 `json:"progress,omitempty"`
	Urgent   bool     `json:"urgent,omitempty"`
}

// launcherApply: le proprietà di un segnale Update sullo stato dell'app
// (solo quelle presenti cambiano, come dice la specifica)
func launcherApply(st map[string]*launcherRaw, uri string, props map[string]dbus.Variant) {
	id := strings.TrimPrefix(uri, "application://")
	if id == "" || len(id) > 255 {
		return
	}
	r := st[id]
	if r == nil {
		if len(st) > 512 {
			return
		}
		r = &launcherRaw{}
		st[id] = r
	}
	for k, v := range props {
		switch k {
		case "count":
			switch n := v.Value().(type) {
			case int64:
				r.count = n
			case int32:
				r.count = int64(n)
			case uint32:
				r.count = int64(n)
			case uint64:
				r.count = int64(n)
			}
		case "count-visible":
			r.countVisible, _ = v.Value().(bool)
		case "progress":
			if f, ok := v.Value().(float64); ok {
				r.progress = min(1, max(0, f))
			}
		case "progress-visible":
			r.progressVisible, _ = v.Value().(bool)
		case "urgent":
			r.urgent, _ = v.Value().(bool)
		}
	}
}

type launcherRaw struct {
	count                         int64
	progress                      float64
	countVisible, progressVisible bool
	urgent                        bool
}

func launcherView(st map[string]*launcherRaw) map[string]LauncherEntry {
	out := map[string]LauncherEntry{}
	for id, r := range st {
		e := LauncherEntry{Urgent: r.urgent}
		if r.countVisible {
			c := r.count
			e.Count = &c
		}
		if r.progressVisible {
			p := r.progress
			e.Progress = &p
		}
		if e.Count != nil || e.Progress != nil || e.Urgent {
			out[id] = e
		}
	}
	return out
}

func cmdLauncherEntries(args []string) error {
	conn, err := dbus.ConnectSessionBus()
	if err != nil {
		return err
	}
	defer conn.Close()
	if err := conn.AddMatchSignal(dbus.WithMatchInterface("com.canonical.Unity.LauncherEntry"),
		dbus.WithMatchMember("Update")); err != nil {
		return err
	}
	// chi esce dal bus non aggiorna più: il suo stato si toglie
	_ = conn.AddMatchSignal(dbus.WithMatchInterface("org.freedesktop.DBus"), dbus.WithMatchMember("NameOwnerChanged"))
	ch := make(chan *dbus.Signal, 64)
	conn.Signal(ch)
	st := map[string]*launcherRaw{}
	mittente := map[string]string{} // id app → nome unico sul bus
	var mu sync.Mutex
	ultimo := ""
	stampa := func() {
		b, _ := json.Marshal(launcherView(st))
		if string(b) != ultimo {
			ultimo = string(b)
			os.Stdout.Write(append(b, '\n'))
		}
	}
	stampa()
	// più segnali di fila (avanzamento): una riga ogni 250 ms al massimo
	t := time.NewTimer(time.Hour)
	t.Stop()
	attesa := false
	for {
		select {
		case s, ok := <-ch:
			if !ok {
				return nil
			}
			mu.Lock()
			switch s.Name {
			case "com.canonical.Unity.LauncherEntry.Update":
				if len(s.Body) >= 2 {
					uri, _ := s.Body[0].(string)
					props, _ := s.Body[1].(map[string]dbus.Variant)
					launcherApply(st, uri, props)
					mittente[strings.TrimPrefix(uri, "application://")] = s.Sender
				}
			case "org.freedesktop.DBus.NameOwnerChanged":
				if len(s.Body) >= 3 {
					nome, _ := s.Body[0].(string)
					nuovo, _ := s.Body[2].(string)
					if strings.HasPrefix(nome, ":") && nuovo == "" {
						for id, m := range mittente {
							if m == nome {
								delete(st, id)
								delete(mittente, id)
							}
						}
					}
				}
			}
			if !attesa {
				attesa = true
				t.Reset(250 * time.Millisecond)
			}
			mu.Unlock()
		case <-t.C:
			mu.Lock()
			attesa = false
			stampa()
			mu.Unlock()
		}
	}
}
