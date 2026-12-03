// dischi.go — Core:File, Guido Cauli <guido.cauli@gmail.com>
//
// Panoramica di dischi, partizioni e file system montati: i dispositivi a
// blocchi da lsblk (dischi → partizioni → LUKS/LVM), i montaggi da
// /proc/self/mountinfo con lo spazio da statfs (dischi, rete, memoria e
// altri tipi; i file system del kernel restano fuori). Montaggio, smontaggio
// ed espulsione dei rimovibili con udisksctl (udisks2), senza root.

package fm

import (
	"encoding/json"
	"errors"
	"os"
	"os/exec"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"syscall"
)

// Dispositivo è un disco o una sua parte (partizione, volume LUKS o LVM).
type Device struct {
	Name      string   `json:"nome"`
	Path      string   `json:"percorso"`
	Kind      string   `json:"tipo"` // disk, part, crypt, lvm, rom, loop…
	FS        string   `json:"fs"`
	Label     string   `json:"etichetta"`
	Model     string   `json:"modello"`
	Transport string   `json:"trasporto"` // usb, sata, nvme, virtio…
	Size      uint64   `json:"dimensione"`
	Removable bool     `json:"rimovibile"`
	ReadOnly  bool     `json:"sola_lettura"`
	Mounts    []string `json:"montaggi"`
	// spazio del file system (se montato)
	Used  uint64 `json:"usato"`
	Total uint64 `json:"totale"`
	// Livello: 0 il disco, 1 le partizioni, 2 LUKS/LVM dentro una partizione…
	Level int `json:"livello"`
}

// Disco con le sue parti in ordine (albero appiattito, con Livello).
type Disk struct {
	Device
	Parts []Device `json:"parti"`
}

// Montaggio è un file system montato.
type Mount struct {
	Point    string `json:"punto"`
	Source   string `json:"sorgente"`
	FS       string `json:"fs"`
	Category string `json:"categoria"` // disco, rimovibile, rete, memoria, altro
	Used     uint64 `json:"usato"`
	Free     uint64 `json:"libero"`
	Total    uint64 `json:"totale"`
	ReadOnly bool   `json:"sola_lettura"`
}

// Panoramica di dischi e montaggi, con il totale dei file system dei dischi.
type Overview struct {
	Disks  []Disk  `json:"dischi"`
	Mounts []Mount `json:"montaggi"`
	Used   uint64  `json:"usato"`
	Total  uint64  `json:"totale"`
	Udisks bool    `json:"udisks"`
}

// file system del kernel: non sono "dischi" e restano fuori dalla panoramica
var fsSystem = map[string]bool{
	"proc": true, "sysfs": true, "devtmpfs": true, "devpts": true, "cgroup": true, "cgroup2": true,
	"securityfs": true, "pstore": true, "bpf": true, "debugfs": true, "tracefs": true, "configfs": true,
	"fusectl": true, "hugetlbfs": true, "mqueue": true, "autofs": true, "binfmt_misc": true,
	"efivarfs": true, "nsfs": true, "rpc_pipefs": true, "selinuxfs": true, "ramfs": true,
	"fuse.gvfsd-fuse": true, "fuse.portal": true, "fuse.xdg-document-portal": true,
}

var fsNetwork = map[string]bool{
	"nfs": true, "nfs4": true, "cifs": true, "smb3": true, "smbfs": true, "fuse.sshfs": true, "9p": true,
	"fuse.rclone": true, "davfs": true, "fuse.davfs2": true, "afs": true, "ceph": true, "glusterfs": true,
	"fuse.glusterfs": true, "fuse.s3fs": true, "lustre": true, "gpfs": true,
}

// Categoria di un montaggio: rete, memoria, disco (o rimovibile), altro.
func Category(fs, source string, removables map[string]bool) string {
	switch {
	case fsNetwork[fs]:
		return "rete"
	case fs == "tmpfs":
		return "memoria"
	case strings.HasPrefix(source, "/dev/") && !strings.HasPrefix(source, "/dev/loop"):
		if removables[source] {
			return "rimovibile"
		}
		return "disco"
	}
	return "altro"
}

// lsblk -J: i campi cambiano tra le versioni (numeri o testo, mountpoint o
// mountpoints): si leggono in modo tollerante.
type lsblkEntry map[string]any

func (v lsblkEntry) text(k string) string {
	switch x := v[k].(type) {
	case string:
		return x
	case float64:
		return strconv.FormatFloat(x, 'f', -1, 64)
	}
	return ""
}

func (v lsblkEntry) number(k string) uint64 {
	switch x := v[k].(type) {
	case float64:
		return uint64(x)
	case string:
		n, _ := strconv.ParseUint(strings.TrimSpace(x), 10, 64)
		return n
	}
	return 0
}

