// Core:File — Guido Cauli <guido.cauli@gmail.com>
//
// Formattazione contro un udisks finto su un bus privato (dbus-daemon): le
// chiamate, le firme e le opzioni che arrivano a udisks.
package fm

import (
	"bufio"
	"fmt"
	"os/exec"
	"strings"
	"sync"
	"testing"

	"github.com/godbus/dbus/v5"
)

type udisksFinto struct {
	mu       sync.Mutex
	chiamate []string
	nega     bool
}

func (u *udisksFinto) annota(s string) {
	u.mu.Lock()
	u.chiamate = append(u.chiamate, s)
	u.mu.Unlock()
}

// prendi: le chiamate arrivate finora, e si riparte da zero.
func (u *udisksFinto) prendi() []string {
	u.mu.Lock()
	defer u.mu.Unlock()
	l := u.chiamate
	u.chiamate = nil
	return l
}

func opzioni(m map[string]dbus.Variant) string {
	out := []string{}
	for _, k := range []string{"label", "take-ownership", "update-partition-type"} {
		if v, ok := m[k]; ok {
			out = append(out, fmt.Sprintf("%s=%v", k, v.Value()))
		}
	}
	return strings.Join(out, ",")
}

type finManager struct{ u *udisksFinto }

func (m finManager) ResolveDevice(spec, _ map[string]dbus.Variant) ([]dbus.ObjectPath, *dbus.Error) {
	p, _ := spec["path"].Value().(string)
	m.u.annota("resolve " + p)
	return []dbus.ObjectPath{dbus.ObjectPath("/org/freedesktop/UDisks2/block_devices/" + udisksEscape(strings.TrimPrefix(p, "/dev/")))}, nil
}

type finBlock struct{ u *udisksFinto }

func (b finBlock) Format(tipo string, o map[string]dbus.Variant) *dbus.Error {
	if b.u.nega {
		return dbus.NewError("org.freedesktop.UDisks2.Error.NotAuthorizedDismissed", []any{"Not authorized to perform operation"})
	}
	b.u.annota("format " + tipo + " " + opzioni(o))
	return nil
}

type finTable struct{ u *udisksFinto }

func (t finTable) CreatePartitionAndFormat(off, size uint64, tipo, nome string, _ map[string]dbus.Variant, fs string, o map[string]dbus.Variant) (dbus.ObjectPath, *dbus.Error) {
	t.u.annota(fmt.Sprintf("create %d %d %s %q %s %s", off, size, tipo, nome, fs, opzioni(o)))
	return "/org/freedesktop/UDisks2/block_devices/sdb1", nil
}

func TestFormatDBus(t *testing.T) {
	if _, err := exec.LookPath("dbus-daemon"); err != nil {
		t.Skip("dbus-daemon assente")
	}
	cmd := exec.Command("dbus-daemon", "--session", "--nofork", "--print-address")
	out, _ := cmd.StdoutPipe()
	if err := cmd.Start(); err != nil {
		t.Skip(err)
	}
	defer cmd.Process.Kill()
	addr, err := bufio.NewReader(out).ReadString('\n')
	if err != nil {
		t.Fatal(err)
	}
	addr = strings.TrimSpace(addr)
	conn, err := dbus.Connect(addr)
	if err != nil {
		t.Fatal(err)
	}
	defer conn.Close()
	if r, err := conn.RequestName(udisksName, 0); err != nil || r != dbus.RequestNameReplyPrimaryOwner {
		t.Fatal(err)
	}
	u := &udisksFinto{}
	conn.Export(finManager{u}, "/org/freedesktop/UDisks2/Manager", udisksName+".Manager")
	for _, n := range []string{"sdb", "sdb1", "sdb2", "sdc"} {
		p := dbus.ObjectPath("/org/freedesktop/UDisks2/block_devices/" + n)
		conn.Export(finBlock{u}, p, udisksName+".Block")
		conn.Export(finTable{u}, p, udisksName+".PartitionTable")
	}
	t.Setenv("DBUS_SYSTEM_BUS_ADDRESS", addr)
	old := findTool
	defer func() { findTool = old }()
	findTool = func(string) bool { return true }

	// nessun file system montato: release non chiama udisksctl
	d, g, _ := ParseLsblkLVM([]byte(strings.NewReplacer(
		`"mountpoints":["/run/media/guido/DATI"]`, `"mountpoints":[null]`,
		`"mountpoints":["/run/media/guido/x"]`, `"mountpoints":[null]`,
		`"fstype":"crypto_LUKS"`, `"fstype":"ext4"`).Replace(lsblkFormat)), nil, nil)
	p := Overview{Disks: d, Groups: g}

	prova := func(dev string, spec FormatSpec, attese ...string) {
		t.Helper()
		u.prendi()
		if err := FormatDevice(p, dev, spec); err != nil {
			t.Fatalf("%s: %v", dev, err)
		}
		if got := strings.Join(u.prendi(), " | "); got != strings.Join(attese, " | ") {
			t.Fatalf("%s:\n%s\n%s", dev, got, strings.Join(attese, " | "))
		}
	}
	prova("/dev/sdb1", FormatSpec{FS: "exfat", Label: "DATI"},
		"resolve /dev/sdb1", "format exfat label=DATI,update-partition-type=true")
	prova("/dev/sdb2", FormatSpec{FS: "ext4"},
		"resolve /dev/sdb2", "format ext4 take-ownership=true,update-partition-type=true")
	prova("/dev/sdb", FormatSpec{FS: "vfat", Label: "CHIAVE", Table: "dos"},
		"resolve /dev/sdb", "format dos ", "create 1048576 0 0x0c \"\" vfat label=CHIAVE")
	prova("/dev/sdb", FormatSpec{FS: "btrfs", Table: "gpt"},
		"resolve /dev/sdb", "format gpt ", "create 1048576 0 "+gptLinuxData+" \"\" btrfs take-ownership=true")
	prova("/dev/sdc", FormatSpec{FS: "ntfs", Label: "Film"},
		"resolve /dev/sdc", "format ntfs label=Film")

	// autorizzazione negata da polkit
	u.mu.Lock()
	u.nega = true
	u.mu.Unlock()
	if err := FormatDevice(p, "/dev/sdb1", FormatSpec{FS: "vfat"}); err == nil || !strings.Contains(err.Error(), "not authorized") {
		t.Fatalf("negata: %v", err)
	}
	// strumento mancante: errore con il pacchetto, prima di udisks
	findTool = func(string) bool { return false }
	u.prendi()
	if err := FormatDevice(p, "/dev/sdb1", FormatSpec{FS: "f2fs"}); err == nil || !strings.Contains(err.Error(), "f2fs-tools") || len(u.prendi()) > 0 {
		t.Fatalf("mancante: %v %v", err, "udisks chiamato")
	}
}
