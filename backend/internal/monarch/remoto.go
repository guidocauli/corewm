// remoto.go — Monarch, Guido Cauli <guido.cauli@gmail.com>
//
// Lo stato di un host via ssh, senza installarci niente: uno script di shell
// manda a ogni giro i file di /proc e /sys che servono, e qui li legge lo
// stesso Reader della macchina locale.
//
// Il lavoro sull'host è poco: quattro processi per giro (grep legge tutti i
// file insieme), e ciò che cambia piano (righe di comando, utenti, servizi,
// spazio dei file system) parte un giro ogni quattro. Lo script finisce da
// sé quando la connessione si chiude: la scrittura fallisce.

package monarch

import (
	"bufio"
	"bytes"
	"context"
	"errors"
	"io"
	"path"
	"sort"
	"strconv"
	"strings"
	"time"

	"corewm/internal/i18n"
	"corewm/internal/remoto"
)

// Righe: "@B 1" comincia un giro (1: anche i dati lenti), "@E" lo chiude,
// "@H" dati fissi, "@U uid nome", "@D" spazio (df), "@P percorso" c'è,
// "@L percorso destinazione", "@N" nvidia-smi; le altre sono di grep,
// "/percorso:riga".
const scriptSys = `LC_ALL=C; export LC_ALL
[ -r /proc/stat ] || { echo "/proc not available: Linux only" >&2; exit 3; }
grep -a '' /dev/null 2>/dev/null; [ $? = 2 ] && a= || a=a
f="grep -s${a}H"
echo "@H $(getconf CLK_TCK 2>/dev/null || echo 100) $(getconf PAGESIZE 2>/dev/null || echo 4096) $(uname -n)"
$f '' /proc/sys/kernel/osrelease /sys/devices/cpu_atom/cpus /sys/devices/system/cpu/cpu[0-9]*/topology/physical_package_id \
  /sys/devices/system/cpu/cpu[0-9]*/topology/core_id /sys/class/hwmon/hwmon*/name /sys/class/hwmon/hwmon*/*_label \
  /sys/class/hwmon/hwmon*/*_max /sys/class/hwmon/hwmon*/*_crit /sys/class/power_supply/*/type
for d in /sys/class/hwmon/hwmon*; do [ -e "$d/device" ] && echo "@L $d/device $(readlink -f "$d/device" 2>/dev/null)"; done
command -v nvidia-smi >/dev/null 2>&1 && nv=1 || nv=
t=; command -v timeout >/dev/null 2>&1 && t="timeout 5"
n=0
while :; do
  [ $((n % 4)) = 0 ] && l=1 || l=0
  echo "@B $l" || exit 0
  $f '' /proc/uptime /proc/stat /proc/loadavg /proc/meminfo /proc/net/dev /proc/diskstats \
    /proc/[0-9]*/stat /proc/[0-9]*/statm /sys/class/hwmon/hwmon*/*_input /sys/class/net/*/operstate \
    /sys/class/drm/card[0-9]*/device/gpu_busy_percent /sys/class/drm/card[0-9]*/device/mem_info_vram_used /sys/class/drm/card[0-9]*/device/mem_info_vram_total
  if [ $l = 1 ]; then
    $f '' /proc/mounts /proc/[0-9]*/cmdline /proc/[0-9]*/cgroup /sys/class/power_supply/*/capacity /sys/class/power_supply/*/status /sys/class/power_supply/*/power_now
    $f '^Uid:' /proc/[0-9]*/status
    $f -E '^(model name|cpu MHz)' /proc/cpuinfo
    for d in /sys/block/*; do echo "@P $d"; done
    stat -c '@U %u %U' /proc/[0-9]* 2>/dev/null | sort -u
    { $t df -Pkl 2>/dev/null || $t df -Pk 2>/dev/null; } | sed 's/^/@D /'
    [ -n "$nv" ] && $t nvidia-smi --query-gpu=name,utilization.gpu,memory.used,memory.total,temperature.gpu --format=csv,noheader,nounits 2>/dev/null | sed 's/^/@N /'
  fi
  echo "@E" || exit 0
  n=$((n + 1))
  sleep "$1" || exit 0
done`