func (v lsblkEntry) truth(k string) bool {
	switch x := v[k].(type) {
	case bool:
		return x
	case string:
		return x == "1" || x == "true"
	case float64:
		return x != 0
	}
	return false
}

func (v lsblkEntry) mounts() []string {
	out := []string{}
	if l, ok := v["mountpoints"].([]any); ok {
		for _, m := range l {
			if s, ok := m.(string); ok && s != "" {
				out = append(out, s)
			}
		}
	} else if s := v.text("mountpoint"); s != "" {
		out = append(out, s)
	}
	return out
}

func (v lsblkEntry) children() []lsblkEntry {
	out := []lsblkEntry{}
	if l, ok := v["children"].([]any); ok {
		for _, f := range l {
			if m, ok := f.(map[string]any); ok {
				out = append(out, lsblkEntry(m))
			}
		}
	}
	return out
}

// LeggiLsblk interpreta l'uscita di lsblk -J -b -o … in dischi con le parti.
// Restano fuori zram, i loop non montati (o di snap) e i dischi vuoti.
func ParseLsblk(payload []byte, space func(string) (uint64, uint64)) ([]Disk, error) {
	var d struct {
		Blockdevices []lsblkEntry `json:"blockdevices"`
	}
	if err := json.Unmarshal(payload, &d); err != nil {
		return nil, err
	}
	var conv func(v lsblkEntry, level int, removed bool) Device
	conv = func(v lsblkEntry, level int, removed bool) Device {
		x := Device{
			Name: v.text("name"), Path: v.text("path"), Kind: v.text("type"), FS: v.text("fstype"),
			Label: v.text("label"), Model: strings.TrimSpace(v.text("model")), Transport: v.text("tran"),
			Size: v.number("size"), Removable: removed || v.truth("rm") || v.truth("hotplug"), ReadOnly: v.truth("ro"),
			Mounts: v.mounts(), Level: level,
		}
		if x.Path == "" && x.Name != "" {
			x.Path = "/dev/" + x.Name
		}
		if len(x.Mounts) > 0 && space != nil {
			x.Used, x.Total = space(x.Mounts[0])
		}
		return x
	}
	disks := []Disk{}
	for _, v := range d.Blockdevices {
		kind := v.text("type")
		name := v.text("name")
		if strings.HasPrefix(name, "zram") || v.number("size") == 0 {
			continue
		}
		if kind == "loop" {
			m := v.mounts()
			if len(m) == 0 || strings.HasPrefix(m[0], "/snap/") {
				continue
			}
		}
		disk := Disk{Device: conv(v, 0, false), Parts: []Device{}}
		var down func(l []lsblkEntry, level int)
		down = func(l []lsblkEntry, level int) {
			for _, f := range l {
				disk.Parts = append(disk.Parts, conv(f, level, disk.Removable))
				down(f.children(), level+1)
			}
		}
		down(v.children(), 1)
		disks = append(disks, disk)
	}
	return disks, nil
}

// decodifica gli escape ottali di mountinfo (\040 = spazio…)
var octal = regexp.MustCompile(`^\\[0-7]{3}$`)

func withoutOctal(s string) string {
	// byte per byte: i nomi in UTF-8 arrivano come più escape di seguito
	var b strings.Builder
	for i := 0; i < len(s); i++ {
		if s[i] == '\\' && i+4 <= len(s) && octal.MatchString(s[i:i+4]) {
			n, _ := strconv.ParseUint(s[i+1:i+4], 8, 8)
			b.WriteByte(byte(n))
			i += 3
			continue
		}
		b.WriteByte(s[i])
	}
	return b.String()
}

// LeggiMountinfo interpreta /proc/self/mountinfo (senza i file system del
// kernel); lo spazio arriva da spazio(punto).
func ParseMountinfo(payload string, removables map[string]bool, space func(string) (uint64, uint64, uint64)) []Mount {
	out := []Mount{}
	seen := map[string]bool{}
	for _, r := range strings.Split(payload, "\n") {
		c := strings.Fields(r)
		sep := -1
		for i, x := range c {
			if x == "-" {
				sep = i
				break
			}
		}
		if len(c) < 6 || sep < 0 || sep+2 >= len(c) {
			continue
		}
		point := withoutOctal(c[4])
		fs, source := c[sep+1], withoutOctal(c[sep+2])
		if fsSystem[fs] || seen[point] || strings.HasPrefix(point, "/snap/") {
			continue
		}
		// tmpfs: solo quelli che si usano (/tmp, /dev/shm, la cartella dell'utente)
		if fs == "tmpfs" && point != "/tmp" && point != "/dev/shm" && !strings.HasPrefix(point, "/run/user/") {
			continue
		}
		seen[point] = true
		m := Mount{Point: point, Source: source, FS: fs, Category: Category(fs, source, removables)}
		for _, o := range strings.Split(c[5], ",") {
			if o == "ro" {
				m.ReadOnly = true
			}
		}
		if space != nil {
			m.Total, m.Free, m.Used = space(point)
		}
		out = append(out, m)
	}
	order := map[string]int{"disco": 0, "rimovibile": 1, "rete": 2, "memoria": 3, "altro": 4}
	sort.SliceStable(out, func(i, j int) bool {
		if order[out[i].Category] != order[out[j].Category] {
			return order[out[i].Category] < order[out[j].Category]
		}
		return out[i].Point < out[j].Point
	})
	return out
}

