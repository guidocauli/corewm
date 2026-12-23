package confronto

import (
	"fmt"
	"math/rand"
	"strings"
	"testing"
	"time"
)

// i tratti uguali devono essere uguali davvero e coprire tutto
func controlla(t *testing.T, a, b []int, l []Tratto) {
	t.Helper()
	i, j := 0, 0
	for _, x := range append(append([]Tratto{}, l...), Tratto{len(a), len(a), len(b), len(b)}) {
		if x.A0-i != x.B0-j || x.A0 < i {
			t.Fatalf("tratti sfasati: %v in %v (%v %v)", x, l, a, b)
		}
		for ; i < x.A0; i, j = i+1, j+1 {
			if a[i] != b[j] {
				t.Fatalf("dati per uguali %d e %d: %v (%v %v)", i, j, l, a, b)
			}
		}
		i, j = x.A1, x.B1
	}
}

func TestCaso(t *testing.T) {
	r := rand.New(rand.NewSource(1))
	for k := 0; k < 4000; k++ {
		a := make([]int, r.Intn(14))
		for i := range a {
			a[i] = r.Intn(2 + k%9)
		}
		b := append([]int{}, a...)
		for q := r.Intn(6); q > 0; q-- {
			i := r.Intn(len(b) + 1)
			if r.Intn(2) == 0 || i == len(b) {
				b = append(b[:i], append([]int{r.Intn(9)}, b[i:]...)...)
			} else {
				b = append(b[:i], b[i+1:]...)
			}
		}
		controlla(t, a, b, Diverse(a, b))
	}
}

func TestConfronta(t *testing.T) {
	d := func(a, b string, o Opzioni) string { return strings.TrimSpace(fmt.Sprint(Confronta(a, b, o))) }
	for _, c := range []struct {
		a, b  string
		o     Opzioni
		vuole string
	}{
		{"a\nb", "a\nb", Opzioni{}, "[]"},
		{"", "", Opzioni{}, "[]"},
		{"a\nc", "a\nb\nc", Opzioni{}, "[{1 1 1 2 []}]"},
		{"a\nb\nc", "a\nc", Opzioni{}, "[{1 2 1 1 []}]"},
		{"a  b", "a b ", Opzioni{Spazi: true}, "[]"},
		{"Ab", "aB", Opzioni{Maiuscole: true}, "[]"},
		{"a\n\nb", "a\nb", Opzioni{Vuote: true}, "[]"},
	} {
		if got := d(c.a, c.b, c.o); got != c.vuole {
			t.Errorf("%q %q: %s, non %s", c.a, c.b, got, c.vuole)
		}
	}
	// le righe simili si accoppiano, anche se in mezzo ce n'è una nuova
	l := Confronta("x\nporta = 22 # 😀 ssh\ny", "x\nnuova riga qui\nporta = 2222 # 😀 sftp\ny", Opzioni{})
	if len(l) != 1 || len(l[0].Coppie) != 1 {
		t.Fatalf("%+v", l)
	}
	p := l[0].Coppie[0]
	if p.A != 1 || p.B != 2 || fmt.Sprint(p.InA) != "[[8 10] [16 19]]" || fmt.Sprint(p.InB) != "[[8 12] [18 22]]" {
		t.Errorf("%+v", p)
	}
}

func TestTempo(t *testing.T) {
	// due testi grandi senza niente in comune, e uno uguale a parte poco
	var a, b, c []string
	for i := 0; i < 40000; i++ {
		a = append(a, fmt.Sprintf("riga %d", i%700))
		b = append(b, fmt.Sprintf("altra %d", i%500))
		if i%100 != 0 {
			c = append(c, a[i])
		}
	}
	A, B, C := strings.Join(a, "\n"), strings.Join(b, "\n"), strings.Join(c, "\n")
	q := time.Now()
	Confronta(A, B, Opzioni{})
	if n := len(Confronta(A, C, Opzioni{})); n != 400 {
		t.Errorf("differenze: %d", n)
	}
	if d := time.Since(q); d > 3*time.Second {
		t.Errorf("ci ha messo %v", d)
	} else {
		t.Log(d)
	}
}
