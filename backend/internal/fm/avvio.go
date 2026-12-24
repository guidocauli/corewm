// avvio.go — Guido Cauli <guido.cauli@gmail.com>
//
// Montaggi di sistema di Core:File: SMB e NFS del kernel e iSCSI, come unità
// di systemd (.mount e .automount) scritte da root (corewmctl mounts, con
// pkexec).
//
// L'avvio non aspetta mai la rete: all'avvio parte solo l'automount, che non
// contatta il server; il montaggio si fa al primo accesso alla cartella e, se
// il server non risponde, fallisce entro pochi secondi. Dopo dieci minuti
// senza uso il volume si smonta da solo. Le unità non hanno le dipendenze di
// serie dei file system di rete, che aspetterebbero network-online.target.
//
// Le password (SMB) stanno in /etc/corewm/mounts, leggibile solo da root;
// quella CHAP nel registro di open-iscsi, anche lui solo di root.

package fm

import (
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"os/exec"
	"path"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"time"

	"corewm/internal/i18n"
)

// radici dei file di sistema (nei test, una cartella a parte)
var (
	dirUnita       = "/etc/systemd/system"
	dirCredenziali = "/etc/corewm/mounts"
	systemctl      = func(args ...string) (string, error) {
		out, err := exec.Command("systemctl", args...).CombinedOutput()
		s := strings.TrimSpace(string(out))
		if err != nil && s != "" {
			return s, errors.New(s)
		}
		return s, err
	}
)

// Sistema: il montaggio è un'unità di systemd (all'avvio, o iSCSI)
func (m NetMount) Sistema() bool { return m.Auto == "boot" || m.Type == "iscsi" }

var nonSicuri = regexp.MustCompile(`[^A-Za-z0-9._-]+`)

// Sigla: il nome del montaggio per un file; con caratteri diversi, anche una
// sigla di controllo (due nomi non diventano mai lo stesso file)
func (m NetMount) Sigla() string {
	s := strings.Trim(nonSicuri.ReplaceAllString(m.Name, "-"), "-.")
	if s == m.Name && s != "" {
		return s
	}
	h := sha256.Sum256([]byte(m.Name))
	return strings.TrimLeft(s+"-"+hex.EncodeToString(h[:3]), "-")
}

// Punto: la cartella di un montaggio di sistema
func (m NetMount) Punto() string {
	if m.Point != "" {
		return m.Point
	}
	return "/mnt/" + m.Sigla()
}

// cartelle in cui un volume non si monta
var vietate = map[string]bool{"/": true, "/bin": true, "/boot": true, "/dev": true, "/etc": true, "/home": true, "/lib": true, "/lib64": true,
	"/opt": true, "/proc": true, "/root": true, "/run": true, "/sbin": true, "/sys": true, "/tmp": true, "/usr": true, "/var": true, "/mnt": true, "/media": true, "/srv": true}

func controllaPunto(p string) error {
	if !path.IsAbs(p) || path.Clean(p) != p || strings.ContainsAny(p, "\n\r\t\\\"'") {
		return i18n.Errorf("mount folder: an absolute path, without quotes")
	}
	if vietate[p] {
		return i18n.Errorf("%s is a system folder: use one inside /mnt, /media or /srv", p)
	}
	for _, d := range []string{"/bin", "/boot", "/dev", "/etc", "/lib", "/lib64", "/proc", "/run", "/sbin", "/sys", "/tmp", "/usr"} {
		if strings.HasPrefix(p, d+"/") {
			return i18n.Errorf("%s is a system folder: use one inside /mnt, /media or /srv", p)
		}
	}
	return nil
}

var opzioniSicure = regexp.MustCompile(`^[A-Za-z0-9_.=,:/@+-]*$`)

func controllaOpzioni(s string) error {
	if !opzioniSicure.MatchString(s) {
		return i18n.Errorf("options: letters, digits and _ . = , : / @ + -")
	}
	for _, o := range strings.Split(s, ",") {
		k, _, _ := strings.Cut(strings.ToLower(o), "=")
		switch k {
		case "password", "pass", "password2", "credentials", "cred", "username", "user", "domain", "dom":
			return i18n.Errorf("options: %s goes in its own field", k)
		}
	}
	return nil
}

