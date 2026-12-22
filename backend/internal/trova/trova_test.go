// Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
package trova

import (
	"context"
	"os"
	"path/filepath"
	"reflect"
	"sort"
	"testing"
)

func TestDividi(t *testing.T) {
	got := Dividi(`*.go  !*_test.go "nome con spazi" 'a b'`)
	want := []string{"*.go", "!*_test.go", "nome con spazi", "a b"}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("%q", got)
	}
}

func TestCorrisponde(t *testing.T) {
	casi := []struct {
		q, rel string
		ok     bool
	}{
		{"relaz", "doc/Relazione.pdf", true},  // testo: contenuto, maiuscole ignorate
		{"Relaz", "doc/relazione.pdf", false}, // con una maiuscola contano
		{"*.png", "a/b/foto.PNG", true},
		{"*.png", "foto.png.bak", false},
		{"*.{png,jpg}", "x.jpg", true},
		{"*.{png,jpg}", "x.gif", false},
		{"img_{a,b{1,2}}.*", "img_b2.txt", true},
		{"file?.txt", "file1.txt", true},
		{"file?.txt", "file12.txt", false},
		{"[ab]*.txt", "beta.txt", true},
		{"[!ab]*.txt", "beta.txt", false},
		{"src/**/*.go", "src/main.go", true},
		{"src/**/*.go", "src/a/b/main.go", true},
		{"src/**/*.go", "lib/src/main.go", false},
		{"**/test/*", "a/test/x", true},
		{"**/test/*", "test/x", true},
		{"src/*.go", "src/a/main.go", false},
		{"*.go !*_test.go", "a_test.go", false},
		{"*.go !*_test.go", "a.go", true},
		{"!*.go", "a.go", false},
		{`\*.txt`, "*.txt", true},
		{`\*.txt`, "a.txt", false},
		{"[abc", "[abc", true}, // classe non chiusa: carattere
	}
	for _, c := range casi {
		r, err := Compila(c.q, nil)
		if err != nil {
			t.Fatalf("%q: %v", c.q, err)
		}
		if got := r.Corrisponde(c.rel, false); got != c.ok {
			t.Errorf("%q su %q: %v, atteso %v", c.q, c.rel, got, c.ok)
		}
	}
	r, _ := Compila("foto", []string{"*.png"})
	if r.Corrisponde("foto.jpg", false) || !r.Corrisponde("foto.png", false) || !r.Corrisponde("foto", true) {
		t.Error("tipi: solo i file del tipo, le cartelle sempre")
	}
	if r, _ := Compila("src/**/*.go", nil); !r.Profonda() {
		t.Error("un modello con / scende da sé")
	}
	if r, _ := Compila("!*.go", nil); !r.Vuota() {
		t.Error("solo esclusioni: vuota")
	}
}

func TestCerca(t *testing.T) {
	d := t.TempDir()
	for _, f := range []string{"a.go", "b.txt", "sub/c.go", "sub/deep/d.go", ".nasc/e.go", "sub/.f.go"} {
		p := filepath.Join(d, f)
		os.MkdirAll(filepath.Dir(p), 0o755)
		os.WriteFile(p, []byte("x"), 0o644)
	}
	os.Symlink(d, filepath.Join(d, "sub", "giro")) // non si segue
	cerca := func(q string, o Opzioni) []string {
		r, err := Compila(q, nil)
		if err != nil {
			t.Fatal(err)
		}
		var l []string
		_, _, err = Cerca(context.Background(), d, r, o, func(v Voce) { l = append(l, v.Rel) })
		if err != nil {
			t.Fatal(err)
		}
		sort.Strings(l)
		return l
	}
	if got := cerca("*.go", Opzioni{}); !reflect.DeepEqual(got, []string{"a.go"}) {
		t.Errorf("solo la cartella: %q", got)
	}
	if got := cerca("*.go", Opzioni{Sottoalbero: true}); !reflect.DeepEqual(got, []string{"a.go", "sub/c.go", "sub/deep/d.go"}) {
		t.Errorf("sottoalbero: %q", got)
	}
	if got := cerca("*.go", Opzioni{Sottoalbero: true, Nascosti: true}); len(got) != 5 {
		t.Errorf("nascosti: %q", got)
	}
	if got := cerca("sub/**/*.go", Opzioni{}); !reflect.DeepEqual(got, []string{"sub/c.go", "sub/deep/d.go"}) {
		t.Errorf("percorso: %q", got)
	}
	if got := cerca("*.go", Opzioni{Sottoalbero: true, Profondita: 2}); !reflect.DeepEqual(got, []string{"a.go", "sub/c.go"}) {
		t.Errorf("profondità: %q", got)
	}
	if got := cerca("sub", Opzioni{Sottoalbero: true, SoloCartelle: true}); !reflect.DeepEqual(got, []string{"sub"}) {
		t.Errorf("cartelle: %q", got)
	}
	if got := cerca("sub/*.go", Opzioni{}); !reflect.DeepEqual(got, []string{"sub/c.go"}) {
		t.Errorf("percorso senza **: due livelli: %q", got)
	}
	if got := cerca(".nasc/*.go", Opzioni{}); !reflect.DeepEqual(got, []string{".nasc/e.go"}) {
		t.Errorf("percorso nascosto nominato: %q", got)
	}
	r, _ := Compila("*", nil)
	n, troncata, _ := Cerca(context.Background(), d, r, Opzioni{Sottoalbero: true, Limite: 2}, func(Voce) {})
	if n != 2 || !troncata {
		t.Errorf("limite: %d %v", n, troncata)
	}
	ctx, annulla := context.WithCancel(context.Background())
	annulla()
	if _, _, err := Cerca(ctx, d, r, Opzioni{Sottoalbero: true}, func(Voce) {}); err == nil {
		t.Error("annullata: errore atteso")
	}
}
