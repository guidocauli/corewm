package sway

import (
	"encoding/json"
	"testing"
)

const albero = `{"type":"root","nodes":[
 {"type":"output","name":"__i3","nodes":[]},
 {"type":"output","name":"HDMI-1","current_workspace":"1","rect":{"x":0,"y":0,"width":1440,"height":900},"nodes":[
  {"type":"workspace","name":"1","layout":"splith","nodes":[
    {"id":5,"type":"con","name":"root@pve-01: ~","pid":10,"rect":{"x":12,"y":38,"width":687,"height":798},"deco_rect":{"x":0,"y":0,"width":687,"height":26},"nodes":[]},
    {"id":20,"type":"con","layout":"tabbed","rect":{"x":707,"y":12,"width":687,"height":824},"deco_rect":{"x":0,"y":0,"width":0,"height":0},"nodes":[
      {"id":21,"type":"con","name":"a","pid":11,"rect":{"x":707,"y":38,"width":687,"height":798},"deco_rect":{"x":0,"y":0,"width":343,"height":26},"nodes":[]},
      {"id":22,"type":"con","name":"b","pid":12,"rect":{"x":707,"y":38,"width":687,"height":798},"deco_rect":{"x":343,"y":0,"width":344,"height":26},"nodes":[]}]}
  ],"floating_nodes":[
    {"id":6,"type":"floating_con","name":"guido@web-test: ~","pid":13,"rect":{"x":100,"y":30,"width":400,"height":300},"deco_rect":{"x":88,"y":-8,"width":400,"height":26},"nodes":[]},
    {"id":8,"type":"floating_con","name":"sopra","pid":14,"focused":true,"rect":{"x":150,"y":20,"width":400,"height":300},"deco_rect":{"x":0,"y":0,"width":400,"height":26},"nodes":[]}
  ]},
  {"type":"workspace","name":"2","nodes":[{"id":9,"type":"con","name":"nascosta","pid":15,"rect":{"x":0,"y":26,"width":10,"height":10},"deco_rect":{"x":0,"y":0,"width":10,"height":26},"nodes":[]}]}
 ]},
 {"type":"output","name":"DP-2","current_workspace":"5","rect":{"x":1440,"y":0,"width":1920,"height":1080},"nodes":[
  {"type":"workspace","name":"5","nodes":[
    {"id":30,"type":"con","name":"schermo intero","pid":16,"fullscreen_mode":1,"rect":{"x":1440,"y":26,"width":1920,"height":1054},"deco_rect":{"x":0,"y":0,"width":1920,"height":26},"nodes":[]},
    {"id":31,"type":"con","name":"destra","pid":17,"rect":{"x":1452,"y":38,"width":900,"height":500},"deco_rect":{"x":0,"y":0,"width":900,"height":26},"nodes":[]}]}
 ]}
]}`

func TestFinestreDa(t *testing.T) {
	var r nodoAlbero
	if err := json.Unmarshal([]byte(albero), &r); err != nil {
		t.Fatal(err)
	}
	l := finestreDa(r)
	per := map[int64]Finestra{}
	for _, f := range l {
		if _, doppia := per[f.ID]; doppia {
			t.Fatalf("finestra %d duplicata", f.ID)
		}
		per[f.ID] = f
	}
	if len(l) != 4 {
		t.Fatalf("attese 4 finestre (5, 6, 8, 31), trovate %d: %+v", len(l), l)
	}
	for _, escluse := range []int64{9, 21, 22, 30} {
		if _, c := per[escluse]; c {
			t.Errorf("la finestra %d non andava inclusa", escluse)
		}
	}
	if f := per[5]; f.Barra != (Rett{12, 12, 687, 26}) || f.Fluttuante || f.Host != "pve-01" {
		t.Errorf("tessera 5: %+v", f)
	}
	if f := per[6]; !f.Fluttuante || !f.Coperta {
		t.Errorf("la fluttuante 6 doveva risultare coperta dalla 8: %+v", f)
	}
	if f := per[8]; f.Coperta || !f.Attiva {
		t.Errorf("la fluttuante 8 è in cima: %+v", f)
	}
	if f := per[31]; f.Uscita != "DP-2" || f.Barra != (Rett{12, 12, 900, 26}) {
		t.Errorf("barra relativa al secondo schermo errata: %+v", f.Barra)
	}
}
