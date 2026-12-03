// pgp_test.go — Core:File, Guido Cauli <guido.cauli@gmail.com>

package fm

import (
	"context"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
)

// portachiavi di prova con due chiavi senza passphrase (io e un collega)
func portachiavi(t *testing.T) (io, collega string) {
	if gpgPath() == "" {
		t.Skip("serve gpg")
	}
	home, err := os.MkdirTemp("/tmp", "gpgtest")
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() {
		exec.Command("gpgconf", "--homedir", home, "--kill", "all").Run()
		os.RemoveAll(home)
	})
	os.Chmod(home, 0o700)
	t.Setenv("GNUPGHOME", home)
	gen := func(uid string) string {
		out, err := exec.Command(gpgPath(), "--batch", "--passphrase", "", "--status-fd", "1", "--quick-generate-key", uid, "future-default", "default", "never").CombinedOutput()
		if err != nil {
			t.Fatalf("%s: %s", err, out)
		}
		for _, r := range strings.Split(string(out), "\n") {
			if w := strings.Fields(strings.TrimPrefix(r, "[GNUPG:] ")); len(w) > 2 && w[0] == "KEY_CREATED" {
				return w[2]
			}
		}
		t.Fatal("chiave non creata")
		return ""
	}
	return gen("Io Prova <io@example.org>"), gen("Collega <collega@example.org>")
}

func TestPgpKeys(t *testing.T) {
	io, collega := portachiavi(t)
	l, err := PgpKeys()
	if err != nil || len(l) != 2 {
		t.Fatalf("chiavi: %+v %v", l, err)
	}
	for _, k := range l {
		if (k.Fingerprint != io && k.Fingerprint != collega) || !k.Secret || !k.Encrypt || len(k.UIDs) != 1 || !strings.Contains(k.Algo, "ed25519") {
			t.Errorf("chiave: %+v", k)
		}
	}
}

func TestPgpRoundTrip(t *testing.T) {
	io, collega := portachiavi(t)
	d, paths := sorgente(t)
	for _, c := range []struct {
		nome   string
		paths  []string
		cont   string
		armor  bool
		atteso string
	}{
		{"file solo", paths[1:], "auto", false, "note.md.gpg"},
		{"cartella e file in zip", paths, "auto", true, "src.zip.asc"},
		{"tar", paths[:1], "tar", false, "dati.tar.gpg"},
	} {
		t.Run(c.nome, func(t *testing.T) {
			out := t.TempDir()
			dest, err := PgpEncryptFiles(context.Background(), PgpEncrypt{Recipients: []string{collega, io}, Signer: io, Container: c.cont, Armor: c.armor},
				c.paths, out, func(Progress) {})
			if err != nil {
				t.Fatal(err)
			}
			if filepath.Base(dest) != c.atteso {
				t.Fatalf("nome: %s", dest)
			}
			if c.armor {
				b, _ := os.ReadFile(dest)
				if !strings.HasPrefix(string(b), "-----BEGIN PGP MESSAGE") || !IsPgpFile(dest) {
					t.Fatal("non è testo ASCII")
				}
			}
			res, err := PgpDecryptFile(context.Background(), dest, out, func(Progress) {})
			if err != nil {
				t.Fatal(err)
			}
			if !res.GoodSig || !strings.Contains(res.Signer, "Io Prova") {
				t.Fatalf("firma: %+v", res)
			}
			switch c.nome {
			case "file solo":
				if b, _ := os.ReadFile(res.Output); string(b) != "# note" || filepath.Base(res.Output) != "note.md" {
					t.Fatalf("decifrato: %s %q", res.Output, b)
				}
			case "cartella e file in zip":
				if _, err := os.Stat(filepath.Join(res.Output, "dati", "a.txt")); err != nil {
					t.Fatalf("estratto: %s %v", res.Output, err)
				}
				if _, err := os.Stat(filepath.Join(out, "src.zip")); err == nil {
					t.Fatal("lo zip intermedio è rimasto")
				}
			case "tar":
				// una sola cartella in cima: resta lei
				if _, err := os.Stat(filepath.Join(res.Output, "sotto", "b.bin")); err != nil || filepath.Base(res.Output) != "dati" {
					t.Fatalf("estratto: %s %v", res.Output, err)
				}
			}
		})
	}
	_ = d
}

func TestPgpChecksAndExport(t *testing.T) {
	io, _ := portachiavi(t)
	d, paths := sorgente(t)
	if _, err := PgpEncryptFiles(context.Background(), PgpEncrypt{}, paths, d, func(Progress) {}); err == nil {
		t.Error("senza destinatari")
	}
	if _, err := PgpEncryptFiles(context.Background(), PgpEncrypt{Recipients: []string{"--armor"}}, paths, d, func(Progress) {}); err == nil {
		t.Error("destinatario non valido accettato")
	}
	p, err := PgpExport(io, d)
	if err != nil || !IsPgpKeyFile(p) || filepath.Base(p) != "Io Prova example.org.asc" && !strings.HasPrefix(filepath.Base(p), "Io Prova") {
		t.Fatalf("esportazione: %s %v", p, err)
	}
	if n, err := PgpImport(p); err != nil || n != 1 {
		t.Fatalf("importazione: %d %v", n, err)
	}
	// un file qualunque non è OpenPGP
	bad := filepath.Join(d, "finto.gpg")
	os.WriteFile(bad, []byte("niente"), 0o644)
	if _, err := PgpDecryptFile(context.Background(), bad, d, func(Progress) {}); err == nil {
		t.Error("decifrato un file non OpenPGP")
	}
}

// uno zip cifrato da solo resta uno zip (non si estrae)
func TestPgpZipSolo(t *testing.T) {
	io, _ := portachiavi(t)
	d, paths := sorgente(t)
	made, err := CreateArchives(context.Background(), ArchiveSpec{Format: "zip", Name: "pacco"}, paths, d, func(Progress) {})
	if err != nil {
		t.Fatal(err)
	}
	dest, err := PgpEncryptFiles(context.Background(), PgpEncrypt{Recipients: []string{io}}, made, d, func(Progress) {})
	if err != nil || filepath.Base(dest) != "pacco.zip.gpg" {
		t.Fatalf("%s %v", dest, err)
	}
	os.Remove(made[0])
	res, err := PgpDecryptFile(context.Background(), dest, d, func(Progress) {})
	if err != nil || filepath.Base(res.Output) != "pacco.zip" || res.Signed {
		t.Fatalf("%+v %v", res, err)
	}
}