// ScappaPercorso: il nome di unità di una cartella (systemd-escape --path)
func ScappaPercorso(p string) string {
	p = strings.Trim(path.Clean("/"+p), "/")
	if p == "" {
		return "-"
	}
	var b strings.Builder
	for i := 0; i < len(p); i++ {
		switch c := p[i]; {
		case c == '/':
			b.WriteByte('-')
		case c == '.' && i == 0, !(c >= 'a' && c <= 'z' || c >= 'A' && c <= 'Z' || c >= '0' && c <= '9' || c == ':' || c == '_' || c == '.'):
			fmt.Fprintf(&b, `\x%02x`, c)
		default:
			b.WriteByte(c)
		}
	}
	return b.String()
}

// nei valori delle unità % introduce uno specificatore
func valoreUnita(s string) string { return strings.ReplaceAll(s, "%", "%%") }

const firmaUnita = "# Core:WM mount: "

// Unita: i file di systemd di un montaggio (nome → contenuto). uid e gid:
// l'utente a cui appartengono i file di un volume SMB.
func (m NetMount) Unita(uid, gid int, iscsiadm string) (map[string]string, error) {
	punto := m.Punto()
	nome := ScappaPercorso(punto)
	var cosa, tipo, extra string
	opz := []string{"nosuid", "nodev"}
	if m.ReadOnly {
		opz = append(opz, "ro")
	}
	ospite := m.Address
	if strings.Contains(ospite, ":") {
		ospite = "[" + ospite + "]"
	}
	attesa := 15
	u := map[string]string{}
	switch m.Type {
	case "smb":
		tipo = "cifs"
		cosa = "//" + m.Address + "/" + strings.Trim(m.Path, "/")
		if m.User == "" {
			opz = append(opz, "guest")
		} else {
			opz = append(opz, "credentials="+filepath.Join(dirCredenziali, m.Sigla()+".cred"))
		}
		opz = append(opz, "uid="+strconv.Itoa(uid), "gid="+strconv.Itoa(gid), "file_mode=0644", "dir_mode=0755", "iocharset=utf8")
		if m.Port > 0 {
			opz = append(opz, "port="+strconv.Itoa(m.Port))
		}
		if m.Wait {
			opz = append(opz, "hard")
		} else {
			opz = append(opz, "soft", "echo_interval=15")
		}
	case "nfs":
		tipo = "nfs"
		cosa = ospite + ":" + m.Path
		// retry=0: mount.nfs non riprova per due minuti
		opz = append(opz, "retry=0")
		if m.Port > 0 {
			opz = append(opz, "port="+strconv.Itoa(m.Port))
		}
		if m.Wait {
			opz = append(opz, "hard")
		} else {
			opz = append(opz, "soft", "timeo=100", "retrans=2")
		}
	case "iscsi":
		if m.Volume == "" || m.Target == "" {
			return nil, i18n.Errorf("iscsi: choose the target and the volume")
		}
		cosa = "/dev/disk/by-uuid/" + m.Volume
		attesa = 30
		serv := m.servizioISCSI()
		extra = "Requires=" + serv + "\nAfter=" + serv + "\n"
		sett := "/usr/bin/udevadm"
		if p, err := exec.LookPath("udevadm"); err == nil {
			sett = p
		}
		nodo := iscsiadm + " -m node -T " + valoreUnita(m.Target) + " -p " + m.portale()
		// 15: la sessione c'è già; 21: non c'è più
		u[serv] = firmaUnita + "iscsi\n[Unit]\nDescription=Core:WM: iSCSI " + valoreUnita(m.Target) + "\nWants=iscsid.service\nAfter=network.target iscsid.service\n" +
			"# senza volumi montati la sessione si chiude\nStopWhenUnneeded=yes\n\n[Service]\nType=oneshot\nRemainAfterExit=yes\nTimeoutStartSec=25\nSuccessExitStatus=15 21\n" +
			"ExecStart=" + nodo + " --login\nExecStartPost=-" + sett + " settle --timeout=8 --exit-if-exists=" + cosa + "\nExecStop=" + nodo + " --logout\n"
	default:
		return nil, i18n.Errorf("%s: connection at system startup is available for SMB, NFS and iSCSI", m.Type)
	}
	if m.Options != "" {
		opz = append(opz, m.Options)
	}
	testa := firmaUnita + m.Name + "\n# scritta da Core:File: le modifiche a mano si perdono\n"
	t := testa + "[Unit]\nDescription=Core:WM: " + valoreUnita(m.Name) + " (" + strings.ToUpper(m.Type) + ")\n" +
		"DefaultDependencies=no\nAfter=network.target\nConflicts=umount.target\nBefore=umount.target\n" + extra +
		"\n[Mount]\nWhat=" + valoreUnita(cosa) + "\nWhere=" + valoreUnita(punto) + "\n"
	if tipo != "" {
		t += "Type=" + tipo + "\n"
	}
	u[nome+".mount"] = t + "Options=" + valoreUnita(strings.Join(opz, ",")) + "\nTimeoutSec=" + strconv.Itoa(attesa) + "\n"
	u[nome+".automount"] = testa + "[Unit]\nDescription=Core:WM: " + valoreUnita(m.Name) + "\nDefaultDependencies=no\nConflicts=umount.target\nBefore=umount.target\n" +
		"\n[Automount]\nWhere=" + valoreUnita(punto) + "\nTimeoutIdleSec=600\n\n[Install]\nWantedBy=multi-user.target\n"
	return u, nil
}

