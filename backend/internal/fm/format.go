// format.go — Core:File, Guido Cauli <guido.cauli@gmail.com>
//
// Formattazione dei dischi rimovibili con udisks2 (D-Bus di sistema, senza
// root: l'autorizzazione la chiede polkit all'agente della sessione). Si
// formatta una partizione, oppure l'intero disco con una nuova tabella delle
// partizioni (GPT o MBR) e una partizione sola, oppure l'intero disco senza
// tabella (come certe chiavette). Solo dischi rimovibili, scrivibili e senza
// file system montati fuori da /run/media, /media e /mnt: prima si smontano
// i file system, si chiudono LUKS e gruppi LVM (come per l'espulsione).
// Per ogni file system: lo strumento mkfs che serve a udisks e i pacchetti
// che lo contengono (Arch, Debian/Ubuntu, RedHat/Fedora).

package fm

import (
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"unicode/utf8"

	"github.com/godbus/dbus/v5"

	"corewm/internal/i18n"
)

// FormatSpec: la richiesta di formattazione.
type FormatSpec struct {
	FS    string `json:"fs"`
	Label string `json:"label"`
	// Table: "gpt" o "dos" per ripartizionare un disco intero; "" per
	// formattare il dispositivo così com'è (partizione o disco senza tabella)
	Table string `json:"table"`
}

// FormatType è un file system che si può creare, con lo strumento che serve.
type FormatType struct {
	FS        string            `json:"fs"`
	Name      string            `json:"name"`
	Tool      string            `json:"tool"`
	Available bool              `json:"available"`
	MaxLabel  int               `json:"max_label"` // byte
	Packages  map[string]string `json:"packages"`  // arch, deb, rpm
	// Owner: udisks dà la radice del file system all'utente (take-ownership);
	// i file system senza proprietari (FAT, exFAT, NTFS) non ne hanno bisogno
	Owner bool `json:"-"`
	// tipo di partizione per MBR e GPT
	mbr, gpt string
}

const (
	gptBasicData = "ebd0a0a2-b9e5-4433-87c0-68b6b72699c7" // Microsoft basic data
	gptLinuxData = "0fc63daf-8483-4772-8e79-3d69d8477de4" // Linux filesystem
)

// formatTypes: in ordine di compatibilità, dal più portabile.
var formatTypes = []FormatType{
	{FS: "vfat", Name: "FAT32", Tool: "mkfs.vfat", MaxLabel: 11, mbr: "0x0c", gpt: gptBasicData,
		Packages: map[string]string{"arch": "dosfstools", "deb": "dosfstools", "rpm": "dosfstools"}},
	{FS: "exfat", Name: "exFAT", Tool: "mkfs.exfat", MaxLabel: 15, mbr: "0x07", gpt: gptBasicData,
		Packages: map[string]string{"arch": "exfatprogs", "deb": "exfatprogs", "rpm": "exfatprogs"}},
	{FS: "ntfs", Name: "NTFS", Tool: "mkfs.ntfs", MaxLabel: 128, mbr: "0x07", gpt: gptBasicData,
		Packages: map[string]string{"arch": "ntfs-3g", "deb": "ntfs-3g", "rpm": "ntfsprogs"}},
	{FS: "ext4", Name: "ext4", Tool: "mkfs.ext4", MaxLabel: 16, Owner: true, mbr: "0x83", gpt: gptLinuxData,
		Packages: map[string]string{"arch": "e2fsprogs", "deb": "e2fsprogs", "rpm": "e2fsprogs"}},
	{FS: "btrfs", Name: "Btrfs", Tool: "mkfs.btrfs", MaxLabel: 255, Owner: true, mbr: "0x83", gpt: gptLinuxData,
		Packages: map[string]string{"arch": "btrfs-progs", "deb": "btrfs-progs", "rpm": "btrfs-progs"}},
	{FS: "xfs", Name: "XFS", Tool: "mkfs.xfs", MaxLabel: 12, Owner: true, mbr: "0x83", gpt: gptLinuxData,
		Packages: map[string]string{"arch": "xfsprogs", "deb": "xfsprogs", "rpm": "xfsprogs"}},
	{FS: "f2fs", Name: "F2FS", Tool: "mkfs.f2fs", MaxLabel: 512, Owner: true, mbr: "0x83", gpt: gptLinuxData,
		Packages: map[string]string{"arch": "f2fs-tools", "deb": "f2fs-tools", "rpm": "f2fs-tools"}},
}