// statfs: totale, libero (per l'utente) e usato in byte
func statfs(p string) (uint64, uint64, uint64) {
	var st syscall.Statfs_t
	if err := syscall.Statfs(p, &st); err != nil {
		return 0, 0, 0
	}
	b := uint64(st.Bsize)
	total := st.Blocks * b
	return total, st.Bavail * b, (st.Blocks - st.Bfree) * b
}

// Dischi raccoglie la panoramica di dischi, partizioni e montaggi.
func Disks() (Overview, error) {
	p := Overview{Disks: []Disk{}}
	_, err := exec.LookPath("udisksctl")
	p.Udisks = err == nil
	removables := map[string]bool{}
	if out, err := exec.Command("lsblk", "-J", "-b", "-o",
		"NAME,PATH,TYPE,SIZE,FSTYPE,LABEL,MOUNTPOINTS,RM,HOTPLUG,MODEL,TRAN,RO").Output(); err == nil {
		p.Disks, _ = ParseLsblk(out, func(m string) (uint64, uint64) { t, _, u := statfs(m); return u, t })
	} else if out, err := exec.Command("lsblk", "-J", "-b", "-o",
		"NAME,TYPE,SIZE,FSTYPE,LABEL,MOUNTPOINT,RM,HOTPLUG,MODEL,TRAN,RO").Output(); err == nil {
		// lsblk vecchi: senza PATH e MOUNTPOINTS
		p.Disks, _ = ParseLsblk(out, func(m string) (uint64, uint64) { t, _, u := statfs(m); return u, t })
	}
	for _, d := range p.Disks {
		for _, x := range d.Parts {
			if x.Removable {
				removables[x.Path] = true
			}
		}
		if d.Removable {
			removables[d.Path] = true
		}
	}
	b, err := os.ReadFile("/proc/self/mountinfo")
	if err != nil {
		return p, err
	}
	p.Mounts = ParseMountinfo(string(b), removables, statfs)
	// totale dei file system su disco, una volta per dispositivo
	counted := map[string]bool{}
	for _, m := range p.Mounts {
		if (m.Category == "disco" || m.Category == "rimovibile") && !counted[m.Source] {
			counted[m.Source] = true
			p.Used += m.Used
			p.Total += m.Total
		}
	}
	return p, nil
}

func udisks(args ...string) (string, error) {
	if _, err := exec.LookPath("udisksctl"); err != nil {
		return "", errors.New("udisksctl non disponibile (pacchetto udisks2)")
	}
	out, err := exec.Command("udisksctl", args...).CombinedOutput()
	s := strings.TrimSpace(string(out))
	if err != nil {
		if s == "" {
			s = err.Error()
		}
		return "", errors.New(s)
	}
	return s, nil
}

var mountedAt = regexp.MustCompile(` at (.+?)\.?$`)

// MontaDispositivo monta un file system con udisks e dice dove.
func MountDevice(dev string) (string, error) {
	if !strings.HasPrefix(dev, "/dev/") {
		return "", errors.New("dispositivo non valido: " + dev)
	}
	out, err := udisks("mount", "-b", dev)
	if err != nil {
		return "", err
	}
	if m := mountedAt.FindStringSubmatch(out); m != nil {
		return m[1], nil
	}
	return "", nil
}

// SmontaDispositivo smonta un file system con udisks.
func UnmountDevice(dev string) error {
	if !strings.HasPrefix(dev, "/dev/") {
		return errors.New("dispositivo non valido: " + dev)
	}
	_, err := udisks("unmount", "-b", dev)
	return err
}

// Espelli smonta le parti montate di un disco e lo spegne (chiavette, dischi USB).
func Eject(disk string, parts []string) error {
	if !strings.HasPrefix(disk, "/dev/") {
		return errors.New("dispositivo non valido: " + disk)
	}
	for _, p := range parts {
		if err := UnmountDevice(p); err != nil {
			return err
		}
	}
	_, err := udisks("power-off", "-b", disk)
	return err
}
