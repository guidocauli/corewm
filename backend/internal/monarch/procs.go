// procs.go — Monarch, Guido Cauli <guido.cauli@gmail.com>
//
// Processi da /proc: uso della CPU tra due letture, memoria, utente, stato,
// priorità; segnali e priorità (con pkexec per i processi degli altri).

package monarch

import (
	"bytes"
	"context"
	"fmt"
	"os"
	"os/exec"
	"os/user"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"syscall"
	"time"

	"corewm/internal/remoto"
)

// Proc: un processo.
type Proc struct {
	PID     int     `json:"pid"`
	PPID    int     `json:"ppid"`
	Name    string  `json:"name"`
	Cmd     string  `json:"cmd"`
	User    string  `json:"user"`
	State   string  `json:"state"`
	CPU     float64 `json:"cpu"` // percento di un core
	RSS     uint64  `json:"rss"`
	Nice    int     `json:"nice"`
	Threads int     `json:"threads"`
	Start   float64 `json:"start"` // secondi dall'avvio della macchina
	// Unit: l'unità systemd del processo (servizio o scope), UserUnit se è
	// del gestore dell'utente
	Unit     string `json:"unit,omitempty"`
	UserUnit bool   `json:"user_unit,omitempty"`
}

type unitInfo struct {
	start float64
	unit  string
	user  bool
}

// UnitOf: l'unità systemd dal contenuto di /proc/PID/cgroup (cgroup v2, o la
// gerarchia name=systemd della v1): l'ultimo componente .service o .scope;
// user: sotto user@UID.service.
func UnitOf(cgroup string) (unit string, user bool) {
	for _, l := range strings.Split(cgroup, "\n") {
		f := strings.SplitN(l, ":", 3)
		if len(f) < 3 || (f[0] != "0" && f[1] != "name=systemd") {
			continue
		}
		parti := strings.Split(f[2], "/")
		for i := len(parti) - 1; i >= 0; i-- {
			x := parti[i]
			if strings.HasSuffix(x, ".service") || strings.HasSuffix(x, ".scope") {
				if strings.HasPrefix(x, "user@") && strings.HasSuffix(x, ".service") {
					break // il gestore dell'utente, non un suo servizio
				}
				unit = x
				for _, y := range parti[:i] {
					if strings.HasPrefix(y, "user@") {
						user = true
					}
				}
				return unit, user
			}
		}
		if f[0] == "0" {
			break
		}
	}
	return "", false
}

var (
	clkTck   = 100.0
	pageSize = uint64(os.Getpagesize())
	users    sync.Map
)

func userName(uid string) string {
	if v, ok := users.Load(uid); ok {
		return v.(string)
	}
	n := uid
	if u, err := user.LookupId(uid); err == nil {
		n = u.Username
	}
	users.Store(uid, n)
	return n
}

func (r *Reader) readProcs(dt float64, first bool) []Proc {
	prev := r.procs
	r.procs = map[int]uint64{}
	units := r.units
	r.units = map[int]unitInfo{}
	tick, pagina, nome := clkTck, pageSize, userName
	h, remoto := r.f.(*lontano)
	if remoto {
		tick, pagina, nome = h.clk, h.pagina, h.utente
	}
	dirs := r.f.glob("proc/[0-9]*")
	out := make([]Proc, 0, len(dirs))
	for _, d := range dirs {
		pid, err := strconv.Atoi(filepath.Base(d))
		if err != nil {
			continue
		}
		base := d + "/"
		st := r.read(base + "stat")
		// il nome sta tra parentesi e può contenere spazi
		i, j := bytes.IndexByte(st, '('), bytes.LastIndexByte(st, ')')
		if i < 0 || j < i {
			continue
		}
		f := strings.Fields(string(st[j+1:]))
		if len(f) < 20 {
			continue
		}
		p := Proc{PID: pid, Name: string(st[i+1 : j]), State: f[0]}
		p.PPID, _ = strconv.Atoi(f[1])
		ticks := num(f[11]) + num(f[12])
		p.Nice, _ = strconv.Atoi(f[16])
		p.Threads, _ = strconv.Atoi(f[17])
		p.Start = fnum(f[19]) / tick
		r.procs[pid] = ticks
		if old, ok := prev[pid]; ok && !first && ticks >= old {
			p.CPU = float64(ticks-old) / tick / dt * 100
		}
		if m := strings.Fields(string(r.read(base + "statm"))); len(m) > 1 {
			p.RSS = num(m[1]) * pagina
		}
		cmd := r.read(base + "cmdline")
		// argomenti separati da NUL; a capo e tabulazioni dentro gli argomenti
		// diventano spazi (una riga per processo)
		p.Cmd = strings.TrimSpace(strings.Map(func(r rune) rune {
			if r == 0 || r == '\n' || r == '\r' || r == '\t' {
				return ' '
			}
			return r
		}, string(cmd)))
		for _, l := range strings.Split(string(r.read(base+"status")), "\n") {
			if strings.HasPrefix(l, "Uid:") {
				if u := strings.Fields(l); len(u) > 1 {
					p.User = nome(u[1])
				}
				break
			}
		}
		// l'unità non cambia per tutta la vita del processo: si legge una volta
		if u, ok := units[pid]; ok && u.start == p.Start {
			p.Unit, p.UserUnit = u.unit, u.user
		} else {
			cg := r.read(base + "cgroup")
			p.Unit, p.UserUnit = UnitOf(string(cg))
			// da un host arriva dopo un po': finché manca si riprova
			ok = len(cg) > 0 || !remoto
			if !ok {
				out = append(out, p)
				continue
			}
		}
		r.units[pid] = unitInfo{p.Start, p.Unit, p.UserUnit}
		out = append(out, p)
	}
	return out
}

