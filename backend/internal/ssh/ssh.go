// Package ssh — Guido Cauli <guido.cauli@gmail.com>
//
// SSH per Core:WM: riga di comando per un host (con le impostazioni di
// [ssh] e dell'host), chiavi in ~/.ssh, agente, importazione da ~/.ssh/config.
package ssh

import (
	"bufio"
	"errors"
	"fmt"
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"time"

	"corewm/internal/hosts"
	"corewm/internal/i18n"
)

// Espandi porta ~ alla home.
func Expand(p string) string {
	if p == "~" || strings.HasPrefix(p, "~/") {
		if h, err := os.UserHomeDir(); err == nil {
			return filepath.Join(h, strings.TrimPrefix(p, "~"))
		}
	}
	return p
}

// Argomenti costruisce "ssh …" per un host: prima i valori dell'host, poi
// quelli di [ssh]. ~/.ssh/config vale comunque per tutto il resto.
func Args(h hosts.Host, imp map[string]string) []string {
	argv := []string{"ssh"}
	user := h.User
	if user == "" {
		user = imp["user"]
	}
	port := h.Port
	if port == 0 {
		port, _ = strconv.Atoi(imp["port"])
	}
	if port > 0 && port != 22 {
		argv = append(argv, "-p", strconv.Itoa(port))
	}
	key := h.Key
	if key == "" {
		key = imp["key"]
	}
	if key != "" && key != "-" {
		argv = append(argv, "-i", Expand(key))
	}
	jump := h.Jump
	if jump == "" {
		jump = imp["jump"]
	}
	if jump != "" && jump != "-" {
		argv = append(argv, "-J", jump)
	}
	if n, _ := strconv.Atoi(imp["keepalive"]); n > 0 {
		argv = append(argv, "-o", "ServerAliveInterval="+strconv.Itoa(n))
	}
	if imp["forward_agent"] == "true" {
		argv = append(argv, "-A")
	}
	if imp["multiplex"] == "true" {
		dir := os.Getenv("XDG_RUNTIME_DIR")
		if dir == "" {
			dir = os.TempDir()
		}
		argv = append(argv, "-o", "ControlMaster=auto", "-o", "ControlPath="+filepath.Join(dir, "corewm-ssh-%C"), "-o", "ControlPersist=10m")
	}
	if o := strings.Fields(imp["options"]); len(o) > 0 {
		argv = append(argv, o...)
	}
	dest := h.Address
	if dest == "" {
		dest = h.Name
	}
	if user != "" {
		dest = user + "@" + dest
	}
	return append(argv, dest)
}

// URISftp: indirizzo sftp:// per il file manager.
func URISftp(h hosts.Host, imp map[string]string) string {
	user := h.User
	if user == "" {
		user = imp["user"]
	}
	port := h.Port
	if port == 0 {
		port, _ = strconv.Atoi(imp["port"])
	}
	dest := h.Address
	if dest == "" {
		dest = h.Name
	}
	if strings.Contains(dest, ":") && !strings.HasPrefix(dest, "[") {
		dest = "[" + dest + "]"
	}
	if user != "" {
		dest = user + "@" + dest
	}
	if port > 0 && port != 22 {
		dest += ":" + strconv.Itoa(port)
	}
	return "sftp://" + dest + "/"
}

// Chiave è una chiave in ~/.ssh.
type Key struct {
	Name        string `json:"name"`
	Path        string `json:"path"`
	Kind        string `json:"type"`
	Bit         int    `json:"bit"`
	Comment     string `json:"comment"`
	Fingerprint string `json:"fingerprint"`
	InAgent     bool   `json:"in_agent"`
	Public      string `json:"public_key"`
	Protected   bool   `json:"encrypted"`
}

// Chiavi elenca le coppie di chiavi in ~/.ssh (i file con un .pub accanto).
func Keys() ([]Key, error) {
	dir := Expand("~/.ssh")
	entries, err := os.ReadDir(dir)
	if errors.Is(err, os.ErrNotExist) {
		return []Key{}, nil
	}
	if err != nil {
		return nil, err
	}
	loaded := AgentFingerprints()
	out := []Key{}
	for _, v := range entries {
		if v.IsDir() || !strings.HasSuffix(v.Name(), ".pub") {
			continue
		}
		priv := filepath.Join(dir, strings.TrimSuffix(v.Name(), ".pub"))
		if _, err := os.Stat(priv); err != nil {
			continue
		}
		pub, _ := os.ReadFile(filepath.Join(dir, v.Name()))
		k := Key{Name: filepath.Base(priv), Path: priv, Public: strings.TrimSpace(string(pub))}
		// ssh-keygen -lf: "256 SHA256:… commento (ED25519)"
		if o, err := exec.Command("ssh-keygen", "-lf", priv+".pub").Output(); err == nil {
			c := strings.Fields(strings.TrimSpace(string(o)))
			if len(c) >= 3 {
				k.Bit, _ = strconv.Atoi(c[0])
				k.Fingerprint = c[1]
				k.Kind = strings.Trim(c[len(c)-1], "()")
				k.Comment = strings.Join(c[2:len(c)-1], " ")
			}
		}
		k.InAgent = loaded[k.Fingerprint]
		// protetta da passphrase: ssh-keygen -y con passphrase vuota fallisce
		k.Protected = exec.Command("ssh-keygen", "-y", "-P", "", "-f", priv).Run() != nil
		out = append(out, k)
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Name < out[j].Name })
	return out, nil
}

