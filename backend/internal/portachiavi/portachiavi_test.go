// Test di portachiavi — Core:WM — Guido Cauli <guido.cauli@gmail.com>
package portachiavi

import (
	"os"
	"path/filepath"
	"reflect"
	"testing"
)

func TestVoci(t *testing.T) {
	for _, n := range []string{"github", "lavoro/proxmox", "email/guido@example.org", "banca 2", "a.b-c_d+e"} {
		if !VoceValida(n) {
			t.Errorf("valida: %q", n)
		}
	}
	for _, n := range []string{"", "-x", "../x", "a/../b", "a//b", "/abs", "a\nb", "a/", "a;b", "a$(b)", "a/.", "fine "} {
		if VoceValida(n) {
			t.Errorf("non valida: %q", n)
		}
	}
}

func TestArchivio(t *testing.T) {
	d := t.TempDir()
	t.Setenv("PASSWORD_STORE_DIR", d)
	os.WriteFile(filepath.Join(d, ".gpg-id"), []byte("AAAA\nBBBB\n"), 0o644)
	os.MkdirAll(filepath.Join(d, "lavoro"), 0o755)
	os.MkdirAll(filepath.Join(d, ".git", "objects"), 0o755)
	os.WriteFile(filepath.Join(d, ".git", "objects", "x.gpg"), nil, 0o644)
	os.WriteFile(filepath.Join(d, "lavoro", "pve.gpg"), nil, 0o600)
	os.WriteFile(filepath.Join(d, "github.gpg"), nil, 0o600)
	os.WriteFile(filepath.Join(d, "nota.txt"), nil, 0o600)
	a := LeggiArchivio()
	if !a.Pronto || !a.Git || !reflect.DeepEqual(a.Chiavi, []string{"AAAA", "BBBB"}) || !reflect.DeepEqual(a.Voci, []string{"github", "lavoro/pve"}) {
		t.Fatalf("%+v", a)
	}
}

func TestDurate(t *testing.T) {
	for _, d := range []string{"0", "1y", "2y", "6m", "90d", "52w", "365"} {
		if !durata.MatchString(d) {
			t.Errorf("valida: %s", d)
		}
	}
	for _, d := range []string{"", "-1", "1x", "1y;x", "01y"} {
		if durata.MatchString(d) {
			t.Errorf("non valida: %s", d)
		}
	}
	if n := contaImportate("[GNUPG:] IMPORT_OK 1 ABC\n[GNUPG:] IMPORT_RES 2 0 2 0 0 0 0 0 0 0 0 0 0 0 0\n"); n != 2 {
		t.Fatal(n)
	}
	if Revoca("non-impronta") != "" {
		t.Fatal("revoca")
	}
	for _, f := range []string{"", "-x", "abc"} {
		if Elimina(f, false) == nil || Scadenza(f, "1y") == nil || Certifica(f) == nil || Pubblica(f) == nil {
			t.Fatalf("impronta accettata: %q", f)
		}
	}
	if Inizializza(nil) == nil || Inizializza([]string{"--help"}) == nil {
		t.Fatal("init")
	}
	if _, err := Cerca("nessuno"); err == nil {
		t.Fatal("cerca")
	}
}
