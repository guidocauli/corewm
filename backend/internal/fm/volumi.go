// volumi.go — Guido Cauli <guido.cauli@gmail.com>
//
// I volumi per la barra: dischi montati, rimovibili (anche da montare) e di
// rete, compresi i montaggi salvati ancora da collegare. Niente file system
// di servizio, contenitori e montaggi "bind".

package fm

import (
	"os"
	"path/filepath"
	"sort"
	"strings"

	"corewm/internal/i18n"
)

// Volume è una voce dell'elenco.
type Volume struct {
	Tipo    string `json:"kind"` // disk, removable, network
	Nome    string `json:"name"`
	Dettagl string `json:"detail"`           // dispositivo o indirizzo
	FS      string `json:"fs"`               // ext4, cifs, sftp…
	Punto   string `json:"point"`            // "" = non montato
	Disp    string `json:"device,omitempty"` // da montare e smontare con udisks
	Disco   string `json:"disk,omitempty"`   // da espellere
	Salvato string `json:"saved,omitempty"`  // nome del montaggio salvato
	Auto    string `json:"auto,omitempty"`
	Chiedi  bool   `json:"ask_password,omitempty"`
	Montato bool   `json:"mounted"`
	Pronto  bool   `json:"ready,omitempty"`  // si monta da sé al primo accesso
	Fallito bool   `json:"failed,omitempty"` // l'ultimo tentativo non è riuscito
	Sistema bool   `json:"system,omitempty"` // radice, /boot, /home…: non si smonta da qui
	Sola    bool   `json:"read_only,omitempty"`
	Usato   uint64 `json:"used"`
	Totale  uint64 `json:"total"`
	Muto    bool   `json:"stuck,omitempty"` // montato, ma il server non risponde
}

// Montaggi salvati, con il loro stato (per corewmctl e la barra)
func Montaggi(file string) ([]map[string]any, error) {
	l, err := conTelefoni(file)
	if err != nil {
		return nil, err
	}
	var roots []string
	for _, m := range l {
		if m.gvfs() {
			roots = gvfsMounts()
			break
		}
	}
	r := []map[string]any{}
	for _, m := range l {
		v := m.Mappa()
		v["mounted"], _ = m.Mounted(roots)
		r = append(r, v)
	}
	return r, nil
}

// TrovaMontaggio salvato, per nome
func TrovaMontaggio(file, nome string) (NetMount, error) {
	l, err := conTelefoni(file)
	if err != nil {
		return NetMount{}, err
	}
	for _, m := range l {
		if m.Name == nome {
			return m, nil
		}
	}
	return NetMount{}, i18n.Errorf("unknown mount: %s", nome)
}

// Scollega smonta e, se era "solo per ora", lo toglie dall'elenco.
func (m NetMount) Scollega(file string) error {
	p := ""
	if m.gvfs() {
		p, _ = localPath(m.URI())
	} else {
		_, p = m.Mounted(nil)
	}
	if err := m.DoUnmount(); err != nil {
		return ConChiLoUsa(p, err)
	}
	if m.Temporary {
		l, err := LoadMounts(file)
		if err != nil {
			return err
		}
		out := l[:0:0]
		for _, x := range l {
			if x.Name != m.Name {
				out = append(out, x)
			}
		}
		return SaveMounts(file, out)
	}
	return nil
}

// SmontaVolume smonta un dispositivo; se è occupato dice da chi.
func SmontaVolume(dev string) error {
	err := UnmountDevice(dev)
	if err == nil {
		return nil
	}
	b, _ := os.ReadFile("/proc/self/mounts")
	for _, r := range strings.Split(string(b), "\n") {
		if c := strings.Fields(r); len(c) > 2 && c[0] == dev {
			return ConChiLoUsa(decode(strings.ReplaceAll(c[1], `\040`, " ")), err)
		}
	}
	return err
}

func diSistema(p string) bool {
	switch p {
	case "/", "/home", "/usr", "/var", "/opt", "/root", "/srv", "/efi", "/nix", "/gnu":
		return true
	}
	return strings.HasPrefix(p, "/boot") || strings.HasPrefix(p, "/var/") || strings.HasPrefix(p, "/usr/") || strings.HasPrefix(p, "/nix/")
}

