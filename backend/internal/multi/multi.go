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
type Event struct {
	Host     string `json:"host"`
	Row      string `json:"line,omitempty"`
	Error    bool   `json:"error,omitempty"` // la riga viene da stderr
	End      bool   `json:"end,omitempty"`
	Code     int    `json:"code"`
	Duration int64  `json:"duration_ms,omitempty"`
}

// Bersagli risolve la scelta in un elenco di host noti, in ordine e senza doppi.
func Targets(inv *hosts.Inventory, choice string) []hosts.Host {
	everyone := inv.List()
	seen := map[string]bool{}
	var out []hosts.Host
	add := func(h hosts.Host) {
		if !seen[h.Name] {
			seen[h.Name] = true
			out = append(out, h)
		}
	}
	for _, p := range strings.Split(choice, ",") {
		p = strings.TrimSpace(p)
		if p == "" {
			continue
		}
		k, v, ha := strings.Cut(p, ":")
		switch {
		case p == "tutti" || p == "all":
			for _, h := range everyone {
				add(h)
			}
		case ha && (k == "group" || k == "gruppo"):
			for _, h := range everyone {
				if strings.EqualFold(h.Group, v) {
					add(h)
				}
			}
		case ha && (k == "environment" || k == "env" || k == "ambiente"):
			for _, h := range everyone {
				if strings.EqualFold(h.Environment, v) || strings.EqualFold(h.State, v) {
					add(h)
				}
			}
		default:
			foundIt := false
			for _, h := range everyone {
				if ok, _ := path.Match(p, h.Name); ok {
					add(h)
					foundIt = true
				}
			}
			// il nome di un gruppo da solo vale come gruppo
			if !foundIt {
				for _, h := range everyone {
					if strings.EqualFold(h.Group, p) {
						add(h)
						foundIt = true
					}
				}
			}
			// un host non elencato si prova lo stesso (inv.Risolvi applica le regole)
			if !foundIt && !strings.ContainsAny(p, "*?[") {
				add(inv.Resolve(p))
			}
		}
	}
	return out
}

// Argomenti: ssh senza domande (BatchMode), con un tempo massimo per la
// connessione, e il comando da eseguire sull'host.
func Args(h hosts.Host, imp map[string]string, command string) []string {
	argv := ssh.Args(h, imp)
	dest := argv[len(argv)-1]
	out := append([]string{}, argv[:len(argv)-1]...)
	out = append(out, "-o", "BatchMode=yes", "-o", "ConnectTimeout=8", "-o", "StrictHostKeyChecking=accept-new", "-T", dest, "--", command)
	return out
}

// Esegui lancia il comando su tutti gli host, al massimo `parallelo` alla
// volta, e manda gli eventi a `invia` (chiamata da una goroutine alla volta).
func Run(ctx context.Context, items []hosts.Host, imp map[string]string, command string, parallel int, limit time.Duration, send func(Event)) {
	if parallel < 1 {
		parallel = 8
	}
	var mu sync.Mutex
	dispatch := func(e Event) {
		mu.Lock()
		defer mu.Unlock()
		send(e)
	}
	spots := make(chan struct{}, parallel)
	var wg sync.WaitGroup
	for _, h := range items {
		wg.Add(1)
		go func(h hosts.Host) {
			defer wg.Done()
			spots <- struct{}{}
			defer func() { <-spots }()
			begin := time.Now()
			c, cancel := context.WithTimeout(ctx, limit)
			defer cancel()
			argv := Args(h, imp, command)
			cmd := exec.CommandContext(c, argv[0], argv[1:]...)
			out, _ := cmd.StdoutPipe()
			errp, _ := cmd.StderrPipe()
			if err := cmd.Start(); err != nil {
				dispatch(Event{Host: h.Name, Row: err.Error(), Error: true})
				dispatch(Event{Host: h.Name, End: true, Code: 127, Duration: time.Since(begin).Milliseconds()})
				return
			}
			var readings sync.WaitGroup
			read := func(r io.Reader, errMsg bool) {
				defer readings.Done()
				sc := bufio.NewScanner(r)
				sc.Buffer(make([]byte, 64*1024), 1024*1024)
				for sc.Scan() {
					dispatch(Event{Host: h.Name, Row: sc.Text(), Error: errMsg})
				}
			}
			readings.Add(2)
			go read(out, false)
			go read(errp, true)
			readings.Wait()
			err := cmd.Wait()
			code := 0
			if c.Err() == context.DeadlineExceeded {
				dispatch(Event{Host: h.Name, Row: "tempo scaduto (" + limit.String() + ")", Error: true})
				code = 124
			} else if err != nil {
				code = 1
				if ee, ok := err.(*exec.ExitError); ok {
					code = ee.ExitCode()
				}
			}
			dispatch(Event{Host: h.Name, End: true, Code: code, Duration: time.Since(begin).Milliseconds()})
		}(h)
	}
	wg.Wait()
}

// Gruppi elenca i gruppi degli host noti, in ordine.
func Groups(inv *hosts.Inventory) []string {
	m := map[string]bool{}
	for _, h := range inv.List() {
		if h.Group != "" {
			m[h.Group] = true
		}
	}
	out := make([]string, 0, len(m))
	for g := range m {
		out = append(out, g)
	}
	sort.Strings(out)
	return out
}
