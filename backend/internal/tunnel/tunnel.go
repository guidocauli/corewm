// Package tunnel gestisce i tunnel SSH salvati in [tunnel] di corewm.toml.
// Core:WM — Guido Cauli <guido.cauli@gmail.com>
//
// Una voce è NOME = "HOST|TIPO|SPEC":
//   - L (locale):   "8006:localhost:8006"  → ssh -L
//   - R (remoto):   "9000:localhost:9000"  → ssh -R
//   - D (dinamico): "1080"                 → ssh -D (proxy SOCKS)
//
// Un tunnel attivo è un ssh -N staccato; il suo pid sta in
// $XDG_RUNTIME_DIR/corewm/tunnel-NOME.pid.
package tunnel

import (
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"syscall"
	"time"

	"corewm/internal/hosts"
	"corewm/internal/i18n"
	"corewm/internal/ssh"
)

// Tunnel è una voce di [tunnel], con il suo stato.
type Tunnel struct {
	Name   string `json:"name"`
	Host   string `json:"host"`
	Kind   string `json:"type"`
	Spec   string `json:"spec"`
	Active bool   `json:"active"`
	Pid    int    `json:"pid,omitempty"`
}

var (
	validName = regexp.MustCompile(`^[A-Za-z0-9][A-Za-z0-9_.-]{0,40}$`)
	specLine  = regexp.MustCompile(`^(\[?[0-9A-Za-z.:-]*\]?:)?\d{1,5}:[0-9A-Za-z.\[\]:-]+:\d{1,5}$`)
	specDir   = regexp.MustCompile(`^([0-9A-Za-z.\[\]:-]+:)?\d{1,5}$`)
)

// Leggi interpreta il valore di una voce ("HOST|TIPO|SPEC").
func Read(name, value string) (Tunnel, error) {
	p := strings.Split(value, "|")
	if len(p) != 3 {
		return Tunnel{}, i18n.Errorf("HOST|L|8080:localhost:80 (or R, or D|1080)")
	}
	t := Tunnel{Name: name, Host: strings.TrimSpace(p[0]), Kind: strings.ToUpper(strings.TrimSpace(p[1])), Spec: strings.TrimSpace(p[2])}
	if !validName.MatchString(name) {
		return t, i18n.Errorf("name: letters, digits, . _ -")
	}
	if t.Host == "" || strings.ContainsAny(t.Host, " \"'") {
		return t, i18n.Errorf("host missing")
	}
	switch t.Kind {
	case "L", "R":
		if !specLine.MatchString(t.Spec) {
			return t, i18n.Errorf("spec: PORT:DESTINATION:PORT (e.g. 8006:localhost:8006)")
		}
	case "D":
		if !specDir.MatchString(t.Spec) {
			return t, i18n.Errorf("spec: PORT (e.g. 1080)")
		}
	default:
		return t, i18n.Errorf("type: L, R or D")
	}
	return t, nil
}

// Valida controlla una voce di [tunnel] (per config-set).
func Validate(name, value string) error {
	_, err := Read(name, value)
	return err
}

func folder() string {
	d := os.Getenv("XDG_RUNTIME_DIR")
	if d == "" {
		d = os.TempDir()
	}
	return filepath.Join(d, "corewm")
}

func pidFile(name string) string { return filepath.Join(folder(), "tunnel-"+name+".pid") }

// pidVivo: il pid salvato è ancora un ssh in vita?
func pidAlive(name string) int {
	b, err := os.ReadFile(pidFile(name))
	if err != nil {
		return 0
	}
	pid, _ := strconv.Atoi(strings.TrimSpace(string(b)))
	if pid <= 0 || syscall.Kill(pid, 0) != nil {
		return 0
	}
	comm, _ := os.ReadFile(fmt.Sprintf("/proc/%d/comm", pid))
	if strings.TrimSpace(string(comm)) != "ssh" {
		return 0
	}
	return pid
}

// Elenco: le voci di [tunnel], in ordine, con lo stato.
func List(tab map[string]string) []Tunnel {
	var out []Tunnel
	for name, v := range tab {
		t, err := Read(name, v)
		if err != nil {
			continue
		}
		if pid := pidAlive(name); pid > 0 {
			t.Active, t.Pid = true, pid
		}
		out = append(out, t)
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Name < out[j].Name })
	return out
}

// Argomenti: ssh -N con il forward e senza domande.
func Args(t Tunnel, h hosts.Host, imp map[string]string) []string {
	argv := ssh.Args(h, imp)
	dest := argv[len(argv)-1]
	out := append([]string{}, argv[:len(argv)-1]...)
	out = append(out, "-N", "-o", "BatchMode=yes", "-o", "ExitOnForwardFailure=yes", "-o", "ServerAliveInterval=30",
		"-o", "ControlMaster=no", "-o", "ControlPath=none", "-"+t.Kind, t.Spec, dest)
	return out
}

// Apri avvia il tunnel staccato e aspetta un momento: se ssh esce subito
// (porta occupata, host irraggiungibile) ritorna l'errore.
func Open(t Tunnel, h hosts.Host, imp map[string]string) error {
	if pidAlive(t.Name) > 0 {
		return nil
	}
	if err := os.MkdirAll(folder(), 0o700); err != nil {
		return err
	}
	argv := Args(t, h, imp)
	c := exec.Command(argv[0], argv[1:]...)
	c.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	var errBuf strings.Builder
	c.Stderr = &errBuf
	if err := c.Start(); err != nil {
		return err
	}
	finished := make(chan error, 1)
	go func() { finished <- c.Wait() }()
	select {
	case err := <-finished:
		msg := strings.TrimSpace(errBuf.String())
		if msg == "" && err != nil {
			msg = err.Error()
		}
		return fmt.Errorf("%s: %s", t.Name, msg)
	case <-time.After(1500 * time.Millisecond):
	}
	return os.WriteFile(pidFile(t.Name), []byte(strconv.Itoa(c.Process.Pid)), 0o600)
}

// Chiudi ferma il tunnel, se attivo.
func Close(name string) error {
	pid := pidAlive(name)
	os.Remove(pidFile(name))
	if pid == 0 {
		return nil
	}
	return syscall.Kill(pid, syscall.SIGTERM)
}