// ApplicaSistema scrive e attiva le unità di un montaggio (da root). prima:
// il montaggio che questo sostituisce, o nil.
func ApplicaSistema(m NetMount, prima *NetMount, password string, uid, gid int) error {
	if err := m.Validate(); err != nil {
		return err
	}
	if !m.Sistema() {
		return i18n.Errorf("%s is not a system mount", m.Name)
	}
	bin := map[string][3]string{"smb": {"mount.cifs", "cifs-utils", ""}, "nfs": {"mount.nfs", "nfs-common (Debian), nfs-utils (Fedora, Arch)", ""},
		"iscsi": {"iscsiadm", "open-iscsi (Debian, Arch), iscsi-initiator-utils (Fedora)", ""}}[m.Type]
	adm, err := cercaSbin(bin[0])
	if err != nil {
		return i18n.Errorf("%s is not installed (package %s)", bin[0], bin[1])
	}
	un, err := m.Unita(uid, gid, adm)
	if err != nil {
		return err
	}
	// mai sopra un'unità di qualcun altro
	for n := range un {
		if b, err := os.ReadFile(filepath.Join(dirUnita, n)); err == nil && !strings.HasPrefix(string(b), firmaUnita) {
			return i18n.Errorf("%s already exists and is not from Core:WM", filepath.Join(dirUnita, n))
		}
	}
	punto := m.Punto()
	nome := ScappaPercorso(punto)
	if prima != nil {
		if err := TogliSistema(*prima, prima.Punto() != punto, prima.Sigla() != m.Sigla() || prima.Type != m.Type || prima.Target != m.Target || prima.portale() != m.portale()); err != nil {
			return err
		}
	} else {
		_, _ = systemctl("stop", nome+".automount", nome+".mount")
	}
	if err := preparaPunto(punto); err != nil {
		return err
	}
	if m.Type == "smb" && m.User != "" {
		if err := scriviCredenziali(m, password); err != nil {
			return err
		}
	}
	if m.Type == "iscsi" {
		if err := registraNodo(adm, m, password); err != nil {
			return err
		}
	}
	for n, t := range un {
		if err := scriviRoot(filepath.Join(dirUnita, n), []byte(t), 0o644); err != nil {
			return err
		}
	}
	if _, err := systemctl("daemon-reload"); err != nil {
		return err
	}
	if m.Auto == "boot" {
		if _, err := systemctl("enable", "--now", nome+".automount"); err != nil {
			return err
		}
	}
	return nil
}

