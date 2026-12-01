// mime_test.go — Guido Cauli <guido.cauli@gmail.com>

package mime

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestImposta(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", dir)
	p := filepath.Join(dir, "mimeapps.list")
	os.WriteFile(p, []byte("[Added Associations]\ntext/plain=gedit.desktop;\n\n[Default Applications]\ntext/plain=gedit.desktop;\nimage/png=eog.desktop;\n\n[Removed Associations]\nx=y;\n"), 0o644)
	if err := Imposta([]string{"text/plain", "text/markdown"}, "org.gnome.TextEditor"); err != nil {
		t.Fatal(err)
	}
	b, _ := os.ReadFile(p)
	s := string(b)
	for _, atteso := range []string{"[Added Associations]\ntext/plain=gedit.desktop;", "[Default Applications]\nimage/png=eog.desktop;\ntext/plain=org.gnome.TextEditor.desktop;\ntext/markdown=org.gnome.TextEditor.desktop;\n\n[Removed Associations]"} {
		if !strings.Contains(s, atteso) {
			t.Fatalf("manca %q in:\n%s", atteso, s)
		}
	}
	if m := sezione(p, "Default Applications"); m["text/plain"][0] != "org.gnome.TextEditor.desktop" || m["image/png"][0] != "eog.desktop" {
		t.Fatalf("sezione: %v", m)
	}
	// togliere
	Imposta([]string{"image/png"}, "")
	if m := sezione(p, "Default Applications"); len(m["image/png"]) != 0 || len(m["text/plain"]) != 1 {
		t.Fatalf("togli: %v", m)
	}
	// file nuovo
	os.Remove(p)
	Imposta([]string{"application/pdf"}, "zathura")
	b, _ = os.ReadFile(p)
	if string(b) != "[Default Applications]\napplication/pdf=zathura.desktop;\n" {
		t.Fatalf("nuovo: %q", b)
	}
}