// cartelle degli strumenti di sistema: su Debian /usr/sbin non è nel PATH
// degli utenti, ma udisks (root) li trova lì
var toolDirs = []string{"/usr/local/sbin", "/usr/sbin", "/sbin", "/usr/local/bin", "/usr/bin", "/bin"}

// findTool cerca un eseguibile nel PATH e nelle cartelle di sistema (le
// prove la sostituiscono).
var findTool = func(name string) bool {
	if _, err := exec.LookPath(name); err == nil {
		return true
	}
	for _, d := range toolDirs {
		if st, err := os.Stat(filepath.Join(d, name)); err == nil && !st.IsDir() && st.Mode()&0o111 != 0 {
			return true
		}
	}
	return false
}

// FormatTypes: i file system che si possono creare, con la disponibilità.
func FormatTypes() []FormatType {
	out := make([]FormatType, len(formatTypes))
	for i, t := range formatTypes {
		t.Available = findTool(t.Tool)
		out[i] = t
	}
	return out
}

func formatType(fs string) (FormatType, bool) {
	for _, t := range formatTypes {
		if t.FS == fs {
			return t, true
		}
	}
	return FormatType{}, false
}

// caratteri che FAT non accetta nelle etichette
const fatForbidden = `*?.,;:/\|+=<>[]"`

// checkLabel controlla l'etichetta per il file system (lunghezza in byte,
// caratteri di controllo, caratteri vietati da FAT).
func checkLabel(t FormatType, label string) error {
	if !utf8.ValidString(label) {
		return i18n.Errorf("invalid label: %s", label)
	}
	for _, r := range label {
		if r < 0x20 || r == 0x7f {
			return i18n.Errorf("invalid label: %s", label)
		}
		if t.FS == "vfat" && (strings.ContainsRune(fatForbidden, r) || r > 0x7e) {
			return i18n.Errorf("character not allowed in a FAT label: %c", r)
		}
	}
	n := len(label)
	if t.FS == "ntfs" || t.FS == "exfat" || t.FS == "f2fs" {
		// UTF-16: conta le unità, non i byte
		n = 0
		for _, r := range label {
			n++
			if r > 0xffff {
				n++
			}
		}
	}
	if n > t.MaxLabel {
		return i18n.Errorf("label too long for %s: at most %d characters", t.Name, t.MaxLabel)
	}
	return nil
}

// punti di montaggio dei rimovibili: gli altri dicono un disco del sistema
func removableMount(p string) bool {
	for _, pre := range []string{"/run/media/", "/media/", "/mnt/"} {
		if strings.HasPrefix(p, pre) {
			return true
		}
	}
	return false
}

