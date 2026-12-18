// Core:File — Guido Cauli <guido.cauli@gmail.com> — test delle azioni personalizzate

package fm

import (
	"context"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func preparaAzioni(t *testing.T, distro ...string) string {
	t.Helper()
	f := filepath.Join(t.TempDir(), "file-actions.toml")
	t.Setenv("COREWM_FILE_ACTIONS", f)
	vecchio, vecchioCerca := leggiOsRelease, cercaProgramma
	leggiOsRelease = func() []string { return distro }
	cercaProgramma = func(p string) (string, error) {
		if p == "manca" {
			return "", os.ErrNotExist
		}
		return "/usr/bin/" + p, nil
	}
	t.Cleanup(func() { leggiOsRelease, cercaProgramma = vecchio, vecchioCerca })
	return f
}

func trova(l []Azione, id string) *Azione {
	for i := range l {
		if l[i].ID == id {
			return &l[i]
		}
	}
	return nil
}

func TestAzioniDistro(t *testing.T) {
	preparaAzioni(t, "arch")
	l, err := Azioni("it", false)
	if err != nil {
		t.Fatal(err)
	}
	a := trova(l, "pacman-install")
	if a == nil || trova(l, "apt-install") != nil || a.Nome != "Installa o aggiorna il pacchetto" || !a.Root {
		t.Fatalf("%+v", l)
	}
	if !a.Vale([]string{"x-1.0-1-x86_64.pkg.tar.zst", "Y.PKG.TAR.ZST"}, []string{"", ""}, []bool{false, false}) {
		t.Fatal("pacchetti non riconosciuti")
	}
	if a.Vale([]string{"x.zst"}, []string{""}, []bool{false}) || a.Vale([]string{"d.pkg.tar.zst"}, []string{""}, []bool{true}) {
		t.Fatal("riconosce ciò che non deve")
	}
	preparaAzioni(t, "ubuntu", "debian")
	l, _ = Azioni("en", false)
	if trova(l, "apt-install") == nil || trova(l, "pacman-install") != nil || trova(l, "apt-install").Nome != "Install or update the package" {
		t.Fatal("debian")
	}
}

func TestAzioniUtente(t *testing.T) {
	f := preparaAzioni(t, "arch")
	os.WriteFile(f, []byte(`
[[action]]
id = "pacman-install"
disabled = true

[[action]]
id = "img"
name = "Ottimizza"
name_en = "Optimize"
mime = ["image/*"]
command = "optipng {files}"
multiple = true

[[action]]
id = "senza"
name = "manca il programma"
patterns = ["*.x"]
command = "manca {file}"

[[action]]
name = "incompleta"
`), 0o644)
	l, err := Azioni("en", false)
	if err != nil {
		t.Fatal(err)
	}
	if trova(l, "pacman-install") != nil || trova(l, "senza") != nil || len(l) != 3 {
		t.Fatalf("%+v", l)
	}
	img := trova(l, "img")
	if img.Nome != "Optimize" || !img.Vale([]string{"a.png", "b.jpg"}, []string{"image/png", "image/jpeg"}, []bool{false, false}) {
		t.Fatalf("%+v", img)
	}
	tutte, _ := Azioni("it", true)
	if p := trova(tutte, "pacman-install"); p == nil || !p.Spenta || !p.Modificata || trova(tutte, "senza").Presente {
		t.Fatal("tutte")
	}
	// salvare e togliere
	if err := SalvaAzione(Azione{ID: "pacman-install", Comando: "pacman -U {files}", Root: true, Uscita: true, Multipli: true, Conferma: false}); err != nil {
		t.Fatal(err)
	}
	if err := SalvaAzione(Azione{Nome: "Nuova", Modelli: []string{"*.iso"}, Comando: "echo {file}"}); err != nil {
		t.Fatal(err)
	}
	if err := SalvaAzione(Azione{Nome: "Rotta"}); err == nil {
		t.Fatal("azione incompleta salvata")
	}
	l, _ = Azioni("it", true)
	p := trova(l, "pacman-install")
	if p.Spenta || p.Comando != "pacman -U {files}" || p.Conferma || len(p.Modelli) != 3 {
		t.Fatalf("%+v", p)
	}
	b, _ := os.ReadFile(f)
	if strings.Contains(string(b), `pacman-install"`+"\n"+`name =`) || !strings.Contains(string(b), `confirm = false`) {
		t.Fatal(string(b))
	}
	if err := TogliAzione("pacman-install"); err != nil {
		t.Fatal(err)
	}
	l, _ = Azioni("it", true)
	if p := trova(l, "pacman-install"); p.Modificata || p.Comando != "pacman -U --noconfirm {files}" || !p.Conferma {
		t.Fatalf("%+v", p)
	}
	if trova(l, "img") == nil {
		t.Fatal("le altre azioni devono restare")
	}
}

func TestPrimoProgramma(t *testing.T) {
	for c, p := range map[string]string{"pacman -U {files}": "pacman", "LC_ALL=C apt-get install": "apt-get",
		"for i in 1 2; do x; done": "", "{file} --version": "", "echo ciao": ""} {
		if g := primoProgramma(c); g != p {
			t.Errorf("%q: %q", c, g)
		}
	}
}

func TestComponiEsegui(t *testing.T) {
	c := ComponiComando("ls {files} > {dir}/x; echo {name}", []string{"/a b/c'd.txt", "/e"}, "/tmp/d")
	if c != `ls '/a b/c'\''d.txt' '/e' > '/tmp/d'/x; echo 'c'\''d.txt'` {
		t.Fatal(c)
	}
	dir := t.TempDir()
	var out strings.Builder
	err := EseguiAzione(context.Background(), Azione{Comando: "echo ciao {name}; echo errore >&2"}, []string{filepath.Join(dir, "f g")}, dir, "", func(s string) { out.WriteString(s) })
	if err != nil || !strings.Contains(out.String(), "ciao f g") || !strings.Contains(out.String(), "errore") {
		t.Fatal(err, out.String())
	}
	err = EseguiAzione(context.Background(), Azione{Comando: "exit 3"}, []string{"x"}, dir, "", func(string) {})
	if err == nil || !strings.Contains(err.Error(), "3") {
		t.Fatal(err)
	}
	ctx, cancel := context.WithCancel(context.Background())
	cancel()
	if err := EseguiAzione(ctx, Azione{Comando: "sleep 5"}, []string{"x"}, dir, "", func(string) {}); err == nil {
		t.Fatal("annullata ma riuscita")
	}
}
