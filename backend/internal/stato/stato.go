// Package stato controlla se gli host rispondono.
// Core:WM — Guido Cauli <guido.cauli@gmail.com>
//
// Per ogni host si prova la porta di ssh (TCP, 3 secondi); se non risponde,
// un ping. Stati: "su" (ssh risponde), "ping" (risponde solo al ping),
// "giu" (niente), "manutenzione" (non si controlla).
package stato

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
type Stato struct {
	Host  string `json:"host"`
	Stato string `json:"stato"`
	Ms    int64  `json:"ms"`
	Ora   string `json:"ora"`
}

// Sonda: per le prove si può sostituire.
type Sonda struct {
	TCP  func(ctx context.Context, indirizzo string) (time.Duration, error)
	Ping func(ctx context.Context, host string) bool
}

// Predefinita usa la rete e il comando ping.
var Predefinita = Sonda{
	TCP: func(ctx context.Context, indirizzo string) (time.Duration, error) {
		inizio := time.Now()
		var d net.Dialer
		c, err := d.DialContext(ctx, "tcp", indirizzo)
		if err != nil {
			return 0, err
		}
		c.Close()
		return time.Since(inizio), nil
	},
	Ping: func(ctx context.Context, host string) bool {
		return exec.CommandContext(ctx, "ping", "-c", "1", "-W", "2", host).Run() == nil
	},
}

// Controlla un host: porta del protocollo (ssh di serie, o quella data), poi ping.
func (s Sonda) Controlla(ctx context.Context, h hosts.Host, portaSerie int) Stato {
	st := Stato{Host: h.Nome, Ora: time.Now().Format(time.RFC3339)}
	if h.Manutenzione {
		st.Stato = "manutenzione"
		return st
	}
	// host web e ftp: la porta del loro protocollo; un indirizzo URL dà il nome
	dest, porta := h.Destinazione()
	if porta == 0 {
		porta = portaSerie
	}
	if porta == 0 {
		porta = 22
	}
	c, annulla := context.WithTimeout(ctx, 3*time.Second)
	defer annulla()
	if d, err := s.TCP(c, net.JoinHostPort(dest, strconv.Itoa(porta))); err == nil {
		st.Stato, st.Ms = "su", d.Milliseconds()
		return st
	}
	c2, annulla2 := context.WithTimeout(ctx, 4*time.Second)
	defer annulla2()
	if s.Ping(c2, dest) {
		st.Stato = "ping"
		return st
	}
	st.Stato = "giu"
	return st
}

// Tutti controlla gli host in parallelo (al massimo 16 alla volta).
func (s Sonda) Tutti(ctx context.Context, elenco []hosts.Host, portaSerie int) []Stato {
	out := make([]Stato, len(elenco))
	posti := make(chan struct{}, 16)
	var wg sync.WaitGroup
	for i, h := range elenco {
		wg.Add(1)
		go func(i int, h hosts.Host) {
			defer wg.Done()
			posti <- struct{}{}
			defer func() { <-posti }()
			out[i] = s.Controlla(ctx, h, portaSerie)
		}(i, h)
	}
	wg.Wait()
	return out
}
