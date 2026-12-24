// dischi.go — Core:File, Guido Cauli <guido.cauli@gmail.com>
//
// Panoramica di dischi, partizioni e file system montati: i dispositivi a
// blocchi da lsblk (dischi → partizioni → LUKS/LVM), i montaggi da
// /proc/self/mountinfo con lo spazio da statfs (dischi, rete, memoria e
// altri tipi; i file system del kernel restano fuori). Montaggio, smontaggio
// ed espulsione dei rimovibili con udisksctl (udisks2), senza root.

package fm

import (
	"context"
	"encoding/json"
	"errors"
	"os"
	"os/exec"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"sync"
	"syscall"
	"time"

	"corewm/internal/i18n"
)

// Dispositivo è un disco o una sua parte (partizione, volume LUKS o LVM).
type Device struct {
	Name      string   `json:"name"`
	Path      string   `json:"path"`
	Kind      string   `json:"type"` // disk, part, crypt, lvm, rom, loop…
	FS        string   `json:"fs"`
	Label     string   `json:"label"`
	Model     string   `json:"model"`
	Transport string   `json:"transport"` // usb, sata, nvme, virtio…
	Size      uint64   `json:"size"`
	Removable bool     `json:"removable"`
	ReadOnly  bool     `json:"read_only"`
	Mounts    []string `json:"mounts"`
	// spazio del file system (se montato)
	Used  uint64 `json:"used"`
	Total uint64 `json:"total"`
	// Livello: 0 il disco, 1 le partizioni, 2 LUKS/LVM dentro una partizione…
	Level int `json:"level"`
	// LVM: gruppo di un volume fisico (PV) o di un volume logico (LV); per un
	// PV vuoto se il gruppo non è attivo
	Group string `json:"group,omitempty"`
}

// VolumeGroup è un gruppo di volumi LVM: i volumi fisici (PV) che lo
// compongono, anche su dischi diversi, e i volumi logici (LV) attivi, ognuno
// una volta sola con quello che contiene (LUKS, file system).
type VolumeGroup struct {
	Name string `json:"name"`
	Size uint64 `json:"size"`
	Used uint64 `json:"used"`
	Free uint64 `json:"free"`
	// Exact: misure da vgs; altrimenti stimate dai PV e dagli LV attivi
	Exact bool     `json:"exact"`
	PVs   []string `json:"pvs"`
	LVs   []Disk   `json:"lvs"`
	// Active: almeno un LV attivo (un gruppo inattivo si conosce solo da vgs)
	Active bool `json:"active"`
}

// LVMInfo: gruppo, nome e strato di un dispositivo device-mapper LVM (dalle
// proprietà di udev; lo strato è vuoto per gli LV veri, "real", "cow",
// "tdata", "tmeta", "tpool"… per quelli interni).
type LVMInfo struct{ VG, LV, Layer string }

// lvmDaNome ricava gruppo e volume dal nome device-mapper "vg-lv" (un "-"
// nei nomi diventa "--") e lo strato dai suffissi interni.
func lvmFromName(dm string) LVMInfo {
	cut := -1
	for i := 0; i < len(dm); i++ {
		if dm[i] != '-' {
			continue
		}
		if i+1 < len(dm) && dm[i+1] == '-' {
			i++
			continue
		}
		cut = i
		break
	}
	if cut <= 0 {
		return LVMInfo{}
	}
	vg := strings.ReplaceAll(dm[:cut], "--", "-")
	lv := strings.ReplaceAll(dm[cut+1:], "--", "-")
	x := LVMInfo{VG: vg, LV: lv}
	for _, suf := range []string{"-real", "-cow", "-tpool"} {
		if strings.HasSuffix(lv, suf) {
			x.Layer = suf[1:]
			x.LV = strings.TrimSuffix(lv, suf)
		}
	}
	if x.Layer == "" {
		for _, suf := range []string{"_tdata", "_tmeta", "_cdata", "_cmeta", "_rimage_", "_rmeta_", "_mimage_", "_mlog", "_vorigin", "_pmspare"} {
			if strings.Contains(lv, suf) {
				x.Layer = strings.Trim(suf, "_")
			}
		}
	}
	return x
}

// Disco con le sue parti in ordine (albero appiattito, con Livello).
type Disk struct {
	Device
	Parts []Device `json:"parts"`
}

// Montaggio è un file system montato.
type Mount struct {
	Point    string `json:"point"`
	Source   string `json:"source"`
	FS       string `json:"fs"`
	Category string `json:"category"` // disco, rimovibile, rete, memoria, altro
	Used     uint64 `json:"used"`
	Free     uint64 `json:"free"`
	Total    uint64 `json:"total"`
	ReadOnly bool   `json:"read_only"`
}

