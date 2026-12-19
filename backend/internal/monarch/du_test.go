// Monarch — Guido Cauli <guido.cauli@gmail.com>
package monarch

import (
	"context"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestDU(t *testing.T) {
	d := t.TempDir()
	scrivi := func(p string, n int) {
		os.MkdirAll(filepath.Dir(filepath.Join(d, p)), 0o755)
		os.WriteFile(filepath.Join(d, p), []byte(strings.Repeat("x", n)), 0o644)
	}
	scrivi("a/grande.bin", 2000000)
	scrivi("a/b/medio.bin", 50000)
	scrivi("a/b/c/piccolo.txt", 10)
	scrivi("solo.txt", 9000)
	for i := 0; i < 30; i++ {
		scrivi(filepath.Join("molte", "d"+string(rune('a'+i%26))+string(rune('a'+i/26)), "f.txt"), 100)
	}
	// un collegamento fisico: contato una volta
	os.Link(filepath.Join(d, "a/grande.bin"), filepath.Join(d, "copia.bin"))
	os.Symlink("a", filepath.Join(d, "collegamento"))
	os.Mkdir(filepath.Join(d, "chiusa"), 0o000)
	defer os.Chmod(filepath.Join(d, "chiusa"), 0o755)

	var du DU
	var giri int
	if err := du.Scan(context.Background(), d, func(DUProgress) { giri++ }); err != nil {
		t.Fatal(err)
	}
	l, err := du.List(d, 0)
	if err != nil {
		t.Fatal(err)
	}
	if n := l.Entries[0].Name; n != "a" && n != "copia.bin" {
		t.Fatalf("prima voce: %+v", l.Entries[0])
	}
	if l.Size < 2000000+50000+10+9000+3000 {
		t.Fatalf("misura: %d", l.Size)
	}
	var copia, a DUEntry
	for _, e := range l.Entries {
		switch e.Name {
		case "copia.bin":
			copia = e
		case "a":
			a = e
		case "collegamento":
			if !e.Link || e.Dir {
				t.Fatalf("collegamento: %+v", e)
			}
		}
	}
	if (copia.Usage == 0) == (a.Usage < 2000000) || l.Usage > 3000000 {
		t.Fatalf("collegamento fisico contato due volte: copia %d, a %d", copia.Usage, a.Usage)
	}
	if a.Items != 5 { // grande.bin, b, medio.bin, c, piccolo.txt
		t.Fatalf("voci di a: %d", a.Items)
	}
	if os.Geteuid() != 0 && !l.Error {
		t.Fatalf("la cartella chiusa doveva dare errore")
	}
	sub, err := du.List(filepath.Join(d, "a", "b"), 0)
	if err != nil || len(sub.Entries) != 2 || sub.Entries[0].Name != "medio.bin" {
		t.Fatalf("a/b: %+v %v", sub, err)
	}
	top, _ := du.Largest(d, 2)
	if len(top) != 2 || !strings.HasSuffix(top[1].Path, "medio.bin") {
		t.Fatalf("più grandi: %+v", top)
	}
	lim, _ := du.List(filepath.Join(d, "molte"), 10)
	if len(lim.Entries) != 10 || lim.More != 20 {
		t.Fatalf("limite: %d %d", len(lim.Entries), lim.More)
	}
	prima := l.Usage
	if err := du.Delete(filepath.Join(d, "a", "b")); err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(filepath.Join(d, "a", "b")); !os.IsNotExist(err) {
		t.Fatal("a/b non cancellata")
	}
	l2, _ := du.List(d, 0)
	if l2.Usage >= prima || l2.Items != l.Items-4 {
		t.Fatalf("dopo la cancellazione: %d→%d, %d→%d", prima, l2.Usage, l.Items, l2.Items)
	}
	if err := du.Delete(d); err == nil {
		t.Fatal("la radice non si cancella")
	}
	if _, err := du.List("/altro", 0); err != ErrNotScanned {
		t.Fatalf("fuori: %v", err)
	}
	// fermata
	ctx, stop := context.WithCancel(context.Background())
	stop()
	if err := du.Scan(ctx, d, nil); !IsCancelled(err) {
		t.Fatalf("fermata: %v", err)
	}
}

func TestUnitOf(t *testing.T) {
	casi := map[string][2]string{
		"0::/system.slice/sshd.service\n":                                           {"sshd.service", ""},
		"0::/user.slice/user-1000.slice/user@1000.service/app.slice/foot.service\n": {"foot.service", "u"},
		"0::/user.slice/user-1000.slice/session-2.scope\n":                          {"session-2.scope", ""},
		"0::/user.slice/user-1000.slice/user@1000.service/init.scope\n":             {"init.scope", "u"},
		"0::/user.slice/user-1000.slice/user@1000.service\n":                        {"", ""},
		"12:pids:/x\n1:name=systemd:/system.slice/cron.service\n":                   {"cron.service", ""},
		"0::/\n": {"", ""},
	}
	for in, w := range casi {
		u, us := UnitOf(in)
		if u != w[0] || us != (w[1] == "u") {
			t.Errorf("%q: %q %v", in, u, us)
		}
	}
}
