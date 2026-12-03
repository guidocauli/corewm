// Core:File — Guido Cauli <guido.cauli@gmail.com>
package fm

import (
	"strings"
	"testing"
)

const lsblkSample = `{"blockdevices": [
 {"name":"zram0","path":"/dev/zram0","type":"disk","size":0,"mountpoints":[null]},
 {"name":"nvme0n1","path":"/dev/nvme0n1","type":"disk","size":512110190592,"rm":false,"hotplug":false,"model":"Samsung SSD 980 ","tran":"nvme","ro":false,"mountpoints":[null],
  "children":[
   {"name":"nvme0n1p1","path":"/dev/nvme0n1p1","type":"part","size":536870912,"fstype":"vfat","label":"EFI","mountpoints":["/boot"]},
   {"name":"nvme0n1p2","path":"/dev/nvme0n1p2","type":"part","size":511571771392,"fstype":"crypto_LUKS","mountpoints":[null],
    "children":[{"name":"root","path":"/dev/mapper/root","type":"crypt","size":511555000000,"fstype":"ext4","mountpoints":["/","/home"]}]}
  ]},
 {"name":"sdb","type":"disk","size":"16008609792","rm":"1","hotplug":"1","model":"Cruzer","tran":"usb","ro":"0","mountpoint":null,
  "children":[{"name":"sdb1","type":"part","size":"16007561216","fstype":"exfat","label":"CHIAVETTA","mountpoint":"/run/media/guido/CHIAVETTA"}]},
 {"name":"loop0","path":"/dev/loop0","type":"loop","size":4096,"mountpoints":["/snap/core/1"]}
]}`

func TestParseLsblk(t *testing.T) {
	d, err := ParseLsblk([]byte(lsblkSample), func(m string) (uint64, uint64) { return 10, 100 })
	if err != nil {
		t.Fatal(err)
	}
	if len(d) != 2 {
		t.Fatalf("dischi: %+v", d)
	}
	n := d[0]
	if n.Model != "Samsung SSD 980" || len(n.Parts) != 3 || n.Parts[2].Level != 2 || n.Parts[2].Mounts[1] != "/home" || n.Parts[0].Total != 100 {
		t.Fatalf("nvme: %+v", n)
	}
	u := d[1]
	// lsblk vecchio: numeri come testo, mountpoint al singolare, senza path
	if !u.Removable || u.Path != "/dev/sdb" || u.Size != 16008609792 || !u.Parts[0].Removable || u.Parts[0].Mounts[0] != "/run/media/guido/CHIAVETTA" {
		t.Fatalf("usb: %+v", u)
	}
}

const mountinfoSample = `22 1 0:21 / /proc rw,nosuid - proc proc rw
25 1 254:0 / / rw,relatime - ext4 /dev/mapper/root rw
26 25 259:1 / /boot rw - vfat /dev/nvme0n1p1 rw
27 25 0:30 / /tmp rw - tmpfs tmpfs rw
28 25 0:31 / /run/lock rw - tmpfs tmpfs rw
29 25 8:17 / /run/media/guido/Chiavetta\040Blu ro - exfat /dev/sdb1 ro
30 25 0:40 / /mnt/dati rw - nfs4 nas:/dati rw
31 25 0:41 / /home/guido/remoto rw - fuse.sshfs pve-01:/ rw
32 25 7:0 / /snap/core/1 ro - squashfs /dev/loop0 ro
33 25 0:50 / /run/media/guido/Caf\303\251 rw - vfat /dev/sdc1 rw`

func TestParseMountinfo(t *testing.T) {
	m := ParseMountinfo(mountinfoSample, map[string]bool{"/dev/sdb1": true, "/dev/sdc1": true}, nil)
	points := []string{}
	cat := map[string]string{}
	for _, x := range m {
		points = append(points, x.Point)
		cat[x.Point] = x.Category
	}
	if len(m) != 7 {
		t.Fatalf("montaggi: %v", points)
	}
	if cat["/"] != "disk" || cat["/run/media/guido/Chiavetta Blu"] != "removable" || cat["/mnt/dati"] != "network" ||
		cat["/home/guido/remoto"] != "network" || cat["/tmp"] != "memory" || cat["/run/media/guido/Café"] != "removable" {
		t.Fatalf("categorie: %v", cat)
	}
	if _, c := cat["/run/lock"]; c {
		t.Fatal("tmpfs di sistema mostrato")
	}
	if m[0].Category != "disk" || m[len(m)-1].Category != "memory" {
		t.Fatalf("ordine: %v", points)
	}
	for _, x := range m {
		if x.Point == "/run/media/guido/Chiavetta Blu" && !x.ReadOnly {
			t.Fatal("sola lettura persa")
		}
	}
}

func TestInvalidDevice(t *testing.T) {
	if _, err := MountDevice("sdb1; rm -rf /"); err == nil {
		t.Fatal("dispositivo non valido accettato")
	}
	if UnmountDevice("../x") == nil || EjectDisk(Overview{}, "x") == nil || ActivateVG("vg; rm", true) == nil {
		t.Fatal("dispositivo non valido accettato")
	}
}

