// Package stato controlla se gli host rispondono.
// Core:WM — Guido Cauli <guido.cauli@gmail.com>
//
// Per ogni host si prova la porta di ssh (TCP, 3 secondi); se non risponde,
// un ping. Stati: "su" (ssh risponde), "ping" (risponde solo al ping),
// "giu" (niente), "manutenzione" (non si controlla).
package status

import (
	"context"
	"net"
	"os/exec"
	"strconv"
	"sync"
	"time"

	"corewm/internal/hosts"
)

// Stato di un host in un controllo.
type State struct {
	Host  string `json:"host"`
	State string `json:"state"`
	Ms    int64  `json:"ms"`
	Now   string `json:"time"`
}

// Sonda: per le prove si può sostituire.
type Probe struct {
	TCP  func(ctx context.Context, address string) (time.Duration, error)
	Ping func(ctx context.Context, host string) bool
}

// Predefinita usa la rete e il comando ping.
var Default = Probe{
	TCP: func(ctx context.Context, address string) (time.Duration, error) {
		begin := time.Now()
		var d net.Dialer
		c, err := d.DialContext(ctx, "tcp", address)
		if err != nil {
			return 0, err
		}
		c.Close()
		return time.Since(begin), nil
	},
	Ping: func(ctx context.Context, host string) bool {
		return exec.CommandContext(ctx, "ping", "-c", "1", "-W", "2", host).Run() == nil
	},
}

// Controlla un host: porta del protocollo (ssh di serie, o quella data), poi ping.
func (s Probe) Check(ctx context.Context, h hosts.Host, defaultPort int) State {
	st := State{Host: h.Name, Now: time.Now().Format(time.RFC3339)}
	if h.Maintenance {
		st.State = "maintenance"
		return st
	}
	// host web e ftp: la porta del loro protocollo; un indirizzo URL dà il nome
	dest, port := h.Destination()
	if port == 0 {
		port = defaultPort
	}
	if port == 0 {
		port = 22
	}
	c, cancel := context.WithTimeout(ctx, 3*time.Second)
	defer cancel()
	if d, err := s.TCP(c, net.JoinHostPort(dest, strconv.Itoa(port))); err == nil {
		st.State, st.Ms = "up", d.Milliseconds()
		return st
	}
	c2, cancel2 := context.WithTimeout(ctx, 4*time.Second)
	defer cancel2()
	if s.Ping(c2, dest) {
		st.State = "ping"
		return st
	}
	st.State = "down"
	return st
}

// Tutti controlla gli host in parallelo (al massimo 16 alla volta).
func (s Probe) All(ctx context.Context, items []hosts.Host, defaultPort int) []State {
	out := make([]State, len(items))
	spots := make(chan struct{}, 16)
	var wg sync.WaitGroup
	for i, h := range items {
		wg.Add(1)
		go func(i int, h hosts.Host) {
			defer wg.Done()
			spots <- struct{}{}
			defer func() { <-spots }()
			out[i] = s.Check(ctx, h, defaultPort)
		}(i, h)
	}
	wg.Wait()
	return out
}
