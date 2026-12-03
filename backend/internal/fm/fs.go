// Package fm — Guido Cauli <guido.cauli@gmail.com>
//
// Motore del file manager di Core:WM (Core:File): file system locale e
// remoti (SFTP sopra il comando ssh, con le impostazioni di Core:WM e di
// ~/.ssh/config), elenchi, operazioni con coda e avanzamento, cestino XDG,
// ricerca, anteprime, checksum, ACL, sshfs. Il programma QML parla con il
// motore a righe JSON (vedi server.go).
package fm

import (
	"fmt"
	"io"
	"io/fs"
	"os"
	"os/exec"
	"path"
	"strings"
	"sync"
	"time"

	"corewm/internal/i18n"

	"github.com/pkg/sftp"
)

// FS è un file system: il disco locale o un host via SFTP. I percorsi sono
// sempre assoluti, con "/".
type FS interface {
	Lstat(p string) (fs.FileInfo, error)
	Stat(p string) (fs.FileInfo, error)
	ReadDir(p string) ([]fs.FileInfo, error)
	Open(p string) (io.ReadCloser, error)
	Create(p string, mode fs.FileMode) (io.WriteCloser, error)
	Mkdir(p string, mode fs.FileMode) error
	Remove(p string) error // file, link o cartella vuota
	Rename(from, a string) error
	Symlink(dest, p string) error
	Readlink(p string) (string, error)
	Chmod(p string, mode fs.FileMode) error
	Chtimes(p string, t time.Time) error
	Home() string
	// Locale: il percorso è anche un percorso del disco (per aprire i file).
	Local() bool
}

// ---------------------------------------------------------------- locale

type Local struct{}

func (Local) Lstat(p string) (fs.FileInfo, error) { return os.Lstat(p) }
func (Local) Stat(p string) (fs.FileInfo, error)  { return os.Stat(p) }
func (Local) ReadDir(p string) ([]fs.FileInfo, error) {
	entries, err := os.ReadDir(p)
	if err != nil {
		return nil, err
	}
	out := make([]fs.FileInfo, 0, len(entries))
	for _, v := range entries {
		if i, err := v.Info(); err == nil {
			out = append(out, i)
		}
	}
	return out, nil
}
func (Local) Open(p string) (io.ReadCloser, error) { return os.Open(p) }
func (Local) Create(p string, mode fs.FileMode) (io.WriteCloser, error) {
	return os.OpenFile(p, os.O_WRONLY|os.O_CREATE|os.O_TRUNC, mode.Perm()|0o200)
}
func (Local) Mkdir(p string, mode fs.FileMode) error { return os.Mkdir(p, mode.Perm()|0o700) }
func (Local) Remove(p string) error                  { return os.Remove(p) }
func (Local) Rename(from, a string) error            { return os.Rename(from, a) }
func (Local) Symlink(dest, p string) error           { return os.Symlink(dest, p) }
func (Local) Readlink(p string) (string, error)      { return os.Readlink(p) }
func (Local) Chmod(p string, mode fs.FileMode) error { return os.Chmod(p, mode) }
func (Local) Chtimes(p string, t time.Time) error    { return os.Chtimes(p, t, t) }
func (Local) Home() string                           { h, _ := os.UserHomeDir(); return h }
func (Local) Local() bool                            { return true }

// ---------------------------------------------------------------- SFTP

// Remoto è un host raggiunto con "ssh -s HOST sftp": vale tutto ciò che vale
// per ssh (chiavi, agente, ProxyJump, ~/.ssh/config, ControlMaster).
type Remote struct {
	Name   string
	cmd    *exec.Cmd
	client *sftp.Client
	home   string
	errs   strings.Builder
}

