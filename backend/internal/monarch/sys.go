// Package monarch: lo stato della macchina per Monarch, il monitor delle
// risorse di Core:WM: CPU per core, memoria, rete, dischi, file system,
// sensori, batteria, GPU e processi. Legge /proc e /sys (root sostituibile
// nei test); i valori al secondo si calcolano tra due letture.
//
// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
package monarch

import (
	"bufio"
	"bytes"
	"context"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"syscall"
	"time"
)

// CPU: uso in percentuale (0-100) in totale e per core.
type CPU struct {
	Total float64   `json:"total"`
	Cores []float64 `json:"cores"`
	MHz   []float64 `json:"mhz,omitempty"`
	Model string    `json:"model"`
}

// Memory in byte.
type Memory struct {
	Total     uint64 `json:"total"`
	Used      uint64 `json:"used"`
	Available uint64 `json:"available"`
	Cached    uint64 `json:"cached"`
	Buffers   uint64 `json:"buffers"`
	SwapTotal uint64 `json:"swap_total"`
	SwapUsed  uint64 `json:"swap_used"`
}

// NetIf: un'interfaccia, byte al secondo e totali.
type NetIf struct {
	Name    string  `json:"name"`
	RxRate  float64 `json:"rx_rate"`
	TxRate  float64 `json:"tx_rate"`
	RxTotal uint64  `json:"rx_total"`
	TxTotal uint64  `json:"tx_total"`
	Up      bool    `json:"up"`
}

// Disk: un disco (non le partizioni), byte al secondo e occupazione.
type Disk struct {
	Name      string  `json:"name"`
	ReadRate  float64 `json:"read_rate"`
	WriteRate float64 `json:"write_rate"`
	Busy      float64 `json:"busy"` // percentuale del tempo con I/O in corso
}

// Filesystem montato (solo quelli veri: niente tmpfs, proc…).
type Filesystem struct {
	Mount string `json:"mount"`
	Dev   string `json:"device"`
	Type  string `json:"type"`
	Total uint64 `json:"total"`
	Used  uint64 `json:"used"`
}

// Sensor: temperatura (°C), ventola (giri) o altro, da hwmon.
type Sensor struct {
	Chip  string  `json:"chip"`
	Label string  `json:"label"`
	Kind  string  `json:"kind"` // temp, fan, power, in
	Value float64 `json:"value"`
	Max   float64 `json:"max,omitempty"`
	Crit  float64 `json:"crit,omitempty"`
}

// Battery da power_supply.
type Battery struct {
	Name     string  `json:"name"`
	Capacity int     `json:"capacity"`
	Status   string  `json:"status"`
	Power    float64 `json:"power_w,omitempty"`
}

// GPU: uso e memoria se il driver li dà (amdgpu da sysfs, NVIDIA con
// nvidia-smi).
type GPU struct {
	Name     string  `json:"name"`
	Busy     float64 `json:"busy"`
	MemUsed  uint64  `json:"mem_used"`
	MemTotal uint64  `json:"mem_total"`
	Temp     float64 `json:"temp,omitempty"`
}

// Snapshot: lo stato in un istante.
type Snapshot struct {
	Time       int64        `json:"time"`
	Host       string       `json:"host"`
	Kernel     string       `json:"kernel"`
	Uptime     float64      `json:"uptime"`
	Load       [3]float64   `json:"load"`
	CPU        CPU          `json:"cpu"`
	Memory     Memory       `json:"memory"`
	Net        []NetIf      `json:"net"`
	Disks      []Disk       `json:"disks"`
	Fs         []Filesystem `json:"filesystems"`
	Sensors    []Sensor     `json:"sensors"`
	Batteries  []Battery    `json:"batteries"`
	GPUs       []GPU        `json:"gpus"`
	Procs      []Proc       `json:"processes,omitempty"`
	ProcsTotal int          `json:"processes_total"`
	Threads    int          `json:"threads_total"`
}

