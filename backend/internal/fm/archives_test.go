// archives_test.go — Core:File, Guido Cauli <guido.cauli@gmail.com>

package fm

import (
	"archive/zip"
	"context"
	"os"
	"os/exec"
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

// Estrazione di ogni formato con le tre scelte per i conflitti: lo stesso
// risultato per tutti (prima si estrae in una cartella provvisoria).
func TestEstrazioneConflitti(t *testing.T) {
	base := t.TempDir()
	src := filepath.Join(base, "src")
	os.MkdirAll(filepath.Join(src, "progetto", "sub"), 0o755)
	os.WriteFile(filepath.Join(src, "progetto", "a.txt"), []byte("nuovo"), 0o644)
	os.WriteFile(filepath.Join(src, "progetto", "sub", "b.txt"), []byte("b"), 0o644)
	os.WriteFile(filepath.Join(src, "sciolto.txt"), []byte("nuovo"), 0o644)
	arch := filepath.Join(base, "arch")
	os.MkdirAll(arch, 0o755)
	crea := func(args ...string) {
		c := exec.Command(args[0], args[1:]...)
		c.Dir = src
		if out, err := c.CombinedOutput(); err != nil {
			t.Fatalf("%v: %v %s", args, err, out)
		}
	}
	nomi := []string{"a.tar.gz", "a.tar.xz"}
	crea("tar", "-czf", filepath.Join(arch, "a.tar.gz"), "progetto", "sciolto.txt")
	crea("tar", "-cJf", filepath.Join(arch, "a.tar.xz"), "progetto", "sciolto.txt")
	if sevenZip() != "" {
		crea(sevenZip(), "a", "-tzip", filepath.Join(arch, "a.zip"), "progetto", "sciolto.txt")
		crea(sevenZip(), "a", filepath.Join(arch, "a.7z"), "progetto", "sciolto.txt")
		nomi = append(nomi, "a.zip", "a.7z")
	}
	leggi := func(p string) string { b, _ := os.ReadFile(p); return string(b) }
	for _, n := range nomi {
		for _, scelta := range []string{"rename", "skip", "replace"} {
			dest := filepath.Join(base, "out", n, scelta)
			os.MkdirAll(filepath.Join(dest, "progetto"), 0o755)
			os.WriteFile(filepath.Join(dest, "progetto", "a.txt"), []byte("vecchio"), 0o644)
			os.WriteFile(filepath.Join(dest, "progetto", "solo-vecchio.txt"), []byte("x"), 0o644)
			os.WriteFile(filepath.Join(dest, "sciolto.txt"), []byte("vecchio"), 0o644)
			if scelta == "replace" {
				if l, err := Sostituite(context.Background(), filepath.Join(arch, n), ExtractSpec{Folder: dest}); err != nil || strings.Join(l, ",") != "progetto,sciolto.txt" && strings.Join(l, ",") != "sciolto.txt,progetto" {
					t.Errorf("%s sostituite: %v %v", n, l, err)
				}
			}
			if _, err := ExtractArchive(context.Background(), filepath.Join(arch, n), ExtractSpec{Folder: dest, Overwrite: scelta}, func(Progress) {}); err != nil {
				t.Fatalf("%s %s: %v", n, scelta, err)
			}
			a, sc := leggi(filepath.Join(dest, "progetto", "a.txt")), leggi(filepath.Join(dest, "sciolto.txt"))
			b := leggi(filepath.Join(dest, "progetto", "sub", "b.txt"))
			switch scelta {
			case "rename":
				if a != "vecchio" || sc != "vecchio" || leggi(filepath.Join(dest, "progetto (2)", "a.txt")) != "nuovo" || leggi(filepath.Join(dest, "sciolto (2).txt")) != "nuovo" {
					t.Errorf("%s rename: a=%q sciolto=%q", n, a, sc)
				}
			case "skip":
				if a != "vecchio" || sc != "vecchio" || b != "b" {
					t.Errorf("%s skip: a=%q sciolto=%q b=%q", n, a, sc, b)
				}
			case "replace":
				// la cartella che c'era lascia il posto, intera, a quella dell'archivio
				if _, err := os.Stat(filepath.Join(dest, "progetto", "solo-vecchio.txt")); a != "nuovo" || sc != "nuovo" || b != "b" || err == nil {
					t.Errorf("%s replace: a=%q sciolto=%q b=%q vecchio rimasto=%v", n, a, sc, b, err == nil)
				}
			}
			// la cartella provvisoria non resta
			if l, _ := filepath.Glob(filepath.Join(dest, ".corewm-estrazione-*")); len(l) > 0 {
				t.Errorf("%s: cartella provvisoria rimasta", n)
			}
		}
	}
	// con la cartella dell'archivio (una sola cartella in cima: "progetto")
	crea("tar", "-czf", filepath.Join(arch, "p.tar.gz"), "progetto")
	for _, scelta := range []string{"rename", "skip", "replace"} {
		dest := filepath.Join(base, "own", scelta)
		os.MkdirAll(filepath.Join(dest, "progetto"), 0o755)
		os.WriteFile(filepath.Join(dest, "progetto", "a.txt"), []byte("vecchio"), 0o644)
		os.WriteFile(filepath.Join(dest, "progetto", "solo-vecchio.txt"), []byte("x"), 0o644)
		spec := ExtractSpec{Folder: dest, OwnFolder: true, Overwrite: scelta}
		if l, _ := Sostituite(context.Background(), filepath.Join(arch, "p.tar.gz"), spec); len(l) != 1 || l[0] != "progetto" {
			t.Errorf("own sostituite: %v", l)
		}
		arrivo, err := ExtractArchive(context.Background(), filepath.Join(arch, "p.tar.gz"), spec, func(Progress) {})
		if err != nil {
			t.Fatal(scelta, err)
		}
		a := leggi(filepath.Join(dest, "progetto", "a.txt"))
		_, vecchio := os.Stat(filepath.Join(dest, "progetto", "solo-vecchio.txt"))
		switch scelta {
		case "rename":
			if arrivo != filepath.Join(dest, "progetto (2)") || a != "vecchio" || leggi(filepath.Join(arrivo, "a.txt")) != "nuovo" {
				t.Errorf("own rename: %s %q", arrivo, a)
			}
		case "skip":
			if a != "vecchio" || vecchio != nil || leggi(filepath.Join(dest, "progetto", "sub", "b.txt")) != "b" {
				t.Errorf("own skip: %q", a)
			}
		case "replace":
			if arrivo != filepath.Join(dest, "progetto") || a != "nuovo" || vecchio == nil {
				t.Errorf("own replace: %s %q vecchio=%v", arrivo, a, vecchio == nil)
			}
		}
	}
	// un file dove c'è una cartella (e viceversa) con replace
	dest := filepath.Join(base, "tipi")
	os.MkdirAll(filepath.Join(dest, "sciolto.txt", "dentro"), 0o755)
	os.WriteFile(filepath.Join(dest, "progetto"), []byte("file"), 0o644)
	if _, err := ExtractArchive(context.Background(), filepath.Join(arch, "a.tar.gz"), ExtractSpec{Folder: dest, Overwrite: "replace"}, func(Progress) {}); err != nil {
		t.Fatal(err)
	}
	if leggi(filepath.Join(dest, "sciolto.txt")) != "nuovo" || leggi(filepath.Join(dest, "progetto", "a.txt")) != "nuovo" {
		t.Error("replace tra file e cartelle")
	}
	// una cartella vuota con lo stesso nome non chiede conferma
	vuota := filepath.Join(base, "vuota")
	os.MkdirAll(filepath.Join(vuota, "progetto"), 0o755)
	if l, _ := Sostituite(context.Background(), filepath.Join(arch, "p.tar.gz"), ExtractSpec{Folder: vuota, OwnFolder: true}); len(l) != 0 {
		t.Errorf("cartella vuota: %v", l)
	}
	// un file compresso da solo
	gz := filepath.Join(arch, "nota.txt.gz")
	crea("sh", "-c", "gzip -c sciolto.txt > "+gz)
	d, err := ExtractArchive(context.Background(), gz, ExtractSpec{Folder: base, OwnFolder: true}, func(Progress) {})
	if err != nil || leggi(filepath.Join(base, "nota.txt")) != "nuovo" || d != base {
		t.Errorf("gz: %q %v", d, err)
	}
	if l, err := ListArchive(context.Background(), gz); err != nil || len(l.Entries) != 1 || l.Entries[0].Name != "nota.txt" {
		t.Errorf("elenco gz: %+v %v", l, err)
	}
}

// copia con replace: una cartella che c'è già lascia il posto a quella che
// arriva, anche al posto di un file; mai se contiene ciò che si copia
func TestTrasferimentoSostituisce(t *testing.T) {
	base := t.TempDir()
	os.MkdirAll(filepath.Join(base, "da", "dir", "sub"), 0o755)
	os.WriteFile(filepath.Join(base, "da", "dir", "sub", "n.txt"), []byte("nuovo"), 0o644)
	os.WriteFile(filepath.Join(base, "da", "f"), []byte("file"), 0o644)
	os.MkdirAll(filepath.Join(base, "a", "dir"), 0o755)
	os.WriteFile(filepath.Join(base, "a", "dir", "vecchio.txt"), []byte("x"), 0o644)
	os.MkdirAll(filepath.Join(base, "a", "f", "dentro"), 0o755)
	tr := &Transfer{From: Local{}, A: Local{}, Paths: []string{filepath.Join(base, "da", "dir"), filepath.Join(base, "da", "f")}, Folder: filepath.Join(base, "a"), Conflict: Replace}
	if _, err := tr.Run(context.Background()); err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(filepath.Join(base, "a", "dir", "vecchio.txt")); err == nil {
		t.Error("la cartella vecchia è rimasta")
	}
	if b, _ := os.ReadFile(filepath.Join(base, "a", "dir", "sub", "n.txt")); string(b) != "nuovo" {
		t.Error("cartella non copiata")
	}
	if b, _ := os.ReadFile(filepath.Join(base, "a", "f")); string(b) != "file" {
		t.Error("file al posto della cartella non copiato")
	}
	// /x/x copiata in / con replace: si perderebbe la sorgente
	os.MkdirAll(filepath.Join(base, "x", "x"), 0o755)
	os.WriteFile(filepath.Join(base, "x", "x", "k"), []byte("k"), 0o644)
	tr = &Transfer{From: Local{}, A: Local{}, Paths: []string{filepath.Join(base, "x", "x")}, Folder: base, Conflict: Replace}
	if _, err := tr.Run(context.Background()); err == nil {
		t.Error("sostituita una cartella che contiene la sorgente")
	}
	if _, err := os.Stat(filepath.Join(base, "x", "x", "k")); err != nil {
		t.Error("sorgente persa")
	}
}