// Panoramica di dischi e montaggi, con il totale dei file system dei dischi.
type Overview struct {
	Disks  []Disk        `json:"disks"`
	Groups []VolumeGroup `json:"groups"`
	Mounts []Mount       `json:"mounts"`
	Used   uint64        `json:"used"`
	Total  uint64        `json:"total"`
	Udisks bool          `json:"udisks"`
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
		return "network"
	case fs == "tmpfs":
		return "memory"
	case strings.HasPrefix(source, "/dev/") && !strings.HasPrefix(source, "/dev/loop"):
		if removables[source] {
			return "removable"
		}
		return "disk"
	}
	return "other"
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
	d, _, err := ParseLsblkLVM(payload, space, nil)
	return d, err
}

// ParseLsblkLVM come ParseLsblk, con i gruppi LVM: sotto i PV dei dischi non
// compaiono gli LV (un LV su più PV comparirebbe più volte), che stanno nei
// gruppi. info dà gruppo, nome e strato di un LV (nil: dal nome).
func ParseLsblkLVM(payload []byte, space func(string) (uint64, uint64), info func(path, name string) LVMInfo) ([]Disk, []VolumeGroup, error) {
	var d struct {
		Blockdevices []lsblkEntry `json:"blockdevices"`
	}
	if err := json.Unmarshal(payload, &d); err != nil {
		return nil, nil, err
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
	pvs := []pvEntry{}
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
				x := conv(f, level, disk.Removable)
				if x.FS == "LVM2_member" {
					// volume fisico: gli LV vanno nel gruppo
					idx := len(disk.Parts)
					disk.Parts = append(disk.Parts, x)
					pvs = append(pvs, pvEntry{disk: len(disks), part: idx, dev: x, kids: f.children()})
					continue
				}
				disk.Parts = append(disk.Parts, x)
				down(f.children(), level+1)
			}
		}
		if v.text("fstype") == "LVM2_member" {
			// PV sull'intero disco, senza partizioni
			pvs = append(pvs, pvEntry{disk: len(disks), part: -1, dev: disk.Device, kids: v.children()})
		} else {
			down(v.children(), 1)
		}
		disks = append(disks, disk)
	}
	return disks, groupLVM(disks, pvs, conv, info), nil
}

type pvEntry struct {
	disk, part int
	dev        Device
	kids       []lsblkEntry
}

// groupLVM raccoglie gli LV sotto i PV in gruppi, una volta per LV; segna
// il gruppo sui PV dei dischi.
func groupLVM(disks []Disk, pvs []pvEntry, conv func(lsblkEntry, int, bool) Device, info func(path, name string) LVMInfo) []VolumeGroup {
	if info == nil {
		info = func(_, name string) LVMInfo { return lvmFromName(name) }
	}
	groups := map[string]*VolumeGroup{}
	order := []string{}
	group := func(n string) *VolumeGroup {
		g := groups[n]
		if g == nil {
			g = &VolumeGroup{Name: n, PVs: []string{}, LVs: []Disk{}, Active: true}
			groups[n] = g
			order = append(order, n)
		}
		return g
	}
	seenLV := map[string]bool{}
	allocated := map[string]map[string]uint64{} // gruppo → LV diretti dei PV (per lo spazio)
	for _, pv := range pvs {
		vg := ""
		// gli LV (e gli strati interni) sotto il PV, in profondità
		var walk func(l []lsblkEntry, direct bool)
		walk = func(l []lsblkEntry, direct bool) {
			for _, f := range l {
				if f.text("type") != "lvm" {
					continue
				}
				x := conv(f, 0, pv.dev.Removable)
				in := info(x.Path, x.Name)
				if in.VG == "" {
					in = lvmFromName(x.Name)
				}
				if in.VG == "" {
					continue
				}
				vg = in.VG
				g := group(in.VG)
				if direct {
					if allocated[in.VG] == nil {
						allocated[in.VG] = map[string]uint64{}
					}
					allocated[in.VG][x.Path] = x.Size
				}
				if in.Layer == "" && !seenLV[x.Path] {
					seenLV[x.Path] = true
					x.Name, x.Group, x.Level = in.LV, in.VG, 0
					lv := Disk{Device: x, Parts: []Device{}}
					// dentro l'LV: LUKS, file system (non altri LV)
					var down func(l []lsblkEntry, level int)
					down = func(l []lsblkEntry, level int) {
						for _, c := range l {
							if c.text("type") == "lvm" {
								continue
							}
							lv.Parts = append(lv.Parts, conv(c, level, pv.dev.Removable))
							down(c.children(), level+1)
						}
					}
					down(f.children(), 1)
					g.LVs = append(g.LVs, lv)
				}
				walk(f.children(), false)
			}
		}
		walk(pv.kids, true)
		if vg == "" {
			continue
		}
		g := group(vg)
		g.PVs = append(g.PVs, pv.dev.Path)
		g.Size += pv.dev.Size
		if pv.part >= 0 {
			disks[pv.disk].Parts[pv.part].Group = vg
		} else {
			disks[pv.disk].Group = vg
		}
	}
	out := []VolumeGroup{}
	for _, n := range order {
		g := groups[n]
		for _, s := range allocated[n] {
			g.Used += s
		}
		if g.Size > g.Used {
			g.Free = g.Size - g.Used
		}
		sort.SliceStable(g.LVs, func(i, j int) bool { return g.LVs[i].Name < g.LVs[j].Name })
		out = append(out, *g)
	}
	return out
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
	order := map[string]int{"disk": 0, "removable": 1, "network": 2, "memory": 3, "other": 4}
	sort.SliceStable(out, func(i, j int) bool {
		if order[out[i].Category] != order[out[j].Category] {
			return order[out[i].Category] < order[out[j].Category]
		}
		return out[i].Point < out[j].Point
	})
	return out
}