// formatTarget trova il disco e la parte da formattare e controlla che si
// possa: disco rimovibile, scrivibile, senza montaggi di sistema.
// Restituisce il disco, le parti coinvolte (dalla più esterna) e se il
// bersaglio è il disco intero.
func formatTarget(p Overview, dev string, spec FormatSpec) (*Disk, []Device, bool, error) {
	if !strings.HasPrefix(dev, "/dev/") {
		return nil, nil, false, i18n.Errorf("invalid device: %s", dev)
	}
	t, ok := formatType(spec.FS)
	if !ok {
		return nil, nil, false, i18n.Errorf("unsupported file system: %s", spec.FS)
	}
	if err := checkLabel(t, spec.Label); err != nil {
		return nil, nil, false, err
	}
	if spec.Table != "" && spec.Table != "gpt" && spec.Table != "dos" {
		return nil, nil, false, i18n.Errorf("unsupported partition table: %s", spec.Table)
	}
	for i := range p.Disks {
		d := &p.Disks[i]
		all := append([]Device{d.Device}, d.Parts...)
		idx := -1
		for j, x := range all {
			if x.Path == dev {
				idx = j
				break
			}
		}
		if idx < 0 {
			continue
		}
		if d.Kind != "disk" || !d.Removable {
			return nil, nil, false, i18n.Errorf("only removable drives can be formatted: %s", dev)
		}
		if d.ReadOnly || all[idx].ReadOnly {
			return nil, nil, false, i18n.Errorf("device is read-only: %s", dev)
		}
		for _, x := range all {
			for _, m := range x.Mounts {
				if !removableMount(m) {
					return nil, nil, false, i18n.Errorf("%s is mounted on %s: not a removable drive", x.Path, m)
				}
			}
		}
		whole := idx == 0
		if !whole {
			if all[idx].Kind != "part" {
				return nil, nil, false, i18n.Errorf("only partitions or whole drives can be formatted: %s", dev)
			}
			if spec.Table != "" {
				return nil, nil, false, i18n.Errorf("a partition table goes on the whole drive, not on %s", dev)
			}
			// la partizione e quello che contiene (LUKS, LVM…)
			sub := []Device{all[idx]}
			for _, x := range all[idx+1:] {
				if x.Level <= all[idx].Level {
					break
				}
				sub = append(sub, x)
			}
			return d, sub, false, nil
		}
		return d, all, true, nil
	}
	return nil, nil, false, i18n.Errorf("invalid device: %s", dev)
}

// release smonta i file system (dal più interno), chiude i gruppi LVM con un
// PV fra le parti e i LUKS aperti: le parti si possono riscrivere o staccare.
func release(p Overview, all []Device) error {
	for i := len(all) - 1; i >= 0; i-- {
		if len(all[i].Mounts) > 0 {
			if err := UnmountDevice(all[i].Path); err != nil {
				return err
			}
		}
	}
	vgs := map[string]bool{}
	for _, x := range all {
		if x.Group != "" {
			vgs[x.Group] = true
		}
	}
	for _, g := range p.Groups {
		if vgs[g.Name] && g.Active {
			if err := closeGroup(g); err != nil {
				return err
			}
		}
	}
	for i := len(all) - 1; i >= 0; i-- {
		if all[i].FS == "crypto_LUKS" && i+1 < len(all) && all[i+1].Level > all[i].Level {
			if err := lockOpen(all[i].Path); err != nil {
				return err
			}
		}
	}
	return nil
}

// FormatDevice formatta una partizione o un disco rimovibile.
func FormatDevice(p Overview, dev string, spec FormatSpec) error {
	_, parts, whole, err := formatTarget(p, dev, spec)
	if err != nil {
		return err
	}
	t, _ := formatType(spec.FS)
	if !findTool(t.Tool) {
		return i18n.Errorf("%s not available (package %s)", t.Tool, t.Packages[distroFamily()])
	}
	if err := release(p, parts); err != nil {
		return err
	}
	bus, err := dbus.ConnectSystemBus()
	if err != nil {
		return i18n.Errorf("udisks2 not reachable: %v", err)
	}
	defer bus.Close()
	obj, err := udisksBlock(bus, dev)
	if err != nil {
		return err
	}
	fsOpts := map[string]dbus.Variant{}
	if spec.Label != "" {
		fsOpts["label"] = dbus.MakeVariant(spec.Label)
	}
	if t.Owner {
		fsOpts["take-ownership"] = dbus.MakeVariant(true)
	}
	if !whole || spec.Table == "" {
		if !whole {
			// il tipo della partizione segue il file system (FAT, NTFS, Linux)
			fsOpts["update-partition-type"] = dbus.MakeVariant(true)
		}
		return udisksErr(bus.Object(udisksName, obj).Call(udisksName+".Block.Format", 0, spec.FS, fsOpts).Err)
	}
	// disco intero: nuova tabella, poi una partizione su tutto lo spazio
	if err := udisksErr(bus.Object(udisksName, obj).Call(udisksName+".Block.Format", 0, spec.Table,
		map[string]dbus.Variant{}).Err); err != nil {
		return err
	}
	kind := t.gpt
	if spec.Table == "dos" {
		kind = t.mbr
	}
	var made dbus.ObjectPath
	// 1 MiB dall'inizio (allineamento); dimensione 0: tutto lo spazio libero
	return udisksErr(bus.Object(udisksName, obj).Call(udisksName+".PartitionTable.CreatePartitionAndFormat", 0,
		uint64(1<<20), uint64(0), kind, "", map[string]dbus.Variant{}, spec.FS, fsOpts).Store(&made))
}