// Reader tiene le letture precedenti per i valori al secondo.
type Reader struct {
	Root  string // "" = /
	cpu   [][]uint64
	net   map[string][2]uint64
	disk  map[string][3]uint64
	procs map[int]uint64
	units map[int]unitInfo // unità systemd per processo (pid e avvio)
	last  time.Time
	nvsmi string
	f     fonte
}

// fonte: da dove si leggono i file di /proc e /sys (percorsi relativi alla
// radice): questa macchina, o ciò che manda un host (remoto.go).
type fonte interface {
	leggi(p string) []byte
	glob(modello string) []string
	esiste(p string) bool
	destinazione(p string) string // il nome a cui porta un collegamento
	spazio(mount string) (totale, libero uint64, ok bool)
}

type locale struct{ root string }

func (l locale) path(p string) string { return filepath.Join(l.root+"/", p) }
func (l locale) leggi(p string) []byte {
	b, _ := os.ReadFile(l.path(p))
	return b
}
func (l locale) glob(m string) []string {
	out, _ := filepath.Glob(l.path(m))
	for i, x := range out {
		out[i], _ = filepath.Rel(l.root+"/", x)
	}
	return out
}
func (l locale) esiste(p string) bool {
	_, err := os.Stat(l.path(p))
	return err == nil
}
func (l locale) destinazione(p string) string {
	d, err := filepath.EvalSymlinks(l.path(p))
	if err != nil {
		return ""
	}
	return filepath.Base(d)
}
func (l locale) spazio(mount string) (uint64, uint64, bool) {
	var st syscall.Statfs_t
	if syscall.Statfs(l.path(mount), &st) != nil || st.Blocks == 0 {
		return 0, 0, false
	}
	return st.Blocks * uint64(st.Bsize), st.Bfree * uint64(st.Bsize), true
}

// NewReader: root "" per la macchina vera.
func NewReader(root string) *Reader {
	r := &Reader{Root: root, f: locale{root}}
	r.nvsmi, _ = exec.LookPath("nvidia-smi")
	return r
}

func (r *Reader) read(p string) []byte { return r.f.leggi(p) }

// testo di un file, senza spazi intorno
func (r *Reader) testo(p string) string { return strings.TrimSpace(string(r.f.leggi(p))) }

func num(s string) uint64 {
	n, _ := strconv.ParseUint(strings.TrimSpace(s), 10, 64)
	return n
}

func fnum(s string) float64 {
	f, _ := strconv.ParseFloat(strings.TrimSpace(s), 64)
	return f
}

// Read legge lo stato; withProcs aggiunge l'elenco dei processi.
func (r *Reader) Read(ctx context.Context, withProcs bool) Snapshot {
	now := time.Now()
	dt := now.Sub(r.last).Seconds()
	first := r.last.IsZero()
	s := Snapshot{Time: now.Unix()}
	h, remoto := r.f.(*lontano)
	if remoto {
		// fra due letture conta l'orologio dell'host: la rete ritarda
		up := fnum(strings.SplitN(r.testo("proc/uptime")+" ", " ", 2)[0])
		dt = up - h.uptime
		first = first || dt < 0
		h.uptime = up
		s.Host = h.nome
	} else {
		s.Host, _ = os.Hostname()
	}
	if first || dt <= 0 {
		dt = 1
	}
	s.Kernel = strings.TrimSpace(string(r.read("proc/sys/kernel/osrelease")))
	if f := strings.Fields(string(r.read("proc/uptime"))); len(f) > 0 {
		s.Uptime = fnum(f[0])
	}
	if f := strings.Fields(string(r.read("proc/loadavg"))); len(f) >= 3 {
		s.Load = [3]float64{fnum(f[0]), fnum(f[1]), fnum(f[2])}
	}
	s.CPU = r.readCPU()
	s.Memory = r.readMem()
	s.Net = r.readNet(dt, first)
	s.Disks = r.readDisks(dt, first)
	s.Fs = r.readFs()
	s.Sensors = r.readSensors()
	s.Batteries = r.readBatteries()
	s.GPUs = r.readGPUs(ctx)
	procs := r.readProcs(dt, first)
	s.ProcsTotal = len(procs)
	for _, p := range procs {
		s.Threads += p.Threads
	}
	if withProcs {
		s.Procs = procs
	}
	r.last = now
	return s
}