// ApriRemoto avvia ssh in modalità sottosistema sftp. argv è "ssh … DEST"
// (vedi internal/ssh.Argomenti).
func OpenRemote(name string, argv []string) (*Remote, error) {
	if len(argv) < 2 {
		return nil, i18n.Errorf("invalid ssh command")
	}
	dest := argv[len(argv)-1]
	args := append([]string{}, argv[1:len(argv)-1]...)
	// senza terminale niente password: servono chiave o agente
	args = append(args, "-o", "BatchMode=yes", "-o", "ConnectTimeout=10", "-s", dest, "sftp")
	r := &Remote{Name: name}
	r.cmd = exec.Command(argv[0], args...)
	r.cmd.Stderr = &limited{b: &r.errs, max: 4096}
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
	ready := make(chan error, 1)
	go func() {
		c, err := sftp.NewClientPipe(out, in)
		if err == nil {
			r.client = c
		}
		ready <- err
	}()
	select {
	case err = <-ready:
	case <-time.After(30 * time.Second):
		err = i18n.Errorf("no reply")
	}
	if err != nil {
		r.cmd.Process.Kill()
		r.cmd.Wait()
		msg := strings.TrimSpace(r.errs.String())
		if msg == "" {
			msg = err.Error()
		}
		switch {
		case strings.Contains(msg, "Host key verification failed"):
			msg += i18n.Msg(" — connect once with SSH (Host tab) to accept the host key")
		case strings.Contains(msg, "Permission denied"):
			msg += i18n.Msg(" — a key or the agent is required (Settings → SSH, «Copy key»): the password cannot be asked here")
		case strings.Contains(msg, "subsystem request failed"):
			msg += i18n.Msg(" — the sftp server is missing on the host")
		}
		return nil, fmt.Errorf("%s: %s", name, msg)
	}
	if h, err := r.client.Getwd(); err == nil {
		r.home = h
	} else {
		r.home = "/"
	}
	return r, nil
}

type limited struct {
	mu  sync.Mutex
	b   *strings.Builder
	max int
}

func (l *limited) Write(p []byte) (int, error) {
	l.mu.Lock()
	defer l.mu.Unlock()
	if l.b.Len() < l.max {
		l.b.Write(p)
	}
	return len(p), nil
}

func (r *Remote) Close() {
	if r.client != nil {
		r.client.Close()
	}
	if r.cmd != nil && r.cmd.Process != nil {
		r.cmd.Process.Kill()
		r.cmd.Wait()
	}
}

func (r *Remote) Lstat(p string) (fs.FileInfo, error)     { return r.client.Lstat(p) }
func (r *Remote) Stat(p string) (fs.FileInfo, error)      { return r.client.Stat(p) }
func (r *Remote) ReadDir(p string) ([]fs.FileInfo, error) { return r.client.ReadDir(p) }
func (r *Remote) Open(p string) (io.ReadCloser, error)    { return r.client.Open(p) }
func (r *Remote) Create(p string, mode fs.FileMode) (io.WriteCloser, error) {
	f, err := r.client.OpenFile(p, os.O_WRONLY|os.O_CREATE|os.O_TRUNC)
	if err == nil {
		_ = r.client.Chmod(p, mode.Perm()|0o200)
	}
	return f, err
}
func (r *Remote) Mkdir(p string, mode fs.FileMode) error {
	if err := r.client.Mkdir(p); err != nil {
		return err
	}
	return r.client.Chmod(p, mode.Perm()|0o700)
}
func (r *Remote) Remove(p string) error {
	st, err := r.client.Lstat(p)
	if err != nil {
		return err
	}
	if st.IsDir() {
		return r.client.RemoveDirectory(p)
	}
	return r.client.Remove(p)
}
func (r *Remote) Rename(from, a string) error {
	if err := r.client.PosixRename(from, a); err != nil {
		return r.client.Rename(from, a)
	}
	return nil
}
func (r *Remote) Symlink(dest, p string) error           { return r.client.Symlink(dest, p) }
func (r *Remote) Readlink(p string) (string, error)      { return r.client.ReadLink(p) }
func (r *Remote) Chmod(p string, mode fs.FileMode) error { return r.client.Chmod(p, mode) }
func (r *Remote) Chtimes(p string, t time.Time) error    { return r.client.Chtimes(p, t, t) }
func (r *Remote) Home() string                           { return r.home }
func (r *Remote) Local() bool                            { return false }

// Pulisci rende assoluto e pulito un percorso ("~" = home del file system).
func Clean(f FS, p string) string {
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
