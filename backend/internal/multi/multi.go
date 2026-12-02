// Package multi esegue un comando su più host in parallelo, via ssh.
// Core:WM — Guido Cauli <guido.cauli@gmail.com>
//
// I bersagli si scelgono per nome (anche con * ? [abc]), per gruppo
// ("gruppo:cluster-pve" o il nome del gruppo), per ambiente
// ("ambiente:produzione") o tutti ("tutti"), separati da virgole.
// Ogni host manda le sue righe man mano e alla fine il codice di uscita.
package multi

import (
	"bufio"
	"context"
	"io"
	"os/exec"
	"path"
	"sort"
	"strings"
	"sync"
	"time"

	"corewm/internal/hosts"
	"corewm/internal/ssh"
)

// Evento è una riga di uscita di un host (Riga) o la sua fine (Fine).
type Evento struct {
	Host   string `json:"host"`
	Riga   string `json:"riga,omitempty"`
	Errore bool   `json:"errore,omitempty"` // la riga viene da stderr
	Fine   bool   `json:"fine,omitempty"`
	Codice int    `json:"codice"`
	Durata int64  `json:"durata_ms,omitempty"`
}

// Bersagli risolve la scelta in un elenco di host noti, in ordine e senza doppi.
func Bersagli(inv *hosts.Inventario, scelta string) []hosts.Host {
	tutti := inv.Elenco()
	visti := map[string]bool{}
	var out []hosts.Host
	aggiungi := func(h hosts.Host) {
		if !visti[h.Nome] {
			visti[h.Nome] = true
			out = append(out, h)
		}
	}
	for _, p := range strings.Split(scelta, ",") {
		p = strings.TrimSpace(p)
		if p == "" {
			continue
		}
		k, v, ha := strings.Cut(p, ":")
		switch {
		case p == "tutti" || p == "all":
			for _, h := range tutti {
				aggiungi(h)
			}
		case ha && (k == "gruppo" || k == "group"):
			for _, h := range tutti {
				if strings.EqualFold(h.Gruppo, v) {
					aggiungi(h)
				}
			}
		case ha && (k == "ambiente" || k == "env"):
			for _, h := range tutti {
				if strings.EqualFold(h.Ambiente, v) || strings.EqualFold(h.Stato, v) {
					aggiungi(h)
				}
			}
		default:
			trovato := false
			for _, h := range tutti {
				if ok, _ := path.Match(p, h.Nome); ok {
					aggiungi(h)
					trovato = true
				}
			}
			// il nome di un gruppo da solo vale come gruppo
			if !trovato {
				for _, h := range tutti {
					if strings.EqualFold(h.Gruppo, p) {
						aggiungi(h)
						trovato = true
					}
				}
			}
			// un host non elencato si prova lo stesso (inv.Risolvi applica le regole)
			if !trovato && !strings.ContainsAny(p, "*?[") {
				aggiungi(inv.Risolvi(p))
			}
		}
	}
	return out
}

// Argomenti: ssh senza domande (BatchMode), con un tempo massimo per la
// connessione, e il comando da eseguire sull'host.
func Argomenti(h hosts.Host, imp map[string]string, comando string) []string {
	argv := ssh.Argomenti(h, imp)
	dest := argv[len(argv)-1]
	out := append([]string{}, argv[:len(argv)-1]...)
	out = append(out, "-o", "BatchMode=yes", "-o", "ConnectTimeout=8", "-o", "StrictHostKeyChecking=accept-new", "-T", dest, "--", comando)
	return out
}

// Esegui lancia il comando su tutti gli host, al massimo `parallelo` alla
// volta, e manda gli eventi a `invia` (chiamata da una goroutine alla volta).
func Esegui(ctx context.Context, elenco []hosts.Host, imp map[string]string, comando string, parallelo int, limite time.Duration, invia func(Evento)) {
	if parallelo < 1 {
		parallelo = 8
	}
	var mu sync.Mutex
	manda := func(e Evento) {
		mu.Lock()
		defer mu.Unlock()
		invia(e)
	}
	posti := make(chan struct{}, parallelo)
	var wg sync.WaitGroup
	for _, h := range elenco {
		wg.Add(1)
		go func(h hosts.Host) {
			defer wg.Done()
			posti <- struct{}{}
			defer func() { <-posti }()
			inizio := time.Now()
			c, annulla := context.WithTimeout(ctx, limite)
			defer annulla()
			argv := Argomenti(h, imp, comando)
			cmd := exec.CommandContext(c, argv[0], argv[1:]...)
			out, _ := cmd.StdoutPipe()
			errp, _ := cmd.StderrPipe()
			if err := cmd.Start(); err != nil {
				manda(Evento{Host: h.Nome, Riga: err.Error(), Errore: true})
				manda(Evento{Host: h.Nome, Fine: true, Codice: 127, Durata: time.Since(inizio).Milliseconds()})
				return
			}
			var letture sync.WaitGroup
			leggi := func(r io.Reader, errore bool) {
				defer letture.Done()
				sc := bufio.NewScanner(r)
				sc.Buffer(make([]byte, 64*1024), 1024*1024)
				for sc.Scan() {
					manda(Evento{Host: h.Nome, Riga: sc.Text(), Errore: errore})
				}
			}
			letture.Add(2)
			go leggi(out, false)
			go leggi(errp, true)
			letture.Wait()
			err := cmd.Wait()
			codice := 0
			if c.Err() == context.DeadlineExceeded {
				manda(Evento{Host: h.Nome, Riga: "tempo scaduto (" + limite.String() + ")", Errore: true})
				codice = 124
			} else if err != nil {
				codice = 1
				if ee, ok := err.(*exec.ExitError); ok {
					codice = ee.ExitCode()
				}
			}
			manda(Evento{Host: h.Nome, Fine: true, Codice: codice, Durata: time.Since(inizio).Milliseconds()})
		}(h)
	}
	wg.Wait()
}

// Gruppi elenca i gruppi degli host noti, in ordine.
func Gruppi(inv *hosts.Inventario) []string {
	m := map[string]bool{}
	for _, h := range inv.Elenco() {
		if h.Gruppo != "" {
			m[h.Gruppo] = true
		}
	}
	out := make([]string, 0, len(m))
	for g := range m {
		out = append(out, g)
	}
	sort.Strings(out)
	return out
}
