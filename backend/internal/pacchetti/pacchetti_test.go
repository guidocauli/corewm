// Test di pacchetti — Core:WM — Guido Cauli <guido.cauli@gmail.com>
package pacchetti

import (
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
)

func TestFreccia(t *testing.T) {
	out := "linux 6.12.1.arch1-1 -> 6.12.4.arch1-1\nmesa 1:24.2.7-1 -> 1:24.3.1-1\n:: riga strana\n"
	a := leggiFreccia(out, "system")
	if len(a) != 2 || a[1] != (Aggiornamento{"mesa", "1:24.2.7-1", "1:24.3.1-1", "system"}) {
		t.Fatalf("%+v", a)
	}
}

func TestApt(t *testing.T) {
	out := "Listing...\nbash/noble-updates 5.2.21-2ubuntu4.1 amd64 [upgradable from: 5.2.21-2ubuntu4]\nlibc6/noble-security,noble-updates 2.39-0ubuntu8.4 amd64 [upgradable from: 2.39-0ubuntu8.3]\n"
	a := leggiApt(out)
	if len(a) != 2 || a[0] != (Aggiornamento{"bash", "5.2.21-2ubuntu4", "5.2.21-2ubuntu4.1", "system"}) || a[1].Nome != "libc6" {
		t.Fatalf("%+v", a)
	}
}

func TestDnf(t *testing.T) {
	out := "\nkernel.x86_64          6.12.5-200.fc41     updates\nkernel.i686 6.12.5-200.fc41 updates\nglibc.x86_64 2.40-12.fc41 updates\nObsoleting Packages\nfoo.x86_64 1-1 updates\n"
	a := leggiDnf(out)
	if len(a) != 2 || a[0].Nome != "kernel" || a[0].A != "6.12.5-200.fc41" || a[1].Nome != "glibc" {
		t.Fatalf("%+v", a)
	}
}

func TestZypper(t *testing.T) {
	out := "S | Repository | Name | Current Version | Available Version | Arch\n--+-----------+------+---+---+---\nv | Main | vim  | 9.1.0-1 | 9.1.1-1 | x86_64\n"
	a := leggiZypper(out)
	if len(a) != 1 || a[0] != (Aggiornamento{"vim", "9.1.0-1", "9.1.1-1", "system"}) {
		t.Fatalf("%+v", a)
	}
}

func TestFlatpak(t *testing.T) {
	a := leggiFlatpak("org.gimp.GIMP\t3.0.2\norg.gimp.GIMP\t3.0.2\norg.gnome.Platform\t\n", map[string]string{"org.gimp.GIMP": "3.0.0"})
	if len(a) != 2 || a[0] != (Aggiornamento{"org.gimp.GIMP", "3.0.0", "3.0.2", "flatpak"}) || a[1].Nome != "org.gnome.Platform" {
		t.Fatalf("%+v", a)
	}
	r := leggiFlatpakSearch("org.gimp.GIMP\tGIMP\tImage editor\t3.0.2\tflathub,altro\n", map[string]bool{"org.gimp.GIMP": true})
	if len(r) != 1 || r[0].Remoto != "flathub" || !r[0].Installato || r[0].Titolo != "GIMP" {
		t.Fatalf("%+v", r)
	}
}

func TestRicerche(t *testing.T) {
	p := leggiPacmanSs("extra/vim 9.1.0-1 [installed]\n    Vi Improved\nextra/gvim 9.1.0-1\n    Vi con GTK\n")
	if len(p) != 2 || !p[0].Installato || p[0].Descrizione != "Vi Improved" || p[1].Installato || p[1].Nome != "gvim" {
		t.Fatalf("%+v", p)
	}
	a := leggiAptSearch("vim - Vi IMproved - enhanced vi editor\nvim-gtk3 - GTK3 GUI\n")
	if len(a) != 2 || a[0].Descrizione != "Vi IMproved - enhanced vi editor" {
		t.Fatalf("%+v", a)
	}
	d4 := leggiDnfSearch("=== Name Exactly Matched: vim ===\nvim-enhanced.x86_64 : A version of the VIM editor\nvim-enhanced.i686 : A version of the VIM editor\n")
	d5 := leggiDnfSearch("Matched fields: name (exact)\n vim-enhanced.x86_64\tA version of the VIM editor\n")
	if len(d4) != 1 || len(d5) != 1 || d4[0] != d5[0] || d4[0].Nome != "vim-enhanced" {
		t.Fatalf("%+v %+v", d4, d5)
	}
	z := leggiZypperSearch("S  | Name | Type    | Version | Arch   | Repository\n---+------+---------+---------+--------+-----\ni+ | vim  | package | 9.1-1   | x86_64 | Main\n   | vim  | srcpackage | 9.1-1 | noarch | Src\n")
	if len(z) != 1 || !z[0].Installato {
		t.Fatalf("%+v", z)
	}
	o := ordinaPerNome([]Pacchetto{{Nome: "neovim"}, {Nome: "xvim-plugin"}, {Nome: "vim"}, {Nome: "vimb"}}, "vim")
	if o[0].Nome != "vim" || o[1].Nome != "vimb" {
		t.Fatalf("%+v", o)
	}
}

