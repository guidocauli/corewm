// compat — Guido Cauli <guido.cauli@gmail.com>

package compat

import "testing"

func TestTranslate(t *testing.T) {
	s := &Schema{Children: map[string]*Schema{
		"layout": {Values: true},
		"rules":  {Free: true, Children: map[string]*Schema{"*": {Fn: Rule}}},
		"workspaces": {KeyFn: func(k string) string {
			if k == "tasto_centrale" {
				return "middle_click"
			}
			return k
		}, Children: map[string]*Schema{"middle_click": {Values: true}}},
	}}
	m := Translate(map[string]any{
		"disposizione": "pila",
		"layout":       "columns", // la voce attuale vince sulla vecchia
		"regole":       map[string]any{"note": "spazio=3, fluttuante"},
		"spazi":        map[string]any{"tasto_centrale": "sempre"},
		"terminale":    "foot",
	}, s)
	if m["layout"] != "columns" || m["terminal"] != "foot" {
		t.Fatalf("%v", m)
	}
	if r := m["rules"].(map[string]any); r["note"] != "workspace=3, floating" {
		t.Fatalf("regole: %v", r)
	}
	if w := m["workspaces"].(map[string]any); w["middle_click"] != "always" {
		t.Fatalf("spazi: %v", w)
	}
	if p, v := s.Entry("spazi.tasto_centrale", "sempre"); p != "workspaces.middle_click" || v != "always" {
		t.Fatalf("Entry: %s %s", p, v)
	}
	if p, v := s.Entry("disposizione", "colonne"); p != "layout" || v != "columns" {
		t.Fatalf("Entry: %s %s", p, v)
	}
	if Action("azione:chiudi") != "action:close" || Pipe("comando|10|uptime") != "command|10|uptime" || Last("/x.png|riempi") != "/x.png|fill" {
		t.Fatal("Action, Pipe o Last")
	}
}
