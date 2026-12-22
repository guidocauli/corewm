// Test di accessibilita — Core:WM — Guido Cauli <guido.cauli@gmail.com>
package accessibilita

import (
	"reflect"
	"testing"

	"corewm/internal/config"
)

func TestVariabili(t *testing.T) {
	g := config.General{Accessibility: map[string]string{"cursor_size": "48", "text_scale": "1.5", "screen_reader": "true"}}
	v := Variabili(g)
	want := map[string]string{"XCURSOR_SIZE": "48", "QT_FONT_DPI": "144", "QT_LINUX_ACCESSIBILITY_ALWAYS_ON": "1", "QT_ACCESSIBILITY": "1"}
	if !reflect.DeepEqual(v, want) {
		t.Fatal(v)
	}
	if v := Variabili(config.General{Accessibility: map[string]string{"text_scale": "1"}}); len(v) != 0 {
		t.Fatal(v)
	}
	for k := range want {
		trovata := false
		for _, x := range TutteLeChiavi {
			trovata = trovata || x == k
		}
		if !trovata {
			t.Fatalf("%s non è in TutteLeChiavi", k)
		}
	}
}

func TestValida(t *testing.T) {
	ok := [][2]string{{"magnifier", "false"}, {"zoom_step", "0.5"}, {"color_filter", "tritanopia"}, {"cursor_size", "96"}, {"text_scale", "2"}, {"slow_keys", "0"}, {"bounce_keys", "300"}, {"visual_bell", "true"}}
	for _, c := range ok {
		if err := config.ValidateAccessibility(c[0], c[1]); err != nil {
			t.Errorf("%v: %v", c, err)
		}
	}
	no := [][2]string{{"magnifier", "sì"}, {"zoom_step", "5"}, {"color_filter", "sepia"}, {"cursor_size", "8"}, {"text_scale", "x"}, {"slow_keys", "-1"}, {"keyboard", "true"}, {"prev_theme", "a\nb"}}
	for _, c := range no {
		if config.ValidateAccessibility(c[0], c[1]) == nil {
			t.Errorf("accettato: %v", c)
		}
	}
}