// statfs: totale, libero (per l'utente) e usato in byte
// statfs: un volume di rete col server sparito può non rispondere mai: si
// aspetta al massimo un secondo, e finché la domanda è in corso non se ne fa
// un'altra (ogni attesa occupa un thread)
func statfs(p string) (uint64, uint64, uint64) {
	statfsInCorso.Lock()
	if statfsInCorso.m[p] {
		statfsInCorso.Unlock()
		return 0, 0, 0
	}
	statfsInCorso.m[p] = true
	statfsInCorso.Unlock()
	r := make(chan [3]uint64, 1)
	go func() {
		a, b, c := statfsDiretto(p)
		statfsInCorso.Lock()
		delete(statfsInCorso.m, p)
		statfsInCorso.Unlock()
		r <- [3]uint64{a, b, c}
	}()
	select {
	case v := <-r:
		return v[0], v[1], v[2]
	case <-time.After(time.Second):
		return 0, 0, 0
	}
}

var statfsInCorso = struct {
	sync.Mutex
	m map[string]bool
}{m: map[string]bool{}}

func statfsDiretto(p string) (uint64, uint64, uint64) {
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
	p := Overview{Disks: []Disk{}, Groups: []VolumeGroup{}}
	_, err := exec.LookPath("udisksctl")
	p.Udisks = err == nil
	removables := map[string]bool{}
	space := func(m string) (uint64, uint64) { t, _, u := statfs(m); return u, t }
	// prove: l'uscita di lsblk da un file (dischi e gruppi finti)
	if f := os.Getenv("COREWM_TEST_LSBLK"); f != "" {
		if out, err := os.ReadFile(f); err == nil {
			p.Disks, p.Groups, _ = ParseLsblkLVM(out, space, nil)
		}
	} else if out, err := lsblk(); err == nil {
		p.Disks, p.Groups, _ = ParseLsblkLVM(out, space, udevLVM)
	}
	p.Groups = withVgs(p.Groups)
	for _, g := range p.Groups {
		for _, lv := range g.LVs {
			if lv.Removable {
				removables[lv.Path] = true
			}
			for _, x := range lv.Parts {
				if x.Removable {
					removables[x.Path] = true
				}
			}
		}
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
		if (m.Category == "disk" || m.Category == "removable") && !counted[m.Source] {
			counted[m.Source] = true
			p.Used += m.Used
			p.Total += m.Total
		}
	}
	return p, nil
}

// lsblk: l'albero dei dispositivi a blocchi in JSON (i lsblk vecchi non
// hanno PATH e MOUNTPOINTS).
func lsblk() ([]byte, error) {
	out, err := exec.Command("lsblk", "-J", "-b", "-o",
		"NAME,PATH,TYPE,SIZE,FSTYPE,LABEL,MOUNTPOINTS,RM,HOTPLUG,MODEL,TRAN,RO").Output()
	if err != nil {
		out, err = exec.Command("lsblk", "-J", "-b", "-o",
			"NAME,TYPE,SIZE,FSTYPE,LABEL,MOUNTPOINT,RM,HOTPLUG,MODEL,TRAN,RO").Output()
	}
	return out, err
}

