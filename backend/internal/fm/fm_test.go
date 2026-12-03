// fm_test.go — Guido Cauli <guido.cauli@gmail.com>

package fm

import (
	"context"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func write(t *testing.T, p, text string) {
	t.Helper()
	os.MkdirAll(filepath.Dir(p), 0o755)
	if err := os.WriteFile(p, []byte(text), 0o640); err != nil {
		t.Fatal(err)
	}
}

func TestTransfers(t *testing.T) {
	d := t.TempDir()
	write(t, d+"/a/uno.txt", "uno")
	write(t, d+"/a/sub/due.txt", "due due")
	os.Symlink("uno.txt", d+"/a/link")
	os.MkdirAll(d+"/b", 0o755)
	ctx := context.Background()
	f := Local{}
	var lastOne Progress
	tr := &Transfer{From: f, A: f, Paths: []string{d + "/a"}, Folder: d + "/b", Advance: func(a Progress) { lastOne = a }}
	if _, err := tr.Run(ctx); err != nil {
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
	if lastOne.Total != 3 || lastOne.BytesTotal != 10 || lastOne.BytesDone != 10 {
		t.Fatalf("avanzamento: %+v", lastOne)
	}
	// di nuovo: conflitto con rinomina
	tr = &Transfer{From: f, A: f, Paths: []string{d + "/a"}, Folder: d + "/b", Conflict: Rename}
	if c, err := tr.Run(ctx); err != nil || c[0] != d+"/b/a (2)" {
		t.Fatalf("rinomina: %v %v", c, err)
	}
	// salta
	tr = &Transfer{From: f, A: f, Paths: []string{d + "/a"}, Folder: d + "/b", Conflict: Skip}
	if c, _ := tr.Run(ctx); len(c) != 0 {
		t.Fatalf("salta: %v", c)
	}
	// copia nella stessa cartella: nome nuovo
	tr = &Transfer{From: f, A: f, Paths: []string{d + "/a/uno.txt"}, Folder: d + "/a"}
	if c, _ := tr.Run(ctx); len(c) != 1 || filepath.Base(c[0]) != "uno (2).txt" {
		t.Fatalf("stessa cartella: %v", c)
	}
	// dentro sé stessa
	tr = &Transfer{From: f, A: f, Paths: []string{d + "/a"}, Folder: d + "/a/sub", Move: true}
	if _, err := tr.Run(ctx); err == nil {
		t.Fatal("cartella dentro sé stessa accettata")
	}
	// spostamento con sostituzione
	write(t, d+"/c/uno.txt", "vecchio")
	tr = &Transfer{From: f, A: f, Paths: []string{d + "/a/uno.txt"}, Folder: d + "/c", Move: true, Conflict: Replace}
	if _, err := tr.Run(ctx); err != nil {
		t.Fatal(err)
	}
	if b, _ := os.ReadFile(d + "/c/uno.txt"); string(b) != "uno" {
		t.Fatalf("sostituisci: %q", b)
	}
	if _, err := os.Stat(d + "/a/uno.txt"); err == nil {
		t.Fatal("lo spostamento ha lasciato l'originale")
	}
	if FreeName(f, d+"/c", "x.tar.gz") != "x.tar.gz" {
		t.Fatal("nome libero")
	}
	write(t, d+"/c/x.tar.gz", "")
	if n := FreeName(f, d+"/c", "x.tar.gz"); n != "x (2).tar.gz" {
		t.Fatalf("nome libero tar.gz: %s", n)
	}
}

func TestTrash(t *testing.T) {
	d := t.TempDir()
	t.Setenv("XDG_DATA_HOME", d+"/dati")
	t.Setenv("PATH", "") // niente gio: il cestino XDG di Core:WM
	write(t, d+"/w/nota.txt", "x")
	if err := InTrash(d + "/w/nota.txt"); err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(d + "/dati/Trash/files/nota.txt"); err != nil {
		t.Fatal("non è nel cestino")
	}
	if b, _ := os.ReadFile(d + "/dati/Trash/info/nota.txt.trashinfo"); !strings.Contains(string(b), "Path="+d+"/w/nota.txt") {
		t.Fatalf("trashinfo: %s", b)
	}
	o, err := Restore(d + "/dati/Trash/files/nota.txt")
	if err != nil || o != d+"/w/nota.txt" {
		t.Fatalf("ripristina: %v %v", o, err)
	}
	InTrash(d + "/w/nota.txt")
	if err := EmptyTrash(context.Background()); err != nil {
		t.Fatal(err)
	}
	if v, _ := os.ReadDir(d + "/dati/Trash/files"); len(v) != 0 {
		t.Fatal("cestino non vuoto")
	}
}

func TestFindChecksumList(t *testing.T) {
	d := t.TempDir()
	write(t, d+"/x/Rapporto.md", "abc")
	write(t, d+"/x/y/rapporto-2.txt", "")
	write(t, d+"/.nascosto/rapporto", "")
	var found []string
	Find(context.Background(), Local{}, d, "RAPPORTO", false, func(v Entry) { found = append(found, v.Name) })
	if len(found) != 2 {
		t.Fatalf("cerca: %v", found)
	}
	found = nil
	Find(context.Background(), Local{}, d, "*.md", true, func(v Entry) { found = append(found, v.Name) })
	if len(found) != 1 {
		t.Fatalf("cerca glob: %v", found)
	}
	h, _ := Checksum(context.Background(), Local{}, d+"/x/Rapporto.md", "sha256")
	if h != "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad" {
		t.Fatalf("sha256: %s", h)
	}
	v, err := List(Local{}, d+"/x", false)
	if err != nil || len(v) != 2 || !v[0].Dir || v[1].Mime != "text/markdown" || v[1].Icon != "text-markdown" {
		t.Fatalf("elenco: %+v %v", v, err)
	}
	if m, err := Mode("2755"); err != nil || m.Perm() != 0o755 || m&os.ModeSetgid == 0 {
		t.Fatalf("modo: %v %v", m, err)
	}
	if _, err := Mode("999"); err == nil {
		t.Fatal("modo non valido accettato")
	}
}