func TestNomi(t *testing.T) {
	for _, n := range []string{"vim", "gcc-c++", "libstdc++6", "lib32-mesa", "org.gimp.GIMP", "python3.12", "@development-tools"} {
		if !NomeValido(n) {
			t.Errorf("valido: %s", n)
		}
	}
	for _, n := range []string{"", "-x", "--all", "a b", "a;b", "a\nb", "$(x)"} {
		if NomeValido(n) {
			t.Errorf("non valido: %q", n)
		}
	}
}

func TestComando(t *testing.T) {
	g := Gestore{Sistema: "apt"}
	c, env, err := Comando(g, "install", []string{"vim"})
	if err != nil || c[0] != "apt-get" || c[len(c)-2] != "--" || c[len(c)-1] != "vim" || len(env) == 0 {
		t.Fatalf("%v %v %v", c, env, err)
	}
	if _, _, err := Comando(g, "install", []string{"-y"}); err == nil {
		t.Fatal("nome con - accettato")
	}
	if _, _, err := Comando(g, "install", nil); err == nil {
		t.Fatal("install senza nomi")
	}
	c, _, _ = Comando(Gestore{Sistema: "pacman"}, "refresh", nil)
	if strings.Join(c, " ") != "pacman -Syu --noconfirm" {
		t.Fatalf("%v", c)
	}
	dir := t.TempDir()
	osRelease = filepath.Join(dir, "os-release")
	defer func() { osRelease = "/etc/os-release" }()
	os.WriteFile(osRelease, []byte("ID=\"opensuse-tumbleweed\"\nPRETTY_NAME=\"openSUSE Tumbleweed\"\n"), 0o644)
	c, _, _ = Comando(Gestore{Sistema: "zypper"}, "upgrade", nil)
	if !reflect.DeepEqual(c, []string{"zypper", "-n", "dup"}) {
		t.Fatalf("%v", c)
	}
	if distro() != "openSUSE Tumbleweed" {
		t.Fatal(distro())
	}
	if _, _, err := Comando(Gestore{}, "upgrade", nil); err == nil {
		t.Fatal("senza gestore")
	}
	f, err := ComandoFlatpak("install", "flathub", []string{"org.gimp.GIMP"})
	if err != nil || f[len(f)-2] != "flathub" {
		t.Fatalf("%v %v", f, err)
	}
	if _, err := ComandoFlatpak("install", "--user", []string{"x"}); err == nil {
		t.Fatal("remoto con -")
	}
}

func TestRiavvio(t *testing.T) {
	dir := t.TempDir()
	fileRiavvio = filepath.Join(dir, "reboot-required")
	moduli = filepath.Join(dir, "moduli")
	defer func() { fileRiavvio = "/var/run/reboot-required"; moduli = "/usr/lib/modules" }()
	if Riavvio(t.Context(), Gestore{Sistema: "apt"}) {
		t.Fatal("riavvio senza file")
	}
	os.WriteFile(fileRiavvio, nil, 0o644)
	if !Riavvio(t.Context(), Gestore{Sistema: "apt"}) {
		t.Fatal("file ignorato")
	}
	os.Remove(fileRiavvio)
	os.MkdirAll(moduli, 0o755)
	if !Riavvio(t.Context(), Gestore{Sistema: "pacman"}) {
		t.Fatal("kernel senza moduli non visto")
	}
}

// Un gestore di un'altra famiglia installato non cambia quello del sistema.
func TestRilevaDistro(t *testing.T) {
	f, prima, primaTrova := filepath.Join(t.TempDir(), "os-release"), osRelease, trova
	defer func() { osRelease, trova = prima, primaTrova }()
	osRelease = f
	trova = func(p string) (string, error) { return "/usr/bin/" + p, nil }
	for os_, atteso := range map[string]string{
		"ID=ubuntu\nID_LIKE=debian":    "apt",
		"ID=arch":                      "pacman",
		"ID=endeavouros\nID_LIKE=arch": "pacman",
		"ID=\"almalinux\"\nID_LIKE=\"rhel centos fedora\"":      "dnf",
		"ID=\"opensuse-tumbleweed\"\nID_LIKE=\"opensuse suse\"": "zypper",
		"ID=sconosciuta": "pacman",
	} {
		os.WriteFile(f, []byte(os_+"\n"), 0o644)
		if g := Rileva(); g.Sistema != atteso {
			t.Errorf("%q: %s, atteso %s", os_, g.Sistema, atteso)
		}
	}
}