func cercaSbin(b string) (string, error) {
	if p, err := exec.LookPath(b); err == nil {
		return p, nil
	}
	for _, d := range []string{"/usr/sbin", "/sbin", "/usr/bin"} {
		if st, err := os.Stat(filepath.Join(d, b)); err == nil && st.Mode()&0o111 != 0 {
			return filepath.Join(d, b), nil
		}
	}
	return "", fs.ErrNotExist
}

// preparaPunto: la cartella, vuota e senza collegamenti nel percorso
func preparaPunto(p string) error {
	if err := controllaPunto(p); err != nil {
		return err
	}
	if err := os.MkdirAll(p, 0o755); err != nil {
		return err
	}
	if vero, err := filepath.EvalSymlinks(p); err != nil || vero != p {
		return i18n.Errorf("%s goes through a symbolic link", p)
	}
	if mounted(p) {
		return i18n.Errorf("%s is already a mount point", p)
	}
	l, err := os.ReadDir(p)
	if err != nil {
		return err
	}
	if len(l) > 0 {
		return i18n.Errorf("%s is not empty: its files would be hidden by the volume", p)
	}
	return nil
}

func scriviCredenziali(m NetMount, password string) error {
	f := filepath.Join(dirCredenziali, m.Sigla()+".cred")
	if password == "" {
		// modifica senza riscrivere la password: resta quella di prima
		if b, err := os.ReadFile(f); err == nil {
			for _, r := range strings.Split(string(b), "\n") {
				if p, ok := strings.CutPrefix(r, "password="); ok {
					password = p
				}
			}
		}
	}
	if strings.ContainsAny(password, "\n\r\x00") {
		return i18n.Errorf("the password must be on one line")
	}
	if err := os.MkdirAll(dirCredenziali, 0o700); err != nil {
		return err
	}
	t := "username=" + m.User + "\npassword=" + password + "\n"
	if m.Domain != "" {
		t += "domain=" + m.Domain + "\n"
	}
	return scriviRoot(f, []byte(t), 0o600)
}

// scriviRoot: in un file a parte e poi al suo posto, con i permessi già giusti
func scriviRoot(f string, b []byte, modo os.FileMode) error {
	t, err := os.CreateTemp(filepath.Dir(f), ".corewm-*")
	if err != nil {
		return err
	}
	defer os.Remove(t.Name())
	if err := errors.Join(t.Chmod(modo), scriviTutto(t, b), t.Close()); err != nil {
		return err
	}
	return os.Rename(t.Name(), f)
}

func scriviTutto(t *os.File, b []byte) error { _, err := t.Write(b); return err }

// TogliSistema ferma e toglie le unità di un montaggio (da root). punto: via
// anche la cartella, se è vuota; tutto: via anche credenziali e registro iSCSI.
func TogliSistema(m NetMount, punto, tutto bool) error {
	nome := ScappaPercorso(m.Punto())
	nostra := func(n string) bool {
		b, err := os.ReadFile(filepath.Join(dirUnita, n))
		return err == nil && strings.HasPrefix(string(b), firmaUnita)
	}
	if !nostra(nome+".mount") && !nostra(nome+".automount") {
		return nil
	}
	// prima l'automount: altrimenti un accesso rimonterebbe subito
	_, _ = systemctl("disable", "--now", nome+".automount")
	if s, err := systemctl("stop", nome+".mount"); err != nil && mounted(m.Punto()) {
		return errors.New(s)
	}
	if mounted(m.Punto()) {
		return i18n.Errorf("%s is busy: close the programs that use it", m.Punto())
	}
	for _, n := range []string{nome + ".automount", nome + ".mount"} {
		if nostra(n) {
			if err := os.Remove(filepath.Join(dirUnita, n)); err != nil {
				return err
			}
		}
	}
	if m.Type == "iscsi" {
		s := m.servizioISCSI()
		// il servizio serve ancora se un altro montaggio usa lo stesso target
		if tutto && nostra(s) && !usato(s) {
			_, _ = systemctl("stop", s)
			_ = os.Remove(filepath.Join(dirUnita, s))
			if adm, err := cercaSbin("iscsiadm"); err == nil {
				_ = exec.Command(adm, "-m", "node", "-T", m.Target, "-p", m.portale(), "-o", "delete").Run()
			}
		}
	}
	_, _ = systemctl("daemon-reload")
	_, _ = systemctl("reset-failed", nome+".mount", nome+".automount")
	if tutto {
		_ = os.Remove(filepath.Join(dirCredenziali, m.Sigla()+".cred"))
	}
	if punto {
		// Remove toglie solo una cartella vuota
		_ = os.Remove(m.Punto())
	}
	return nil
}