// Signals: i segnali che Monarch manda.
var Signals = map[string]syscall.Signal{"TERM": syscall.SIGTERM, "KILL": syscall.SIGKILL, "HUP": syscall.SIGHUP,
	"INT": syscall.SIGINT, "STOP": syscall.SIGSTOP, "CONT": syscall.SIGCONT, "USR1": syscall.SIGUSR1, "USR2": syscall.SIGUSR2}

// Signal manda sig a pid; asRoot passa da pkexec (processi di altri utenti).
func Signal(ctx context.Context, h *remoto.Host, password string, pid int, sig string, asRoot bool) error {
	s, ok := Signals[strings.ToUpper(sig)]
	if !ok || pid <= 1 {
		return fmt.Errorf("invalid signal or pid: %s %d", sig, pid)
	}
	if h.Remoto() {
		return suHost(ctx, h, password, asRoot, "kill", "-s", strings.ToUpper(sig), strconv.Itoa(pid))
	}
	if asRoot {
		return pkexec("kill", "-s", strings.ToUpper(sig), strconv.Itoa(pid))
	}
	return syscall.Kill(pid, s)
}

// Renice cambia la priorità (-20…19); abbassare il nice serve a root.
func Renice(ctx context.Context, h *remoto.Host, password string, pid, nice int, asRoot bool) error {
	if pid <= 1 || nice < -20 || nice > 19 {
		return fmt.Errorf("invalid pid or priority: %d %d", pid, nice)
	}
	if h.Remoto() {
		return suHost(ctx, h, password, asRoot, "renice", "-n", strconv.Itoa(nice), "-p", strconv.Itoa(pid))
	}
	if asRoot {
		return pkexec("renice", "-n", strconv.Itoa(nice), "-p", strconv.Itoa(pid))
	}
	return syscall.Setpriority(syscall.PRIO_PROCESS, pid, nice)
}

func suHost(ctx context.Context, h *remoto.Host, password string, asRoot bool, argv ...string) error {
	c, cancel := context.WithTimeout(ctx, 30*time.Second)
	defer cancel()
	if asRoot {
		_, err := h.EseguiRoot(c, password, argv...)
		return err
	}
	// «kill» da solo può essere solo un comando interno della shell
	_, err := h.Esegui(c, append([]string{"sh", "-c", `"$@"`, "sh"}, argv...)...)
	return err
}

func pkexec(args ...string) error {
	out, err := exec.Command("pkexec", args...).CombinedOutput()
	if err != nil {
		if m := strings.TrimSpace(string(out)); m != "" {
			return fmt.Errorf("%s", m)
		}
	}
	return err
}

// Exe: il programma del processo (per l'icona dell'app nella tabella).
func Exe(pid int) string {
	p, _ := os.Readlink(filepath.Join("/proc", strconv.Itoa(pid), "exe"))
	return p
}
