package monarch

import (
	"context"
	"errors"
	"math"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"corewm/internal/remoto"
)

// un ssh finto: esegue qui l'ultimo argomento, come farebbe sshd
func finto(t *testing.T, corpo string) *remoto.Host {
	t.Helper()
	p := filepath.Join(t.TempDir(), "ssh")
	if err := os.WriteFile(p, []byte("#!/bin/sh\n"+corpo), 0o755); err != nil {
		t.Fatal(err)
	}
	return remoto.Con("prova", []string{p, "utente@prova"})
}

const esegui = `for a; do :; done; exec sh -c "$a"`

func TestSysRemoto(t *testing.T) {
	if _, err := os.Stat("/proc/stat"); err != nil {
		t.Skip("niente /proc")
	}
	h := finto(t, esegui)
	basta := errors.New("basta")
	var l []Snapshot
	err := SysRemoto(context.Background(), h, 1, true, func(s Snapshot) error {
		l = append(l, s)
		if len(l) == 3 {
			return basta
		}
		return nil
	})
	if err != basta {
		t.Fatal(err)
	}
	r := NewReader("")
	loc := r.Read(context.Background(), true)
	s := l[2]
	nome, _ := os.Hostname()
	if s.Host != nome || s.Kernel != loc.Kernel || s.Memory.Total != loc.Memory.Total || len(s.CPU.Cores) != len(loc.CPU.Cores) || s.CPU.Model != loc.CPU.Model {
		t.Errorf("macchina diversa: %+v %+v", s.CPU, loc.CPU)
	}
	if math.Abs(float64(s.ProcsTotal-loc.ProcsTotal)) > 12 || len(s.Net) != len(loc.Net) || len(s.Disks) != len(loc.Disks) {
		t.Errorf("processi %d e %d, rete %d e %d, dischi %d e %d", s.ProcsTotal, loc.ProcsTotal, len(s.Net), len(loc.Net), len(s.Disks), len(loc.Disks))
	}
	per := map[int]Proc{}
	for _, p := range loc.Procs {
		per[p.PID] = p
	}
	uguali := 0
	for _, p := range s.Procs {
		q, ok := per[p.PID]
		if !ok || q.Cmd == "" {
			continue
		}
		if p.Cmd != q.Cmd || p.User != q.User || p.Unit != q.Unit || p.Start != q.Start || p.Name != q.Name {
			t.Errorf("processo diverso: %+v\n%+v", p, q)
		} else {
			uguali++
		}
	}
	if uguali == 0 {
		t.Error("nessun processo confrontato")
	}
	for _, f := range loc.Fs {
		trovato := false
		for _, g := range s.Fs {
			if g.Mount == f.Mount {
				trovato = g.Total/1024 == f.Total/1024 && g.Dev == f.Dev && g.Type == f.Type && math.Abs(float64(g.Used)-float64(f.Used)) < 1<<30
			}
		}
		if !trovato {
			t.Errorf("file system: %+v fra %+v", f, s.Fs)
		}
	}
	if s.Time < l[0].Time {
		t.Error("tempo")
	}
}

func TestSysRemotoErrori(t *testing.T) {
	niente := func(Snapshot) error { return nil }
	err := SysRemoto(context.Background(), finto(t, `echo "Permission denied (publickey)." >&2; exit 255`), 1, false, niente)
	if err == nil || !strings.Contains(err.Error(), "Permission denied") {
		t.Errorf("errore di ssh: %v", err)
	}
	// un host senza /proc
	err = SysRemoto(context.Background(), finto(t, `exit 0`), 1, false, niente)
	if err == nil {
		t.Error("nessun dato: niente errore")
	}
	// righe rotte e un giro a metà non fanno danni
	if err := (&Reader{f: nuovoLontano("x")}).Segui(context.Background(), strings.NewReader("@\n@H\n@B\n/proc\n:\n/x:\n@E 1\n@B 1\n@D a\n@L\n/proc/stat:cpu 1 2\n/proc/7/stat:7 (a) S\n@E\n@B 0\n/proc/uptime:"), true, niente); err != nil {
		t.Error(err)
	}
}

func TestSensoriRemoti(t *testing.T) {
	r := &Reader{f: nuovoLontano("x")}
	var s Snapshot
	in := "@H 100 4096 nodo\n/sys/class/hwmon/hwmon2/name:coretemp\n/sys/class/hwmon/hwmon2/temp2_label:Core 0\n/sys/class/hwmon/hwmon2/temp2_crit:100000\n" +
		"@L /sys/class/hwmon/hwmon2/device /sys/devices/platform/coretemp.1\n" +
		"@B 1\n/proc/uptime:100.0 5\n/sys/class/hwmon/hwmon2/temp2_input:42000\n/proc/diskstats:   8       0 sda 1 0 10 0 1 0 20 0 0 5 0 0 0 0\n@P /sys/block/sda\n" +
		"/proc/mounts:/dev/sda1 /mnt/con\\040spazio ext4 rw 0 0\n@D /dev/sda1 1000 250 750 25% /mnt/con spazio\n@E\n" +
		"@B 0\n/proc/uptime:102.0 5\n/sys/class/hwmon/hwmon2/temp2_input:43000\n/proc/diskstats:   8       0 sda 1 0 30 0 1 0 20 0 0 5 0 0 0 0\n@E\n"
	if err := r.Segui(context.Background(), strings.NewReader(in), false, func(x Snapshot) error { s = x; return nil }); err != nil {
		t.Fatal(err)
	}
	if len(s.Sensors) != 1 || s.Sensors[0].Value != 43 || s.Sensors[0].Crit != 100 || s.Sensors[0].Chip != "coretemp package 1" {
		t.Errorf("sensori: %+v", s.Sensors)
	}
	if len(s.Disks) != 1 || s.Disks[0].ReadRate != 5120 {
		t.Errorf("dischi: %+v", s.Disks)
	}
	if len(s.Fs) != 1 || s.Fs[0].Mount != "/mnt/con spazio" || s.Fs[0].Used != 250*1024 {
		t.Errorf("file system: %+v", s.Fs)
	}
}
