// archives_test.go — Core:File, Guido Cauli <guido.cauli@gmail.com>

package fm

import (
	"archive/zip"
	"context"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// una cartella con sottocartella, file e collegamento
func sorgente(t *testing.T) (string, []string) {
	d := t.TempDir()
	src := filepath.Join(d, "src")
	must := func(err error) {
		if err != nil {
			t.Fatal(err)
		}
	}
	must(os.MkdirAll(filepath.Join(src, "dati", "sotto"), 0o755))
	must(os.WriteFile(filepath.Join(src, "dati", "a.txt"), []byte(strings.Repeat("ciao ", 1000)), 0o644))
	must(os.WriteFile(filepath.Join(src, "dati", "sotto", "b.bin"), []byte{0, 1, 2, 3}, 0o600))
	must(os.Symlink("a.txt", filepath.Join(src, "dati", "link")))
	must(os.WriteFile(filepath.Join(src, "note.md"), []byte("# note"), 0o644))
	return d, []string{filepath.Join(src, "dati"), filepath.Join(src, "note.md")}
}

func TestArchiveRoundTrip(t *testing.T) {
	formati := []string{"zip", "tar", "tar.gz"}
	if has("bzip2") {
		formati = append(formati, "tar.bz2")
	}
	if has("xz") {
		formati = append(formati, "tar.xz")
	}
	if has("zstd") {
		formati = append(formati, "tar.zst")
	}
	if sevenZip() != "" {
		formati = append(formati, "7z")
	}
	for _, f := range formati {
		t.Run(f, func(t *testing.T) {
			d, paths := sorgente(t)
			ultimo := Progress{}
			made, err := CreateArchives(context.Background(), ArchiveSpec{Format: f, Name: "prova", Level: 6}, paths, d, func(p Progress) { ultimo = p })
			if err != nil {
				t.Fatal(err)
			}
			if len(made) != 1 || filepath.Base(made[0]) != "prova."+f || ultimo.BytesDone != ultimo.BytesTotal || ultimo.BytesTotal == 0 {
				t.Fatalf("creato %v, avanzamento %+v", made, ultimo)
			}
			l, err := ListArchive(context.Background(), made[0])
			if err != nil {
				t.Fatal(err)
			}
			nomi := map[string]bool{}
			for _, e := range l.Entries {
				nomi[e.Name] = true
			}
			if !nomi["dati/sotto/b.bin"] || !nomi["note.md"] || !nomi["dati"] {
				t.Fatalf("elenco: %+v", l.Entries)
			}
			out, err := ExtractArchive(context.Background(), made[0], ExtractSpec{Folder: d, OwnFolder: true}, func(Progress) {})
			if err != nil {
				t.Fatal(err)
			}
			if filepath.Base(out) != "prova" {
				t.Fatalf("cartella: %s", out)
			}
			// due voci in cima (dati e note.md): nessun appiattimento
			b, err := os.ReadFile(filepath.Join(out, "dati", "a.txt"))
			if err != nil || len(b) != 5000 {
				t.Fatalf("a.txt: %d %v", len(b), err)
			}
			if f != "zip" {
				if l, err := os.Readlink(filepath.Join(out, "dati", "link")); err != nil || l != "a.txt" {
					t.Fatalf("collegamento: %q %v", l, err)
				}
			}
			// una seconda volta: un nome libero, niente sovrascritture
			made2, _ := CreateArchives(context.Background(), ArchiveSpec{Format: f, Name: "prova", Level: 1}, paths, d, func(Progress) {})
			if len(made2) != 1 || made2[0] == made[0] {
				t.Fatalf("seconda creazione: %v", made2)
			}
		})
	}
}

func TestArchiveSeparate(t *testing.T) {
	d, paths := sorgente(t)
	made, err := CreateArchives(context.Background(), ArchiveSpec{Format: "tar.gz", Separate: true, Level: 5}, paths, d, func(Progress) {})
	if err != nil {
		t.Fatal(err)
	}
	if len(made) != 2 || filepath.Base(made[0]) != "dati.tar.gz" || filepath.Base(made[1]) != "note.md.tar.gz" {
		t.Fatalf("separati: %v", made)
	}
}

func TestArchiveChecks(t *testing.T) {
	d, paths := sorgente(t)
	bad := []ArchiveSpec{
		{Format: "rar"},
		{Format: "zip", Level: 12},
		{Format: "tar.gz", Volume: "100m"},
		{Format: "zip", Volume: "cento"},
		{Format: "zip", Name: "../fuori"},
	}
	if sevenZip() == "" {
		bad = append(bad, ArchiveSpec{Format: "zip", Password: "x"})
	}
	for _, b := range bad {
		if _, err := CreateArchives(context.Background(), b, paths, d, func(Progress) {}); err == nil {
			t.Errorf("accettato: %+v", b)
		}
	}
	if ArchiveKind("x.TGZ") != "tar.gz" || ArchiveKind("a.tar.zst") != "tar.zst" || ArchiveKind("a.txt") != "" || baseName("dati.tar.gz") != "dati" {
		t.Error("riconoscimento dei formati")
	}
}

// uno zip con un nome che esce dalla cartella non viene estratto fuori
func TestZipSlip(t *testing.T) {
	if sevenZip() != "" {
		t.Skip("con 7-Zip l'estrazione è sua")
	}
	d := t.TempDir()
	z := filepath.Join(d, "cattivo.zip")
	f, _ := os.Create(z)
	w := zip.NewWriter(f)
	x, _ := w.Create("../../fuori.txt")
	x.Write([]byte("no"))
	w.Close()
	f.Close()
	dest := filepath.Join(d, "qui")
	os.Mkdir(dest, 0o755)
	if _, err := ExtractArchive(context.Background(), z, ExtractSpec{Folder: dest}, func(Progress) {}); err == nil {
		t.Fatal("percorso non sicuro accettato")
	}
	if _, err := os.Stat(filepath.Join(d, "..", "fuori.txt")); err == nil {
		t.Fatal("file scritto fuori")
	}
}

func TestArchivePassword(t *testing.T) {
	if sevenZip() == "" {
		t.Skip("serve 7-Zip")
	}
	for _, f := range []string{"7z", "zip"} {
		d, paths := sorgente(t)
		made, err := CreateArchives(context.Background(), ArchiveSpec{Format: f, Name: "segreto", Level: 5, Password: "pa ss", EncryptNames: true}, paths, d, func(Progress) {})
		if err != nil {
			t.Fatal(f, err)
		}
		if f == "7z" {
			l, err := ListArchive(context.Background(), made[0])
			if err != nil || !l.Encrypted {
				t.Fatalf("%s: elenco di un archivio cifrato: %+v %v", f, l, err)
			}
		}
		if _, err := ExtractArchive(context.Background(), made[0], ExtractSpec{Folder: d, OwnFolder: true, Password: "sbagliata"}, func(Progress) {}); err != ErrPassword {
			t.Fatalf("%s: password sbagliata: %v", f, err)
		}
		out, err := ExtractArchive(context.Background(), made[0], ExtractSpec{Folder: d, OwnFolder: true, Password: "pa ss"}, func(Progress) {})
		if err != nil {
			t.Fatal(f, err)
		}
		if _, err := os.Stat(filepath.Join(out, "note.md")); err != nil {
			t.Fatal(f, err)
		}
	}
}

func TestArchiveVolumes(t *testing.T) {
	if sevenZip() == "" {
		t.Skip("serve 7-Zip")
	}
	d := t.TempDir()
	big := filepath.Join(d, "grande.bin")
	b := make([]byte, 300<<10)
	for i := range b {
		b[i] = byte(i*7919 + i/13)
	}
	os.WriteFile(big, b, 0o644)
	if _, err := CreateArchives(context.Background(), ArchiveSpec{Format: "7z", Name: "parti", Level: 0, Volume: "100k"}, []string{big}, d, func(Progress) {}); err != nil {
		t.Fatal(err)
	}
	l, _ := filepath.Glob(filepath.Join(d, "parti.7z.*"))
	if len(l) < 3 {
		t.Fatalf("volumi: %v", l)
	}
}

func TestExtractFlatten(t *testing.T) {
	d, paths := sorgente(t)
	made, err := CreateArchives(context.Background(), ArchiveSpec{Format: "tar.gz", Name: "solo"}, paths[:1], d, func(Progress) {})
	if err != nil {
		t.Fatal(err)
	}
	out, err := ExtractArchive(context.Background(), made[0], ExtractSpec{Folder: d, OwnFolder: true}, func(Progress) {})
	if err != nil {
		t.Fatal(err)
	}
	// una sola cartella in cima: resta lei (dati/, che c'è già: «dati (2)»), niente solo/dati/…
	if _, err := os.Stat(filepath.Join(out, "a.txt")); err != nil || filepath.Base(out) == "solo" {
		t.Fatalf("appiattimento: %s %v", out, err)
	}
}
