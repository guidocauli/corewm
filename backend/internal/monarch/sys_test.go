// sys_test.go — Monarch, Guido Cauli <guido.cauli@gmail.com>

package monarch

import (
	"context"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
	"time"
)

func scrivi(t *testing.T, root, p, s string) {
	t.Helper()
	f := filepath.Join(root, p)
	os.MkdirAll(filepath.Dir(f), 0o755)
	if err := os.WriteFile(f, []byte(s), 0o644); err != nil {
		t.Fatal(err)
	}
}

func TestRead(t *testing.T) {
	root := t.TempDir()
	scrivi(t, root, "proc/stat", "cpu  100 0 100 800 0 0 0 0\ncpu0 50 0 50 400 0 0 0 0\ncpu1 50 0 50 400 0 0 0 0\n")
	scrivi(t, root, "proc/meminfo", "MemTotal: 1000 kB\nMemAvailable: 400 kB\nSwapTotal: 100 kB\nSwapFree: 50 kB\n")
	scrivi(t, root, "proc/net/dev", "Inter-|\n face |\n    lo: 1 0 0 0 0 0 0 0 1 0\n  eth0: 1000 0 0 0 0 0 0 0 2000 0\n")
	scrivi(t, root, "proc/42/stat", "42 (mio prog) S 1 0 0 0 0 0 0 0 0 0 100 50 0 0 20 5 3 0 1000 0 0")
	scrivi(t, root, "proc/42/statm", "10 2 0 0 0 0 0")
	scrivi(t, root, "proc/42/cmdline", "mio\x00--x\x00")
	scrivi(t, root, "proc/42/status", "Name:\tmio\nUid:\t0\t0\t0\t0\n")
	scrivi(t, root, "sys/class/hwmon/hwmon0/name", "k10temp\n")
	scrivi(t, root, "sys/class/hwmon/hwmon0/temp1_input", "45500\n")
	scrivi(t, root, "sys/class/hwmon/hwmon0/temp1_label", "Tctl\n")
	r := NewReader(root)
	r.Read(context.Background(), true)
	r.last = time.Now().Add(-time.Second)
	scrivi(t, root, "proc/stat", "cpu  150 0 150 900 0 0 0 0\ncpu0 100 0 50 400 0 0 0 0\ncpu1 50 0 100 500 0 0 0 0\n")
	scrivi(t, root, "proc/net/dev", "Inter-|\n face |\n  eth0: 3000 0 0 0 0 0 0 0 2500 0\n")
	scrivi(t, root, "proc/42/stat", "42 (mio prog) R 1 0 0 0 0 0 0 0 0 0 150 100 0 0 20 5 3 0 1000 0 0")
	s := r.Read(context.Background(), true)
	if int(s.CPU.Total) != 50 || len(s.CPU.Cores) != 2 || int(s.CPU.Cores[0]) != 100 || int(s.CPU.Cores[1]) != 33 {
		t.Fatalf("cpu %+v", s.CPU)
	}
	if s.Memory.Used != 600*1024 || s.Memory.SwapUsed != 50*1024 {
		t.Fatalf("memoria %+v", s.Memory)
	}
	if len(s.Net) != 1 || s.Net[0].RxRate < 1900 || s.Net[0].RxRate > 2100 {
		t.Fatalf("rete %+v", s.Net)
	}
	if len(s.Procs) != 1 || s.Procs[0].Name != "mio prog" || s.Procs[0].Cmd != "mio --x" || s.Procs[0].User != "root" ||
		s.Procs[0].CPU < 90 || s.Procs[0].Nice != 5 || s.Procs[0].Threads != 3 {
		t.Fatalf("processi %+v", s.Procs)
	}
	if len(s.Sensors) != 1 || s.Sensors[0].Value != 45.5 || s.Sensors[0].Label != "Tctl" {
		t.Fatalf("sensori %+v", s.Sensors)
	}
}

// coretemp su una CPU ibrida: core_id 0 e 4 (P, due CPU ciascuno) e 32, 33
// (E): nomi di seguito per tipo con le CPU logiche, package in testa,
// temp2 prima di temp10
func TestCoretempIbrida(t *testing.T) {
	root := t.TempDir()
	cpu := func(n, core int) {
		scrivi(t, root, filepath.Join("sys/devices/system/cpu", "cpu"+strconv.Itoa(n), "topology/core_id"), strconv.Itoa(core)+"\n")
		scrivi(t, root, filepath.Join("sys/devices/system/cpu", "cpu"+strconv.Itoa(n), "topology/physical_package_id"), "0\n")
	}
	cpu(0, 0)
	cpu(1, 0)
	cpu(2, 4)
	cpu(3, 4)
	cpu(4, 32)
	cpu(5, 33)
	scrivi(t, root, "sys/devices/cpu_atom/cpus", "4-5\n")
	h := "sys/class/hwmon/hwmon3/"
	scrivi(t, root, h+"name", "coretemp\n")
	for _, x := range []struct{ f, l string }{{"temp1", "Package id 0"}, {"temp2", "Core 0"}, {"temp6", "Core 4"}, {"temp10", "Core 32"}, {"temp11", "Core 33"}} {
		scrivi(t, root, h+x.f+"_input", "50000\n")
		scrivi(t, root, h+x.f+"_label", x.l+"\n")
	}
	r := NewReader(root)
	var nomi []string
	for _, s := range r.readSensors() {
		nomi = append(nomi, s.Label)
	}
	atteso := []string{"Package id 0", "P-core 0 · CPU 0-1", "P-core 1 · CPU 2-3", "E-core 0 · CPU 4", "E-core 1 · CPU 5"}
	if strings.Join(nomi, "|") != strings.Join(atteso, "|") {
		t.Fatalf("nomi %q", nomi)
	}
}
