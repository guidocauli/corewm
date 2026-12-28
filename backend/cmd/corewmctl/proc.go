// corewmctl — Guido Cauli <guido.cauli@gmail.com>
//
// proc PID...: i processi delle finestre per la barra (suggerimento del
// task e sottobarra): nome, comando, utente, CPU (in 250 ms) e memoria, sommati ai
// processi figli (Firefox, Chromium e simili lavorano in più processi).
// Si legge solo quando il suggerimento o la sottobarra si aprono.

package main

import (
	"io/fs"
	"os"
	"os/user"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"
	"time"

	"corewm/internal/i18n"
)

// ProcInfo: il processo e i suoi discendenti
type ProcInfo struct {
	PID      int     `json:"pid"`
	Name     string  `json:"name"`
	Cmd      string  `json:"cmd"`
	User     string  `json:"user"`
	CPU      float64 `json:"cpu"`      // percentuale di un core (100 = un core pieno)
	RSS      int64   `json:"rss"`      // byte
	Children int     `json:"children"` // discendenti
	Threads  int     `json:"threads"`
	State    string  `json:"state"` // R, S, D, Z, T…
}

// procStat: stato, genitore, tempo di CPU (tick) e thread da /proc/PID/stat
func procStat(pid int) (state string, ppid int, ticks int64, threads int, ok bool) {
	b, err := os.ReadFile("/proc/" + strconv.Itoa(pid) + "/stat")
	if err != nil {
		return "", 0, 0, 0, false
	}
	s := string(b)
	// il nome sta fra parentesi e può contenerne: si riparte dall'ultima
	i := strings.LastIndexByte(s, ')')
	if i < 0 {
		return "", 0, 0, 0, false
	}
	f := strings.Fields(s[i+1:])
	if len(f) < 18 {
		return "", 0, 0, 0, false
	}
	ppid, _ = strconv.Atoi(f[1])
	ut, _ := strconv.ParseInt(f[11], 10, 64)
	st, _ := strconv.ParseInt(f[12], 10, 64)
	threads, _ = strconv.Atoi(f[17])
	return f[0], ppid, ut + st, threads, true
}

// procRSS: la memoria residente (VmRSS) in byte
func procRSS(pid int) int64 {
	b, err := os.ReadFile("/proc/" + strconv.Itoa(pid) + "/status")
	if err != nil {
		return 0
	}
	for _, l := range strings.Split(string(b), "\n") {
		if strings.HasPrefix(l, "VmRSS:") {
			f := strings.Fields(l)
			if len(f) >= 2 {
				n, _ := strconv.ParseInt(f[1], 10, 64)
				return n * 1024
			}
		}
	}
	return 0
}

// procFigli: i figli di ogni processo
func procFigli() map[int][]int {
	figli := map[int][]int{}
	ents, _ := os.ReadDir("/proc")
	for _, e := range ents {
		pid, err := strconv.Atoi(e.Name())
		if err != nil {
			continue
		}
		if _, ppid, _, _, ok := procStat(pid); ok {
			figli[ppid] = append(figli[ppid], pid)
		}
	}
	return figli
}

// procTree: il processo e i suoi discendenti
func procTree(figli map[int][]int, root int) []int {
	l := []int{root}
	for i := 0; i < len(l) && len(l) < 4096; i++ {
		l = append(l, figli[l[i]]...)
	}
	return l
}

// cmdProc: con un PID un oggetto, con più PID un elenco (letti insieme, senza
// quelli finiti nel frattempo)
func cmdProc(args []string) error {
	if err := atLeast(args, 1, "proc PID..."); err != nil {
		return err
	}
	var pids []int
	for _, a := range args {
		pid, err := strconv.Atoi(a)
		if err != nil || pid <= 0 {
			return i18n.Errorf("invalid pid: %s", a)
		}
		pids = append(pids, pid)
	}
	l := procInfos(pids)
	if len(pids) == 1 && len(l) == 0 {
		return i18n.Errorf("process %d not found", pids[0])
	}
	if jsonOut {
		if len(pids) == 1 {
			return printJSON(l[0])
		}
		return printJSON(l)
	}
	for _, info := range l {
		os.Stdout.WriteString(info.Name + "\t" + strconv.FormatFloat(info.CPU, 'f', 1, 64) + "%\t" +
			strconv.FormatInt(info.RSS/1048576, 10) + " MiB\t" + filepath.Base(info.Cmd) + "\n")
	}
	return nil
}

// procInfos: i processi con i loro discendenti, con una misura di CPU sola
func procInfos(pids []int) []ProcInfo {
	l := []ProcInfo{}
	var alberi [][]int
	figli := procFigli()
	for _, pid := range pids {
		state, _, _, threads, ok := procStat(pid)
		if !ok {
			continue
		}
		info := ProcInfo{PID: pid, State: state, Threads: threads}
		if b, err := os.ReadFile("/proc/" + strconv.Itoa(pid) + "/comm"); err == nil {
			info.Name = strings.TrimSpace(string(b))
		}
		if b, err := os.ReadFile("/proc/" + strconv.Itoa(pid) + "/cmdline"); err == nil {
			info.Cmd = strings.TrimSpace(strings.ReplaceAll(string(b), "\x00", " "))
			if r := []rune(info.Cmd); len(r) > 300 {
				info.Cmd = string(r[:300]) + "…"
			}
		}
		if st, err := os.Stat("/proc/" + strconv.Itoa(pid)); err == nil {
			if uid, ok := fileUID(st); ok {
				if u, err := user.LookupId(strconv.Itoa(uid)); err == nil {
					info.User = u.Username
				} else {
					info.User = strconv.Itoa(uid)
				}
			}
		}
		albero := procTree(figli, pid)
		info.Children = len(albero) - 1
		for _, p := range albero {
			info.RSS += procRSS(p)
		}
		l = append(l, info)
		alberi = append(alberi, albero)
	}
	if len(l) == 0 {
		return l
	}
	tempi := func() []int64 {
		t := make([]int64, len(alberi))
		for i, albero := range alberi {
			for _, p := range albero {
				if _, _, k, _, ok := procStat(p); ok {
					t[i] += k
				}
			}
		}
		return t
	}
	t0, w0 := tempi(), time.Now()
	time.Sleep(250 * time.Millisecond)
	t1, dt := tempi(), time.Since(w0).Seconds()
	for i := range l {
		// tick di 1/100 s (USER_HZ su Linux)
		if dt > 0 && t1[i] >= t0[i] {
			l[i].CPU = float64(t1[i]-t0[i]) / 100 / dt * 100
		}
	}
	return l
}

// fileUID: il proprietario di un file (per /proc/PID: l'utente del processo)
func fileUID(fi fs.FileInfo) (int, bool) {
	if st, ok := fi.Sys().(*syscall.Stat_t); ok {
		return int(st.Uid), true
	}
	return 0, false
}
