// procs.go — Monarch, Guido Cauli <guido.cauli@gmail.com>
//
// Processi da /proc: uso della CPU tra due letture, memoria, utente, stato,
// priorità; segnali e priorità (con pkexec per i processi degli altri).

package monarch

import (
	"bytes"
	"fmt"
	"os"
	"os/exec"
	"os/user"
	"path/filepath"
	"strconv"
	"strings"
	"sync"
	"syscall"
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
	dirs, _ := os.ReadDir(r.path("proc"))
	out := make([]Proc, 0, len(dirs))
	for _, d := range dirs {
		pid, err := strconv.Atoi(d.Name())
		if err != nil {
			continue
		}
		base := "proc/" + d.Name() + "/"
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
		p.Start = fnum(f[19]) / clkTck
		r.procs[pid] = ticks
		if old, ok := prev[pid]; ok && !first && ticks >= old {
			p.CPU = float64(ticks-old) / clkTck / dt * 100
		}
		if m := strings.Fields(string(r.read(base + "statm"))); len(m) > 1 {
			p.RSS = num(m[1]) * pageSize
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
					p.User = userName(u[1])
				}
				break
			}
		}
		out = append(out, p)
	}
	return out
}

// Signals: i segnali che Monarch manda.
var Signals = map[string]syscall.Signal{"TERM": syscall.SIGTERM, "KILL": syscall.SIGKILL, "HUP": syscall.SIGHUP,
	"INT": syscall.SIGINT, "STOP": syscall.SIGSTOP, "CONT": syscall.SIGCONT, "USR1": syscall.SIGUSR1, "USR2": syscall.SIGUSR2}

// Signal manda sig a pid; asRoot passa da pkexec (processi di altri utenti).
func Signal(pid int, sig string, asRoot bool) error {
	s, ok := Signals[strings.ToUpper(sig)]
	if !ok || pid <= 1 {
		return fmt.Errorf("invalid signal or pid: %s %d", sig, pid)
	}
	if asRoot {
		return pkexec("kill", "-s", strings.ToUpper(sig), strconv.Itoa(pid))
	}
	return syscall.Kill(pid, s)
}

// Renice cambia la priorità (-20…19); abbassare il nice serve a root.
func Renice(pid, nice int, asRoot bool) error {
	if pid <= 1 || nice < -20 || nice > 19 {
		return fmt.Errorf("invalid pid or priority: %d %d", pid, nice)
	}
	if asRoot {
		return pkexec("renice", "-n", strconv.Itoa(nice), "-p", strconv.Itoa(pid))
	}
	return syscall.Setpriority(syscall.PRIO_PROCESS, pid, nice)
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