// lontano: la fonte dei file mandati da un host.
type lontano struct {
	nome   string
	clk    float64
	pagina uint64
	uptime float64
	nvidia []byte

	fissi  map[string][]byte
	lenti  map[string][]byte
	svelti map[string][]byte
	utenti map[string]string
	df     map[string][2]uint64
	dest   map[string]string
	albero map[string][]string // cartella → nomi, del giro corrente
}

func nuovoLontano(nome string) *lontano {
	return &lontano{nome: nome, clk: 100, pagina: 4096, fissi: map[string][]byte{}, lenti: map[string][]byte{},
		svelti: map[string][]byte{}, utenti: map[string]string{}, df: map[string][2]uint64{}, dest: map[string]string{}}
}

func (l *lontano) leggi(p string) []byte {
	for _, m := range []map[string][]byte{l.svelti, l.lenti, l.fissi} {
		if b, ok := m[p]; ok {
			return b
		}
	}
	return nil
}

func (l *lontano) esiste(p string) bool {
	d, n := path.Split(p)
	i := l.albero[path.Clean(d)]
	k := sort.SearchStrings(i, n)
	return k < len(i) && i[k] == n
}

func (l *lontano) destinazione(p string) string { return l.dest[p] }

func (l *lontano) spazio(m string) (uint64, uint64, bool) {
	x, ok := l.df[m]
	return x[0], x[1], ok
}

func (l *lontano) utente(uid string) string {
	if n := l.utenti[uid]; n != "" && n != "UNKNOWN" {
		return n
	}
	return uid
}

// glob come filepath.Glob, un pezzo del percorso alla volta
func (l *lontano) glob(modello string) []string {
	base := []string{"."}
	for _, m := range strings.Split(modello, "/") {
		var dopo []string
		for _, b := range base {
			for _, n := range l.albero[b] {
				if ok, _ := path.Match(m, n); ok {
					dopo = append(dopo, path.Join(b, n))
				}
			}
		}
		base = dopo
	}
	return base
}

// l'albero delle cartelle dai percorsi dei file
func (l *lontano) indice() {
	nomi := map[string]map[string]bool{}
	metti := func(p string) {
		for p != "." && p != "" {
			d, n := path.Split(p)
			d = path.Clean(d)
			if d == "" {
				d = "."
			}
			if nomi[d] == nil {
				nomi[d] = map[string]bool{}
			}
			if nomi[d][n] {
				return // con tutte le cartelle sopra
			}
			nomi[d][n] = true
			p = d
		}
	}
	for _, m := range []map[string][]byte{l.svelti, l.lenti, l.fissi} {
		for p := range m {
			metti(p)
		}
	}
	l.albero = make(map[string][]string, len(nomi))
	for d, s := range nomi {
		v := make([]string, 0, len(s))
		for n := range s {
			v = append(v, n)
		}
		sort.Strings(v)
		l.albero[d] = v
	}
}

// aggiunge una riga di grep a un gruppo di file
func aggiungi(m map[string][]byte, riga []byte) {
	i := bytes.IndexByte(riga, ':')
	if i < 2 || riga[0] != '/' {
		return
	}
	p := string(riga[1:i])
	if b, ok := m[p]; ok {
		m[p] = append(append(b, '\n'), riga[i+1:]...)
	} else {
		m[p] = append([]byte(nil), riga[i+1:]...)
	}
}

