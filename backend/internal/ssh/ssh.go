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
)

// Espandi porta ~ alla home.
func Espandi(p string) string {
	if p == "~" || strings.HasPrefix(p, "~/") {
		if h, err := os.UserHomeDir(); err == nil {
			return filepath.Join(h, strings.TrimPrefix(p, "~"))
		}
	}
	return p
}

// Argomenti costruisce "ssh …" per un host: prima i valori dell'host, poi
// quelli di [ssh]. ~/.ssh/config vale comunque per tutto il resto.
func Argomenti(h hosts.Host, imp map[string]string) []string {
	argv := []string{"ssh"}
	utente := h.Utente
	if utente == "" {
		utente = imp["utente"]
	}
	porta := h.Porta
	if porta == 0 {
		porta, _ = strconv.Atoi(imp["porta"])
	}
	if porta > 0 && porta != 22 {
		argv = append(argv, "-p", strconv.Itoa(porta))
	}
	chiave := h.Chiave
	if chiave == "" {
		chiave = imp["chiave"]
	}
	if chiave != "" && chiave != "-" {
		argv = append(argv, "-i", Espandi(chiave))
	}
	salto := h.Salto
	if salto == "" {
		salto = imp["salto"]
	}
	if salto != "" && salto != "-" {
		argv = append(argv, "-J", salto)
	}
	if n, _ := strconv.Atoi(imp["keepalive"]); n > 0 {
		argv = append(argv, "-o", "ServerAliveInterval="+strconv.Itoa(n))
	}
	if imp["inoltro_agente"] == "true" {
		argv = append(argv, "-A")
	}
	if imp["multiplex"] == "true" {
		dir := os.Getenv("XDG_RUNTIME_DIR")
		if dir == "" {
			dir = os.TempDir()
		}
		argv = append(argv, "-o", "ControlMaster=auto", "-o", "ControlPath="+filepath.Join(dir, "corewm-ssh-%C"), "-o", "ControlPersist=10m")
	}
	if o := strings.Fields(imp["opzioni"]); len(o) > 0 {
		argv = append(argv, o...)
	}
	dest := h.Indirizzo
	if dest == "" {
		dest = h.Nome
	}
	if utente != "" {
		dest = utente + "@" + dest
	}
	return append(argv, dest)
}

// URISftp: indirizzo sftp:// per il file manager.
func URISftp(h hosts.Host, imp map[string]string) string {
	utente := h.Utente
	if utente == "" {
		utente = imp["utente"]
	}
	porta := h.Porta
	if porta == 0 {
		porta, _ = strconv.Atoi(imp["porta"])
	}
	dest := h.Indirizzo
	if dest == "" {
		dest = h.Nome
	}
	if strings.Contains(dest, ":") && !strings.HasPrefix(dest, "[") {
		dest = "[" + dest + "]"
	}
	if utente != "" {
		dest = utente + "@" + dest
	}
	if porta > 0 && porta != 22 {
		dest += ":" + strconv.Itoa(porta)
	}
	return "sftp://" + dest + "/"
}

// Chiave è una chiave in ~/.ssh.
type Chiave struct {
	Nome       string `json:"nome"`
	Percorso   string `json:"percorso"`
	Tipo       string `json:"tipo"`
	Bit        int    `json:"bit"`
	Commento   string `json:"commento"`
	Impronta   string `json:"impronta"`
	NellAgente bool   `json:"nell_agente"`
	Pubblica   string `json:"pubblica"`
	Protetta   bool   `json:"protetta"`
}

// Chiavi elenca le coppie di chiavi in ~/.ssh (i file con un .pub accanto).
func Chiavi() ([]Chiave, error) {
	dir := Espandi("~/.ssh")
	voci, err := os.ReadDir(dir)
	if errors.Is(err, os.ErrNotExist) {
		return []Chiave{}, nil
	}
	if err != nil {
		return nil, err
	}
	caricate := ImpronteAgente()
	out := []Chiave{}
	for _, v := range voci {
		if v.IsDir() || !strings.HasSuffix(v.Name(), ".pub") {
			continue
		}
		priv := filepath.Join(dir, strings.TrimSuffix(v.Name(), ".pub"))
		if _, err := os.Stat(priv); err != nil {
			continue
		}
		pub, _ := os.ReadFile(filepath.Join(dir, v.Name()))
		k := Chiave{Nome: filepath.Base(priv), Percorso: priv, Pubblica: strings.TrimSpace(string(pub))}
		// ssh-keygen -lf: "256 SHA256:… commento (ED25519)"
		if o, err := exec.Command("ssh-keygen", "-lf", priv+".pub").Output(); err == nil {
			c := strings.Fields(strings.TrimSpace(string(o)))
			if len(c) >= 3 {
				k.Bit, _ = strconv.Atoi(c[0])
				k.Impronta = c[1]
				k.Tipo = strings.Trim(c[len(c)-1], "()")
				k.Commento = strings.Join(c[2:len(c)-1], " ")
			}
		}
		k.NellAgente = caricate[k.Impronta]
		// protetta da passphrase: ssh-keygen -y con passphrase vuota fallisce
		k.Protetta = exec.Command("ssh-keygen", "-y", "-P", "", "-f", priv).Run() != nil
		out = append(out, k)
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Nome < out[j].Nome })
	return out, nil
}

