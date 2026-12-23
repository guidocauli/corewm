package espr

import (
	"strings"
	"testing"
	"time"
)

func prova(t *testing.T, testo, mod, con string, r Richiesta) (string, Esito) {
	t.Helper()
	r.Modello, r.Sostituto = mod, &con
	c, err := Compila(r)
	if err != nil {
		t.Fatalf("%q: %v", mod, err)
	}
	e, err := c.Cerca(testo)
	if err != nil {
		t.Fatalf("%q: %v", mod, err)
	}
	return Applica(testo, e.Trovate), e
}

func TestSostituisci(t *testing.T) {
	re := Richiesta{Regex: true, Maiuscole: true}
	for _, c := range []struct {
		testo, mod, con, vuole string
		r                      Richiesta
	}{
		{"a.b axb", "a.b", "X", "X axb", Richiesta{Maiuscole: true}},
		{"Ciao CIAO", "ciao", "$1", "$1 $1", Richiesta{}},
		{"Ciao CIAO", "CIAO", "x", "Ciao x", Richiesta{Maiuscole: true}},
		{"$x x$x", "$x", "y", "y x$x", Richiesta{Parola: true, Maiuscole: true}},
		{"a\nb", `a\nb`, `x\ty`, "x\ty", Richiesta{Esteso: true}},
		{"C:\\x", `\x`, "y", "C:y", Richiesta{}},
		{"a # b", "a # b", "y", "y", Richiesta{}},
		// espressioni
		{"nome=uno\nnome=due", `^(\w+)=(.*)$`, "$2: ${1}", "uno: nome\ndue: nome", re},
		{"uno due", `(?<a>\w+) (?P<b>\w+)`, `$<b> ${a}`, "due uno", re},
		// i gruppi con nome contano insieme agli altri, da sinistra
		{"ab", `(?<x>a)(b)`, "$2$1${x}", "baa", re},
		{"abab", `(?<x>a)(b)\k<x>(?P=x)?b`, "<$1$2>", "<ab>", re},
		{"[(a", `[](?<n>]*(?<y>a)`, "$1", "[a", re},
		{"xb a", `(?<q>x)?(?(q)b|a)`, "-", "- -", re},
		{"foobar barbar", `(?<=foo)bar`, "X", "fooX barbar", re},
		{"foobar foobaz", `foo(?!bar)`, "X", "foobar Xbaz", re},
		{"aa bb ab", `(\w)\1`, "<$&>", "<aa> <bb> ab", re},
		{"èàì 123", `\p{L}+`, "x", "x 123", re},
		{"Uno UNO", `(?i)uno`, "x", "x x", re},
		{"a\n\nb", `a(?s:.*)b`, "x", "x", re},
		{"a\nb", `a.b`, "x", "x", Richiesta{Regex: true, PuntoRighe: true}},
		{"uno\ndue", `^`, "# ", "# uno\n# due", re},
		{"uno\ndue", `$`, ";", "uno;\ndue;", re},
		{"uno\n\n\ndue\n", `\n{2,}`, `\n`, "uno\ndue\n", re},
		{"mario rossi", `(\w+) (\w+)`, `\u$1 \U$2\E!`, "Mario ROSSI!", re},
		{"ABC", `(\w+)`, `\L$1`, "abc", re},
		{"a1", `(a)(1)`, `$12 $$ \$ $9 $z`, "a2 $ $  $z", re},
		{"ab12", `[[:alpha:]]+`, "x", "x12", re},
		{"a€b", `\x{20AC}`, `\x{41}`, "aAb", re},
		{"😀 x 😀 y", `x|y`, "z", "😀 z 😀 z", re},
		{"aaa", `a*?`, "-", "-a-a-a-", re},
		{"foo", "(?x) f o+ # commento", "x", "x", Richiesta{Regex: true, Parola: true}},
	} {
		if got, _ := prova(t, c.testo, c.mod, c.con, c.r); got != c.vuole {
			t.Errorf("%q /%s/ → %q: %q, non %q", c.testo, c.mod, c.con, got, c.vuole)
		}
	}
}

func TestPosizioni(t *testing.T) {
	// UTF-16: ogni emoji vale due
	_, e := prova(t, "😀ab\n😀😀ab", "ab", "x", Richiesta{Righe: true})
	if len(e.Trovate) != 2 || e.Trovate[0].Da != 2 || e.Trovate[1].Da != 9 || e.Trovate[1].A != 11 {
		t.Fatalf("posizioni: %+v", e.Trovate)
	}
	if x := e.Trovate[1]; x.Riga != 2 || x.Testo != "😀😀ab" || x.In != 4 || x.Lungo != 2 {
		t.Errorf("riga: %+v", x)
	}
	// nella selezione, con il contesto fuori
	_, e = prova(t, "xa xa xa", `(?<=x)a`, "b", Richiesta{Regex: true, Da: 4, A: 5})
	if len(e.Trovate) != 1 || e.Trovate[0].Da != 4 {
		t.Errorf("selezione: %+v", e.Trovate)
	}
	_, e = prova(t, "aaaa", "a", "b", Richiesta{Limite: 2})
	if len(e.Trovate) != 2 || !e.Troncata {
		t.Errorf("limite: %+v", e)
	}
	// una riga lunghissima si accorcia intorno
	_, e = prova(t, strings.Repeat("x", 5000)+"ago"+strings.Repeat("y", 5000), "ago", "b", Richiesta{Righe: true})
	if x := e.Trovate[0]; len(x.Testo) > lungoRiga || x.Testo[x.In:x.In+x.Lungo] != "ago" || x.Col != 5001 {
		t.Errorf("riga lunga: %+v", x)
	}
}

func TestErrori(t *testing.T) {
	for _, m := range []string{"(", "a)", "[a", "*a", `(?<n`, `\p{Boh}`, `(a)\2`} {
		if _, err := Compila(Richiesta{Modello: m, Regex: true}); err == nil {
			t.Errorf("%q: niente errore", m)
		}
	}
	if _, err := Compila(Richiesta{}); err == nil {
		t.Error("vuota: niente errore")
	}
	// un'espressione che esplode si ferma
	c, err := Compila(Richiesta{Modello: `(a+)+$`, Regex: true})
	if err != nil {
		t.Fatal(err)
	}
	q := time.Now()
	if _, err = c.Cerca(strings.Repeat("a", 60) + "b"); err != ErrLento {
		t.Errorf("lenta: %v", err)
	}
	if d := time.Since(q); d > Attesa*3 {
		t.Errorf("ci ha messo %v", d)
	}
}

func BenchmarkGrande(b *testing.B) {
	s := strings.Repeat("una riga di prova con qualche parola in mezzo\n", 45000)
	c, _ := Compila(Richiesta{Modello: `\bpro\w+`, Regex: true, Limite: 20000, Righe: true})
	for i := 0; i < b.N; i++ {
		c.Cerca(s)
	}
}
