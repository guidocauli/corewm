// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0

package fonts

import (
	"os"
	"path/filepath"
	"reflect"
	"testing"
)

func TestGrid(t *testing.T) {
	d := t.TempDir()
	t.Setenv("COREWM_GRIGLIA", d)
	if g := FindGrid(); g != nil {
		t.Fatalf("cartella vuota: %+v", g)
	}
	// 21 non ha il Bold: non si usa
	for _, n := range []string{"CHM-18.ttf", "CHM-18b.ttf", "CHM-16.5.ttf", "CHM-16.5b.ttf", "CHM-21.ttf", "altro.ttf"} {
		if err := os.WriteFile(filepath.Join(d, n), nil, 0o644); err != nil {
			t.Fatal(err)
		}
	}
	g := FindGrid()
	if g == nil || g.Dir != d || !reflect.DeepEqual(g.Sizes, []float64{16.5, 18}) {
		t.Fatalf("griglia: %+v", g)
	}
	t.Setenv("COREWM_GRIGLIA", "../../../fonts/griglia")
	if g = FindGrid(); g == nil || len(g.Sizes) < 30 {
		t.Fatalf("font del repository: %+v", g)
	}
}
