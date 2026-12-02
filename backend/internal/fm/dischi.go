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
type Dispositivo struct {
	Nome        string   `json:"nome"`
	Percorso    string   `json:"percorso"`
	Tipo        string   `json:"tipo"` // disk, part, crypt, lvm, rom, loop…
	FS          string   `json:"fs"`
	Etichetta   string   `json:"etichetta"`
	Modello     string   `json:"modello"`
	Trasporto   string   `json:"trasporto"` // usb, sata, nvme, virtio…
	Dimensione  uint64   `json:"dimensione"`
	Rimovibile  bool     `json:"rimovibile"`
	SolaLettura bool     `json:"sola_lettura"`
	Montaggi    []string `json:"montaggi"`
	// spazio del file system (se montato)
	Usato  uint64 `json:"usato"`
	Totale uint64 `json:"totale"`
	// Livello: 0 il disco, 1 le partizioni, 2 LUKS/LVM dentro una partizione…
	Livello int `json:"livello"`
}

// Disco con le sue parti in ordine (albero appiattito, con Livello).
type Disco struct {
	Dispositivo
	Parti []Dispositivo `json:"parti"`
}

// Montaggio è un file system montato.
type Montaggio struct {
	Punto       string `json:"punto"`
	Sorgente    string `json:"sorgente"`
	FS          string `json:"fs"`
	Categoria   string `json:"categoria"` // disco, rimovibile, rete, memoria, altro
	Usato       uint64 `json:"usato"`
	Libero      uint64 `json:"libero"`
	Totale      uint64 `json:"totale"`
	SolaLettura bool   `json:"sola_lettura"`
}

// Panoramica di dischi e montaggi, con il totale dei file system dei dischi.
type Panoramica struct {
	Dischi   []Disco     `json:"dischi"`
	Montaggi []Montaggio `json:"montaggi"`
	Usato    uint64      `json:"usato"`
	Totale   uint64      `json:"totale"`
	Udisks   bool        `json:"udisks"`
}

// file system del kernel: non sono "dischi" e restano fuori dalla panoramica
var fsSistema = map[string]bool{
	"proc": true, "sysfs": true, "devtmpfs": true, "devpts": true, "cgroup": true, "cgroup2": true,
	"securityfs": true, "pstore": true, "bpf": true, "debugfs": true, "tracefs": true, "configfs": true,
	"fusectl": true, "hugetlbfs": true, "mqueue": true, "autofs": true, "binfmt_misc": true,
	"efivarfs": true, "nsfs": true, "rpc_pipefs": true, "selinuxfs": true, "ramfs": true,
	"fuse.gvfsd-fuse": true, "fuse.portal": true, "fuse.xdg-document-portal": true,
}

var fsRete = map[string]bool{
	"nfs": true, "nfs4": true, "cifs": true, "smb3": true, "smbfs": true, "fuse.sshfs": true, "9p": true,
	"fuse.rclone": true, "davfs": true, "fuse.davfs2": true, "afs": true, "ceph": true, "glusterfs": true,
	"fuse.glusterfs": true, "fuse.s3fs": true, "lustre": true, "gpfs": true,
}

// Categoria di un montaggio: rete, memoria, disco (o rimovibile), altro.
func Categoria(fs, sorgente string, rimovibili map[string]bool) string {
	switch {
	case fsRete[fs]:
		return "rete"
	case fs == "tmpfs":
		return "memoria"
	case strings.HasPrefix(sorgente, "/dev/") && !strings.HasPrefix(sorgente, "/dev/loop"):
		if rimovibili[sorgente] {
			return "rimovibile"
		}
		return "disco"
	}
	return "altro"
}

// lsblk -J: i campi cambiano tra le versioni (numeri o testo, mountpoint o
// mountpoints): si leggono in modo tollerante.
type voceLsblk map[string]any

func (v voceLsblk) testo(k string) string {
	switch x := v[k].(type) {
	case string:
		return x
	case float64:
		return strconv.FormatFloat(x, 'f', -1, 64)
	}
	return ""
}

func (v voceLsblk) numero(k string) uint64 {
	switch x := v[k].(type) {
	case float64:
		return uint64(x)
	case string:
		n, _ := strconv.ParseUint(strings.TrimSpace(x), 10, 64)
		return n
	}
	return 0
}

