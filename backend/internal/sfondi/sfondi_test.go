package sfondi

import (
	"bytes"
	"testing"
)

var next = Colori{"#06080e", "#0f2a36", "#1f3242", "#19f0ff", "#ff2bd6"}

func TestLeggi(t *testing.T) {
	v, err := Leggi("neon:cells|cell=70|seed=4|glow=500")
	if err != nil || v != (Voce{"cells", 70, 4, 200}) {
		t.Errorf("%+v %v", v, err)
	}
	for _, s := range []string{"neon:", "neon:boh", "/a.png", "neon:cells|cell=x", "neon:cells|altro=3", "neon:cells|cell"} {
		if v, err := Leggi(s); err == nil {
			t.Errorf("%q accettato: %+v", s, v)
		}
	}
}

// ogni trama: stessa immagine con lo stesso seme, diversa con un altro, colori
// del tema presenti, chiaro resta chiaro, misure strane senza errori
func TestDisegna(t *testing.T) {
	for _, n := range Trame {
		v := Voce{n, 46, 1, 100}
		a, err := Disegna(v, next, 480, 270)
		if err != nil {
			t.Fatal(n, err)
		}
		b, _ := Disegna(v, next, 480, 270)
		if !bytes.Equal(a.Pix, b.Pix) {
			t.Errorf("%s: due disegni diversi con lo stesso seme", n)
		}
		v.Seme = 2
		if b, _ = Disegna(v, next, 480, 270); bytes.Equal(a.Pix, b.Pix) {
			t.Errorf("%s: il seme non cambia niente", n)
		}
		ciano, media := 0, 0
		for i := 0; i < len(a.Pix); i += 4 {
			r, g, bl := int(a.Pix[i]), int(a.Pix[i+1]), int(a.Pix[i+2])
			media += (r + g + bl) / 3
			if g > r+60 && bl > r+60 {
				ciano++
			}
		}
		if ciano < 50 {
			t.Errorf("%s: il colore primario non si vede (%d punti)", n, ciano)
		}
		if m := media / (480 * 270); m > 70 {
			t.Errorf("%s: troppo chiaro per stare sotto le finestre: %d", n, m)
		}
		c, _ := Disegna(v, Colori{"#eef3f7", "#dfe8ee", "#b8c6d0", "#006a80", "#b0128c"}, 480, 270)
		media = 0
		for i := 0; i < len(c.Pix); i += 4 {
			media += (int(c.Pix[i]) + int(c.Pix[i+1]) + int(c.Pix[i+2])) / 3
		}
		if m := media / (480 * 270); m < 170 {
			t.Errorf("%s: scuro con un tema chiaro: %d", n, m)
		}
		for _, d := range [][2]int{{16, 16}, {90, 700}, {700, 90}} {
			for _, cella := range []int{16, 160} {
				if _, err := Disegna(Voce{n, cella, 3, 200}, next, d[0], d[1]); err != nil {
					t.Errorf("%s %v: %v", n, d, err)
				}
			}
		}
	}
	if _, err := Disegna(Voce{"cells", 46, 1, 100}, next, 100000, 100000); err == nil {
		t.Error("misura enorme accettata")
	}
	if _, err := Disegna(Voce{"cells", 46, 1, 100}, Colori{}, 100, 100); err == nil {
		t.Error("colori vuoti accettati")
	}
}
