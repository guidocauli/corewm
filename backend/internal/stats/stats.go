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
type Resources struct {
	CPU       float64 `json:"cpu"`         // percentuale 0-100
	MemUsed   uint64  `json:"mem_usata"`   // byte
	MemTotal  uint64  `json:"mem_totale"`  // byte
	DiskUsed  uint64  `json:"disco_usato"` // byte, filesystem di /
	DiskTotal uint64  `json:"disco_totale"`
	LoadAvg   float64 `json:"carico"` // load average a 1 minuto
	RxBps     uint64  `json:"rx_bps"` // byte/s ricevuti (escluso lo)
	TxBps     uint64  `json:"tx_bps"`
	Battery   int     `json:"batteria"` // -1 se assente
	Charging  bool    `json:"in_carica"`
}

type cpuSample struct{ isActive, total uint64 }

func readCPU(root string) (cpuSample, error) {
	f, err := os.Open(filepath.Join(root, "proc/stat"))
	if err != nil {
		return cpuSample{}, err
	}
	defer f.Close()
	s := bufio.NewScanner(f)
	for s.Scan() {
		fields := strings.Fields(s.Text())
		if len(fields) < 5 || fields[0] != "cpu" {
			continue
		}
		var tot, idle uint64
		for i, c := range fields[1:] {
			v, _ := strconv.ParseUint(c, 10, 64)
			tot += v
			if i == 3 || i == 4 { // idle, iowait
				idle += v
			}
		}
		return cpuSample{isActive: tot - idle, total: tot}, nil
	}
	return cpuSample{}, s.Err()
}

func readNet(root string) (rx, tx uint64) {
	f, err := os.Open(filepath.Join(root, "proc/net/dev"))
	if err != nil {
		return 0, 0
	}
	defer f.Close()
	s := bufio.NewScanner(f)
	for s.Scan() {
		row := s.Text()
		i := strings.IndexByte(row, ':')
		if i < 0 {
			continue
		}
		name := strings.TrimSpace(row[:i])
		if name == "lo" {
			continue
		}
		c := strings.Fields(row[i+1:])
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

func readMem(root string) (used, total uint64) {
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
			total = v * 1024
		case "MemAvailable:":
			disp = v * 1024
		}
	}
	if total >= disp {
		used = total - disp
	}
	return used, total
}

func readLoad(root string) float64 {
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

func readBattery(root string) (int, bool) {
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
		state := strings.TrimSpace(string(st))
		return v, state == "Charging" || state == "Full"
	}
	return -1, false
}

// Leggi misura le risorse. CPU e rete richiedono due campioni a distanza di
// intervallo. root vale "/" sul sistema reale (diverso solo nei test).
func Read(root string, interval time.Duration) (Resources, error) {
	c1, err := readCPU(root)
	if err != nil {
		return Resources{}, err
	}
	rx1, tx1 := readNet(root)
	time.Sleep(interval)
	c2, _ := readCPU(root)
	rx2, tx2 := readNet(root)

	var r Resources
	if dt := c2.total - c1.total; dt > 0 && c2.total >= c1.total {
		r.CPU = float64(c2.isActive-c1.isActive) / float64(dt) * 100
	}
	sec := interval.Seconds()
	if sec > 0 {
		if rx2 >= rx1 {
			r.RxBps = uint64(float64(rx2-rx1) / sec)
		}
		if tx2 >= tx1 {
			r.TxBps = uint64(float64(tx2-tx1) / sec)
		}
	}
	r.MemUsed, r.MemTotal = readMem(root)
	r.LoadAvg = readLoad(root)
	var fs syscall.Statfs_t
	if err := syscall.Statfs(filepath.Join(root, "."), &fs); err == nil {
		bs := uint64(fs.Bsize)
		r.DiskTotal = fs.Blocks * bs
		r.DiskUsed = (fs.Blocks - fs.Bfree) * bs
	}
	r.Battery, r.Charging = readBattery(root)
	return r, nil
}