func (r *Reader) readCPU() CPU {
	var c CPU
	var rows [][]uint64
	sc := bufio.NewScanner(bytes.NewReader(r.read("proc/stat")))
	for sc.Scan() {
		f := strings.Fields(sc.Text())
		if len(f) < 5 || !strings.HasPrefix(f[0], "cpu") {
			continue
		}
		v := make([]uint64, 0, len(f)-1)
		for _, x := range f[1:] {
			v = append(v, num(x))
		}
		rows = append(rows, v)
	}
	use := func(i int) float64 {
		if i >= len(rows) || i >= len(r.cpu) {
			return 0
		}
		var tot, idle, ptot, pidle uint64
		for k, x := range rows[i] {
			tot += x
			if k == 3 || k == 4 { // idle, iowait
				idle += x
			}
		}
		for k, x := range r.cpu[i] {
			ptot += x
			if k == 3 || k == 4 {
				pidle += x
			}
		}
		if tot <= ptot {
			return 0
		}
		return 100 * (1 - float64(idle-min(idle, pidle))/float64(tot-ptot))
	}
	if len(rows) > 0 {
		c.Total = use(0)
		for i := 1; i < len(rows); i++ {
			c.Cores = append(c.Cores, use(i))
		}
	}
	r.cpu = rows
	sc = bufio.NewScanner(bytes.NewReader(r.read("proc/cpuinfo")))
	for sc.Scan() {
		k, v, ok := strings.Cut(sc.Text(), ":")
		if !ok {
			continue
		}
		switch strings.TrimSpace(k) {
		case "model name":
			if c.Model == "" {
				c.Model = strings.TrimSpace(v)
			}
		case "cpu MHz":
			c.MHz = append(c.MHz, fnum(v))
		}
	}
	return c
}

func (r *Reader) readMem() Memory {
	m := map[string]uint64{}
	sc := bufio.NewScanner(bytes.NewReader(r.read("proc/meminfo")))
	for sc.Scan() {
		f := strings.Fields(sc.Text())
		if len(f) >= 2 {
			m[strings.TrimSuffix(f[0], ":")] = num(f[1]) * 1024
		}
	}
	out := Memory{Total: m["MemTotal"], Available: m["MemAvailable"], Cached: m["Cached"] + m["SReclaimable"],
		Buffers: m["Buffers"], SwapTotal: m["SwapTotal"]}
	if out.Total > out.Available {
		out.Used = out.Total - out.Available
	}
	if m["SwapTotal"] > m["SwapFree"] {
		out.SwapUsed = m["SwapTotal"] - m["SwapFree"]
	}
	return out
}

func rate(now, prev uint64, dt float64, first bool) float64 {
	if first || now < prev {
		return 0
	}
	return float64(now-prev) / dt
}

func (r *Reader) readNet(dt float64, first bool) []NetIf {
	prev := r.net
	r.net = map[string][2]uint64{}
	out := []NetIf{}
	sc := bufio.NewScanner(bytes.NewReader(r.read("proc/net/dev")))
	for sc.Scan() {
		name, rest, ok := strings.Cut(sc.Text(), ":")
		if !ok {
			continue
		}
		name = strings.TrimSpace(name)
		f := strings.Fields(rest)
		if name == "lo" || len(f) < 9 {
			continue
		}
		rx, tx := num(f[0]), num(f[8])
		r.net[name] = [2]uint64{rx, tx}
		p, had := prev[name]
		up := strings.TrimSpace(string(r.read("sys/class/net/"+name+"/operstate"))) != "down"
		out = append(out, NetIf{Name: name, RxTotal: rx, TxTotal: tx, Up: up,
			RxRate: rate(rx, p[0], dt, first || !had), TxRate: rate(tx, p[1], dt, first || !had)})
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Name < out[j].Name })
	return out
}

