// fm_test.go — Guido Cauli <guido.cauli@gmail.com>

package fm

import (
	"context"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func scrivi(t *testing.T, p, testo string) {
	t.Helper()
	os.MkdirAll(filepath.Dir(p), 0o755)
	if err := os.WriteFile(p, []byte(testo), 0o640); err != nil {
		t.Fatal(err)
	}
}

func TestTrasferimenti(t *testing.T) {
	d := t.TempDir()
	scrivi(t, d+"/a/uno.txt", "uno")
	scrivi(t, d+"/a/sub/due.txt", "due due")
	os.Symlink("uno.txt", d+"/a/link")
	os.MkdirAll(d+"/b", 0o755)
	ctx := context.Background()
	f := Locale{}
	var ultimo Avanzamento
	tr := &Trasferimento{Da: f, A: f, Percorsi: []string{d + "/a"}, Cartella: d + "/b", Avanza: func(a Avanzamento) { ultimo = a }}
	if _, err := tr.Esegui(ctx); err != nil {
		t.Fatal(err)
	}
	if b, _ := os.ReadFile(d + "/b/a/sub/due.txt"); string(b) != "due due" {
		t.Fatalf("copia: %q", b)
	}
	if l, _ := os.Readlink(d + "/b/a/link"); l != "uno.txt" {
		t.Fatalf("link: %q", l)
	}
	if st, _ := os.Stat(d + "/b/a/uno.txt"); st.Mode().Perm() != 0o640 {
		t.Fatalf("permessi: %v", st.Mode())
	}
	if ultimo.Totale != 3 || ultimo.ByteTotali != 10 || ultimo.ByteFatti != 10 {
		t.Fatalf("avanzamento: %+v", ultimo)
	}
	// di nuovo: conflitto con rinomina
	tr = &Trasferimento{Da: f, A: f, Percorsi: []string{d + "/a"}, Cartella: d + "/b", Conflitto: Rinomina}
	if c, err := tr.Esegui(ctx); err != nil || c[0] != d+"/b/a (2)" {
		t.Fatalf("rinomina: %v %v", c, err)
	}
	// salta
	tr = &Trasferimento{Da: f, A: f, Percorsi: []string{d + "/a"}, Cartella: d + "/b", Conflitto: Salta}
	if c, _ := tr.Esegui(ctx); len(c) != 0 {
		t.Fatalf("salta: %v", c)
	}
	// copia nella stessa cartella: nome nuovo
	tr = &Trasferimento{Da: f, A: f, Percorsi: []string{d + "/a/uno.txt"}, Cartella: d + "/a"}
	if c, _ := tr.Esegui(ctx); len(c) != 1 || filepath.Base(c[0]) != "uno (2).txt" {
		t.Fatalf("stessa cartella: %v", c)
	}
	// dentro sé stessa
	tr = &Trasferimento{Da: f, A: f, Percorsi: []string{d + "/a"}, Cartella: d + "/a/sub", Sposta: true}
	if _, err := tr.Esegui(ctx); err == nil {
		t.Fatal("cartella dentro sé stessa accettata")
	}
	// spostamento con sostituzione
	scrivi(t, d+"/c/uno.txt", "vecchio")
	tr = &Trasferimento{Da: f, A: f, Percorsi: []string{d + "/a/uno.txt"}, Cartella: d + "/c", Sposta: true, Conflitto: Sostituisci}
	if _, err := tr.Esegui(ctx); err != nil {
		t.Fatal(err)
	}
	if b, _ := os.ReadFile(d + "/c/uno.txt"); string(b) != "uno" {
		t.Fatalf("sostituisci: %q", b)
	}
	if _, err := os.Stat(d + "/a/uno.txt"); err == nil {
		t.Fatal("lo spostamento ha lasciato l'originale")
	}
	if NomeLibero(f, d+"/c", "x.tar.gz") != "x.tar.gz" {
		t.Fatal("nome libero")
	}
	scrivi(t, d+"/c/x.tar.gz", "")
	if n := NomeLibero(f, d+"/c", "x.tar.gz"); n != "x (2).tar.gz" {
		t.Fatalf("nome libero tar.gz: %s", n)
	}
}

func TestCestino(t *testing.T) {
	d := t.TempDir()
	t.Setenv("XDG_DATA_HOME", d+"/dati")
	t.Setenv("PATH", "") // niente gio: il cestino XDG di Core:WM
	scrivi(t, d+"/w/nota.txt", "x")
	if err := NelCestino(d + "/w/nota.txt"); err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(d + "/dati/Trash/files/nota.txt"); err != nil {
		t.Fatal("non è nel cestino")
	}
	if b, _ := os.ReadFile(d + "/dati/Trash/info/nota.txt.trashinfo"); !strings.Contains(string(b), "Path="+d+"/w/nota.txt") {
		t.Fatalf("trashinfo: %s", b)
	}
	o, err := Ripristina(d + "/dati/Trash/files/nota.txt")
	if err != nil || o != d+"/w/nota.txt" {
		t.Fatalf("ripristina: %v %v", o, err)
	}
	NelCestino(d + "/w/nota.txt")
	if err := SvuotaCestino(context.Background()); err != nil {
		t.Fatal(err)
	}
	if v, _ := os.ReadDir(d + "/dati/Trash/files"); len(v) != 0 {
		t.Fatal("cestino non vuoto")
	}
}

func TestCercaChecksumElenco(t *testing.T) {
	d := t.TempDir()
	scrivi(t, d+"/x/Rapporto.md", "abc")
	scrivi(t, d+"/x/y/rapporto-2.txt", "")
	scrivi(t, d+"/.nascosto/rapporto", "")
	var trovati []string
	Cerca(context.Background(), Locale{}, d, "RAPPORTO", false, func(v Voce) { trovati = append(trovati, v.Nome) })
	if len(trovati) != 2 {
		t.Fatalf("cerca: %v", trovati)
	}
	trovati = nil
	Cerca(context.Background(), Locale{}, d, "*.md", true, func(v Voce) { trovati = append(trovati, v.Nome) })
	if len(trovati) != 1 {
		t.Fatalf("cerca glob: %v", trovati)
	}
	h, _ := Checksum(context.Background(), Locale{}, d+"/x/Rapporto.md", "sha256")
	if h != "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad" {
		t.Fatalf("sha256: %s", h)
	}
	v, err := Elenco(Locale{}, d+"/x", false)
	if err != nil || len(v) != 2 || !v[0].Dir || v[1].Mime != "text/markdown" || v[1].Icona != "text-markdown" {
		t.Fatalf("elenco: %+v %v", v, err)
	}
	if m, err := Modo("2755"); err != nil || m.Perm() != 0o755 || m&os.ModeSetgid == 0 {
		t.Fatalf("modo: %v %v", m, err)
	}
	if _, err := Modo("999"); err == nil {
		t.Fatal("modo non valido accettato")
	}
}
