// Core:File — Guido Cauli <guido.cauli@gmail.com>
package fm

import (
	"strings"
	"testing"
)

// un disco interno, una chiavetta con due partizioni (una montata), un disco
// USB con il file system sull'intero disco, un DVD, un disco USB con un
// montaggio di sistema (non si formatta)
const lsblkFormat = `{"blockdevices": [
 {"name":"nvme0n1","path":"/dev/nvme0n1","type":"disk","size":512110190592,"rm":false,"hotplug":false,"ro":false,"mountpoints":[null],
  "children":[{"name":"nvme0n1p1","path":"/dev/nvme0n1p1","type":"part","size":536870912,"fstype":"vfat","mountpoints":["/boot"]}]},
 {"name":"sdb","path":"/dev/sdb","type":"disk","size":16008609792,"rm":true,"hotplug":true,"model":"Cruzer","tran":"usb","ro":false,"mountpoints":[null],
  "children":[
   {"name":"sdb1","path":"/dev/sdb1","type":"part","size":8000000000,"fstype":"exfat","label":"DATI","mountpoints":["/run/media/guido/DATI"]},
   {"name":"sdb2","path":"/dev/sdb2","type":"part","size":8000000000,"fstype":"crypto_LUKS","mountpoints":[null],
    "children":[{"name":"luks-x","path":"/dev/mapper/luks-x","type":"crypt","size":7990000000,"fstype":"ext4","mountpoints":["/run/media/guido/x"]}]},
   {"name":"sdb3","path":"/dev/sdb3","type":"part","size":1000000,"fstype":"swap","mountpoints":[null]}
  ]},
 {"name":"sdc","path":"/dev/sdc","type":"disk","size":4000000000,"rm":false,"hotplug":true,"model":"Flash","tran":"usb","ro":false,"fstype":"vfat","label":"","mountpoints":[null]},
 {"name":"sr0","path":"/dev/sr0","type":"rom","size":4000000000,"rm":true,"hotplug":false,"ro":true,"fstype":"iso9660","label":"DVD","mountpoints":[null]},
 {"name":"sdd","path":"/dev/sdd","type":"disk","size":500000000000,"rm":false,"hotplug":true,"tran":"usb","ro":false,"mountpoints":[null],
  "children":[{"name":"sdd1","path":"/dev/sdd1","type":"part","size":499000000000,"fstype":"ext4","mountpoints":["/srv/backup"]}]}
]}`

func formatOverview(t *testing.T) Overview {
	d, g, err := ParseLsblkLVM([]byte(lsblkFormat), nil, nil)
	if err != nil {
		t.Fatal(err)
	}
	return Overview{Disks: d, Groups: g}
}

func TestFormatTarget(t *testing.T) {
	p := formatOverview(t)
	ok := FormatSpec{FS: "ext4", Label: "Backup"}
	// partizione di un rimovibile: con quello che contiene
	d, parts, whole, err := formatTarget(p, "/dev/sdb2", ok)
	if err != nil || whole || d.Path != "/dev/sdb" || len(parts) != 2 || parts[1].Path != "/dev/mapper/luks-x" {
		t.Fatalf("sdb2: %v %+v %v", err, parts, whole)
	}
	// disco intero con tabella nuova: tutte le parti
	_, parts, whole, err = formatTarget(p, "/dev/sdb", FormatSpec{FS: "vfat", Label: "CHIAVE", Table: "gpt"})
	if err != nil || !whole || len(parts) != 5 {
		t.Fatalf("sdb: %v %d %v", err, len(parts), whole)
	}
	// file system sull'intero disco (hotplug senza rm)
	if _, _, whole, err = formatTarget(p, "/dev/sdc", FormatSpec{FS: "exfat"}); err != nil || !whole {
		t.Fatalf("sdc: %v", err)
	}
	for _, c := range []struct {
		dev  string
		spec FormatSpec
		want string
	}{
		{"/dev/nvme0n1p1", ok, "removable"},
		{"/dev/nvme0n1", ok, "removable"},
		{"/dev/sr0", ok, "removable"},                                     // un DVD non è un "disk"
		{"/dev/sdd1", ok, "/srv/backup"},                                  // montato fuori da /run/media
		{"/dev/sdb1", FormatSpec{FS: "ext4", Table: "gpt"}, "whole"},      // tabella su una partizione
		{"/dev/mapper/luks-x", ok, "partitions"},                          // non una partizione
		{"/dev/sdb", FormatSpec{FS: "zfs"}, "unsupported"},                // file system
		{"/dev/sdb", FormatSpec{FS: "ext4", Table: "aix"}, "unsupported"}, // tabella
		{"/dev/sdz", ok, "invalid device"},
		{"sdb", ok, "invalid device"},
		{"/dev/sdb1", FormatSpec{FS: "vfat", Label: "TROPPO LUNGA"}, "too long"},
		{"/dev/sdb1", FormatSpec{FS: "vfat", Label: "A.B"}, "FAT"},
		{"/dev/sdb1", FormatSpec{FS: "ext4", Label: "a\tb"}, "invalid label"},
	} {
		_, _, _, err := formatTarget(p, c.dev, c.spec)
		if err == nil || !strings.Contains(err.Error(), c.want) {
			t.Errorf("%s %+v: errore %v, atteso %q", c.dev, c.spec, err, c.want)
		}
	}
}