func (r *Reader) readDisks(dt float64, first bool) []Disk {
	prev := r.disk
	r.disk = map[string][3]uint64{}
	out := []Disk{}
	sc := bufio.NewScanner(bytes.NewReader(r.read("proc/diskstats")))
	for sc.Scan() {
		f := strings.Fields(sc.Text())
		if len(f) < 14 {
			continue
		}
		name := f[2]
		// solo i dischi interi (in /sys/block), senza loop, ram e zram
		if strings.HasPrefix(name, "loop") || strings.HasPrefix(name, "ram") || strings.HasPrefix(name, "zram") {
			continue
		}
		if !r.f.esiste("sys/block/" + name) {
			continue
		}
		rd, wr, busy := num(f[5])*512, num(f[9])*512, num(f[12])
		r.disk[name] = [3]uint64{rd, wr, busy}
		p, had := prev[name]
		d := Disk{Name: name, ReadRate: rate(rd, p[0], dt, first || !had), WriteRate: rate(wr, p[1], dt, first || !had)}
		d.Busy = min(100, rate(busy, p[2], dt, first || !had)/10) // ms al secondo → %
		out = append(out, d)
	}
	return out
}

// file system che non sono dischi
var pseudoFs = map[string]bool{"proc": true, "sysfs": true, "tmpfs": true, "devtmpfs": true, "devpts": true, "cgroup": true,
	"cgroup2": true, "securityfs": true, "pstore": true, "bpf": true, "debugfs": true, "tracefs": true, "mqueue": true,
	"hugetlbfs": true, "configfs": true, "fusectl": true, "autofs": true, "binfmt_misc": true, "efivarfs": true,
	"overlay": true, "squashfs": true, "nsfs": true, "ramfs": true, "rpc_pipefs": true, "fuse.portal": true,
	"fuse.gvfsd-fuse": true, "9p": true}

func (r *Reader) readFs() []Filesystem {
	out := []Filesystem{}
	seen := map[string]bool{}
	sc := bufio.NewScanner(bytes.NewReader(r.read("proc/mounts")))
	for sc.Scan() {
		f := strings.Fields(sc.Text())
		if len(f) < 3 || pseudoFs[f[2]] || seen[f[0]] || !strings.HasPrefix(f[0], "/") {
			continue
		}
		mount := strings.ReplaceAll(f[1], `\040`, " ")
		total, free, ok := r.f.spazio(mount)
		if !ok {
			continue
		}
		seen[f[0]] = true
		out = append(out, Filesystem{Mount: mount, Dev: f[0], Type: f[2], Total: total, Used: total - min(free, total)})
	}
	return out
}

