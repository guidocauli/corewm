// corewmctl — Guido Cauli <guido.cauli@gmail.com>
//
// terminal-info PID…: che cosa c'è in primo piano nei terminali della barra
// (sottobarra dei task): il comando, l'host se è una sessione ssh, la
// cartella se c'è solo la shell. Il titolo della finestra spesso non lo dice.
// Dei comandi si mostrano nome e argomenti semplici: opzioni e loro valori
// possono contenere password.

package main

import (
	"net/url"
	"os"
	"path/filepath"
	"strconv"
	"strings"
)

// TermInfo: un terminale
type TermInfo struct {
	Command string `json:"command,omitempty"` // vuoto: la shell aspetta
	Dir     string `json:"dir,omitempty"`     // cartella della shell
	User    string `json:"user,omitempty"`    // della sessione ssh
	Host    string `json:"host,omitempty"`    // idem
	Root    bool   `json:"root,omitempty"`    // il comando gira come root e il terminale no
}

type unProc struct {
	pid, ppid, pgrp, tty, tpgid int
	nome                        string
}

// leggiProcessi: genitore, gruppo e terminale di ogni processo
func leggiProcessi(root string) map[int]unProc {
	m := map[int]unProc{}
	ents, _ := os.ReadDir(root)
	for _, e := range ents {
		pid, err := strconv.Atoi(e.Name())
		if err != nil {
			continue
		}
		b, err := os.ReadFile(filepath.Join(root, e.Name(), "stat"))
		if err != nil {
			continue
		}
		s := string(b)
		a, z := strings.IndexByte(s, '('), strings.LastIndexByte(s, ')')
		if a < 0 || z < a {
			continue
		}
		f := strings.Fields(s[z+1:])
		if len(f) < 6 {
			continue
		}
		n := func(i int) int { x, _ := strconv.Atoi(f[i]); return x }
		m[pid] = unProc{pid: pid, ppid: n(1), pgrp: n(2), tty: n(4), tpgid: n(5), nome: s[a+1 : z]}
	}
	return m
}

func argomenti(root string, pid int) []string {
	b, _ := os.ReadFile(filepath.Join(root, strconv.Itoa(pid), "cmdline"))
	s := strings.TrimRight(string(b), "\x00")
	if s == "" {
		return nil
	}
	return strings.Split(s, "\x00")
}

// opzioni di ssh che vogliono un valore
const sshConValore = "BbcDEeFIiJLlmOoPpQRSWw"

// destinazioneSSH: utente e host degli argomenti di ssh
func destinazioneSSH(argv []string) (utente, host string) {
	for i := 1; i < len(argv); i++ {
		a := argv[i]
		if len(a) > 1 && a[0] == '-' {
			// l'ultima lettera di un gruppo (-tp 22) può volere il valore dopo
			for j := 1; j < len(a); j++ {
				if strings.IndexByte(sshConValore, a[j]) < 0 {
					continue
				}
				v := a[j+1:]
				if v == "" && i+1 < len(argv) {
					i++
					v = argv[i]
				}
				if a[j] == 'l' {
					utente = v
				}
				break
			}
			continue
		}
		if u, err := url.Parse(a); err == nil && u.Scheme == "ssh" {
			if n := u.User.Username(); n != "" {
				utente = n
			}
			return utente, u.Hostname()
		}
		if k := strings.LastIndexByte(a, '@'); k >= 0 {
			utente, a = a[:k], a[k+1:]
		}
		return utente, a
	}
	return "", ""
}

