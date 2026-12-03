// mounts.go — Guido Cauli <guido.cauli@gmail.com>
//
// Montaggi salvati di Core:File (mounts.toml nella cartella di Core:WM):
// file system di rete che si montano senza privilegi.
//
//	sftp            sshfs (chiavi, agente o password chiesta al montaggio)
//	smb, nfs, ftp,  GVfs (gio mount): il montaggio compare in
//	webdav, webdavs /run/user/UID/gvfs
//	fuse            un comando FUSE qualsiasi (rclone mount, s3fs…) con
//	                {point} al posto del punto di montaggio
//
// Le password non si salvano mai: si chiedono al montaggio.

package fm

import (
	"bytes"
	"context"
	"errors"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"syscall"
	"time"

	"github.com/BurntSushi/toml"

	"corewm/internal/i18n"
)

// NetMount è un montaggio di rete salvato.
type NetMount struct {
	Name    string `toml:"name" json:"name"`
	Type    string `toml:"type" json:"type"`
	Address string `toml:"address,omitempty" json:"address"`
	Port    int    `toml:"port,omitzero" json:"port"`
	Path    string `toml:"path,omitempty" json:"path"`
	User    string `toml:"user,omitempty" json:"user"`
	Domain  string `toml:"domain,omitempty" json:"domain"`
	Command string `toml:"command,omitempty" json:"command"`
	// AskPassword: la password si chiede a ogni montaggio
	AskPassword bool `toml:"ask_password,omitempty" json:"ask_password"`
}

// MountTypes sono i tipi ammessi.
var MountTypes = []string{"sftp", "smb", "nfs", "ftp", "webdav", "webdavs", "fuse"}

var mountName = regexp.MustCompile(`^[\p{L}\p{N}][\p{L}\p{N} ._@-]{0,63}$`)

type mountFile struct {
	NetMount []NetMount `toml:"mount"`
}

// LoadMounts legge mounts.toml ("" o assente: nessun montaggio).
func LoadMounts(file string) ([]NetMount, error) {
	if file == "" {
		return nil, nil
	}
	var f mountFile
	if _, err := toml.DecodeFile(file, &f); err != nil {
		if errors.Is(err, os.ErrNotExist) {
			return nil, nil
		}
		return nil, err
	}
	return f.NetMount, nil
}

// SaveMounts riscrive mounts.toml in ordine di nome.
func SaveMounts(file string, l []NetMount) error {
	if file == "" {
		return i18n.Errorf("mounts file not available")
	}
	sort.Slice(l, func(i, j int) bool { return strings.ToLower(l[i].Name) < strings.ToLower(l[j].Name) })
	var b bytes.Buffer
	b.WriteString("# Core:File — montaggi salvati (Guido Cauli <guido.cauli@gmail.com>)\n# Le password non si salvano: si chiedono al montaggio.\n\n")
	if err := toml.NewEncoder(&b).Encode(mountFile{NetMount: l}); err != nil {
		return err
	}
	if err := os.MkdirAll(filepath.Dir(file), 0o755); err != nil {
		return err
	}
	tmp := file + ".tmp"
	if err := os.WriteFile(tmp, b.Bytes(), 0o600); err != nil {
		return err
	}
	return os.Rename(tmp, file)
}

// Validate controlla e normalizza un montaggio.
func (m *NetMount) Validate() error {
	m.Name = strings.TrimSpace(m.Name)
	m.Type = strings.ToLower(strings.TrimSpace(m.Type))
	m.Address = strings.TrimSpace(m.Address)
	m.Path = strings.TrimSpace(m.Path)
	m.User = strings.TrimSpace(m.User)
	m.Domain = strings.TrimSpace(m.Domain)
	m.Command = strings.TrimSpace(m.Command)
	if !mountName.MatchString(m.Name) || strings.Contains(m.Name, "/") {
		return i18n.Errorf("mount name: letters, digits, spaces, . _ @ -")
	}
	ok := false
	for _, t := range MountTypes {
		ok = ok || t == m.Type
	}
	if !ok {
		return i18n.Errorf("mount type: %s", strings.Join(MountTypes, ", "))
	}
	if m.Port < 0 || m.Port > 65535 {
		return i18n.Errorf("port out of range")
	}
	if strings.ContainsAny(m.Address+m.User+m.Domain+m.Path, "\n\r") {
		return i18n.Errorf("fields must be on one line")
	}
	if m.Type == "fuse" {
		if m.Command == "" || !strings.Contains(m.Command, "{point}") {
			return i18n.Errorf("fuse: a command with {point} (e.g. rclone mount remote: {point})")
		}
		m.Address, m.Port, m.User, m.Domain, m.AskPassword = "", 0, "", "", false
		return nil
	}
	m.Command = ""
	if m.Address == "" || strings.ContainsAny(m.Address, " /@") {
		return i18n.Errorf("address: a host name or IP, without user or path")
	}
	if m.Type == "smb" && strings.Trim(m.Path, "/") == "" {
		return i18n.Errorf("smb: the share name is required (path)")
	}
	if m.Type == "nfs" {
		if !strings.HasPrefix(m.Path, "/") {
			return i18n.Errorf("nfs: the exported path is required (/export/…)")
		}
		m.User, m.AskPassword = "", false
	}
	if m.Type != "smb" {
		m.Domain = ""
	}
	return nil
}