// ImpronteAgente: le impronte delle chiavi caricate nell'agente.
func ImpronteAgente() map[string]bool {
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
type StatoAgente struct {
	Socket  string `json:"socket"`
	Attivo  bool   `json:"attivo"`
	Chiavi  int    `json:"chiavi"`
	Origine string `json:"origine"`
}

func vivo(sock string) bool {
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
func Agente() StatoAgente {
	s := StatoAgente{Socket: os.Getenv("SSH_AUTH_SOCK")}
	s.Attivo = vivo(s.Socket)
	if s.Attivo {
		s.Chiavi = len(ImpronteAgente())
		s.Origine = origine(s.Socket)
	}
	return s
}

func origine(sock string) string {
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
func AssicuraAgente() (string, error) {
	if s := os.Getenv("SSH_AUTH_SOCK"); vivo(s) {
		return s, nil
	}
	run := os.Getenv("XDG_RUNTIME_DIR")
	if run == "" {
		return "", errors.New("XDG_RUNTIME_DIR non impostata")
	}
	candidati := []string{
		filepath.Join(run, "ssh-agent.socket"),
		filepath.Join(run, "openssh_agent"),
		filepath.Join(run, "gcr", "ssh"),
		filepath.Join(run, "keyring", "ssh"),
		filepath.Join(run, "gnupg", "S.gpg-agent.ssh"),
		filepath.Join(run, "corewm", "ssh-agent.sock"),
	}
	for _, c := range candidati {
		if vivo(c) {
			return c, nil
		}
	}
	sock := filepath.Join(run, "corewm", "ssh-agent.sock")
	if err := os.MkdirAll(filepath.Dir(sock), 0o700); err != nil {
		return "", err
	}
	os.Remove(sock)
	if _, err := exec.LookPath("ssh-agent"); err != nil {
		return "", errors.New("ssh-agent non installato (pacchetto openssh)")
	}
	// ssh-agent -a si stacca da solo e resta per tutte le sessioni dell'utente
	if err := exec.Command("ssh-agent", "-a", sock).Run(); err != nil {
		return "", fmt.Errorf("ssh-agent: %w", err)
	}
	for i := 0; i < 20 && !vivo(sock); i++ {
		time.Sleep(50 * time.Millisecond)
	}
	if !vivo(sock) {
		return "", errors.New("ssh-agent non risponde")
	}
	return sock, nil
}

// VoceConfig è un host di ~/.ssh/config.
type VoceConfig struct {
	Nome, Indirizzo, Utente, Chiave, Salto string
	Porta                                  int
}

// LeggiConfig legge gli Host di ~/.ssh/config (senza caratteri jolly).
func LeggiConfig(path string) ([]VoceConfig, error) {
	f, err := os.Open(Espandi(path))
	if err != nil {
		return nil, err
	}
	defer f.Close()
	var out []VoceConfig
	var attuali []int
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
			attuali = nil
			for _, n := range strings.Fields(v) {
				if strings.ContainsAny(n, "*?!") {
					continue
				}
				out = append(out, VoceConfig{Nome: n})
				attuali = append(attuali, len(out)-1)
			}
		case "match":
			attuali = nil
		case "hostname":
			for _, i := range attuali {
				out[i].Indirizzo = v
			}
		case "user":
			for _, i := range attuali {
				out[i].Utente = v
			}
		case "port":
			p, _ := strconv.Atoi(v)
			for _, i := range attuali {
				out[i].Porta = p
			}
		case "identityfile":
			for _, i := range attuali {
				if out[i].Chiave == "" {
					out[i].Chiave = v
				}
			}
		case "proxyjump":
			for _, i := range attuali {
				out[i].Salto = v
			}
		}
	}
	return out, sc.Err()
}
