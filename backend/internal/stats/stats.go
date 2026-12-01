// Package stats legge le risorse della macchina locale da /proc e /sys.
//
// Core:WM — Guido Cauli <guido.cauli@gmail.com>
// Licenza GPL-3.0
package stats

import (
	"bufio"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"
	"time"
)

// Risorse è un'istantanea dello stato della macchina.
type Risorse struct {
	CPU        float64 `json:"cpu"`         // percentuale 0-100
	MemUsata   uint64  `json:"mem_usata"`   // byte
	MemTotale  uint64  `json:"mem_totale"`  // byte
	DiscoUsato uint64  `json:"disco_usato"` // byte, filesystem di /
	DiscoTot   uint64  `json:"disco_totale"`
	Carico     float64 `json:"carico"` // load average a 1 minuto
	RxBps      uint64  `json:"rx_bps"` // byte/s ricevuti (escluso lo)
	TxBps      uint64  `json:"tx_bps"`
	Batteria   int     `json:"batteria"` // -1 se assente
	InCarica   bool    `json:"in_carica"`
}

type cpuCampione struct{ attivo, totale uint64 }

func leggiCPU(root string) (cpuCampione, error) {
	f, err := os.Open(filepath.Join(root, "proc/stat"))
	if err != nil {
		return cpuCampione{}, err
	}
	defer f.Close()
	s := bufio.NewScanner(f)
	for s.Scan() {
		campi := strings.Fields(s.Text())
		if len(campi) < 5 || campi[0] != "cpu" {
			continue
		}
		var tot, idle uint64
		for i, c := range campi[1:] {
			v, _ := strconv.ParseUint(c, 10, 64)
			tot += v
			if i == 3 || i == 4 { // idle, iowait
				idle += v
			}
		}
		return cpuCampione{attivo: tot - idle, totale: tot}, nil
	}
	return cpuCampione{}, s.Err()
}

func leggiRete(root string) (rx, tx uint64) {
	f, err := os.Open(filepath.Join(root, "proc/net/dev"))
	if err != nil {
		return 0, 0
	}
	defer f.Close()
	s := bufio.NewScanner(f)
	for s.Scan() {
		riga := s.Text()
		i := strings.IndexByte(riga, ':')
		if i < 0 {
			continue
		}
		nome := strings.TrimSpace(riga[:i])
		if nome == "lo" {
			continue
		}
		c := strings.Fields(riga[i+1:])
		if len(c) < 9 {
			continue
		}
		r, _ := strconv.ParseUint(c[0], 10, 64)
		t, _ := strconv.ParseUint(c[8], 10, 64)
		rx += r
		tx += t
	}
	return rx, tx
}

func leggiMem(root string) (usata, totale uint64) {
	f, err := os.Open(filepath.Join(root, "proc/meminfo"))
	if err != nil {
		return 0, 0
	}
	defer f.Close()
	var disp uint64
	s := bufio.NewScanner(f)
	for s.Scan() {
		c := strings.Fields(s.Text())
		if len(c) < 2 {
			continue
		}
		v, _ := strconv.ParseUint(c[1], 10, 64)
		switch c[0] {
		case "MemTotal:":
			totale = v * 1024
		case "MemAvailable:":
			disp = v * 1024
		}
	}
	if totale >= disp {
		usata = totale - disp
	}
	return usata, totale
}

func leggiCarico(root string) float64 {
	b, err := os.ReadFile(filepath.Join(root, "proc/loadavg"))
	if err != nil {
		return 0
	}
	c := strings.Fields(string(b))
	if len(c) == 0 {
		return 0
	}
	v, _ := strconv.ParseFloat(c[0], 64)
	return v
}

func leggiBatteria(root string) (int, bool) {
	dirs, _ := filepath.Glob(filepath.Join(root, "sys/class/power_supply/BAT*"))
	for _, d := range dirs {
		b, err := os.ReadFile(filepath.Join(d, "capacity"))
		if err != nil {
			continue
		}
		v, err := strconv.Atoi(strings.TrimSpace(string(b)))
		if err != nil {
			continue
		}
		st, _ := os.ReadFile(filepath.Join(d, "status"))
		stato := strings.TrimSpace(string(st))
		return v, stato == "Charging" || stato == "Full"
	}
	return -1, false
}

// Leggi misura le risorse. CPU e rete richiedono due campioni a distanza di
// intervallo. root vale "/" sul sistema reale (diverso solo nei test).
func Leggi(root string, intervallo time.Duration) (Risorse, error) {
	c1, err := leggiCPU(root)
	if err != nil {
		return Risorse{}, err
	}
	rx1, tx1 := leggiRete(root)
	time.Sleep(intervallo)
	c2, _ := leggiCPU(root)
	rx2, tx2 := leggiRete(root)

	var r Risorse
	if dt := c2.totale - c1.totale; dt > 0 && c2.totale >= c1.totale {
		r.CPU = float64(c2.attivo-c1.attivo) / float64(dt) * 100
	}
	sec := intervallo.Seconds()
	if sec > 0 {
		if rx2 >= rx1 {
			r.RxBps = uint64(float64(rx2-rx1) / sec)
		}
		if tx2 >= tx1 {
			r.TxBps = uint64(float64(tx2-tx1) / sec)
		}
	}
	r.MemUsata, r.MemTotale = leggiMem(root)
	r.Carico = leggiCarico(root)
	var fs syscall.Statfs_t
	if err := syscall.Statfs(filepath.Join(root, "."), &fs); err == nil {
		bs := uint64(fs.Bsize)
		r.DiscoTot = fs.Blocks * bs
		r.DiscoUsato = (fs.Blocks - fs.Bfree) * bs
	}
	r.Batteria, r.InCarica = leggiBatteria(root)
	return r, nil
}