func (r *Reader) readSensors() []Sensor {
	out := []Sensor{}
	dirs := r.f.glob("sys/class/hwmon/hwmon*")
	sort.Strings(dirs)
	var topo map[int]map[int]*coreInfo
	for _, d := range dirs {
		chip := r.testo((filepath.Join(d, "name")))
		inputs := r.f.glob(filepath.Join(d, "*_input"))
		// temp2 prima di temp10
		sort.Slice(inputs, func(i, j int) bool {
			a, b := strings.TrimSuffix(filepath.Base(inputs[i]), "_input"), strings.TrimSuffix(filepath.Base(inputs[j]), "_input")
			ka, kb := strings.TrimRight(a, "0123456789"), strings.TrimRight(b, "0123456789")
			if ka != kb {
				return ka < kb
			}
			return numeroFinale(a) < numeroFinale(b)
		})
		inizio := len(out)
		ordine := map[int]int{} // posizione in out → chiave per ordinare i core
		pk := 0
		if chip == "coretemp" {
			if topo == nil {
				topo = r.topologia()
			}
			pk = r.packageCoretemp(d)
			// più CPU fisiche: un gruppo per package, i core hanno gli stessi nomi
			if pk > 0 {
				chip = fmt.Sprintf("coretemp package %d", pk)
			}
		}
		for _, in := range inputs {
			base := strings.TrimSuffix(filepath.Base(in), "_input")
			kind := strings.TrimRight(base, "0123456789")
			div := map[string]float64{"temp": 1000, "fan": 1, "power": 1e6, "in": 1000, "curr": 1000}[kind]
			if div == 0 {
				continue
			}
			v := fnum(r.testo(in))
			label := r.testo((filepath.Join(d, base+"_label")))
			if label == "" {
				label = base
			}
			if chip == "coretemp" {
				if nome, k, ok := nomeCore(topo, pk, label); ok {
					label = nome
					ordine[len(out)] = k
				}
			}
			s := Sensor{Chip: chip, Label: label, Kind: kind, Value: v / div}
			if x := r.testo(filepath.Join(d, base+"_max")); x != "" {
				s.Max = fnum(x) / div
			}
			if x := r.testo(filepath.Join(d, base+"_crit")); x != "" {
				s.Crit = fnum(x) / div
			}
			out = append(out, s)
		}
		// coretemp: prima il package, poi i P-core e gli E-core in ordine
		if len(ordine) > 0 {
			parte := out[inizio:]
			k := make([]int, len(parte))
			for i := range parte {
				k[i] = ordine[inizio+i]
			}
			idx := make([]int, len(parte))
			for i := range idx {
				idx[i] = i
			}
			sort.SliceStable(idx, func(a, b int) bool { return k[idx[a]] < k[idx[b]] })
			ordinati := make([]Sensor, len(parte))
			for i, j := range idx {
				ordinati[i] = parte[j]
			}
			copy(parte, ordinati)
		}
	}
	return out
}

func (r *Reader) readBatteries() []Battery {
	out := []Battery{}
	dirs := r.f.glob("sys/class/power_supply/*")
	for _, d := range dirs {
		if r.testo(filepath.Join(d, "type")) != "Battery" {
			continue
		}
		b := Battery{Name: filepath.Base(d), Capacity: int(num(r.testo(filepath.Join(d, "capacity")))), Status: r.testo(filepath.Join(d, "status"))}
		if p := r.testo(filepath.Join(d, "power_now")); p != "" {
			b.Power = fnum(p) / 1e6
		}
		out = append(out, b)
	}
	return out
}

func (r *Reader) readGPUs(ctx context.Context) []GPU {
	out := []GPU{}
	cards := r.f.glob("sys/class/drm/card[0-9]*/device")
	sort.Strings(cards)
	for _, d := range cards {
		busy := r.testo(filepath.Join(d, "gpu_busy_percent")) // amdgpu
		if busy == "" {
			continue
		}
		g := GPU{Name: filepath.Base(filepath.Dir(d)), Busy: fnum(busy),
			MemUsed: num(r.testo(filepath.Join(d, "mem_info_vram_used"))), MemTotal: num(r.testo(filepath.Join(d, "mem_info_vram_total")))}
		if t := r.f.glob(filepath.Join(d, "hwmon/hwmon*/temp1_input")); len(t) > 0 {
			g.Temp = fnum(r.testo(t[0])) / 1000
		}
		out = append(out, g)
	}
	if h, ok := r.f.(*lontano); ok {
		return append(out, gpuNvidia(string(h.nvidia))...)
	}
	if r.nvsmi != "" && r.Root == "" {
		c, cancel := context.WithTimeout(ctx, 2*time.Second)
		defer cancel()
		b, err := exec.CommandContext(c, r.nvsmi, "--query-gpu=name,utilization.gpu,memory.used,memory.total,temperature.gpu",
			"--format=csv,noheader,nounits").Output()
		if err == nil {
			out = append(out, gpuNvidia(string(b))...)
		}
	}
	return out
}

func gpuNvidia(s string) []GPU {
	var out []GPU
	for _, l := range strings.Split(strings.TrimSpace(s), "\n") {
		if f := strings.Split(l, ","); len(f) == 5 {
			out = append(out, GPU{Name: strings.TrimSpace(f[0]), Busy: fnum(f[1]),
				MemUsed: num(f[2]) << 20, MemTotal: num(f[3]) << 20, Temp: fnum(f[4])})
		}
	}
	return out
}