// Segui legge i giri dello script da in e chiama letto a ognuno, finché
// l'ingresso finisce o letto restituisce un errore.
func (r *Reader) Segui(ctx context.Context, in io.Reader, conProcessi bool, letto func(Snapshot) error) error {
	l := r.f.(*lontano)
	sc := bufio.NewReaderSize(in, 1<<16)
	dentro, lento := false, false
	var svelti, lenti map[string][]byte
	df, nv := map[string][2]uint64{}, []byte(nil)
	for {
		riga, err := sc.ReadBytes('\n')
		if len(riga) > 0 && riga[len(riga)-1] == '\n' {
			riga = riga[:len(riga)-1]
			switch {
			case len(riga) > 1 && riga[0] == '@':
				f := strings.Fields(string(riga))
				switch f[0] {
				case "@H":
					if len(f) >= 4 {
						if c := fnum(f[1]); c > 0 {
							l.clk = c
						}
						if z := num(f[2]); z > 0 {
							l.pagina = z
						}
						l.nome = f[3]
					}
				case "@B":
					dentro, lento = true, len(f) > 1 && f[1] == "1"
					svelti, lenti = map[string][]byte{}, map[string][]byte{}
					df, nv = map[string][2]uint64{}, nil
				case "@L":
					if len(f) == 3 {
						l.dest[f[1][1:]] = path.Base(f[2])
					}
				case "@P":
					if len(f) == 2 && !strings.HasSuffix(f[1], "*") {
						lenti[f[1][1:]] = nil
					}
				case "@U":
					if len(f) == 3 {
						l.utenti[f[1]] = f[2]
					}
				case "@N":
					nv = append(append(nv, riga[3:]...), '\n')
				case "@D":
					// device blocchi usati liberi % mount (con spazi)
					if len(f) >= 7 {
						if t := num(f[2]) * 1024; t > 0 {
							x := string(riga)
							i := strings.Index(x, f[5])
							m := strings.TrimSpace(x[i+len(f[5]):])
							df[m] = [2]uint64{t, t - min(t, num(f[3])*1024)}
						}
					}
				case "@E":
					if !dentro {
						continue
					}
					dentro = false
					l.svelti = svelti
					if lento {
						l.lenti, l.df, l.nvidia = lenti, df, nv
					} else {
						// i processi finiti intanto
						for p := range l.lenti {
							if s := strings.SplitN(p, "/", 3); len(s) == 3 && s[0] == "proc" && s[1][0] <= '9' {
								if _, c := svelti["proc/"+s[1]+"/stat"]; !c {
									delete(l.lenti, p)
								}
							}
						}
					}
					l.indice()
					if err := letto(r.Read(ctx, conProcessi)); err != nil {
						return err
					}
				}
			case !dentro:
				aggiungi(l.fissi, riga)
			case lento && lentoDi(riga):
				aggiungi(lenti, riga)
			default:
				aggiungi(svelti, riga)
			}
		}
		if err != nil {
			if err == io.EOF {
				return nil
			}
			return err
		}
	}
}

// i file che lo script manda solo nei giri lenti
func lentoDi(riga []byte) bool {
	p, _, _ := bytes.Cut(riga, []byte{':'})
	for _, f := range []string{"/cmdline", "/cgroup", "/status", "/proc/mounts", "/proc/cpuinfo", "/capacity", "/power_now"} {
		if bytes.HasSuffix(p, []byte(f)) {
			return true
		}
	}
	return false
}

// SysRemoto segue lo stato di un host ogni tanti secondi.
func SysRemoto(ctx context.Context, h *remoto.Host, ogni float64, conProcessi bool, letto func(Snapshot) error) error {
	if ogni < 1 {
		ogni = 1
	}
	ctx, ferma := context.WithCancel(ctx)
	defer ferma()
	c := h.Comando(ctx, "sh", "-c", scriptSys, "sh", strconv.Itoa(int(ogni+0.5)))
	var e bytes.Buffer
	c.Stderr = &e
	out, err := c.StdoutPipe()
	if err != nil {
		return err
	}
	if err := c.Start(); err != nil {
		return err
	}
	// un host che non manda più niente (rete caduta): ssh se ne accorge da
	// sé con ServerAliveInterval, ma non oltre questo tempo
	attesa := time.Duration(ogni*4+40) * time.Second
	guardia := time.AfterFunc(attesa, ferma)
	r := &Reader{f: nuovoLontano(h.Nome)}
	giri := 0
	errL := r.Segui(ctx, out, conProcessi, func(s Snapshot) error {
		guardia.Reset(attesa)
		giri++
		return letto(s)
	})
	guardia.Stop()
	scaduto := ctx.Err() != nil
	ferma()
	err = c.Wait()
	switch {
	case errL != nil:
		return errL
	case scaduto:
		return i18n.Errorf("%s does not reply", h.Nome)
	case e.Len() > 0 && remoto.Errore(err, e.String()) != nil:
		return remoto.Errore(err, e.String())
	case giri == 0 && err != nil:
		return err
	case giri == 0:
		return errors.New(i18n.Msg("no data from the host"))
	}
	return i18n.Errorf("connection to %s closed", h.Nome)
}
