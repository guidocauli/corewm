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
	"errors"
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
	"corewm/internal/ssh"
)

// Tunnel è una voce di [tunnel], con il suo stato.
type Tunnel struct {
	Nome   string `json:"nome"`
	Host   string `json:"host"`
	Tipo   string `json:"tipo"`
	Spec   string `json:"spec"`
	Attivo bool   `json:"attivo"`
	Pid    int    `json:"pid,omitempty"`
}

var (
	nomeValido = regexp.MustCompile(`^[A-Za-z0-9][A-Za-z0-9_.-]{0,40}$`)
	specL      = regexp.MustCompile(`^(\[?[0-9A-Za-z.:-]*\]?:)?\d{1,5}:[0-9A-Za-z.\[\]:-]+:\d{1,5}$`)
	specD      = regexp.MustCompile(`^([0-9A-Za-z.\[\]:-]+:)?\d{1,5}$`)
)

// Leggi interpreta il valore di una voce ("HOST|TIPO|SPEC").
func Leggi(nome, valore string) (Tunnel, error) {
	p := strings.Split(valore, "|")
	if len(p) != 3 {
		return Tunnel{}, errors.New("HOST|L|8080:localhost:80 (o R, o D|1080)")
	}
	t := Tunnel{Nome: nome, Host: strings.TrimSpace(p[0]), Tipo: strings.ToUpper(strings.TrimSpace(p[1])), Spec: strings.TrimSpace(p[2])}
	if !nomeValido.MatchString(nome) {
		return t, errors.New("nome: lettere, cifre, . _ -")
	}
	if t.Host == "" || strings.ContainsAny(t.Host, " \"'") {
		return t, errors.New("host mancante")
	}
	switch t.Tipo {
	case "L", "R":
		if !specL.MatchString(t.Spec) {
			return t, errors.New("spec: PORTA:DESTINAZIONE:PORTA (es. 8006:localhost:8006)")
		}
	case "D":
		if !specD.MatchString(t.Spec) {
			return t, errors.New("spec: PORTA (es. 1080)")
		}
	default:
		return t, errors.New("tipo: L, R o D")
	}
	return t, nil
}

// Valida controlla una voce di [tunnel] (per config-set).
func Valida(nome, valore string) error {
	_, err := Leggi(nome, valore)
	return err
}

func cartella() string {
	d := os.Getenv("XDG_RUNTIME_DIR")
	if d == "" {
		d = os.TempDir()
	}
	return filepath.Join(d, "corewm")
}

func filePid(nome string) string { return filepath.Join(cartella(), "tunnel-"+nome+".pid") }

// pidVivo: il pid salvato è ancora un ssh in vita?
func pidVivo(nome string) int {
	b, err := os.ReadFile(filePid(nome))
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
func Elenco(tab map[string]string) []Tunnel {
	var out []Tunnel
	for nome, v := range tab {
		t, err := Leggi(nome, v)
		if err != nil {
			continue
		}
		if pid := pidVivo(nome); pid > 0 {
			t.Attivo, t.Pid = true, pid
		}
		out = append(out, t)
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Nome < out[j].Nome })
	return out
}

// Argomenti: ssh -N con il forward e senza domande.
func Argomenti(t Tunnel, h hosts.Host, imp map[string]string) []string {
	argv := ssh.Argomenti(h, imp)
	dest := argv[len(argv)-1]
	out := append([]string{}, argv[:len(argv)-1]...)
	out = append(out, "-N", "-o", "BatchMode=yes", "-o", "ExitOnForwardFailure=yes", "-o", "ServerAliveInterval=30",
		"-o", "ControlMaster=no", "-o", "ControlPath=none", "-"+t.Tipo, t.Spec, dest)
	return out
}

// Apri avvia il tunnel staccato e aspetta un momento: se ssh esce subito
// (porta occupata, host irraggiungibile) ritorna l'errore.
func Apri(t Tunnel, h hosts.Host, imp map[string]string) error {
	if pidVivo(t.Nome) > 0 {
		return nil
	}
	if err := os.MkdirAll(cartella(), 0o700); err != nil {
		return err
	}
	argv := Argomenti(t, h, imp)
	c := exec.Command(argv[0], argv[1:]...)
	c.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	var errBuf strings.Builder
	c.Stderr = &errBuf
	if err := c.Start(); err != nil {
		return err
	}
	finito := make(chan error, 1)
	go func() { finito <- c.Wait() }()
	select {
	case err := <-finito:
		msg := strings.TrimSpace(errBuf.String())
		if msg == "" && err != nil {
			msg = err.Error()
		}
		return fmt.Errorf("%s: %s", t.Nome, msg)
	case <-time.After(1500 * time.Millisecond):
	}
	return os.WriteFile(filePid(t.Nome), []byte(strconv.Itoa(c.Process.Pid)), 0o600)
}

// Chiudi ferma il tunnel, se attivo.
func Chiudi(nome string) error {
	pid := pidVivo(nome)
	os.Remove(filePid(nome))
	if pid == 0 {
		return nil
	}
	return syscall.Kill(pid, syscall.SIGTERM)
}