func (v voceLsblk) vero(k string) bool {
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

func (v voceLsblk) montaggi() []string {
	out := []string{}
	if l, ok := v["mountpoints"].([]any); ok {
		for _, m := range l {
			if s, ok := m.(string); ok && s != "" {
				out = append(out, s)
			}
		}
	} else if s := v.testo("mountpoint"); s != "" {
		out = append(out, s)
	}
	return out
}

func (v voceLsblk) figli() []voceLsblk {
	out := []voceLsblk{}
	if l, ok := v["children"].([]any); ok {
		for _, f := range l {
			if m, ok := f.(map[string]any); ok {
				out = append(out, voceLsblk(m))
			}
		}
	}
	return out
}

// LeggiLsblk interpreta l'uscita di lsblk -J -b -o … in dischi con le parti.
// Restano fuori zram, i loop non montati (o di snap) e i dischi vuoti.
func LeggiLsblk(dati []byte, spazio func(string) (uint64, uint64)) ([]Disco, error) {
	var d struct {
		Blockdevices []voceLsblk `json:"blockdevices"`
	}
	if err := json.Unmarshal(dati, &d); err != nil {
		return nil, err
	}
	var conv func(v voceLsblk, livello int, rim bool) Dispositivo
	conv = func(v voceLsblk, livello int, rim bool) Dispositivo {
		x := Dispositivo{
			Nome: v.testo("name"), Percorso: v.testo("path"), Tipo: v.testo("type"), FS: v.testo("fstype"),
			Etichetta: v.testo("label"), Modello: strings.TrimSpace(v.testo("model")), Trasporto: v.testo("tran"),
			Dimensione: v.numero("size"), Rimovibile: rim || v.vero("rm") || v.vero("hotplug"), SolaLettura: v.vero("ro"),
			Montaggi: v.montaggi(), Livello: livello,
		}
		if x.Percorso == "" && x.Nome != "" {
			x.Percorso = "/dev/" + x.Nome
		}
		if len(x.Montaggi) > 0 && spazio != nil {
			x.Usato, x.Totale = spazio(x.Montaggi[0])
		}
		return x
	}
	dischi := []Disco{}
	for _, v := range d.Blockdevices {
		tipo := v.testo("type")
		nome := v.testo("name")
		if strings.HasPrefix(nome, "zram") || v.numero("size") == 0 {
			continue
		}
		if tipo == "loop" {
			m := v.montaggi()
			if len(m) == 0 || strings.HasPrefix(m[0], "/snap/") {
				continue
			}
		}
		disco := Disco{Dispositivo: conv(v, 0, false), Parti: []Dispositivo{}}
		var giu func(l []voceLsblk, livello int)
		giu = func(l []voceLsblk, livello int) {
			for _, f := range l {
				disco.Parti = append(disco.Parti, conv(f, livello, disco.Rimovibile))
				giu(f.figli(), livello+1)
			}
		}
		giu(v.figli(), 1)
		dischi = append(dischi, disco)
	}
	return dischi, nil
}

// decodifica gli escape ottali di mountinfo (\040 = spazio…)
var ottale = regexp.MustCompile(`^\\[0-7]{3}$`)

func senzaOttali(s string) string {
	// byte per byte: i nomi in UTF-8 arrivano come più escape di seguito
	var b strings.Builder
	for i := 0; i < len(s); i++ {
		if s[i] == '\\' && i+4 <= len(s) && ottale.MatchString(s[i:i+4]) {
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
func LeggiMountinfo(dati string, rimovibili map[string]bool, spazio func(string) (uint64, uint64, uint64)) []Montaggio {
	out := []Montaggio{}
	visti := map[string]bool{}
	for _, r := range strings.Split(dati, "\n") {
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
		punto := senzaOttali(c[4])
		fs, sorgente := c[sep+1], senzaOttali(c[sep+2])
		if fsSistema[fs] || visti[punto] || strings.HasPrefix(punto, "/snap/") {
			continue
		}
		// tmpfs: solo quelli che si usano (/tmp, /dev/shm, la cartella dell'utente)
		if fs == "tmpfs" && punto != "/tmp" && punto != "/dev/shm" && !strings.HasPrefix(punto, "/run/user/") {
			continue
		}
		visti[punto] = true
		m := Montaggio{Punto: punto, Sorgente: sorgente, FS: fs, Categoria: Categoria(fs, sorgente, rimovibili)}
		for _, o := range strings.Split(c[5], ",") {
			if o == "ro" {
				m.SolaLettura = true
			}
		}
		if spazio != nil {
			m.Totale, m.Libero, m.Usato = spazio(punto)
		}
		out = append(out, m)
	}
	ordine := map[string]int{"disco": 0, "rimovibile": 1, "rete": 2, "memoria": 3, "altro": 4}
	sort.SliceStable(out, func(i, j int) bool {
		if ordine[out[i].Categoria] != ordine[out[j].Categoria] {
			return ordine[out[i].Categoria] < ordine[out[j].Categoria]
		}
		return out[i].Punto < out[j].Punto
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
	totale := st.Blocks * b
	return totale, st.Bavail * b, (st.Blocks - st.Bfree) * b
}

// Dischi raccoglie la panoramica di dischi, partizioni e montaggi.
func Dischi() (Panoramica, error) {
	p := Panoramica{Dischi: []Disco{}}
	_, err := exec.LookPath("udisksctl")
	p.Udisks = err == nil
	rimovibili := map[string]bool{}
	if out, err := exec.Command("lsblk", "-J", "-b", "-o",
		"NAME,PATH,TYPE,SIZE,FSTYPE,LABEL,MOUNTPOINTS,RM,HOTPLUG,MODEL,TRAN,RO").Output(); err == nil {
		p.Dischi, _ = LeggiLsblk(out, func(m string) (uint64, uint64) { t, _, u := statfs(m); return u, t })
	} else if out, err := exec.Command("lsblk", "-J", "-b", "-o",
		"NAME,TYPE,SIZE,FSTYPE,LABEL,MOUNTPOINT,RM,HOTPLUG,MODEL,TRAN,RO").Output(); err == nil {
		// lsblk vecchi: senza PATH e MOUNTPOINTS
		p.Dischi, _ = LeggiLsblk(out, func(m string) (uint64, uint64) { t, _, u := statfs(m); return u, t })
	}
	for _, d := range p.Dischi {
		for _, x := range d.Parti {
			if x.Rimovibile {
				rimovibili[x.Percorso] = true
			}
		}
		if d.Rimovibile {
			rimovibili[d.Percorso] = true
		}
	}
	b, err := os.ReadFile("/proc/self/mountinfo")
	if err != nil {
		return p, err
	}
	p.Montaggi = LeggiMountinfo(string(b), rimovibili, statfs)
	// totale dei file system su disco, una volta per dispositivo
	contati := map[string]bool{}
	for _, m := range p.Montaggi {
		if (m.Categoria == "disco" || m.Categoria == "rimovibile") && !contati[m.Sorgente] {
			contati[m.Sorgente] = true
			p.Usato += m.Usato
			p.Totale += m.Totale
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

var montatoIn = regexp.MustCompile(` at (.+?)\.?$`)

// MontaDispositivo monta un file system con udisks e dice dove.
func MontaDispositivo(dev string) (string, error) {
	if !strings.HasPrefix(dev, "/dev/") {
		return "", errors.New("dispositivo non valido: " + dev)
	}
	out, err := udisks("mount", "-b", dev)
	if err != nil {
		return "", err
	}
	if m := montatoIn.FindStringSubmatch(out); m != nil {
		return m[1], nil
	}
	return "", nil
}

// SmontaDispositivo smonta un file system con udisks.
func SmontaDispositivo(dev string) error {
	if !strings.HasPrefix(dev, "/dev/") {
		return errors.New("dispositivo non valido: " + dev)
	}
	_, err := udisks("unmount", "-b", dev)
	return err
}

// Espelli smonta le parti montate di un disco e lo spegne (chiavette, dischi USB).
func Espelli(disco string, parti []string) error {
	if !strings.HasPrefix(disco, "/dev/") {
		return errors.New("dispositivo non valido: " + disco)
	}
	for _, p := range parti {
		if err := SmontaDispositivo(p); err != nil {
			return err
		}
	}
	_, err := udisks("power-off", "-b", disco)
	return err
}