// comandoBreve: nome e argomenti semplici, senza opzioni né ciò che le segue
// (tranne i percorsi), al massimo tre
func comandoBreve(argv []string) string {
	if len(argv) == 0 {
		return ""
	}
	r := []string{strings.TrimPrefix(filepath.Base(argv[0]), "-")}
	dopo := false // il precedente era un'opzione: questo può essere il suo valore
	for _, a := range argv[1:] {
		if len(r) > 3 {
			break
		}
		if a == "" || a[0] == '-' {
			dopo = a != "" && !strings.Contains(a, "=")
			continue
		}
		percorso := strings.HasPrefix(a, "/") || strings.HasPrefix(a, "./") || strings.HasPrefix(a, "../") || strings.HasPrefix(a, "~")
		if dopo && !percorso {
			dopo = false
			continue
		}
		dopo = false
		// credenziali negli indirizzi e nelle variabili (CHIAVE=valore)
		if strings.Contains(a, "://") {
			u, err := url.Parse(a)
			if err != nil {
				continue
			}
			a = u.Host + u.Path
		} else if strings.Contains(a, "=") {
			continue
		}
		if percorso && len(a) > 40 {
			a = "…/" + filepath.Base(a)
		}
		r = append(r, a)
	}
	s := []rune(strings.Map(func(c rune) rune {
		if c < 32 || c == 127 {
			return ' '
		}
		return c
	}, strings.Join(r, " ")))
	if len(s) > 80 {
		s = append(s[:79], '…')
	}
	return string(s)
}

// infoTerminale: nil se il processo non ha uno e un solo terminale sotto di
// sé (un emulatore con più finestre non dice quale è quale)
func infoTerminale(root string, m map[int]unProc, figli map[int][]int, pid int) *TermInfo {
	if _, ok := m[pid]; !ok {
		return nil
	}
	// il primo livello di discendenti con un terminale diverso da quello
	// dell'emulatore: lì ci sono le shell
	livello := []int{pid}
	shell := 0
	for giri := 0; len(livello) > 0 && shell == 0 && giri < 8; giri++ {
		var prossimo []int
		tty := map[int]bool{}
		for _, p := range livello {
			for _, f := range figli[p] {
				prossimo = append(prossimo, f)
				if m[f].tty != 0 && m[f].tty != m[pid].tty {
					if !tty[m[f].tty] {
						shell = f
					}
					tty[m[f].tty] = true
				}
			}
		}
		if len(tty) > 1 {
			return nil
		}
		livello = prossimo
	}
	if shell == 0 {
		return nil
	}
	t := &TermInfo{}
	davanti := m[shell].tpgid
	if davanti <= 0 || davanti == m[shell].pgrp {
		// solo la shell, oppure un comando lanciato al suo posto (foot htop)
		argv := argomenti(root, shell)
		if n := m[shell].nome; !eShell(n) {
			t.Command = comandoBreve(argv)
			if n == "ssh" {
				t.User, t.Host = destinazioneSSH(argv)
			}
		} else if d, err := os.Readlink(filepath.Join(root, strconv.Itoa(shell), "cwd")); err == nil {
			t.Dir = conTilde(d)
		}
		return t
	}
	t.Command = comandoBreve(argomenti(root, davanti))
	// ssh, anche lanciato da un altro comando del gruppo (corewmctl, sshpass)
	for _, p := range m {
		if p.pgrp == davanti && p.nome == "ssh" {
			t.User, t.Host = destinazioneSSH(argomenti(root, p.pid))
			break
		}
	}
	uid := func(p int) int {
		if fi, err := os.Stat(filepath.Join(root, strconv.Itoa(p))); err == nil {
			if u, ok := fileUID(fi); ok {
				return u
			}
		}
		return -1
	}
	t.Root = uid(davanti) == 0 && uid(pid) > 0
	return t
}

func eShell(n string) bool {
	switch strings.TrimPrefix(n, "-") {
	case "sh", "bash", "zsh", "fish", "dash", "ash", "ksh", "mksh", "tcsh", "csh", "nu", "elvish", "xonsh", "pwsh":
		return true
	}
	return false
}

func conTilde(d string) string {
	if h, err := os.UserHomeDir(); err == nil && h != "/" {
		if d == h {
			return "~"
		}
		if strings.HasPrefix(d, h+"/") {
			return "~" + d[len(h):]
		}
	}
	return d
}

func cmdTerminalInfo(root string, args []string) error {
	m := leggiProcessi(root)
	figli := map[int][]int{}
	for _, p := range m {
		figli[p.ppid] = append(figli[p.ppid], p.pid)
	}
	r := map[string]*TermInfo{}
	for _, a := range args {
		if pid, err := strconv.Atoi(a); err == nil && pid > 1 {
			if t := infoTerminale(root, m, figli, pid); t != nil {
				r[a] = t
			}
		}
	}
	return printJSON(r)
}
