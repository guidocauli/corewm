// Core:File — Guido Cauli <guido.cauli@gmail.com>
package fm

import "testing"

const lsblkProva = `{"blockdevices": [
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

func TestLeggiLsblk(t *testing.T) {
	d, err := LeggiLsblk([]byte(lsblkProva), func(m string) (uint64, uint64) { return 10, 100 })
	if err != nil {
		t.Fatal(err)
	}
	if len(d) != 2 {
		t.Fatalf("dischi: %+v", d)
	}
	n := d[0]
	if n.Modello != "Samsung SSD 980" || len(n.Parti) != 3 || n.Parti[2].Livello != 2 || n.Parti[2].Montaggi[1] != "/home" || n.Parti[0].Totale != 100 {
		t.Fatalf("nvme: %+v", n)
	}
	u := d[1]
	// lsblk vecchio: numeri come testo, mountpoint al singolare, senza path
	if !u.Rimovibile || u.Percorso != "/dev/sdb" || u.Dimensione != 16008609792 || !u.Parti[0].Rimovibile || u.Parti[0].Montaggi[0] != "/run/media/guido/CHIAVETTA" {
		t.Fatalf("usb: %+v", u)
	}
}

const mountinfoProva = `22 1 0:21 / /proc rw,nosuid - proc proc rw
25 1 254:0 / / rw,relatime - ext4 /dev/mapper/root rw
26 25 259:1 / /boot rw - vfat /dev/nvme0n1p1 rw
27 25 0:30 / /tmp rw - tmpfs tmpfs rw
28 25 0:31 / /run/lock rw - tmpfs tmpfs rw
29 25 8:17 / /run/media/guido/Chiavetta\040Blu ro - exfat /dev/sdb1 ro
30 25 0:40 / /mnt/dati rw - nfs4 nas:/dati rw
31 25 0:41 / /home/guido/remoto rw - fuse.sshfs pve-01:/ rw
32 25 7:0 / /snap/core/1 ro - squashfs /dev/loop0 ro
33 25 0:50 / /run/media/guido/Caf\303\251 rw - vfat /dev/sdc1 rw`

func TestLeggiMountinfo(t *testing.T) {
	m := LeggiMountinfo(mountinfoProva, map[string]bool{"/dev/sdb1": true, "/dev/sdc1": true}, nil)
	punti := []string{}
	cat := map[string]string{}
	for _, x := range m {
		punti = append(punti, x.Punto)
		cat[x.Punto] = x.Categoria
	}
	if len(m) != 7 {
		t.Fatalf("montaggi: %v", punti)
	}
	if cat["/"] != "disco" || cat["/run/media/guido/Chiavetta Blu"] != "rimovibile" || cat["/mnt/dati"] != "rete" ||
		cat["/home/guido/remoto"] != "rete" || cat["/tmp"] != "memoria" || cat["/run/media/guido/Café"] != "rimovibile" {
		t.Fatalf("categorie: %v", cat)
	}
	if _, c := cat["/run/lock"]; c {
		t.Fatal("tmpfs di sistema mostrato")
	}
	if m[0].Categoria != "disco" || m[len(m)-1].Categoria != "memoria" {
		t.Fatalf("ordine: %v", punti)
	}
	for _, x := range m {
		if x.Punto == "/run/media/guido/Chiavetta Blu" && !x.SolaLettura {
			t.Fatal("sola lettura persa")
		}
	}
}

func TestDispositivoNonValido(t *testing.T) {
	if _, err := MontaDispositivo("sdb1; rm -rf /"); err == nil {
		t.Fatal("dispositivo non valido accettato")
	}
	if SmontaDispositivo("../x") == nil || Espelli("x", nil) == nil {
		t.Fatal("dispositivo non valido accettato")
	}
}