const udisksName = "org.freedesktop.UDisks2"

// udisksBlock: l'oggetto udisks di un dispositivo a blocchi (ResolveDevice,
// o il nome ricavato dal dispositivo con udisks vecchi).
func udisksBlock(bus *dbus.Conn, dev string) (dbus.ObjectPath, error) {
	var found []dbus.ObjectPath
	err := bus.Object(udisksName, "/org/freedesktop/UDisks2/Manager").Call(udisksName+".Manager.ResolveDevice", 0,
		map[string]dbus.Variant{"path": dbus.MakeVariant(dev)}, map[string]dbus.Variant{}).Store(&found)
	if err == nil && len(found) > 0 {
		return found[0], nil
	}
	if real, e := filepath.EvalSymlinks(dev); e == nil {
		dev = real
	}
	return dbus.ObjectPath("/org/freedesktop/UDisks2/block_devices/" + udisksEscape(filepath.Base(dev))), nil
}

// udisksEscape: come udisks_safe_append_to_object_path (_XX per i caratteri
// fuori da [A-Za-z0-9_]).
func udisksEscape(s string) string {
	var b strings.Builder
	for i := 0; i < len(s); i++ {
		c := s[i]
		if c >= 'A' && c <= 'Z' || c >= 'a' && c <= 'z' || c >= '0' && c <= '9' || c == '_' {
			b.WriteByte(c)
		} else {
			b.WriteString("_" + hex2(c))
		}
	}
	return b.String()
}

func hex2(c byte) string {
	const h = "0123456789abcdef"
	return string([]byte{h[c>>4], h[c&15]})
}

// udisksErr toglie dagli errori udisks il prefisso GDBus.
func udisksErr(err error) error {
	if err == nil {
		return nil
	}
	if e, ok := err.(dbus.Error); ok {
		msg := e.Name
		if len(e.Body) > 0 {
			if s, ok := e.Body[0].(string); ok && s != "" {
				msg = s
			}
		}
		if strings.HasSuffix(e.Name, ".NotAuthorized") || strings.HasSuffix(e.Name, ".NotAuthorizedDismissed") {
			return i18n.Errorf("not authorized: %s", msg)
		}
		return i18n.Errorf("udisks2: %s", msg)
	}
	return err
}

// distroFamily: arch, deb o rpm, da /etc/os-release (per il nome del
// pacchetto negli errori).
func distroFamily() string {
	b, _ := os.ReadFile("/etc/os-release")
	return familyFromOSRelease(string(b))
}

func familyFromOSRelease(s string) string {
	ids := ""
	for _, r := range strings.Split(s, "\n") {
		k, v, ok := strings.Cut(strings.TrimSpace(r), "=")
		if ok && (k == "ID" || k == "ID_LIKE") {
			ids += " " + strings.Trim(v, `"'`)
		}
	}
	for _, f := range strings.Fields(ids) {
		switch f {
		case "arch", "manjaro", "endeavouros", "cachyos":
			return "arch"
		case "debian", "ubuntu", "linuxmint", "pop", "raspbian":
			return "deb"
		case "fedora", "rhel", "centos", "almalinux", "rocky", "suse", "opensuse":
			return "rpm"
		}
	}
	return "deb"
}
