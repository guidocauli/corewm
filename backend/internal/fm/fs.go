// Package fm — Guido Cauli <guido.cauli@gmail.com>
//
// Motore del file manager di Core:WM (Core:File): file system locale e
// remoti (SFTP sopra il comando ssh, con le impostazioni di Core:WM e di
// ~/.ssh/config), elenchi, operazioni con coda e avanzamento, cestino XDG,
// ricerca, anteprime, checksum, ACL, sshfs. Il programma QML parla con il
// motore a righe JSON (vedi server.go).
package fm

import (
	"errors"
	"fmt"
	"io"
	"io/fs"
	"os"
	"os/exec"
	"path"
	"strings"
	"sync"
	"time"

	"github.com/pkg/sftp"
)

// FS è un file system: il disco locale o un host via SFTP. I percorsi sono
// sempre assoluti, con "/".
type FS interface {
	Lstat(p string) (fs.FileInfo, error)
	Stat(p string) (fs.FileInfo, error)
	ReadDir(p string) ([]fs.FileInfo, error)
	Open(p string) (io.ReadCloser, error)
	Create(p string, modo fs.FileMode) (io.WriteCloser, error)
	Mkdir(p string, modo fs.FileMode) error
	Remove(p string) error // file, link o cartella vuota
	Rename(da, a string) error
	Symlink(dest, p string) error
	Readlink(p string) (string, error)
	Chmod(p string, modo fs.FileMode) error
	Chtimes(p string, t time.Time) error
	Home() string
	// Locale: il percorso è anche un percorso del disco (per aprire i file).
	Locale() bool
}

// ---------------------------------------------------------------- locale

type Locale struct{}

func (Locale) Lstat(p string) (fs.FileInfo, error) { return os.Lstat(p) }
func (Locale) Stat(p string) (fs.FileInfo, error)  { return os.Stat(p) }
func (Locale) ReadDir(p string) ([]fs.FileInfo, error) {
	voci, err := os.ReadDir(p)
	if err != nil {
		return nil, err
	}
	out := make([]fs.FileInfo, 0, len(voci))
	for _, v := range voci {
		if i, err := v.Info(); err == nil {
			out = append(out, i)
		}
	}
	return out, nil
}
func (Locale) Open(p string) (io.ReadCloser, error) { return os.Open(p) }
func (Locale) Create(p string, modo fs.FileMode) (io.WriteCloser, error) {
	return os.OpenFile(p, os.O_WRONLY|os.O_CREATE|os.O_TRUNC, modo.Perm()|0o200)
}
func (Locale) Mkdir(p string, modo fs.FileMode) error { return os.Mkdir(p, modo.Perm()|0o700) }
func (Locale) Remove(p string) error                  { return os.Remove(p) }
func (Locale) Rename(da, a string) error              { return os.Rename(da, a) }
func (Locale) Symlink(dest, p string) error           { return os.Symlink(dest, p) }
func (Locale) Readlink(p string) (string, error)      { return os.Readlink(p) }
func (Locale) Chmod(p string, modo fs.FileMode) error { return os.Chmod(p, modo) }
func (Locale) Chtimes(p string, t time.Time) error    { return os.Chtimes(p, t, t) }
func (Locale) Home() string                           { h, _ := os.UserHomeDir(); return h }
func (Locale) Locale() bool                           { return true }

// ---------------------------------------------------------------- SFTP

// Remoto è un host raggiunto con "ssh -s HOST sftp": vale tutto ciò che vale
// per ssh (chiavi, agente, ProxyJump, ~/.ssh/config, ControlMaster).
type Remoto struct {
	Nome   string
	cmd    *exec.Cmd
	client *sftp.Client
	home   string
	errori strings.Builder
}

