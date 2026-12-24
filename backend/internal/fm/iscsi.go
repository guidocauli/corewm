// iscsi.go — Guido Cauli <guido.cauli@gmail.com>
//
// iSCSI per i montaggi di sistema (open-iscsi, da root). La ricerca elenca
// solo i target; ci si collega soltanto a quello scelto: entrare in tutti i
// volumi di una SAN farebbe attivare LVM e RAID di altri server.

package fm

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"time"

	"crypto/sha256"
	"encoding/hex"

	"corewm/internal/i18n"
)

// TargetISCSI trovato su un portale.
type TargetISCSI struct {
	Nome    string `json:"target"`
	Portale string `json:"portal"`
}

// VolumeISCSI: un file system (o un disco senza) di un target.
type VolumeISCSI struct {
	Dispositivo string `json:"device"`
	FS          string `json:"fs"`
	Etichetta   string `json:"label"`
	UUID        string `json:"uuid"`
	Byte        uint64 `json:"size"`
	Modello     string `json:"model"`
}

var iqn = regexp.MustCompile(`^(iqn|eui|naa)\.[A-Za-z0-9.:_-]{1,220}$`)
var uuidFS = regexp.MustCompile(`^[A-Za-z0-9-]{4,64}$`)

func (m NetMount) portale() string {
	a := m.Address
	if strings.Contains(a, ":") {
		a = "[" + a + "]"
	}
	p := m.Port
	if p == 0 {
		p = 3260
	}
	return a + ":" + strconv.Itoa(p)
}

func (m NetMount) servizioISCSI() string {
	h := sha256.Sum256([]byte(m.Target + " " + m.portale()))
	return "corewm-iscsi-" + hex.EncodeToString(h[:6]) + ".service"
}

func lancia(d time.Duration, nome string, args ...string) (string, error) {
	ctx, fine := context.WithTimeout(context.Background(), d)
	defer fine()
	out, err := exec.CommandContext(ctx, nome, args...).CombinedOutput()
	s := strings.TrimSpace(string(out))
	if ctx.Err() != nil {
		return s, i18n.Errorf("timed out")
	}
	if err != nil && s != "" {
		return s, errors.New(s)
	}
	return s, err
}

// CercaTarget: i target che un portale offre, e il nome di questo computer
// (da autorizzare sul server)
func CercaTarget(m NetMount) ([]TargetISCSI, string, error) {
	adm, err := cercaSbin("iscsiadm")
	if err != nil {
		return nil, "", i18n.Errorf("%s is not installed (package %s)", "iscsiadm", "open-iscsi (Debian, Arch), iscsi-initiator-utils (Fedora)")
	}
	if m.Address == "" || strings.ContainsAny(m.Address, " /@") || strings.HasPrefix(m.Address, "-") {
		return nil, "", i18n.Errorf("address: a host name or IP, without user or path")
	}
	_, _ = systemctl("start", "iscsid.service")
	// nonpersistent: la ricerca non lascia target nel registro
	out, err := lancia(20*time.Second, adm, "-m", "discovery", "-t", "sendtargets", "-p", m.portale(), "-o", "nonpersistent")
	if err != nil {
		return nil, iniziatore(), err
	}
	return leggiTarget(out), iniziatore(), nil
}

func leggiTarget(out string) []TargetISCSI {
	l := []TargetISCSI{}
	visti := map[string]bool{}
	for _, r := range strings.Split(out, "\n") {
		// "10.0.0.5:3260,1 iqn.2003-01.org.linux-iscsi.nas:disco1"
		f := strings.Fields(r)
		if len(f) == 2 && iqn.MatchString(f[1]) && !visti[f[1]] {
			visti[f[1]] = true
			p, _, _ := strings.Cut(f[0], ",")
			l = append(l, TargetISCSI{f[1], p})
		}
	}
	return l
}

func iniziatore() string {
	b, _ := os.ReadFile("/etc/iscsi/initiatorname.iscsi")
	for _, r := range strings.Split(string(b), "\n") {
		if n, ok := strings.CutPrefix(strings.TrimSpace(r), "InitiatorName="); ok {
			return n
		}
	}
	return ""
}

// VolumiTarget si collega a un target, elenca i suoi volumi e si scollega
// (se prima non era collegato).
func VolumiTarget(m NetMount, password string) ([]VolumeISCSI, error) {
	adm, err := cercaSbin("iscsiadm")
	if err != nil {
		return nil, err
	}
	if !iqn.MatchString(m.Target) {
		return nil, i18n.Errorf("iscsi: invalid target name: %s", m.Target)
	}
	_, _ = systemctl("start", "iscsid.service")
	eraDentro := len(discoDelTarget(m.Target)) > 0
	if err := registraNodo(adm, m, password); err != nil {
		return nil, err
	}
	nodo := []string{"-m", "node", "-T", m.Target, "-p", m.portale()}
	if !eraDentro {
		out, err := lancia(25*time.Second, adm, append(nodo, "--login")...)
		if err != nil && !strings.Contains(out, "already present") {
			return nil, errors.New(ultimaRiga(out, err))
		}
		defer func() { _, _ = lancia(15*time.Second, adm, append(nodo, "--logout")...) }()
	}
	// i dischi arrivano poco dopo il collegamento
	var dischi []string
	for i := 0; i < 20 && len(dischi) == 0; i++ {
		_, _ = lancia(5*time.Second, "udevadm", "settle", "--timeout=3")
		if dischi = discoDelTarget(m.Target); len(dischi) == 0 {
			time.Sleep(250 * time.Millisecond)
		}
	}
	l := []VolumeISCSI{}
	for _, d := range dischi {
		out, err := exec.Command("lsblk", "-J", "-b", "-o", "NAME,PATH,TYPE,SIZE,FSTYPE,LABEL,UUID,MODEL", d).Output()
		if err != nil {
			continue
		}
		l = append(l, volumiLsblk(out)...)
	}
	return l, nil
}