// URI per GVfs (smb, nfs, ftp, webdav): smb://utente@host:porta/condivisione/…
func (m NetMount) URI() string {
	scheme := map[string]string{"smb": "smb", "nfs": "nfs", "ftp": "ftp", "webdav": "dav", "webdavs": "davs", "sftp": "sftp"}[m.Type]
	if scheme == "" {
		return ""
	}
	u := url.URL{Scheme: scheme, Host: m.Address, Path: "/" + strings.TrimLeft(m.Path, "/")}
	if m.Port > 0 {
		u.Host += ":" + strconv.Itoa(m.Port)
	}
	if m.User != "" {
		u.User = url.User(m.User)
	}
	return u.String()
}

// gvfs: i tipi montati da GVfs
func (m NetMount) gvfs() bool { return m.Type != "sftp" && m.Type != "fuse" }

// MountPoint: dove montano sshfs e i comandi FUSE.
func MountPoint(name string) string {
	d := os.Getenv("XDG_RUNTIME_DIR")
	if d == "" {
		d = os.TempDir()
	}
	return filepath.Join(d, "corewm", "mounts", name)
}

// gvfsMounts: radici dei montaggi GVfs attivi (gio mount -l), con lo schema.
func gvfsMounts() []string {
	if _, err := exec.LookPath("gio"); err != nil {
		return nil
	}
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
	defer cancel()
	out, err := exec.CommandContext(ctx, "gio", "mount", "-l").Output()
	if err != nil {
		return nil
	}
	var l []string
	for _, r := range strings.Split(string(out), "\n") {
		// "NetMount(0): media su nas -> smb://nas/media/"
		if !strings.HasPrefix(strings.TrimSpace(r), "NetMount(") {
			continue
		}
		if _, u, ok := strings.Cut(r, " -> "); ok {
			l = append(l, strings.TrimSpace(u))
		}
	}
	return l
}

// underRoot: la radice GVfs contiene l'URI del montaggio (host senza
// maiuscole, utente facoltativo nella radice).
func underRoot(uri, root string) bool {
	norm := func(s string) string {
		u, err := url.Parse(s)
		if err != nil {
			return strings.TrimRight(s, "/")
		}
		u.User = nil
		u.Host = strings.ToLower(u.Host)
		return strings.TrimRight(u.Scheme+"://"+u.Host+u.Path, "/")
	}
	a, b := norm(uri), norm(root)
	return a == b || strings.HasPrefix(a, b+"/")
}

// Mounted dice se il montaggio è attivo e dove.
func (m NetMount) Mounted(roots []string) (bool, string) {
	if !m.gvfs() {
		p := MountPoint(m.Name)
		return mounted(p), p
	}
	for _, r := range roots {
		if underRoot(m.URI(), r) {
			return true, ""
		}
	}
	return false, ""
}

// localPath: la cartella locale di un URI GVfs (gio info → "local path:").
func localPath(uri string) (string, error) {
	out, err := exec.Command("gio", "info", "-a", "standard::name", uri).CombinedOutput()
	if err != nil {
		return "", errors.New(strings.TrimSpace(string(out)))
	}
	for _, r := range strings.Split(string(out), "\n") {
		if p, ok := strings.CutPrefix(strings.TrimSpace(r), "local path:"); ok {
			return strings.TrimSpace(p), nil
		}
	}
	return "", i18n.Errorf("GVfs has no local path for %s (gvfs-fuse not running?)", uri)
}

// gioAnswers: le risposte alle domande di gio mount (utente, dominio, password).
func gioAnswers(m NetMount, password string) string {
	switch m.Type {
	case "smb":
		return m.User + "\n" + m.Domain + "\n" + password + "\n"
	case "ftp", "webdav", "webdavs":
		return m.User + "\n" + password + "\n"
	}
	return ""
}

