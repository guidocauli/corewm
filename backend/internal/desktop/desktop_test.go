// Core:WM — Guido Cauli <guido.cauli@gmail.com>
package desktop

import (
	"os"
	"path/filepath"
	"reflect"
	"testing"
)

func write(t *testing.T, p, text string) {
	t.Helper()
	os.MkdirAll(filepath.Dir(p), 0o755)
	if err := os.WriteFile(p, []byte(text), 0o644); err != nil {
		t.Fatal(err)
	}
}

func TestSplit(t *testing.T) {
	cases := map[string][]string{
		`foot -e htop`:                   {"foot", "-e", "htop"},
		`"/opt/my app/bin" --x "a b" %U`: {"/opt/my app/bin", "--x", "a b", "%U"},
		`sh -c "echo \"ciao\" \$HOME"`:   {"sh", "-c", `echo "ciao" $HOME`},
		`app ""`:                         {"app", ""},
	}
	for in, expected := range cases {
		got, err := Split(in)
		if err != nil || !reflect.DeepEqual(got, expected) {
			t.Errorf("%q: %q %v", in, got, err)
		}
	}
	if _, err := Split(`app "aperto`); err == nil {
		t.Error("virgolette non chiuse accettate")
	}
}

func TestExpand(t *testing.T) {
	v := &Entry{Name: "Editor", Icon: "ed", File: "/x/ed.desktop"}
	c, _ := Expand(v, "ed %F --name=%c %i %k %%", []string{"a", "b"})
	if !reflect.DeepEqual(c, [][]string{{"ed", "a", "b", "--name=Editor", "--icon", "ed", "/x/ed.desktop", "%"}}) {
		t.Fatalf("%q", c)
	}
	c, _ = Expand(v, "ed %u", []string{"a", "b"})
	if len(c) != 2 || c[1][1] != "b" {
		t.Fatalf("%%u con due file: %q", c)
	}
	c, _ = Expand(v, "ed %f %d", nil)
	if !reflect.DeepEqual(c, [][]string{{"ed"}}) {
		t.Fatalf("senza file: %q", c)
	}
}

func TestReadFindCommands(t *testing.T) {
	// il nome tradotto dipende dalla lingua: non da quella di chi prova
	t.Setenv("LC_ALL", "it_IT.UTF-8")
	t.Setenv("LANG", "it_IT.UTF-8")
	d := t.TempDir()
	t.Setenv("XDG_DATA_HOME", filepath.Join(d, "dati"))
	t.Setenv("XDG_DATA_DIRS", filepath.Join(d, "sistema"))
	t.Setenv("LANG", "it_IT.UTF-8")
	t.Setenv("XDG_CURRENT_DESKTOP", "CoreWM")
	write(t, filepath.Join(d, "sistema/applications/hx.desktop"), `[Desktop Entry]
Type=Application
Name=Helix
Name[it]=Helix (it)
Exec=hx %F
Terminal=true
Actions=nuovo;

[Desktop Action nuovo]
Name=New
Name[it]=Nuovo
Exec=hx --nuovo
`)
	write(t, filepath.Join(d, "sistema/applications/kde/foo.desktop"), "[Desktop Entry]\nType=Application\nName=Foo\nExec=foo\n")
	// la copia personale vince
	write(t, filepath.Join(d, "dati/applications/hx.desktop"), "[Desktop Entry]\nType=Application\nName=Mio\nExec=hx\nTerminal=true\n")

	v, err := Find("hx")
	if err != nil || v.Name != "Mio" {
		t.Fatalf("personale non prima: %+v %v", v, err)
	}
	os.Remove(filepath.Join(d, "dati/applications/hx.desktop"))
	v, err = Find("hx.desktop")
	if err != nil || v.Name != "Helix (it)" || len(v.Actions) != 1 || v.Actions[0].Name != "Nuovo" {
		t.Fatalf("%+v %v", v, err)
	}
	if _, err := Find("kde-foo"); err != nil {
		t.Fatalf("id con sottocartella: %v", err)
	}
	term := func(title string, argv ...string) []string {
		return append([]string{"foot", "-T", title, "-e"}, argv...)
	}
	c, err := Commands(v, "", []string{"/tmp/a"}, term)
	if err != nil || !reflect.DeepEqual(c[0], []string{"foot", "-T", "Helix (it)", "-e", "hx", "/tmp/a"}) {
		t.Fatalf("%q %v", c, err)
	}
	c, err = Commands(v, "nuovo", nil, term)
	if err != nil || c[0][len(c[0])-1] != "--nuovo" {
		t.Fatalf("azione: %q %v", c, err)
	}
	if _, err := Commands(v, "manca", nil, term); err == nil {
		t.Fatal("azione inesistente accettata")
	}
}

func TestAutostart(t *testing.T) {
	d := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", filepath.Join(d, "utente"))
	t.Setenv("XDG_CONFIG_DIRS", filepath.Join(d, "etc"))
	t.Setenv("XDG_CURRENT_DESKTOP", "CoreWM")
	a := func(name, extra string) string {
		return "[Desktop Entry]\nType=Application\nName=" + name + "\nExec=true\n" + extra
	}
	write(t, filepath.Join(d, "etc/autostart/si.desktop"), a("si", ""))
	write(t, filepath.Join(d, "etc/autostart/gnome.desktop"), a("gnome", "OnlyShowIn=GNOME;\n"))
	write(t, filepath.Join(d, "etc/autostart/no-corewm.desktop"), a("no", "NotShowIn=CoreWM;KDE;\n"))
	write(t, filepath.Join(d, "etc/autostart/spento.desktop"), a("spento", ""))
	write(t, filepath.Join(d, "utente/autostart/spento.desktop"), a("spento", "Hidden=true\n"))
	write(t, filepath.Join(d, "etc/autostart/manca.desktop"), a("manca", "TryExec=/non/esiste\n"))
	write(t, filepath.Join(d, "etc/autostart/disattivo.desktop"), a("disattivo", "X-GNOME-Autostart-enabled=false\n"))
	write(t, filepath.Join(d, "etc/autostart/core.desktop"), a("core", "OnlyShowIn=CoreWM;\n"))
	var names []string
	for _, v := range Autostart() {
		names = append(names, v.Name)
	}
	if !reflect.DeepEqual(names, []string{"core", "si"}) {
		t.Fatalf("autostart: %v", names)
	}
}