func ultimaRiga(s string, err error) string {
	r := strings.Split(strings.TrimSpace(s), "\n")
	if t := strings.TrimSpace(r[len(r)-1]); t != "" {
		return t
	}
	return err.Error()
}

func volumiLsblk(out []byte) []VolumeISCSI {
	var a struct {
		D []lsblkEntry `json:"blockdevices"`
	}
	if json.Unmarshal(out, &a) != nil {
		return nil
	}
	var l []VolumeISCSI
	var giu func(v lsblkEntry, modello string)
	giu = func(v lsblkEntry, modello string) {
		if x := strings.TrimSpace(v.text("model")); x != "" {
			modello = x
		}
		figli := v.children()
		for _, f := range figli {
			giu(f, modello)
		}
		if len(figli) == 0 {
			l = append(l, VolumeISCSI{v.text("path"), v.text("fstype"), v.text("label"), v.text("uuid"), v.number("size"), modello})
		}
	}
	for _, v := range a.D {
		giu(v, "")
	}
	return l
}

// discoDelTarget: i dischi delle sessioni aperte di un target (da sysfs)
func discoDelTarget(target string) []string {
	var l []string
	s, _ := filepath.Glob("/sys/class/iscsi_session/session*")
	for _, d := range s {
		b, err := os.ReadFile(filepath.Join(d, "targetname"))
		if err != nil || strings.TrimSpace(string(b)) != target {
			continue
		}
		x, _ := filepath.Glob(filepath.Join(d, "device/target*/*/block/*"))
		for _, p := range x {
			l = append(l, "/dev/"+filepath.Base(p))
		}
	}
	return l
}

// cartelle del registro di open-iscsi secondo la distribuzione
var registriISCSI = []string{"/etc/iscsi/nodes", "/var/lib/iscsi/nodes"}

// registraNodo scrive il target nel registro di open-iscsi: collegamento a
// richiesta, attese brevi e, se serve, CHAP. La password va direttamente nel
// file del registro (solo di root): sulla riga di comando la vedrebbe chiunque
// con ps.
func registraNodo(adm string, m NetMount, password string) error {
	if !iqn.MatchString(m.Target) {
		return i18n.Errorf("iscsi: invalid target name: %s", m.Target)
	}
	if strings.ContainsAny(password+m.User, "\n\r\x00") {
		return i18n.Errorf("the password must be on one line")
	}
	nodo := []string{"-m", "node", "-T", m.Target, "-p", m.portale()}
	if out, err := lancia(10*time.Second, adm, append(nodo, "-o", "new")...); err != nil && !strings.Contains(out, "exists") {
		return errors.New(ultimaRiga(out, err))
	}
	v := map[string]string{"node.startup": "manual", "node.conn[0].startup": "manual", "node.leading_login": "No",
		"node.session.initial_login_retry_max": "1", "node.conn[0].timeo.login_timeout": "8"}
	if m.Wait {
		v["node.session.timeo.replacement_timeout"] = "120"
	} else {
		v["node.session.timeo.replacement_timeout"] = "20"
	}
	if m.User != "" {
		v["node.session.auth.authmethod"] = "CHAP"
		v["node.session.auth.username"] = m.User
		if password != "" {
			v["node.session.auth.password"] = password
		}
	} else {
		v["node.session.auth.authmethod"] = "None"
	}
	fatto := false
	for _, d := range registriISCSI {
		_ = filepath.WalkDir(filepath.Join(d, m.Target), func(p string, e os.DirEntry, err error) error {
			if err != nil || e.IsDir() || !strings.HasPrefix(filepath.Base(filepath.Dir(p)), strings.Trim(indirizzoNodo(m), "[]")) && !strings.HasPrefix(e.Name(), strings.Trim(indirizzoNodo(m), "[]")) {
				return nil
			}
			if err := cambiaNodo(p, v); err == nil {
				fatto = true
			}
			return nil
		})
	}
	if !fatto {
		return i18n.Errorf("iscsi: the record of %s was not found", m.Target)
	}
	return nil
}

// il registro ha "INDIRIZZO,PORTA[,TPGT]" (file, o cartella con un file per interfaccia)
func indirizzoNodo(m NetMount) string {
	p := m.Port
	if p == 0 {
		p = 3260
	}
	return m.Address + "," + strconv.Itoa(p)
}

// cambiaNodo sostituisce o aggiunge delle voci in un file del registro
func cambiaNodo(file string, v map[string]string) error {
	b, err := os.ReadFile(file)
	if err != nil {
		return err
	}
	if !strings.Contains(string(b), "node.name") {
		return i18n.Errorf("%s: not an open-iscsi record", file)
	}
	messi := map[string]bool{}
	var r []string
	sc := bufio.NewScanner(strings.NewReader(string(b)))
	for sc.Scan() {
		k, _, ok := strings.Cut(sc.Text(), "=")
		k = strings.TrimSpace(k)
		if x, c := v[k]; ok && c {
			if !messi[k] {
				r = append(r, k+" = "+x)
				messi[k] = true
			}
			continue
		}
		if strings.HasPrefix(sc.Text(), "# END RECORD") {
			for k, x := range v {
				if !messi[k] {
					r = append(r, k+" = "+x)
					messi[k] = true
				}
			}
		}
		r = append(r, sc.Text())
	}
	for k, x := range v {
		if !messi[k] {
			r = append(r, k+" = "+x)
		}
	}
	return scriviRoot(file, []byte(strings.Join(r, "\n")+"\n"), 0o600)
}