// ApriRemoto avvia ssh in modalità sottosistema sftp. argv è "ssh … DEST"
// (vedi internal/ssh.Argomenti).
func ApriRemoto(nome string, argv []string) (*Remoto, error) {
	if len(argv) < 2 {
		return nil, errors.New("comando ssh non valido")
	}
	dest := argv[len(argv)-1]
	args := append([]string{}, argv[1:len(argv)-1]...)
	// senza terminale niente password: servono chiave o agente
	args = append(args, "-o", "BatchMode=yes", "-o", "ConnectTimeout=10", "-s", dest, "sftp")
	r := &Remoto{Nome: nome}
	r.cmd = exec.Command(argv[0], args...)
	r.cmd.Stderr = &limitato{b: &r.errori, max: 4096}
	in, err := r.cmd.StdinPipe()
	if err != nil {
		return nil, err
	}
	out, err := r.cmd.StdoutPipe()
	if err != nil {
		return nil, err
	}
	if err := r.cmd.Start(); err != nil {
		return nil, err
	}
	pronto := make(chan error, 1)
	go func() {
		c, err := sftp.NewClientPipe(out, in)
		if err == nil {
			r.client = c
		}
		pronto <- err
	}()
	select {
	case err = <-pronto:
	case <-time.After(30 * time.Second):
		err = errors.New("nessuna risposta")
	}
	if err != nil {
		r.cmd.Process.Kill()
		r.cmd.Wait()
		msg := strings.TrimSpace(r.errori.String())
		if msg == "" {
			msg = err.Error()
		}
		switch {
		case strings.Contains(msg, "Host key verification failed"):
			msg += " — collegati una volta con SSH (linguetta Host) per accettare la chiave dell'host"
		case strings.Contains(msg, "Permission denied"):
			msg += " — serve una chiave o l'agente (Impostazioni → SSH, «Copia chiave»): qui non si può chiedere la password"
		case strings.Contains(msg, "subsystem request failed"):
			msg += " — sull'host manca il server sftp"
		}
		return nil, fmt.Errorf("%s: %s", nome, msg)
	}
	if h, err := r.client.Getwd(); err == nil {
		r.home = h
	} else {
		r.home = "/"
	}
	return r, nil
}

type limitato struct {
	mu  sync.Mutex
	b   *strings.Builder
	max int
}

func (l *limitato) Write(p []byte) (int, error) {
	l.mu.Lock()
	defer l.mu.Unlock()
	if l.b.Len() < l.max {
		l.b.Write(p)
	}
	return len(p), nil
}

func (r *Remoto) Chiudi() {
	if r.client != nil {
		r.client.Close()
	}
	if r.cmd != nil && r.cmd.Process != nil {
		r.cmd.Process.Kill()
		r.cmd.Wait()
	}
}

func (r *Remoto) Lstat(p string) (fs.FileInfo, error)     { return r.client.Lstat(p) }
func (r *Remoto) Stat(p string) (fs.FileInfo, error)      { return r.client.Stat(p) }
func (r *Remoto) ReadDir(p string) ([]fs.FileInfo, error) { return r.client.ReadDir(p) }
func (r *Remoto) Open(p string) (io.ReadCloser, error)    { return r.client.Open(p) }
func (r *Remoto) Create(p string, modo fs.FileMode) (io.WriteCloser, error) {
	f, err := r.client.OpenFile(p, os.O_WRONLY|os.O_CREATE|os.O_TRUNC)
	if err == nil {
		_ = r.client.Chmod(p, modo.Perm()|0o200)
	}
	return f, err
}
func (r *Remoto) Mkdir(p string, modo fs.FileMode) error {
	if err := r.client.Mkdir(p); err != nil {
		return err
	}
	return r.client.Chmod(p, modo.Perm()|0o700)
}
func (r *Remoto) Remove(p string) error {
	st, err := r.client.Lstat(p)
	if err != nil {
		return err
	}
	if st.IsDir() {
		return r.client.RemoveDirectory(p)
	}
	return r.client.Remove(p)
}
func (r *Remoto) Rename(da, a string) error {
	if err := r.client.PosixRename(da, a); err != nil {
		return r.client.Rename(da, a)
	}
	return nil
}
func (r *Remoto) Symlink(dest, p string) error           { return r.client.Symlink(dest, p) }
func (r *Remoto) Readlink(p string) (string, error)      { return r.client.ReadLink(p) }
func (r *Remoto) Chmod(p string, modo fs.FileMode) error { return r.client.Chmod(p, modo) }
func (r *Remoto) Chtimes(p string, t time.Time) error    { return r.client.Chtimes(p, t, t) }
func (r *Remoto) Home() string                           { return r.home }
func (r *Remoto) Locale() bool                           { return false }

// Pulisci rende assoluto e pulito un percorso ("~" = home del file system).
func Pulisci(f FS, p string) string {
	p = strings.TrimSpace(p)
	if p == "" || p == "~" {
		return f.Home()
	}
	if strings.HasPrefix(p, "~/") {
		p = path.Join(f.Home(), p[2:])
	}
	if !strings.HasPrefix(p, "/") {
		p = path.Join(f.Home(), p)
	}
	return path.Clean(p)
}