// Removable è un file system di un disco rimovibile (barra laterale).
type Removable struct {
	Name  string `json:"name"`
	Label string `json:"label"`
	Path  string `json:"path"`  // dispositivo
	Disk  string `json:"disk"`  // il disco che lo contiene
	Mount string `json:"mount"` // "" se non montato
	FS    string `json:"fs"`
	Size  uint64 `json:"size"`
	Kind  string `json:"type"` // part, disk (file system sull'intero disco), crypt, lvm
	Media bool   `json:"optical"`
}

// RemovablesFrom: i file system montabili dei dischi rimovibili (le parti,
// o il disco se il file system è sull'intero disco).
func RemovablesFrom(disks []Disk) []Removable {
	out := []Removable{}
	skip := map[string]bool{"swap": true, "crypto_LUKS": true, "LVM2_member": true, "linux_raid_member": true, "zfs_member": true}
	for _, d := range disks {
		if !d.Removable || (d.Kind != "disk" && d.Kind != "rom") {
			continue
		}
		cand := d.Parts
		if len(cand) == 0 {
			cand = []Device{d.Device}
		}
		for _, x := range cand {
			if x.FS == "" || skip[x.FS] {
				continue
			}
			r := Removable{Name: x.Label, Label: x.Label, Path: x.Path, Disk: d.Path, FS: x.FS, Size: x.Size, Kind: x.Kind, Media: d.Kind == "rom"}
			if len(x.Mounts) > 0 {
				r.Mount = x.Mounts[0]
			}
			if r.Name == "" {
				r.Name = strings.TrimSpace(d.Model + " " + x.Name)
			}
			out = append(out, r)
		}
	}
	return out
}

// cache dei rimovibili: lsblk si rilegge solo quando cambiano le partizioni,
// i montaggi o i collegamenti di udev (un file system nuovo, un'etichetta)
var removablesCache struct {
	sync.Mutex
	key  string
	list []Removable
}

func removablesKey() string {
	var b strings.Builder
	for _, f := range []string{"/proc/partitions", "/proc/self/mounts"} {
		c, _ := os.ReadFile(f)
		b.Write(c)
	}
	for _, d := range []string{"/dev/disk/by-uuid", "/dev/disk/by-label", "/dev/disk/by-id"} {
		if st, err := os.Stat(d); err == nil {
			b.WriteString(d + st.ModTime().String())
		}
	}
	return b.String()
}

// Removables: i file system dei dischi rimovibili, dalla cache se nulla è
// cambiato.
func Removables() []Removable {
	key := removablesKey()
	c := &removablesCache
	c.Lock()
	defer c.Unlock()
	if c.list != nil && c.key == key {
		return c.list
	}
	var out []byte
	var err error
	// prove: l'uscita di lsblk da un file, come Disks
	if f := os.Getenv("COREWM_TEST_LSBLK"); f != "" {
		out, err = os.ReadFile(f)
	} else {
		out, err = lsblk()
	}
	if err != nil {
		// senza lsblk: niente rimovibili, fino al prossimo cambiamento
		c.key, c.list = key, []Removable{}
		return c.list
	}
	disks, _ := ParseLsblk(out, nil)
	c.key, c.list = key, RemovablesFrom(disks)
	return c.list
}

// forgetRemovables svuota la cache (dopo monta, smonta, formatta).
func forgetRemovables() {
	removablesCache.Lock()
	removablesCache.list = nil
	removablesCache.Unlock()
}

// udevLVM legge gruppo, nome e strato di un LV dalle proprietà di udev
// (leggibili senza root); senza udev si ricava dal nome.
func udevLVM(path, name string) LVMInfo {
	if path == "" {
		return lvmFromName(name)
	}
	out, err := exec.Command("udevadm", "info", "--query=property", "--name="+path).Output()
	if err != nil {
		return lvmFromName(name)
	}
	x := LVMInfo{}
	for _, r := range strings.Split(string(out), "\n") {
		k, v, _ := strings.Cut(r, "=")
		switch k {
		case "DM_VG_NAME":
			x.VG = v
		case "DM_LV_NAME":
			x.LV = v
		case "DM_LV_LAYER":
			x.Layer = v
		}
	}
	if x.VG == "" {
		return lvmFromName(name)
	}
	return x
}

