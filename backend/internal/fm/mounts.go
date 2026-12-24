// mounts.go — Guido Cauli <guido.cauli@gmail.com>
//
// Montaggi salvati di Core:File (mounts.toml nella cartella di Core:WM):
// file system di rete che si montano senza privilegi.
//
//	sftp            sshfs (chiavi, agente o password chiesta al montaggio;
//	                anche una chiave specifica, con la passphrase chiesta
//	                al montaggio se è protetta)
//	smb, nfs, ftp,  GVfs (gio mount): il montaggio compare in
//	webdav, webdavs /run/user/UID/gvfs
//	fuse            un comando FUSE qualsiasi (rclone mount, s3fs…) con
//	                {point} al posto del punto di montaggio
//
//	iscsi           un volume a blocchi (open-iscsi), sempre di sistema
//
// Le password non stanno mai in mounts.toml: si chiedono al montaggio o
// stanno nel portachiavi della sessione (save_password).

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
	"sync"
	"syscall"
	"time"

	"github.com/BurntSushi/toml"

	"corewm/internal/bt"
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
	// AskPassword: la password (o la passphrase della chiave) si chiede a
	// ogni montaggio
	AskPassword bool `toml:"ask_password,omitempty" json:"ask_password"`
	// IdentityFile (sftp): la chiave privata da usare, solo quella
	// (IdentitiesOnly); "" = chiavi di default, agente e ~/.ssh/config
	IdentityFile string `toml:"identity_file,omitempty" json:"identity_file"`
	// Auto: "" a mano, "login" all'accesso (nella sessione), "boot"
	// all'avvio del sistema (unità di systemd, per tutti gli utenti: avvio.go)
	Auto string `toml:"auto,omitempty" json:"auto"`
	// SavePassword: la password sta nel portachiavi della sessione
	SavePassword bool `toml:"save_password,omitempty" json:"save_password"`
	// Temporary: "solo per ora", si toglie smontandolo
	Temporary bool `toml:"temporary,omitempty" json:"temporary"`
	// Per i montaggi di sistema: cartella ("" = /mnt/NOME), sola lettura,
	// opzioni in più, attesa senza limiti se il server sparisce
	Point    string `toml:"point,omitempty" json:"point"`
	ReadOnly bool   `toml:"read_only,omitempty" json:"read_only"`
	Options  string `toml:"options,omitempty" json:"options"`
	Wait     bool   `toml:"wait,omitempty" json:"wait"`
	// iSCSI: il target (IQN) e l'UUID del file system da montare
	Target string `toml:"target,omitempty" json:"target"`
	Volume string `toml:"volume,omitempty" json:"volume"`
}