func usato(servizio string) bool {
	l, _ := filepath.Glob(filepath.Join(dirUnita, "*.mount"))
	for _, f := range l {
		if b, err := os.ReadFile(f); err == nil && strings.HasPrefix(string(b), firmaUnita) && strings.Contains(string(b), "Requires="+servizio+"\n") {
			return true
		}
	}
	return false
}

// StatoSistema: montato, in attesa (automount pronto) o con l'ultimo
// tentativo fallito. Non tocca la cartella: guardarla farebbe montare.
type StatoSistema struct {
	Montato bool
	Pronto  bool
	Fallito bool
}

func (m NetMount) statoSistema() StatoSistema {
	nome := ScappaPercorso(m.Punto())
	s := StatoSistema{Montato: mounted(m.Punto())}
	out, _ := systemctl("show", "--property=Id,ActiveState,Result", nome+".mount", nome+".automount")
	for _, b := range strings.Split(out, "\n\n") {
		auto := strings.Contains(b, ".automount")
		if auto && strings.Contains(b, "ActiveState=active") {
			s.Pronto = true
		}
		if !auto && strings.Contains(b, "ActiveState=failed") {
			s.Fallito = true
		}
	}
	return s
}

// montaSistema: chiede a systemd (polkit autorizza chi può) e spiega gli errori
func (m NetMount) montaSistema() (string, error) {
	p := m.Punto()
	if mounted(p) {
		return p, nil
	}
	n := ScappaPercorso(p) + ".mount"
	if _, err := os.Stat(filepath.Join(dirUnita, n)); err != nil {
		return "", i18n.Errorf("%s is not configured on this computer: save it again", m.Name)
	}
	if m.statoSistema().Pronto {
		// l'automount è attivo: basta guardare la cartella, senza chiedere
		// l'autorizzazione a nessuno
		fatto := make(chan error, 1)
		go func() { _, err := os.ReadDir(p); fatto <- err }()
		select {
		case <-fatto:
		case <-time.After(45 * time.Second):
		}
		if mounted(p) {
			return p, nil
		}
		return "", m.motivo(n, i18n.Errorf("%s did not answer", m.Address))
	}
	_, _ = systemctl("reset-failed", n)
	if _, err := systemctl("start", n); err != nil {
		return "", m.motivo(n, err)
	}
	return p, nil
}

// motivo: le ultime righe del registro dell'unità dicono più di systemctl
func (m NetMount) motivo(unita string, err error) error {
	l := []string{unita}
	if m.Type == "iscsi" {
		l = append(l, m.servizioISCSI())
	}
	for _, u := range l {
		out, e := exec.Command("journalctl", "-q", "-u", u, "-n", "12", "-o", "cat", "--no-pager").Output()
		if e != nil {
			continue
		}
		for _, r := range strings.Split(string(out), "\n") {
			if t := strings.TrimSpace(r); strings.HasPrefix(t, "mount error") || strings.HasPrefix(t, "mount.nfs:") || strings.HasPrefix(t, "iscsiadm: ") || strings.HasPrefix(t, "mount: ") {
				err = errors.New(t)
			}
		}
	}
	return err
}

func (m NetMount) smontaSistema() error {
	// l'automount resta: la cartella si rimonta al prossimo accesso
	_, err := systemctl("stop", ScappaPercorso(m.Punto())+".mount")
	return err
}
