// corewm-handy-tray — prove
// Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0

package main

import (
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strings"
	"testing"
	"time"

	"github.com/godbus/dbus/v5"
)

func TestImpostaBoolTieneIlResto(t *testing.T) {
	f := filepath.Join(t.TempDir(), "handy.toml")
	orig := "# commento\n\n[gesti]\nfps = 20\nsempre_in_ascolto = false   # a mano\n\n[abilitati]\nThumb_Up = true\nVictory = false\n\n[taratura]\nfermo = 0.06\n"
	os.WriteFile(f, []byte(orig), 0o644)
	if err := impostaBool(f, "abilitati", "Victory", true); err != nil {
		t.Fatal(err)
	}
	if err := impostaBool(f, "gesti", "sempre_in_ascolto", true); err != nil {
		t.Fatal(err)
	}
	// chiave nuova in una sezione che c'è: dopo l'ultima riga della sezione
	if err := impostaBool(f, "abilitati", "palm_far", false); err != nil {
		t.Fatal(err)
	}
	// sezione nuova: in fondo
	if err := impostaBool(f, "nuova", "x", true); err != nil {
		t.Fatal(err)
	}
	b, _ := os.ReadFile(f)
	atteso := "# commento\n\n[gesti]\nfps = 20\nsempre_in_ascolto = true   # a mano\n\n[abilitati]\nThumb_Up = true\nVictory = true\npalm_far = false\n\n[taratura]\nfermo = 0.06\n\n[nuova]\nx = true\n"
	if string(b) != atteso {
		t.Fatalf("file:\n%s\natteso:\n%s", b, atteso)
	}
	c := leggiConfig(f)
	if !valoreBool(c, "abilitati", "Victory", false) || valoreBool(c, "abilitati", "palm_far", true) ||
		!valoreBool(c, "abilitati", "manca", true) {
		t.Fatal("valori letti sbagliati")
	}
}

func TestImpostaBoolFileNuovo(t *testing.T) {
	f := filepath.Join(t.TempDir(), "sotto", "handy.toml")
	if err := impostaBool(f, "abilitati", "Victory", false); err != nil {
		t.Fatal(err)
	}
	c := leggiConfig(f)
	if valoreBool(c, "abilitati", "Victory", true) {
		t.Fatal("Victory dovrebbe essere false")
	}
}

func TestAvvio(t *testing.T) {
	t.Setenv("XDG_CONFIG_HOME", t.TempDir())
	if avvioAttivo() {
		t.Fatal("niente file: spento")
	}
	if err := impostaAvvio(true, "/usr/bin/corewm-handy-tray"); err != nil {
		t.Fatal(err)
	}
	if !avvioAttivo() {
		t.Fatal("acceso dopo impostaAvvio(true)")
	}
	b, _ := os.ReadFile(fileAvvio())
	if !strings.Contains(string(b), "Exec=/usr/bin/corewm-handy-tray\n") {
		t.Fatalf("voce: %s", b)
	}
	if err := impostaAvvio(false, ""); err != nil || avvioAttivo() {
		t.Fatal("spento dopo impostaAvvio(false)")
	}
	if err := impostaAvvio(false, ""); err != nil {
		t.Fatal("rimuovere due volte non è un errore")
	}
}

// i gesti come nell'interfaccia (Core.qml), stesso ordine
func TestGestiComeInterfaccia(t *testing.T) {
	b, err := os.ReadFile("../../../handy/Core.qml")
	if err != nil {
		t.Skip("Core.qml non trovato")
	}
	re := regexp.MustCompile(`\{ id: "([A-Za-z_]+)", key: "(ui\.hd_g_[a-z_]+)", ripetibile`)
	var qml []string
	for _, m := range re.FindAllStringSubmatch(string(b), -1) {
		qml = append(qml, m[1]+"="+m[2])
	}
	var nostri []string
	for _, g := range gesti {
		if g.id != "" {
			nostri = append(nostri, g.id+"="+g.chiave)
		}
	}
	if strings.Join(qml, ",") != strings.Join(nostri, ",") {
		t.Fatalf("gesti diversi:\nQML:  %v\ntray: %v", qml, nostri)
	}
}

// i valori di serie delle regolazioni come nel motore (PREDEFINITI)
func TestRegolazioniComeMotore(t *testing.T) {
	py, err := exec.LookPath("python3")
	if err != nil {
		t.Skip("python3 assente")
	}
	out, err := exec.Command(py, "-c", "import sys, json; sys.path.insert(0, '../../../handy'); import handy; print(json.dumps(handy.PREDEFINITI))").Output()
	if err != nil {
		t.Skip("handy.py non importabile: ", err)
	}
	var p map[string]map[string]any
	if err := json.Unmarshal(out, &p); err != nil {
		t.Fatal(err)
	}
	for _, r := range regolazioni {
		if v, ok := p["gesti"][r.chiave].(bool); !ok || v != r.serie {
			t.Errorf("%s: motore %v, tray %v", r.chiave, p["gesti"][r.chiave], r.serie)
		}
	}
	for _, g := range gesti {
		if g.id != "" {
			if v, ok := p["abilitati"][g.id].(bool); !ok || !v {
				t.Errorf("abilitati.%s: motore %v, tray true", g.id, p["abilitati"][g.id])
			}
		}
	}
}

func TestMenuLayout(t *testing.T) {
	m := &menu{}
	clic := make(chan bool, 2)
	m.imposta([]*voce{
		{testo: "a_b", attiva: true, spunta: 2},
		{separa: true, attiva: true},
		{testo: "sotto", attiva: true, figli: []*voce{{testo: "x", attiva: true, alClic: func() { clic <- true }}}},
	})
	rev, l, e := m.GetLayout(0, -1, nil)
	if e != nil || rev != 1 || len(l.Children) != 3 {
		t.Fatalf("layout: %v %v %v", rev, l, e)
	}
	primo := l.Children[0].Value().(layout)
	if primo.Props["label"].Value() != "a__b" || primo.Props["toggle-state"].Value() != int32(1) {
		t.Fatalf("voce: %v", primo.Props)
	}
	sotto := l.Children[2].Value().(layout)
	if sotto.Props["children-display"].Value() != "submenu" || len(sotto.Children) != 1 {
		t.Fatalf("sottomenu: %v", sotto)
	}
	// profondità 1: i figli senza i nipoti
	_, l1, _ := m.GetLayout(0, 1, nil)
	if len(l1.Children[2].Value().(layout).Children) != 0 {
		t.Fatal("profondità 1 con i nipoti")
	}
	// solo le proprietà chieste
	_, l2, _ := m.GetLayout(0, -1, []string{"label"})
	if _, ok := l2.Children[0].Value().(layout).Props["toggle-state"]; ok {
		t.Fatal("proprietà non chiesta")
	}
	if _, _, e := m.GetLayout(99, -1, nil); e == nil {
		t.Fatal("id inesistente senza errore")
	}
	// il segno di tipo che DBusMenu vuole
	if s := dbus.SignatureOf(l).String(); s != "(ia{sv}av)" {
		t.Fatalf("firma %s", s)
	}
	gp, _ := m.GetGroupProperties([]int32{1, 4}, nil)
	if len(gp) != 2 {
		t.Fatalf("gruppo: %v", gp)
	}
	m.evento(4, "hovered")
	m.evento(4, "clicked")
	select {
	case <-clic:
	case <-time.After(2 * time.Second):
		t.Fatal("clic non arrivato")
	}
	select {
	case <-clic:
		t.Fatal("hovered non deve fare il clic")
	case <-time.After(100 * time.Millisecond):
	}
}
