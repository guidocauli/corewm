// corewmctl — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
package main

import (
	"os"
	"path/filepath"
	"reflect"
	"testing"

	"corewm/internal/desktop"
)

func TestUnisciPercorsi(t *testing.T) {
	v, add := mergePathList("/home/u/.local/bin:/usr/bin", "/usr/bin:/var/lib/flatpak/exports/bin/:/home/u/.local/bin:/opt/x/bin")
	if v != "/home/u/.local/bin:/usr/bin:/var/lib/flatpak/exports/bin:/opt/x/bin" {
		t.Fatal(v)
	}
	if !reflect.DeepEqual(add, []string{"/var/lib/flatpak/exports/bin", "/opt/x/bin"}) {
		t.Fatal(add)
	}
	if _, add := mergePathList("/a:/b", "/b:/a:"); len(add) != 0 {
		t.Fatal("niente di nuovo", add)
	}
	if v, _ := mergePathList("", "/x"); v != "/x" {
		t.Fatal(v)
	}
}

func TestNuovoID(t *testing.T) {
	d := t.TempDir()
	t.Setenv("XDG_DATA_HOME", d)
	t.Setenv("XDG_DATA_DIRS", filepath.Join(d, "vuota"))
	app := filepath.Join(d, "applications")
	os.MkdirAll(app, 0o755)
	scrivi := func(n, testo string) { os.WriteFile(filepath.Join(app, n), []byte(testo), 0o644) }
	scrivi("org.mozilla.firefox.desktop", "[Desktop Entry]\nType=Application\nName=Firefox\nExec=/usr/lib/firefox/firefox %u\n")
	scrivi("org.gnome.Nautilus.desktop", "[Desktop Entry]\nType=Application\nName=Files\nExec=nautilus --new-window\nStartupWMClass=nautilus-x\n")
	scrivi("a.foo.desktop", "[Desktop Entry]\nType=Application\nName=A\nExec=foo\n")
	scrivi("b.foo.desktop", "[Desktop Entry]\nType=Application\nName=B\nExec=bar\n")
	scrivi("com.example.Pippo.desktop", "[Desktop Entry]\nType=Application\nName=Pippo\nExec=flatpak run com.example.Pippo\n")
	all := desktop.All()
	for id, voluto := range map[string]string{
		"firefox": "org.mozilla.firefox", "firefox.desktop": "org.mozilla.firefox",
		"nautilus": "org.gnome.Nautilus", "nautilus-x": "org.gnome.Nautilus",
		"foo":      "", // due candidati
		"flatpak":  "", // il programma flatpak non identifica un'app
		"pippo":    "com.example.Pippo", "nessuna": "",
	} {
		if n := newDesktopID(id, all); n != voluto {
			t.Errorf("%s: %q, voluto %q", id, n, voluto)
		}
	}
	res := refreshResult{}
	l, ch := fixIDs("favorites", []string{"org.mozilla.firefox", "firefox", "nessuna"}, all, &res)
	if !ch || !reflect.DeepEqual(l, []string{"org.mozilla.firefox", "nessuna"}) || len(res.Fixed) != 1 || len(res.Missing) != 1 {
		t.Fatalf("%v %+v", l, res)
	}
}