// ImpronteAgente: le impronte delle chiavi caricate nell'agente.
func AgentFingerprints() map[string]bool {
	m := map[string]bool{}
	o, err := exec.Command("ssh-add", "-l").Output()
	if err != nil {
		return m
	}
	for _, r := range strings.Split(string(o), "\n") {
		if c := strings.Fields(r); len(c) >= 2 {
			m[c[1]] = true
		}
	}
	return m
}

// StatoAgente descrive l'agente raggiungibile da SSH_AUTH_SOCK.
type AgentState struct {
	Socket string `json:"socket"`
	Active bool   `json:"active"`
	Keys   int    `json:"keys"`
	Origin string `json:"origin"`
}

func alive(sock string) bool {
	if sock == "" {
		return false
	}
	c, err := net.DialTimeout("unix", sock, time.Second)
	if err != nil {
		return false
	}
	c.Close()
	return true
}

// Agente restituisce lo stato dell'agente attuale.
func Agent() AgentState {
	s := AgentState{Socket: os.Getenv("SSH_AUTH_SOCK")}
	s.Active = alive(s.Socket)
	if s.Active {
		s.Keys = len(AgentFingerprints())
		s.Origin = origin(s.Socket)
	}
	return s
}

func origin(sock string) string {
	switch {
	case strings.Contains(sock, "/gcr/"), strings.Contains(sock, "/keyring/"):
		return "gnome-keyring"
	case strings.Contains(sock, "/corewm/"):
		return "corewm"
	case strings.Contains(sock, "gpg-agent"), strings.Contains(sock, "gnupg"):
		return "gpg-agent"
	case strings.HasSuffix(sock, "ssh-agent.socket"):
		return "systemd"
	}
	return "ssh-agent"
}

// AssicuraAgente trova un agente vivo (quello dell'ambiente, di systemd, di
// gnome-keyring o gpg) o ne avvia uno di Core:WM in $XDG_RUNTIME_DIR/corewm.
// Restituisce il socket.
func EnsureAgent() (string, error) {
	if s := os.Getenv("SSH_AUTH_SOCK"); alive(s) {
		return s, nil
	}
	run := os.Getenv("XDG_RUNTIME_DIR")
	if run == "" {
		return "", i18n.Errorf("XDG_RUNTIME_DIR not set")
	}
	candidates := []string{
		filepath.Join(run, "ssh-agent.socket"),
		filepath.Join(run, "openssh_agent"),
		filepath.Join(run, "gcr", "ssh"),
		filepath.Join(run, "keyring", "ssh"),
		filepath.Join(run, "gnupg", "S.gpg-agent.ssh"),
		filepath.Join(run, "corewm", "ssh-agent.sock"),
	}
	for _, c := range candidates {
		if alive(c) {
			return c, nil
		}
	}
	sock := filepath.Join(run, "corewm", "ssh-agent.sock")
	if err := os.MkdirAll(filepath.Dir(sock), 0o700); err != nil {
		return "", err
	}
	os.Remove(sock)
	if _, err := exec.LookPath("ssh-agent"); err != nil {
		return "", i18n.Errorf("ssh-agent not installed (package openssh)")
	}
	// ssh-agent -a si stacca da solo e resta per tutte le sessioni dell'utente
	if err := exec.Command("ssh-agent", "-a", sock).Run(); err != nil {
		return "", fmt.Errorf("ssh-agent: %w", err)
	}
	for i := 0; i < 20 && !alive(sock); i++ {
		time.Sleep(50 * time.Millisecond)
	}
	if !alive(sock) {
		return "", i18n.Errorf("ssh-agent is not responding")
	}
	return sock, nil
}

// VoceConfig è un host di ~/.ssh/config.
type ConfigEntry struct {
	Name, Address, User, Key, Jump string
	Port                           int
}

// LeggiConfig legge gli Host di ~/.ssh/config (senza caratteri jolly).
func ReadConfig(path string) ([]ConfigEntry, error) {
	f, err := os.Open(Expand(path))
	if err != nil {
		return nil, err
	}
	defer f.Close()
	var out []ConfigEntry
	var currentItems []int
	sc := bufio.NewScanner(f)
	for sc.Scan() {
		r := strings.TrimSpace(sc.Text())
		if r == "" || strings.HasPrefix(r, "#") {
			continue
		}
		k, v, _ := strings.Cut(strings.Replace(r, "=", " ", 1), " ")
		k = strings.ToLower(strings.TrimSpace(k))
		v = strings.Trim(strings.TrimSpace(v), "\"")
		switch k {
		case "host":
			currentItems = nil
			for _, n := range strings.Fields(v) {
				if strings.ContainsAny(n, "*?!") {
					continue
				}
				out = append(out, ConfigEntry{Name: n})
				currentItems = append(currentItems, len(out)-1)
			}
		case "match":
			currentItems = nil
		case "hostname":
			for _, i := range currentItems {
				out[i].Address = v
			}
		case "user":
			for _, i := range currentItems {
				out[i].User = v
			}
		case "port":
			p, _ := strconv.Atoi(v)
			for _, i := range currentItems {
				out[i].Port = p
			}
		case "identityfile":
			for _, i := range currentItems {
				if out[i].Key == "" {
					out[i].Key = v
				}
			}
		case "proxyjump":
			for _, i := range currentItems {
				out[i].Jump = v
			}
		}
	}
	return out, sc.Err()
}