// MountTypes sono i tipi ammessi.
var MountTypes = []string{"sftp", "smb", "nfs", "ftp", "webdav", "webdavs", "fuse", "iscsi", "phone"}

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
	b.WriteString("# Core:File — montaggi salvati (Guido Cauli <guido.cauli@gmail.com>)\n# Le password non stanno qui: si chiedono al montaggio o sono nel portachiavi.\n\n")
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
	m.IdentityFile = strings.TrimSpace(m.IdentityFile)
	m.Point, m.Options, m.Target, m.Volume = strings.TrimSpace(m.Point), strings.TrimSpace(m.Options), strings.TrimSpace(m.Target), strings.TrimSpace(m.Volume)
	if err := m.controllaAuto(); err != nil {
		return err
	}
	if strings.ContainsAny(m.Address+m.User+m.Domain+m.Path+m.IdentityFile, "\n\r") {
		return i18n.Errorf("fields must be on one line")
	}
	if m.Type != "sftp" {
		m.IdentityFile = ""
	} else if m.IdentityFile != "" {
		// la chiave deve esistere ed essere una chiave privata leggibile
		k := espandiCasa(m.IdentityFile)
		if !filepath.IsAbs(k) {
			return i18n.Errorf("key: an absolute path or ~/…")
		}
		st, err := os.Stat(k)
		if err != nil || st.IsDir() {
			return i18n.Errorf("key %s not found", m.IdentityFile)
		}
		if !chiavePrivata(k) {
			return i18n.Errorf("%s is not a private key", m.IdentityFile)
		}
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
	if strings.HasPrefix(m.Address, "-") || strings.HasPrefix(m.User, "-") {
		return i18n.Errorf("address: a host name or IP, without user or path")
	}
	if m.Type == "iscsi" {
		m.Path, m.AskPassword, m.SavePassword = "", false, false
		if !iqn.MatchString(m.Target) {
			return i18n.Errorf("iscsi: invalid target name: %s", m.Target)
		}
		if !uuidFS.MatchString(m.Volume) {
			return i18n.Errorf("iscsi: choose the target and the volume")
		}
	}
	if m.Type == "phone" {
		// l'indirizzo è quello Bluetooth: niente porta, utente o password
		if err := bt.MACValido(m.Address); err != nil {
			return err
		}
		m.Address = strings.ToUpper(m.Address)
		m.Port, m.User, m.AskPassword, m.SavePassword = 0, "", false, false
		if m.Path != "" && !strings.HasPrefix(m.Path, "/") {
			m.Path = "/" + m.Path
		}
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

// controllaAuto: ricollegamento e opzioni di sistema
func (m *NetMount) controllaAuto() error {
	if m.Auto != "" && m.Auto != "login" && m.Auto != "boot" {
		return i18n.Errorf("reconnection: empty, login or boot")
	}
	if m.Type != "iscsi" {
		m.Target, m.Volume = "", ""
	} else if m.Auto == "login" {
		m.Auto = "boot"
	}
	if m.Auto == "boot" && m.Type != "smb" && m.Type != "nfs" && m.Type != "iscsi" {
		return i18n.Errorf("%s: connection at system startup is available for SMB, NFS and iSCSI", m.Type)
	}
	if m.Type == "nfs" || m.Type == "fuse" {
		m.SavePassword = false
	}
	if !m.Sistema() {
		m.Point, m.ReadOnly, m.Options, m.Wait = "", false, "", false
		if m.Auto == "login" && m.AskPassword && !m.SavePassword {
			return i18n.Errorf("to reconnect at login the password must be saved in the keyring")
		}
	} else {
		m.AskPassword, m.SavePassword, m.Temporary = false, false, false
		if err := controllaPunto(m.Punto()); err != nil {
			return err
		}
		if err := controllaOpzioni(m.Options); err != nil {
			return err
		}
	}
	if m.Auto != "" {
		m.Temporary = false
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
func (m NetMount) gvfs() bool {
	return m.Type != "sftp" && m.Type != "fuse" && m.Type != "phone" && !m.Sistema()
}

// MountPoint: dove montano sshfs e i comandi FUSE.
func MountPoint(name string) string {
	d := os.Getenv("XDG_RUNTIME_DIR")
	if d == "" {
		d = os.TempDir()
	}
	return filepath.Join(d, "corewm", "mounts", name)
}

// gio con i testi in inglese: si leggono, e tradotti cambiano
func gio(ctx context.Context, args ...string) *exec.Cmd {
	c := exec.CommandContext(ctx, "gio", args...)
	c.Env = append(os.Environ(), "LC_ALL=C.UTF-8", "LANGUAGE=")
	return c
}

// gvfsMounts: radici dei montaggi GVfs attivi (gio mount -l), con lo schema.
func gvfsMounts() []string {
	if _, err := exec.LookPath("gio"); err != nil {
		return nil
	}
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
	defer cancel()
	out, err := gio(ctx, "mount", "-l").Output()
	if err != nil {
		return nil
	}
	var l []string
	for _, r := range strings.Split(string(out), "\n") {
		// "Mount(0): media su nas -> smb://nas/media/"
		if _, u, ok := strings.Cut(r, " -> "); ok && strings.Contains(u, "://") {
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
	if m.Sistema() {
		return mounted(m.Punto()), m.Punto()
	}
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

// memoriaPunti: le cartelle dei volumi GVfs montati. Il percorso si chiede a gio
// una volta per montaggio e in disparte: un server muto non ferma l'elenco.
type memoriaPunti struct {
	sync.Mutex
	punti  map[string]string
	chiede map[string]bool
}

var puntiGVfs = memoriaPunti{punti: map[string]string{}, chiede: map[string]bool{}}

// leggi: la cartella di uri, o "" se non è montato o non si sa ancora.
func (m *memoriaPunti) leggi(uri string, montato bool) string {
	m.Lock()
	defer m.Unlock()
	if !montato {
		delete(m.punti, uri)
		return ""
	}
	p, c := m.punti[uri]
	if !c && !m.chiede[uri] {
		m.chiede[uri] = true
		go func() {
			p, _ := localPath(uri)
			m.Lock()
			m.punti[uri] = p
			delete(m.chiede, uri)
			m.Unlock()
		}()
	}
	return p
}

// localPath: la cartella locale di un URI GVfs (gio info → "local path:").
func localPath(uri string) (string, error) {
	ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
	defer cancel()
	out, err := gio(ctx, "info", "-a", "standard::name", uri).CombinedOutput()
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
	// l'utente sta già nell'URI: gio lo chiede solo se manca (e lì una riga
	// vuota lascia la sua proposta)
	u := ""
	if m.User == "" {
		u = "\n"
	}
	switch m.Type {
	case "smb":
		return u + m.Domain + "\n" + password + "\n"
	case "ftp", "webdav", "webdavs":
		return u + password + "\n"
	}
	return ""
}

// erroreGio: il motivo, senza le domande e gli avvisi di GVfs; l'accesso
// negato si dice con parole sue (gio ripete solo la domanda)
func erroreGio(out string, err error) error {
	domande, motivo := 0, ""
	for _, r := range strings.Split(out, "\n") {
		r = strings.TrimSpace(r)
		if strings.HasPrefix(r, "Authentication Required") {
			domande++
		}
		if i := strings.Index(r, "gio: "); i >= 0 {
			motivo = r[i+5:]
			// "smb://…/: Failed to mount…": l'indirizzo c'è già nel nome
			if _, dopo, ok := strings.Cut(motivo, "/: "); ok {
				motivo = dopo
			}
		}
	}
	if domande > 1 || strings.Contains(motivo, "Permission denied") {
		return i18n.Errorf("access denied: wrong user or password")
	}
	if strings.Contains(motivo, "doesn’t implement mount") || strings.Contains(motivo, "doesn't implement mount") || strings.Contains(motivo, "not supported") {
		return i18n.Errorf("GVfs cannot open this kind of address: install its module (gvfs-smb, gvfs-nfs; gvfs-backends on Debian) and log in again")
	}
	if motivo != "" {
		return errors.New(motivo)
	}
	if s := strings.TrimSpace(out); s != "" {
		return errors.New(ultimaRiga(s, err))
	}
	return err
}

// DoMount monta (se serve) e dà la cartella locale.
func (m NetMount) DoMount(password string) (string, error) {
	switch {
	case m.Sistema():
		return m.montaSistema()
	case m.gvfs():
		if _, err := exec.LookPath("gio"); err != nil {
			return "", i18n.Errorf("gio is not installed (package glib2 / libglib2.0-bin and gvfs)")
		}
		uri := m.URI()
		if ok, _ := m.Mounted(gvfsMounts()); !ok {
			ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
			defer cancel()
			c := gio(ctx, "mount", uri)
			c.Stdin = strings.NewReader(gioAnswers(m, password))
			if out, err := c.CombinedOutput(); err != nil {
				if ctx.Err() != nil {
					return "", i18n.Errorf("timed out connecting to %s", m.Address)
				}
				return "", erroreGio(string(out), err)
			}
		}
		return localPath(uri)
	case m.Type == "phone":
		return m.montaTelefono()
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
		args, env, stdin := m.argomentiSSHFS(dest+":"+dir, point, password)
		ctx, cancel := context.WithTimeout(context.Background(), 90*time.Second)
		defer cancel()
		c := exec.CommandContext(ctx, "sshfs", args...)
		if env != nil {
			c.Env = env
		}
		if stdin != "" {
			c.Stdin = strings.NewReader(stdin)
		}
		// i messaggi in un file, non in una pipe: sshfs va in background e il
		// suo ssh resta vivo con lo stderr ereditato, e una pipe non si
		// chiuderebbe mai (Core:File resterebbe in attesa)
		f, err := os.CreateTemp("", "corewm-sshfs-*.log")
		if err != nil {
			return "", err
		}
		defer os.Remove(f.Name())
		defer f.Close()
		c.Stdout, c.Stderr = f, f
		if err := c.Run(); err != nil {
			out, _ := os.ReadFile(f.Name())
			msg := strings.TrimSpace(string(out))
			if ctx.Err() != nil {
				msg = i18n.Errorf("timed out connecting to %s", m.Address).Error()
				_ = exec.Command("fusermount3", "-u", point).Run()
			}
			if msg == "" {
				msg = err.Error()
			}
			// sshfs non riporta il motivo di ssh: lo si chiede a ssh stesso
			if ctx.Err() == nil {
				if d := m.diagnosiSSH(args, env, password); d != "" {
					msg = d
				}
			}
			_ = os.Remove(point)
			return "", errors.New(msg)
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
	if m.Sistema() {
		return m.smontaSistema()
	}
	if m.gvfs() {
		ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
		defer cancel()
		out, err := gio(ctx, "mount", "-u", m.URI()).CombinedOutput()
		if err != nil {
			return erroreGio(string(out), err)
		}
		return nil
	}
	p := MountPoint(m.Name)
	for _, c := range [][]string{{"fusermount3", "-u", p}, {"fusermount", "-u", p}, {"umount", p}} {
		if _, err := exec.LookPath(c[0]); err == nil {
			out, err := exec.Command(c[0], c[1:]...).CombinedOutput()
			if err != nil && mounted(p) && soloCoreFile(p) && c[0] != "umount" {
				// lo tengono solo le letture di Core:File (elenchi,
				// miniature): si stacca adesso, e il collegamento si chiude
				// con l'ultima
				out, err = exec.Command(c[0], "-uz", p).CombinedOutput()
			}
			if err != nil {
				return errors.New(strings.TrimSpace(string(out)))
			}
			_ = os.Remove(p)
			return nil
		}
	}
	return i18n.Errorf("fusermount not found")
}

// argomentiSSHFS: argomenti, ambiente (nil = quello di Core:File) e stdin di
// sshfs. Con una chiave specifica ssh usa solo quella; se è protetta, la
// "password" chiesta al montaggio è la sua passphrase e arriva a ssh da
// corewmctl come SSH_ASKPASS (nell'ambiente del solo sshfs: niente file e
// niente riga di comando). Senza password: BatchMode, nessuna domanda.
func (m NetMount) argomentiSSHFS(sorgente, point, password string) ([]string, []string, string) {
	args := []string{sorgente, point, "-o", "reconnect,ServerAliveInterval=15,follow_symlinks"}
	if m.Port > 0 {
		args = append(args, "-p", strconv.Itoa(m.Port))
	}
	args = append(args, opzioniSSHTest...)
	chiave := ""
	if m.IdentityFile != "" {
		chiave = espandiCasa(m.IdentityFile)
		// le opzioni di FUSE sono separate da virgole: nel percorso si proteggono
		args = append(args, "-o", "IdentityFile="+strings.ReplaceAll(chiave, ",", "\\,"), "-o", "IdentitiesOnly=yes")
	}
	switch {
	case password != "" && chiave != "" && chiaveProtetta(chiave):
		exe, err := os.Executable()
		if err != nil {
			exe = "corewmctl"
		}
		env := append(os.Environ(), "SSH_ASKPASS="+exe, "SSH_ASKPASS_REQUIRE=force",
			AskpassVar+"=1", AskpassSegreto+"="+password)
		// senza un terminale ssh chiede solo all'askpass
		args = append(args, "-o", "NumberOfPasswordPrompts=1")
		return args, env, ""
	case password != "":
		return append(args, "-o", "password_stdin"), nil, password + "\n"
	default:
		return append(args, "-o", "BatchMode=yes"), nil, ""
	}
}

// RispostaAskpass: cosa risponde corewmctl quando ssh lo avvia come
// SSH_ASKPASS (con AskpassVar=1). Alla domanda della passphrase o della
// password il segreto; a ogni altra domanda (la chiave di un host
// sconosciuto: "yes/no") "no", come con BatchMode: rispondere col segreto
// farebbe richiedere ssh all'infinito.
func RispostaAskpass(domanda string) string {
	d := strings.ToLower(domanda)
	if strings.Contains(d, "passphrase") || strings.Contains(d, "password") {
		return os.Getenv(AskpassSegreto)
	}
	return "no"
}

// AskpassVar e AskpassSegreto: corewmctl avviato da ssh come SSH_ASKPASS
// con AskpassVar=1 risponde con RispostaAskpass e termina (cmd/corewmctl).
const (
	AskpassVar     = "COREWM_SSH_ASKPASS"
	AskpassSegreto = "COREWM_SSH_ASKPASS_SECRET"
)

// diagnosiSSH: dopo un montaggio fallito, ssh con le stesse opzioni dice
// perché (sshfs riporta solo "Connection reset by peer"). "" = niente di
// riconoscibile.
func (m NetMount) diagnosiSSH(argsSSHFS, env []string, password string) string {
	args := []string{"-o", "ConnectTimeout=15"}
	for i := 2; i < len(argsSSHFS); i++ {
		switch a := argsSSHFS[i]; {
		case a == "-p" && i+1 < len(argsSSHFS):
			args = append(args, "-p", argsSSHFS[i+1])
			i++
		case a == "-o" && i+1 < len(argsSSHFS):
			o := argsSSHFS[i+1]
			i++
			// solo le opzioni di ssh (Nome=valore con la maiuscola)
			if k, _, ok := strings.Cut(o, "="); ok && k != "" && k[0] >= 'A' && k[0] <= 'Z' {
				args = append(args, "-o", strings.ReplaceAll(o, "\\,", ","))
			}
		}
	}
	// ssh vuole l'indirizzo senza parentesi (anche IPv6), sshfs con
	dest := m.Address
	if m.User != "" {
		dest = m.User + "@" + dest
	}
	args = append(args, "-T", "--", dest, "true")
	ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
	defer cancel()
	c := exec.CommandContext(ctx, "ssh", args...)
	if env == nil && password != "" {
		// password del server (password_stdin in sshfs): qui via askpass
		exe, _ := os.Executable()
		env = append(os.Environ(), "SSH_ASKPASS="+exe, "SSH_ASKPASS_REQUIRE=force", AskpassVar+"=1", AskpassSegreto+"="+password)
	}
	if env != nil {
		c.Env = env
	}
	out, err := c.CombinedOutput()
	if err == nil {
		return ""
	}
	t := string(out)
	switch {
	case strings.Contains(t, "REMOTE HOST IDENTIFICATION HAS CHANGED"):
		return i18n.Errorf("%s: the host key has CHANGED (possible attack, or the server was reinstalled): check it, then fix ~/.ssh/known_hosts", m.Address).Error()
	case strings.Contains(t, "Host key verification failed") || strings.Contains(t, "No ED25519 host key is known") || strings.Contains(t, "host key is known"):
		return i18n.Errorf("%s: unknown host key; connect once with ssh %s to check and accept it", m.Address, m.Address).Error()
	case strings.Contains(t, "Permission denied"):
		if m.IdentityFile != "" {
			return i18n.Errorf("access denied: wrong passphrase, or key %s not authorized on the server", filepath.Base(espandiCasa(m.IdentityFile))).Error()
		}
		return i18n.Errorf("access denied: wrong password or no authorized key").Error()
	case strings.Contains(t, "Could not resolve hostname"), strings.Contains(t, "Connection refused"), strings.Contains(t, "timed out"), strings.Contains(t, "No route to host"):
		righe := strings.Split(strings.TrimSpace(t), "\n")
		return strings.TrimSpace(righe[len(righe)-1])
	}
	return ""
}

// opzioniSSHTest: opzioni di ssh in più, solo nei test (ssh legge la
// configurazione dalla casa dell'utente di sistema, non da $HOME)
var opzioniSSHTest []string

func espandiCasa(p string) string {
	if p == "~" || strings.HasPrefix(p, "~/") {
		if h, err := os.UserHomeDir(); err == nil {
			return filepath.Join(h, strings.TrimPrefix(p, "~"))
		}
	}
	return p
}

// chiavePrivata: il file comincia come una chiave privata (OpenSSH, PEM, PuTTY no)
func chiavePrivata(p string) bool {
	f, err := os.Open(p)
	if err != nil {
		return false
	}
	defer f.Close()
	b := make([]byte, 64)
	n, _ := f.Read(b)
	t := string(b[:n])
	return strings.HasPrefix(t, "-----BEGIN ") && strings.Contains(t, "PRIVATE KEY")
}

// chiaveProtetta: ssh-keygen -y con passphrase vuota fallisce
func chiaveProtetta(p string) bool {
	return exec.Command("ssh-keygen", "-y", "-P", "", "-f", p).Run() != nil
}
