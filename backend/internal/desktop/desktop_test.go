// Core:WM — Guido Cauli <guido.cauli@gmail.com>
package desktop

import (
	"os"
	"path/filepath"
	"reflect"
	"testing"
)

func scrivi(t *testing.T, p, testo string) {
	t.Helper()
	os.MkdirAll(filepath.Dir(p), 0o755)
	if err := os.WriteFile(p, []byte(testo), 0o644); err != nil {
		t.Fatal(err)
	}
}

func TestDividi(t *testing.T) {
	casi := map[string][]string{
		`foot -e htop`:                   {"foot", "-e", "htop"},
		`"/opt/my app/bin" --x "a b" %U`: {"/opt/my app/bin", "--x", "a b", "%U"},
		`sh -c "echo \"ciao\" \$HOME"`:   {"sh", "-c", `echo "ciao" $HOME`},
		`app ""`:                         {"app", ""},
	}
	for in, atteso := range casi {
		got, err := Dividi(in)
		if err != nil || !reflect.DeepEqual(got, atteso) {
			t.Errorf("%q: %q %v", in, got, err)
		}
	}
	if _, err := Dividi(`app "aperto`); err == nil {
		t.Error("virgolette non chiuse accettate")
	}
}

func TestEspandi(t *testing.T) {
	v := &Voce{Nome: "Editor", Icona: "ed", File: "/x/ed.desktop"}
	c, _ := Espandi(v, "ed %F --name=%c %i %k %%", []string{"a", "b"})
	if !reflect.DeepEqual(c, [][]string{{"ed", "a", "b", "--name=Editor", "--icon", "ed", "/x/ed.desktop", "%"}}) {
		t.Fatalf("%q", c)
	}
	c, _ = Espandi(v, "ed %u", []string{"a", "b"})
	if len(c) != 2 || c[1][1] != "b" {
		t.Fatalf("%%u con due file: %q", c)
	}
	c, _ = Espandi(v, "ed %f %d", nil)
	if !reflect.DeepEqual(c, [][]string{{"ed"}}) {
		t.Fatalf("senza file: %q", c)
	}
}

func TestLeggiTrovaComandi(t *testing.T) {
	d := t.TempDir()
	t.Setenv("XDG_DATA_HOME", filepath.Join(d, "dati"))
	t.Setenv("XDG_DATA_DIRS", filepath.Join(d, "sistema"))
	t.Setenv("LANG", "it_IT.UTF-8")
	t.Setenv("XDG_CURRENT_DESKTOP", "CoreWM")
	scrivi(t, filepath.Join(d, "sistema/applications/hx.desktop"), `[Desktop Entry]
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
	scrivi(t, filepath.Join(d, "sistema/applications/kde/foo.desktop"), "[Desktop Entry]\nType=Application\nName=Foo\nExec=foo\n")
	// la copia personale vince
	scrivi(t, filepath.Join(d, "dati/applications/hx.desktop"), "[Desktop Entry]\nType=Application\nName=Mio\nExec=hx\nTerminal=true\n")

	v, err := Trova("hx")
	if err != nil || v.Nome != "Mio" {
		t.Fatalf("personale non prima: %+v %v", v, err)
	}
	os.Remove(filepath.Join(d, "dati/applications/hx.desktop"))
	v, err = Trova("hx.desktop")
	if err != nil || v.Nome != "Helix (it)" || len(v.Azioni) != 1 || v.Azioni[0].Nome != "Nuovo" {
		t.Fatalf("%+v %v", v, err)
	}
	if _, err := Trova("kde-foo"); err != nil {
		t.Fatalf("id con sottocartella: %v", err)
	}
	term := func(titolo string, argv ...string) []string {
		return append([]string{"foot", "-T", titolo, "-e"}, argv...)
	}
	c, err := Comandi(v, "", []string{"/tmp/a"}, term)
	if err != nil || !reflect.DeepEqual(c[0], []string{"foot", "-T", "Helix (it)", "-e", "hx", "/tmp/a"}) {
		t.Fatalf("%q %v", c, err)
	}
	c, err = Comandi(v, "nuovo", nil, term)
	if err != nil || c[0][len(c[0])-1] != "--nuovo" {
		t.Fatalf("azione: %q %v", c, err)
	}
	if _, err := Comandi(v, "manca", nil, term); err == nil {
		t.Fatal("azione inesistente accettata")
	}
}

func TestAutostart(t *testing.T) {
	d := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", filepath.Join(d, "utente"))
	t.Setenv("XDG_CONFIG_DIRS", filepath.Join(d, "etc"))
	t.Setenv("XDG_CURRENT_DESKTOP", "CoreWM")
	a := func(nome, extra string) string {
		return "[Desktop Entry]\nType=Application\nName=" + nome + "\nExec=true\n" + extra
	}
	scrivi(t, filepath.Join(d, "etc/autostart/si.desktop"), a("si", ""))
	scrivi(t, filepath.Join(d, "etc/autostart/gnome.desktop"), a("gnome", "OnlyShowIn=GNOME;\n"))
	scrivi(t, filepath.Join(d, "etc/autostart/no-corewm.desktop"), a("no", "NotShowIn=CoreWM;KDE;\n"))
	scrivi(t, filepath.Join(d, "etc/autostart/spento.desktop"), a("spento", ""))
	scrivi(t, filepath.Join(d, "utente/autostart/spento.desktop"), a("spento", "Hidden=true\n"))
	scrivi(t, filepath.Join(d, "etc/autostart/manca.desktop"), a("manca", "TryExec=/non/esiste\n"))
	scrivi(t, filepath.Join(d, "etc/autostart/disattivo.desktop"), a("disattivo", "X-GNOME-Autostart-enabled=false\n"))
	scrivi(t, filepath.Join(d, "etc/autostart/core.desktop"), a("core", "OnlyShowIn=CoreWM;\n"))
	var nomi []string
	for _, v := range Autostart() {
		nomi = append(nomi, v.Nome)
	}
	if !reflect.DeepEqual(nomi, []string{"core", "si"}) {
		t.Fatalf("autostart: %v", nomi)
	}
}