// Volumi raccoglie l'elenco.
func Volumi(file string) ([]Volume, error) {
	d, err := Disks()
	if err != nil {
		return nil, err
	}
	l := []Volume{}
	visti := map[string]bool{}
	// i rimovibili, montati o no
	rim := map[string]bool{}
	for _, x := range RemovablesFrom(d.Disks) {
		rim[x.Path] = true
		v := Volume{Tipo: "removable", Nome: x.Name, Dettagl: x.Path, FS: x.FS, Punto: x.Mount, Disp: x.Path, Disco: x.Disk, Montato: x.Mount != ""}
		if x.Mount != "" {
			visti[x.Mount] = true
			v.Totale, _, v.Usato = statfs(x.Mount)
		}
		l = append(l, v)
	}
	// i montaggi salvati
	// e i telefoni abbinati
	salvati, err := conTelefoni(file)
	if err != nil {
		return nil, err
	}
	var radici []string
	for _, m := range salvati {
		if m.gvfs() {
			radici = gvfsMounts()
			break
		}
	}
	var connessi map[string]bool
	for _, m := range salvati {
		su, p := m.Mounted(radici)
		if m.Type == "phone" {
			if connessi == nil {
				connessi = telefoniConnessi()
			}
			// nella barra solo i telefoni a portata; in Core:File tutti
			if !su && !connessi[m.Address] {
				continue
			}
		}
		v := Volume{Tipo: "network", Nome: m.Name, Dettagl: m.Address, FS: m.Type, Salvato: m.Name, Auto: m.Auto, Chiedi: m.AskPassword && !m.SavePassword, Montato: su}
		if s := strings.Trim(m.Path, "/"); s != "" {
			v.Dettagl += "/" + s
		}
		if m.Type == "phone" {
			v.Dettagl = "Bluetooth"
		}
		if m.Sistema() {
			s := m.statoSistema()
			v.Pronto, v.Fallito = s.Pronto && !su, s.Fallito && !su
		}
		if su {
			if m.gvfs() {
				p, _ = localPath(m.URI())
			}
			v.Punto = p
			if p != "" {
				visti[p] = true
				v.Totale, _, v.Usato = statfs(p)
				// GVfs può non sapere lo spazio, e un telefono che sta copiando
				// risponde tardi: non sono server muti
				v.Muto = v.Totale == 0 && !m.gvfs() && m.Type != "phone"
			}
		}
		l = append(l, v)
	}
	// gli altri montaggi; lo stesso dispositivo una volta sola (bind, subvolumi)
	dispositivi := map[string]bool{}
	sort.SliceStable(d.Mounts, func(i, j int) bool { return len(d.Mounts[i].Point) < len(d.Mounts[j].Point) })
	for _, m := range d.Mounts {
		if visti[m.Point] || rim[m.Source] || m.Category == "memory" || m.Category == "other" && !networkFS(m.FS) || m.FS == "squashfs" {
			continue
		}
		if strings.HasPrefix(m.Point, "/var/lib/docker/") || strings.HasPrefix(m.Point, "/var/lib/containers/") || strings.HasPrefix(m.Point, "/var/lib/kubelet/") || strings.HasPrefix(m.Point, "/snap/") {
			continue
		}
		v := Volume{Tipo: "disk", Nome: filepath.Base(m.Point), Dettagl: m.Source, FS: m.FS, Punto: m.Point, Montato: true, Sistema: diSistema(m.Point),
			Sola: m.ReadOnly, Usato: m.Used, Totale: m.Total}
		if m.Category == "network" || networkFS(m.FS) {
			if visti["rete:"+m.Source] {
				continue
			}
			visti["rete:"+m.Source] = true
			v.Tipo = "network"
			v.Muto = m.Total == 0
		} else {
			if dispositivi[m.Source] {
				continue
			}
			dispositivi[m.Source] = true
			v.Disp = m.Source
		}
		if m.Point == "/" {
			v.Nome = "/"
		}
		l = append(l, v)
	}
	// partizioni e volumi logici dei dischi fissi non montati
	salta := map[string]bool{"": true, "swap": true, "crypto_LUKS": true, "LVM2_member": true, "linux_raid_member": true, "zfs_member": true, "BitLocker": true}
	libero := func(x Device, dentro []Device) {
		if salta[x.FS] || len(x.Mounts) > 0 || rim[x.Path] || dispositivi[x.Path] || x.Removable || len(dentro) > 0 {
			return
		}
		dispositivi[x.Path] = true
		n := x.Label
		if n == "" {
			n = x.Name
		}
		l = append(l, Volume{Tipo: "disk", Nome: n, Dettagl: x.Path, FS: x.FS, Disp: x.Path, Totale: x.Size})
	}
	for _, x := range d.Disks {
		if x.Removable || x.Kind == "loop" || x.Kind == "rom" {
			continue
		}
		libero(x.Device, x.Parts)
		for _, p := range x.Parts {
			libero(p, nil)
		}
	}
	for _, g := range d.Groups {
		for _, v := range g.LVs {
			libero(v.Device, v.Parts)
		}
	}
	ord := map[string]int{"removable": 0, "network": 1, "disk": 2}
	sort.SliceStable(l, func(i, j int) bool { return ord[l[i].Tipo] < ord[l[j].Tipo] })
	return l, nil
}
