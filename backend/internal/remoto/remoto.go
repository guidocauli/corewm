// Package remoto: comandi su questa macchina o su un host via ssh, con lo
// stesso codice. Per Monarch e per i log.
//
// Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Sull'host non si installa niente: servono una chiave (o l'agente) e una
// shell. I comandi brevi condividono la connessione (ControlMaster), anche
// se nelle Impostazioni la condivisione è spenta: altrimenti un elenco che si
// aggiorna ogni pochi secondi farebbe un login ogni volta.
package remoto

import (
	"bytes"
	"context"
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"time"

	"corewm/internal/config"
	"corewm/internal/hosts"
	"corewm/internal/i18n"
	"corewm/internal/ssh"
)

// Errori riconoscibili dalla finestra (che chiede la password).
var (
	ErrServePassword = errors.New("sudo asks for a password on this host")
	ErrPassword      = errors.New("sudo did not accept the password")
)

// Host su cui si eseguono i comandi; nil o con nome vuoto: questa macchina.
type Host struct {
	Nome string
	base []string // ssh … utente@host
}

// Apri prepara un host dell'inventario (o un nome qualsiasi che ssh conosce).
func Apri(dir, nome string) (*Host, error) {
	if nome == "" {
		return nil, nil
	}
	if strings.HasPrefix(nome, "-") || strings.ContainsAny(nome, " \t\n") {
		return nil, i18n.Errorf("invalid host: %s", nome)
	}
	inv, err := hosts.Load(dir)
	if err != nil {
		return nil, err
	}
	g, _ := config.Load()
	return Con(nome, ssh.Args(inv.Resolve(nome), g.SSH)), nil
}

// Con: un host con la sua riga di ssh già pronta.
func Con(nome string, argv []string) *Host {
	dest := argv[len(argv)-1]
	b := append([]string{}, argv[:len(argv)-1]...)
	b = append(b, "-o", "BatchMode=yes", "-o", "ConnectTimeout=10")
	riga := strings.Join(argv, " ")
	if !strings.Contains(riga, "ServerAliveInterval") {
		b = append(b, "-o", "ServerAliveInterval=15", "-o", "ServerAliveCountMax=2")
	}
	if !strings.Contains(riga, "ControlPath") && !strings.Contains(riga, "ControlMaster") {
		if d := os.Getenv("XDG_RUNTIME_DIR"); d != "" {
			b = append(b, "-o", "ControlMaster=auto", "-o", "ControlPath="+filepath.Join(d, "corewm-ssh-%C"), "-o", "ControlPersist=2m")
		}
	}
	return &Host{Nome: nome, base: append(b, dest)}
}

// Remoto: i comandi vanno su un host.
func (h *Host) Remoto() bool { return h != nil && len(h.base) > 0 }

// Quota: una parola per la shell remota.
func Quota(s string) string { return "'" + strings.ReplaceAll(s, "'", `'\''`) + "'" }

func riga(argv []string) string {
	q := make([]string, len(argv))
	for i, a := range argv {
		q[i] = Quota(a)
	}
	return strings.Join(q, " ")
}

// Comando: il processo per argv, qui o sull'host.
func (h *Host) Comando(ctx context.Context, argv ...string) *exec.Cmd {
	var c *exec.Cmd
	if h.Remoto() {
		a := append(append([]string{}, h.base[1:]...), "--", riga(argv))
		c = exec.CommandContext(ctx, h.base[0], a...)
	} else {
		c = exec.CommandContext(ctx, argv[0], argv[1:]...)
	}
	// la connessione condivisa resta aperta in sottofondo: non deve tenere
	// in attesa chi legge l'uscita
	c.WaitDelay = 2 * time.Second
	return c
}

// da root: niente se lo si è già, altrimenti sudo ($1: con la password su
// stdin o no). In inglese, per riconoscere gli errori.
const comeRoot = `p=$1; shift
[ "$(id -u)" = 0 ] && exec "$@"
command -v sudo >/dev/null 2>&1 || { echo "sudo not available" >&2; exit 126; }
if [ "$p" = 1 ]; then LC_ALL=C exec sudo -S -k -p '' -- "$@"; else LC_ALL=C exec sudo -n -- "$@"; fi`

// ComandoRoot: come Comando, da amministratore sull'host; password "" prova
// senza (root, NOPASSWD).
func (h *Host) ComandoRoot(ctx context.Context, password string, argv ...string) *exec.Cmd {
	p := "0"
	if password != "" {
		p = "1"
	}
	c := h.Comando(ctx, append([]string{"sh", "-c", comeRoot, "sh", p}, argv...)...)
	if password != "" {
		c.Stdin = strings.NewReader(password + "\n")
	}
	return c
}

// Esegui e restituisce l'uscita; l'errore è quello scritto su stderr.
func (h *Host) Esegui(ctx context.Context, argv ...string) ([]byte, error) {
	return Uscita(h.Comando(ctx, argv...))
}

// EseguiRoot: da amministratore.
func (h *Host) EseguiRoot(ctx context.Context, password string, argv ...string) ([]byte, error) {
	return Uscita(h.ComandoRoot(ctx, password, argv...))
}

// Uscita di un comando, con l'errore leggibile.
func Uscita(c *exec.Cmd) ([]byte, error) {
	var o, e bytes.Buffer
	c.Stdout, c.Stderr = &o, &e
	err := c.Run()
	if errors.Is(err, exec.ErrWaitDelay) {
		err = nil
	}
	if err != nil {
		err = Errore(err, e.String())
	}
	return o.Bytes(), err
}

// Errore traduce stderr: la password di sudo, o le ultime parole utili.
func Errore(err error, stderr string) error {
	var utili []string
	for _, l := range strings.Split(stderr, "\n") {
		l = strings.TrimSpace(l)
		if l == "" || strings.HasPrefix(l, "Warning: Permanently added") || strings.HasPrefix(l, "mux_client") || strings.HasPrefix(l, "ControlSocket ") {
			continue
		}
		b := strings.ToLower(l)
		switch {
		case strings.HasPrefix(b, "sudo:") && (strings.Contains(b, "password is required") || strings.Contains(b, "terminal is required")):
			return ErrServePassword
		case strings.HasPrefix(b, "sorry, try again"), strings.HasPrefix(b, "sudo:") && strings.Contains(b, "incorrect password"),
			strings.HasPrefix(b, "sudo:") && strings.Contains(b, "no password was provided"):
			return ErrPassword
		}
		utili = append(utili, strings.TrimPrefix(l, "sudo: "))
	}
	if len(utili) == 0 {
		return err
	}
	m := strings.Join(utili[max(0, len(utili)-3):], " · ")
	switch {
	case strings.Contains(m, "Host key verification failed"):
		m += i18n.Msg(" — connect once with SSH (Host tab) to accept the host key")
	case strings.Contains(m, "Permission denied (") && len(utili) > 0:
		m += i18n.Msg(" — a key or the agent is required (Settings → SSH, «Copy key»): the password cannot be asked here")
	}
	return errors.New(m)
}