func TestCheckLabel(t *testing.T) {
	ntfs, _ := formatType("ntfs")
	ext4, _ := formatType("ext4")
	xfs, _ := formatType("xfs")
	if checkLabel(ntfs, strings.Repeat("è", 128)) != nil {
		t.Fatal("ntfs: 128 caratteri UTF-16")
	}
	if checkLabel(ntfs, strings.Repeat("è", 129)) == nil {
		t.Fatal("ntfs: 129")
	}
	// ext4: 16 byte, non caratteri
	if checkLabel(ext4, strings.Repeat("è", 8)) != nil || checkLabel(ext4, strings.Repeat("è", 9)) == nil {
		t.Fatal("ext4: byte")
	}
	if checkLabel(xfs, "dodicicaratt") != nil || checkLabel(xfs, "tredicicarat.") == nil {
		t.Fatal("xfs: 12")
	}
}

func TestFormatTypes(t *testing.T) {
	old := findTool
	defer func() { findTool = old }()
	findTool = func(n string) bool { return n == "mkfs.vfat" || n == "mkfs.ext4" }
	seen := map[string]bool{}
	for _, x := range FormatTypes() {
		seen[x.FS] = x.Available
		for _, f := range []string{"arch", "deb", "rpm"} {
			if x.Packages[f] == "" {
				t.Errorf("%s: manca il pacchetto %s", x.FS, f)
			}
		}
		if x.mbr == "" || x.gpt == "" || x.MaxLabel == 0 {
			t.Errorf("%s: tipi di partizione o etichetta", x.FS)
		}
	}
	if !seen["vfat"] || !seen["ext4"] || seen["ntfs"] || len(seen) != 7 {
		t.Fatalf("disponibili: %v", seen)
	}
}

func TestUdisksEscape(t *testing.T) {
	if udisksEscape("sdb1") != "sdb1" || udisksEscape("dm-0") != "dm_2d0" || udisksEscape("mmcblk0p1") != "mmcblk0p1" {
		t.Fatal(udisksEscape("dm-0"))
	}
}

func TestFamily(t *testing.T) {
	for in, want := range map[string]string{
		"ID=arch\n":                   "arch",
		"ID=ubuntu\nID_LIKE=debian\n": "deb",
		"ID=\"almalinux\"\nID_LIKE=\"rhel centos fedora\"\n": "rpm",
		"ID=cachyos\nID_LIKE=arch\n":                         "arch",
		"":                                                   "deb",
	} {
		if got := familyFromOSRelease(in); got != want {
			t.Errorf("%q: %s", in, got)
		}
	}
}

func TestRemovablesFrom(t *testing.T) {
	p := formatOverview(t)
	r := RemovablesFrom(p.Disks)
	names := []string{}
	for _, x := range r {
		names = append(names, x.Path+"="+x.Name+"@"+x.Mount)
	}
	got := strings.Join(names, " ")
	// sdb1 (montata), il volume LUKS aperto, sdc (intero disco, senza
	// etichetta), sr0, sdd1 (hotplug); niente contenitori LUKS, swap, dischi
	// interni
	want := "/dev/sdb1=DATI@/run/media/guido/DATI /dev/mapper/luks-x=Cruzer luks-x@/run/media/guido/x /dev/sdc=Flash sdc@ /dev/sr0=DVD@ /dev/sdd1=sdd1@/srv/backup"
	if got != want {
		t.Fatalf("rimovibili:\n%s\n%s", got, want)
	}
	if !r[3].Media || r[0].Disk != "/dev/sdb" || r[0].Kind != "part" || r[1].Kind != "crypt" || r[2].Kind != "disk" {
		t.Fatalf("%+v", r)
	}
}