// DoMount monta (se serve) e dà la cartella locale.
func (m NetMount) DoMount(password string) (string, error) {
	switch {
	case m.gvfs():
		if _, err := exec.LookPath("gio"); err != nil {
			return "", i18n.Errorf("gio is not installed (package glib2 / libglib2.0-bin and gvfs)")
		}
		uri := m.URI()
		if ok, _ := m.Mounted(gvfsMounts()); !ok {
			ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
			defer cancel()
			c := exec.CommandContext(ctx, "gio", "mount", uri)
			c.Stdin = strings.NewReader(gioAnswers(m, password))
			if out, err := c.CombinedOutput(); err != nil {
				msg := strings.TrimSpace(string(out))
				if msg == "" {
					msg = err.Error()
				}
				return "", errors.New(msg)
			}
		}
		return localPath(uri)
	case m.Type == "sftp":
		if _, err := exec.LookPath("sshfs"); err != nil {
			return "", i18n.Errorf("sshfs is not installed (package sshfs)")
		}
		point := MountPoint(m.Name)
		if mounted(point) {
			return point, nil
		}
		if err := os.MkdirAll(point, 0o700); err != nil {
			return "", err
		}
		dest := m.Address
		if strings.Contains(dest, ":") {
			dest = "[" + dest + "]"
		}
		if m.User != "" {
			dest = m.User + "@" + dest
		}
		dir := m.Path
		if dir == "" {
			dir = "/"
		}
		args := []string{dest + ":" + dir, point, "-o", "reconnect,ServerAliveInterval=15,follow_symlinks"}
		if m.Port > 0 {
			args = append(args, "-p", strconv.Itoa(m.Port))
		}
		if password != "" {
			args = append(args, "-o", "password_stdin")
		} else {
			args = append(args, "-o", "BatchMode=yes")
		}
		c := exec.Command("sshfs", args...)
		if password != "" {
			c.Stdin = strings.NewReader(password + "\n")
		}
		if out, err := c.CombinedOutput(); err != nil {
			_ = os.Remove(point)
			return "", errors.New(strings.TrimSpace(string(out)))
		}
		return point, nil
	default: // fuse
		point := MountPoint(m.Name)
		if mounted(point) {
			return point, nil
		}
		if err := os.MkdirAll(point, 0o700); err != nil {
			return "", err
		}
		cmd := strings.ReplaceAll(m.Command, "{point}", quota(point))
		c := exec.Command("sh", "-c", cmd)
		c.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
		var out bytes.Buffer
		c.Stdout, c.Stderr = &out, &out
		if err := c.Start(); err != nil {
			return "", err
		}
		finished := make(chan error, 1)
		go func() { finished <- c.Wait() }()
		// i comandi che restano in primo piano (rclone mount) si lasciano andare
		deadline := time.After(15 * time.Second)
		tick := time.NewTicker(200 * time.Millisecond)
		defer tick.Stop()
		for {
			select {
			case err := <-finished:
				if err != nil {
					_ = os.Remove(point)
					return "", errors.New(strings.TrimSpace(out.String() + " " + err.Error()))
				}
				// terminato bene (comando che va in sottofondo): il montaggio arriva
				for i := 0; i < 25 && !mounted(point); i++ {
					time.Sleep(200 * time.Millisecond)
				}
				if !mounted(point) {
					_ = os.Remove(point)
					return "", i18n.Errorf("the command ended without mounting %s", point)
				}
				return point, nil
			case <-tick.C:
				if mounted(point) {
					return point, nil
				}
			case <-deadline:
				_ = syscall.Kill(-c.Process.Pid, syscall.SIGTERM)
				_ = os.Remove(point)
				return "", i18n.Errorf("the command did not mount %s within 15 seconds", point)
			}
		}
	}
}

// DoUnmount smonta.
func (m NetMount) DoUnmount() error {
	if m.gvfs() {
		out, err := exec.Command("gio", "mount", "-u", m.URI()).CombinedOutput()
		if err != nil {
			return errors.New(strings.TrimSpace(string(out)))
		}
		return nil
	}
	p := MountPoint(m.Name)
	for _, c := range [][]string{{"fusermount3", "-u", p}, {"fusermount", "-u", p}, {"umount", p}} {
		if _, err := exec.LookPath(c[0]); err == nil {
			if out, err := exec.Command(c[0], c[1:]...).CombinedOutput(); err != nil {
				return errors.New(strings.TrimSpace(string(out)))
			}
			_ = os.Remove(p)
			return nil
		}
	}
	return i18n.Errorf("fusermount not found")
}
