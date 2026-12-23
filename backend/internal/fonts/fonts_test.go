package fonts

import (
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"

	"corewm/internal/config"
)

func TestParse(t *testing.T) {
	l := parse("Inter\t\tTrue\nJetBrains Mono\t100\tTrue\nJetBrains Mono\t\tTrue\nFixed\t100\tFalse\n.Nascosto\t\tTrue\nBrutto:nome\t\tTrue\nCoreHack Mono\t\tTrue\n")
	want := []Family{{"CoreHack Mono", true}, {"Inter", false}, {"JetBrains Mono", true}}
	if !reflect.DeepEqual(l, want) {
		t.Errorf("%+v", l)
	}
}

func TestTerminal(t *testing.T) {
	f := config.Font{Family: "Fira Code", Size: 10.5}
	for _, c := range []struct{ in, out string }{
		{"foot|-T|x|-e|sh", "foot|--font=Fira Code:size=10.5|-T|x|-e|sh"},
		{"systemd-cat|-t|corewm-app-foot|--|/usr/bin/foot", "systemd-cat|-t|corewm-app-foot|--|/usr/bin/foot|--font=Fira Code:size=10.5"},
		{"kitty", "kitty|-o|font_family=Fira Code|-o|font_size=10.5"},
		{"alacritty|-e|top", `alacritty|-o|font.normal.family="Fira Code"|-o|font.size=10.5|-e|top`},
		{"footclient", "footclient"},
		{"firefox|foot", "firefox|foot"},
		{"systemd-cat|-t|x", "systemd-cat|-t|x"},
	} {
		if g := strings.Join(Command(strings.Split(c.in, "|"), f), "|"); g != c.out {
			t.Errorf("%s → %s, attesa %s", c.in, g, c.out)
		}
	}
	if a := Command([]string{"foot"}, config.Font{}); len(a) != 1 {
		t.Errorf("senza scelta: %v", a)
	}
	if a := Command([]string{"foot"}, config.Font{Size: 12}); a[1] != "--font=monospace:size=12" {
		t.Errorf("solo il corpo: %v", a)
	}
}

// Le scelte arrivano a gsettings; tolte, tornano i valori di prima.
func TestApplyApps(t *testing.T) {
	d := t.TempDir()
	t.Setenv("XDG_STATE_HOME", d)
	os.WriteFile(filepath.Join(d, "gsettings"), []byte("#!/bin/sh\n"), 0o755)
	t.Setenv("PATH", d)
	vero := run
	defer func() { run = vero }()
	db := map[string]string{"font-name": "Cantarell 11", "document-font-name": "Cantarell 11", "monospace-font-name": "Source Code Pro 10"}
	scritture := 0
	run = func(_ string, a ...string) (string, error) {
		if a[0] == "set" {
			scritture++
			db[a[2]] = a[3]
			return "", nil
		}
		return "'" + db[a[2]] + "'", nil
	}
	g := config.General{}
	if err := ApplyApps(g); err != nil || scritture != 0 {
		t.Fatalf("senza scelte non si tocca niente: %v %d", err, scritture)
	}
	g.Fonts = map[string]string{"apps_size": "13"}
	if err := ApplyApps(g); err != nil {
		t.Fatal(err)
	}
	if db["font-name"] != "Cantarell 13" || db["monospace-font-name"] != "Source Code Pro 10" {
		t.Errorf("%v", db)
	}
	g.Fonts = map[string]string{"apps": "Noto Sans"}
	ApplyApps(g)
	// il corpo tolto torna quello di prima, non l'ultimo
	if db["font-name"] != "Noto Sans 11" {
		t.Errorf("%v", db)
	}
	n := scritture
	ApplyApps(g)
	if scritture != n {
		t.Error("riscrive anche senza cambi")
	}
	g.Fonts = nil
	ApplyApps(g)
	if db["font-name"] != "Cantarell 11" || db["document-font-name"] != "Cantarell 11" {
		t.Errorf("non torna il carattere di prima: %v", db)
	}
	if _, err := os.Stat(stateFile()); err == nil {
		t.Error("lo stato resta")
	}
}