// due dischi, il gruppo dati su entrambi (LV "archivio" a cavallo), un thin
// pool con un volume sottile e un LUKS dentro un LV
const lsblkLVM = `{"blockdevices": [
 {"name":"sda","path":"/dev/sda","type":"disk","size":1000,"children":[
   {"name":"sda1","path":"/dev/sda1","type":"part","size":100,"fstype":"vfat","mountpoints":["/boot"]},
   {"name":"sda2","path":"/dev/sda2","type":"part","size":900,"fstype":"LVM2_member","children":[
     {"name":"dati-archivio","path":"/dev/mapper/dati-archivio","type":"lvm","size":600,"fstype":"xfs","mountpoints":["/srv/archivio"]},
     {"name":"dati-segreti","path":"/dev/mapper/dati-segreti","type":"lvm","size":100,"fstype":"crypto_LUKS","children":[
       {"name":"segreti","path":"/dev/mapper/segreti","type":"crypt","size":98,"fstype":"ext4","mountpoints":["/srv/segreti"]}]},
     {"name":"dati-pool_tmeta","path":"/dev/mapper/dati-pool_tmeta","type":"lvm","size":4,"children":[
       {"name":"dati-pool-tpool","path":"/dev/mapper/dati-pool-tpool","type":"lvm","size":100,"children":[
         {"name":"dati-pool","path":"/dev/mapper/dati-pool","type":"lvm","size":100},
         {"name":"dati-vm--01","path":"/dev/mapper/dati-vm--01","type":"lvm","size":300}]}]}
   ]}]},
 {"name":"sdb","path":"/dev/sdb","type":"disk","size":500,"children":[
   {"name":"sdb1","path":"/dev/sdb1","type":"part","size":500,"fstype":"LVM2_member","children":[
     {"name":"dati-archivio","path":"/dev/mapper/dati-archivio","type":"lvm","size":600,"fstype":"xfs","mountpoints":["/srv/archivio"]},
     {"name":"dati-pool_tdata","path":"/dev/mapper/dati-pool_tdata","type":"lvm","size":100,"children":[
       {"name":"dati-pool-tpool","path":"/dev/mapper/dati-pool-tpool","type":"lvm","size":100,"children":[
         {"name":"dati-pool","path":"/dev/mapper/dati-pool","type":"lvm","size":100},
         {"name":"dati-vm--01","path":"/dev/mapper/dati-vm--01","type":"lvm","size":300}]}]}
   ]}]},
 {"name":"sdc","path":"/dev/sdc","type":"disk","size":200,"fstype":"LVM2_member"}
]}`

func TestLVM(t *testing.T) {
	d, g, err := ParseLsblkLVM([]byte(lsblkLVM), nil, nil)
	if err != nil {
		t.Fatal(err)
	}
	if len(d) != 3 || len(d[0].Parts) != 2 || d[0].Parts[1].Group != "dati" || d[1].Parts[0].Group != "dati" {
		t.Fatalf("dischi: %+v", d)
	}
	// sdc: PV senza LV attivi, gruppo sconosciuto
	if d[2].Group != "" || len(d[2].Parts) != 0 {
		t.Fatalf("PV inattivo: %+v", d[2])
	}
	if len(g) != 1 || g[0].Name != "dati" || len(g[0].PVs) != 2 || g[0].Size != 1400 {
		t.Fatalf("gruppi: %+v", g)
	}
	nomi := []string{}
	for _, lv := range g[0].LVs {
		nomi = append(nomi, lv.Name)
	}
	// una volta sola l'LV a cavallo, niente strati interni, "--" → "-"
	if strings.Join(nomi, ",") != "archivio,pool,segreti,vm-01" {
		t.Fatalf("LV: %v", nomi)
	}
	for _, lv := range g[0].LVs {
		if lv.Name == "segreti" && (len(lv.Parts) != 1 || lv.Parts[0].Mounts[0] != "/srv/segreti" || lv.Parts[0].Level != 1) {
			t.Fatalf("LUKS nell'LV: %+v", lv)
		}
	}
	// allocato: archivio, segreti, tmeta e tdata (i diretti dei PV, una volta)
	if g[0].Used != 600+100+4+100 || g[0].Free != 1400-804 || g[0].Exact {
		t.Fatalf("spazio: %+v", g[0])
	}
}

func TestLVMFromName(t *testing.T) {
	cases := map[string]LVMInfo{
		"vg0-root":      {VG: "vg0", LV: "root"},
		"my--vg-lv--a":  {VG: "my-vg", LV: "lv-a"},
		"vg-pool_tdata": {VG: "vg", LV: "pool_tdata", Layer: "tdata"},
		"vg-snap-cow":   {VG: "vg", LV: "snap", Layer: "cow"},
		"senzatrattino": {},
	}
	for n, want := range cases {
		if got := lvmFromName(n); got != want {
			t.Errorf("%s: %+v, atteso %+v", n, got, want)
		}
	}
}
