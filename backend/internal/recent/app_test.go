// Core:WM — Guido Cauli <guido.cauli@gmail.com>
package recent

import (
	"os"
	"path/filepath"
	"testing"
)

func TestDocumentiPerApp(t *testing.T) {
	d := t.TempDir()
	f := filepath.Join(d, "nota.txt")
	os.WriteFile(f, []byte("x"), 0o644)
	x := `<?xml version="1.0" encoding="UTF-8"?>
<xbel version="1.0" xmlns:bookmark="http://www.freedesktop.org/standards/desktop-bookmarks" xmlns:mime="http://www.freedesktop.org/standards/shared-mime-info">
<bookmark href="file://` + f + `" added="2026-12-21T10:00:00Z" modified="2026-12-21T10:00:00Z" visited="2026-12-21T10:00:00Z">
<info><metadata owner="http://freedesktop.org"><mime:mime-type type="text/plain"/>
<bookmark:applications><bookmark:application name="Mousepad" exec="&apos;mousepad %u&apos;" modified="2026-12-21T10:00:00Z" count="1"/></bookmark:applications>
</metadata></info></bookmark></xbel>`
	p := filepath.Join(d, "r.xbel")
	os.WriteFile(p, []byte(x), 0o644)
	docs, err := Read(p, 0)
	if err != nil || len(docs) != 1 {
		t.Fatal(docs, err)
	}
	if len(ForApp(docs, "mousepad")) != 1 || len(ForApp(docs, "gimp")) != 0 {
		t.Fatalf("app: %+v", docs[0].Apps)
	}
	for in, out := range map[string]string{"'mousepad %u'": "mousepad", "/usr/bin/gimp-2.10 %U": "gimp-2.10",
		"flatpak run --branch=stable org.gimp.GIMP %U": "org.gimp.gimp", "env A=1 kate -b %U": "kate"} {
		if g := ExecProgram(in); g != out {
			t.Errorf("%q: %q", in, g)
		}
	}
}