// withVgs: con vgs (se risponde: di solito serve root) misure esatte dei
// gruppi e anche i gruppi non attivi.
func withVgs(groups []VolumeGroup) []VolumeGroup {
	if _, err := exec.LookPath("vgs"); err != nil {
		return groups
	}
	ctx, cancel := context.WithTimeout(context.Background(), 3*time.Second)
	defer cancel()
	out, err := exec.CommandContext(ctx, "vgs", "--reportformat", "json", "--units", "b", "--nosuffix", "-o", "vg_name,vg_size,vg_free").Output()
	if err != nil {
		return groups
	}
	var r struct {
		Report []struct {
			VG []map[string]string `json:"vg"`
		} `json:"report"`
	}
	if json.Unmarshal(out, &r) != nil || len(r.Report) == 0 {
		return groups
	}
	for _, v := range r.Report[0].VG {
		size, _ := strconv.ParseUint(v["vg_size"], 10, 64)
		free, _ := strconv.ParseUint(v["vg_free"], 10, 64)
		found := false
		for i := range groups {
			if groups[i].Name == v["vg_name"] {
				groups[i].Size, groups[i].Free, groups[i].Exact = size, free, true
				if size >= free {
					groups[i].Used = size - free
				}
				found = true
			}
		}
		if !found && v["vg_name"] != "" {
			groups = append(groups, VolumeGroup{Name: v["vg_name"], Size: size, Free: free, Used: size - min(size, free), Exact: true, PVs: []string{}, LVs: []Disk{}})
		}
	}
	return groups
}

// ActivateVG attiva (o disattiva) un gruppo di volumi, o tutti con vg "",
// con pkexec: chiede l'autenticazione all'agente polkit.
func ActivateVG(vg string, on bool) error {
	if vg != "" && !regexp.MustCompile(`^[A-Za-z0-9+_.][A-Za-z0-9+_.-]*$`).MatchString(vg) {
		return i18n.Errorf("invalid volume group: %s", vg)
	}
	if _, err := exec.LookPath("pkexec"); err != nil {
		return i18n.Errorf("pkexec not available (package polkit)")
	}
	flag := "-ay"
	if !on {
		flag = "-an"
	}
	args := []string{"vgchange", flag}
	if vg != "" {
		args = append(args, vg)
	}
	out, err := exec.Command("pkexec", args...).CombinedOutput()
	if err != nil {
		s := strings.TrimSpace(string(out))
		if s == "" {
			s = err.Error()
		}
		return errors.New(s)
	}
	return nil
}

func udisks(args ...string) (string, error) {
	if _, err := exec.LookPath("udisksctl"); err != nil {
		return "", i18n.Errorf("udisksctl not available (package udisks2)")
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
		return "", i18n.Errorf("invalid device: %s", dev)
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
		return i18n.Errorf("invalid device: %s", dev)
	}
	_, err := udisks("unmount", "-b", dev)
	return err
}

// lockOpen chiude un contenitore LUKS aperto (ha sotto il volume "crypt").
func lockOpen(dev string) error {
	_, err := udisks("lock", "-b", dev)
	return err
}

// closeGroup smonta i file system degli LV di un gruppo, chiude i LUKS dentro
// gli LV e disattiva il gruppo (pkexec vgchange -an).
func closeGroup(g VolumeGroup) error {
	for _, lv := range g.LVs {
		for _, d := range append([]Device{lv.Device}, lv.Parts...) {
			if len(d.Mounts) > 0 {
				if err := UnmountDevice(d.Path); err != nil {
					return err
				}
			}
		}
		// LUKS nell'LV, aperto
		if lv.FS == "crypto_LUKS" && len(lv.Parts) > 0 {
			if err := lockOpen(lv.Path); err != nil {
				return err
			}
		}
	}
	return ActivateVG(g.Name, false)
}

// EjectDisk prepara un disco a essere staccato e lo spegne: smonta i file
// system delle partizioni, chiude gli LV dei gruppi LVM che stanno (anche in
// parte) sul disco e disattiva i gruppi, chiude i LUKS aperti, poi power-off.
func EjectDisk(p Overview, disk string) error {
	if !strings.HasPrefix(disk, "/dev/") {
		return i18n.Errorf("invalid device: %s", disk)
	}
	var d *Disk
	for i := range p.Disks {
		if p.Disks[i].Path == disk {
			d = &p.Disks[i]
		}
	}
	if d == nil {
		return i18n.Errorf("invalid device: %s", disk)
	}
	if err := release(p, append([]Device{d.Device}, d.Parts...)); err != nil {
		return err
	}
	_, err := udisks("power-off", "-b", disk)
	return err
}
