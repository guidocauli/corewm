// xdg_test.go — Guido Cauli <guido.cauli@gmail.com>

package mime

import (
	"os"
	"path/filepath"
	"strings"
	"testing"

	"corewm/internal/desktop"
)

func ambiente(t *testing.T) (conf, data string) {
	dir := t.TempDir()
	conf, data = filepath.Join(dir, "conf"), filepath.Join(dir, "data")
	t.Setenv("XDG_CONFIG_HOME", conf)
	t.Setenv("XDG_CONFIG_DIRS", filepath.Join(dir, "nessuna"))
	t.Setenv("XDG_DATA_HOME", data)
	t.Setenv("XDG_DATA_DIRS", filepath.Join(dir, "nessuna"))
	app := filepath.Join(data, "applications")
	os.MkdirAll(app, 0o755)
	os.MkdirAll(filepath.Join(data, "mime", "text"), 0o755)
	scrivi := func(p, testo string) { os.WriteFile(p, []byte(testo), 0o644) }
	scrivi(filepath.Join(data, "mime", "subclasses"), "text/x-python application/x-executable\n")
	scrivi(filepath.Join(data, "mime", "aliases"), "text/x-python3 text/x-python\n")
	scrivi(filepath.Join(data, "mime", "text", "x-python.xml"), `<?xml version="1.0"?><mime-type xmlns="http://www.freedesktop.org/standards/shared-mime-info" type="text/x-python"><comment>Python script</comment><comment xml:lang="it">Script Python</comment></mime-type>`)
	for id, mt := range map[string]string{"ed": "text/plain;", "py": "text/x-python;", "vis": "image/*;", "tolta": "text/x-python;", "nulla": ""} {
		scrivi(filepath.Join(app, id+".desktop"), "[Desktop Entry]\nType=Application\nName="+id+"\nExec=sh %f\nMimeType="+mt+"\n")
	}
	os.MkdirAll(conf, 0o755)
	scrivi(filepath.Join(conf, "mimeapps.list"), "[Removed Associations]\ntext/x-python=tolta.desktop;\n")
	return
}

func TestCompatible(t *testing.T) {
	ambiente(t)
	if c := Canonical("text/x-python3"); c != "text/x-python" {
		t.Fatalf("alias: %s", c)
	}
	if p := Parents("text/x-python"); strings.Join(p, ",") != "application/x-executable,text/plain" {
		t.Fatalf("padri: %v", p)
	}
	if c := Comment("text/x-python", "it"); c != "Script Python" {
		t.Fatalf("descrizione it: %q", c)
	}
	if c := Comment("text/x-python", "de"); c != "Python script" {
		t.Fatalf("descrizione de: %q", c)
	}
	l := Compatible(desktop.All(), "text/x-python3")
	var got []string
	for _, a := range l {
		got = append(got, a.ID+":"+a.Reason+":"+a.Via)
	}
	if strings.Join(got, " ") != "py.desktop:declared: ed.desktop:parent:text/plain" {
		t.Fatalf("compatibili: %v", got)
	}
	if l := Compatible(desktop.All(), "image/png"); len(l) != 1 || l[0].Reason != ReasonWildcard || l[0].Via != "image/*" {
		t.Fatalf("jolly: %v", l)
	}
	altre := Others(desktop.All(), l)
	if len(altre) != 3 {
		t.Fatalf("altre: %v", altre)
	}
}

func TestCustom(t *testing.T) {
	conf, data := ambiente(t)
	if _, err := NewCustom("text/x-python", "", "nessuncomando-xyz", false); err == nil {
		t.Fatal("comando inesistente accettato")
	}
	id, err := NewCustom("text/x-python", "Shell", "sh -c 'cat \"$1\"' x", true)
	if err != nil {
		t.Fatal(err)
	}
	// stesso comando per un altro tipo: stessa app, due tipi
	if id2, _ := NewCustom("text/markdown", "Shell", "sh -c 'cat \"$1\"' x", true); id2 != id {
		t.Fatalf("id diverso: %s %s", id, id2)
	}
	v, err := desktop.Find(id)
	if err != nil || !IsCustom(v) || !v.Terminal || !strings.HasSuffix(v.Exec, " %f") || len(v.Mime) != 2 || v.Icon != "utilities-terminal" {
		t.Fatalf("app: %+v %v", v, err)
	}
	if l := Compatible(desktop.All(), "text/x-python"); l[0].ID != id+".desktop" || l[0].Reason != ReasonAdded || !l[0].Custom {
		t.Fatalf("compatibili: %v", l)
	}
	Set([]string{"text/x-python"}, id)
	if err := RemoveCustom(id); err != nil {
		t.Fatal(err)
	}
	b, _ := os.ReadFile(filepath.Join(conf, "mimeapps.list"))
	if strings.Contains(string(b), "corewm-custom") || !strings.Contains(string(b), "text/x-python=tolta.desktop;") {
		t.Fatalf("mimeapps.list:\n%s", b)
	}
	if _, err := os.Stat(filepath.Join(data, "applications", id+".desktop")); err == nil {
		t.Fatal("file rimasto")
	}
	if RemoveCustom("ed") == nil {
		t.Fatal("tolta un'app non custom")
	}
}

func TestAssociate(t *testing.T) {
	conf, _ := ambiente(t)
	Associate("text/x-python", "tolta")
	Associate("text/x-python", "ed")
	b, _ := os.ReadFile(filepath.Join(conf, "mimeapps.list"))
	if string(b) != "[Removed Associations]\n\n[Added Associations]\ntext/x-python=ed.desktop;tolta.desktop;\n" {
		t.Fatalf("%q", b)
	}
	// corewm-mimeapps.list di ~/.config non nasconde più la scelta
	os.WriteFile(filepath.Join(conf, "corewm-mimeapps.list"), []byte("[Default Applications]\ntext/plain=py.desktop;\n"), 0o644)
	Set([]string{"text/plain"}, "ed")
	if d := Default("text/plain"); d != "ed.desktop" {
		t.Fatalf("predefinita: %s", d)
	}
}

// Le app di partenza di Core:WM (desktop/corewm-mimeapps.list) valgono finché
// l'utente non sceglie, e solo se l'app è installata.
func TestAppDiPartenza(t *testing.T) {
	d := t.TempDir()
	t.Setenv("HOME", d)
	t.Setenv("XDG_CONFIG_HOME", filepath.Join(d, "config"))
	t.Setenv("XDG_CONFIG_DIRS", filepath.Join(d, "etc"))
	t.Setenv("XDG_DATA_HOME", filepath.Join(d, "share"))
	t.Setenv("XDG_DATA_DIRS", filepath.Join(d, "usr"))
	app := filepath.Join(d, "usr", "applications")
	os.MkdirAll(app, 0o755)
	os.MkdirAll(filepath.Join(d, "config"), 0o755)
	elenco, err := os.ReadFile("../../../desktop/corewm-mimeapps.list")
	if err != nil {
		t.Skip("desktop/ non c'è")
	}
	os.WriteFile(filepath.Join(app, "corewm-mimeapps.list"), elenco, 0o644)
	for _, id := range []string{"corewm-file", "corewm-edit", "altro"} {
		os.WriteFile(filepath.Join(app, id+".desktop"), []byte("[Desktop Entry]\nType=Application\nName="+id+"\nExec=true\nMimeType=inode/directory;text/plain;\n"), 0o644)
	}
	if v := Default("inode/directory"); !strings.HasPrefix(v, "corewm-file") {
		t.Errorf("cartelle: %q", v)
	}
	if v := Default("text/plain"); !strings.HasPrefix(v, "corewm-edit") {
		t.Errorf("testo: %q", v)
	}
	if v := Default("image/png"); strings.HasPrefix(v, "corewm-view") {
		t.Errorf("immagini con Core:view non installato: %q", v)
	}
	os.WriteFile(filepath.Join(d, "config", "mimeapps.list"), []byte("[Default Applications]\ntext/plain=altro.desktop\n"), 0o644)
	if v := Default("text/plain"); !strings.HasPrefix(v, "altro") {
		t.Errorf("la scelta dell'utente: %q", v)
	}
}

// Firefox non deve ricevere come ripiego ciò che non sa mostrare: lo
// ripasserebbe a xdg-open, all'infinito
func TestForFileBrowser(t *testing.T) {
	conf, data := ambiente(t)
	app := filepath.Join(data, "applications")
	scrivi := func(p, testo string) {
		t.Helper()
		if err := os.WriteFile(p, []byte(testo), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	scrivi(filepath.Join(app, "firefox.desktop"), "[Desktop Entry]\nType=Application\nName=Firefox\nExec=sh %u\nCategories=Network;WebBrowser;\nMimeType=text/html;x-scheme-handler/http;x-scheme-handler/https;\n")
	scrivi(filepath.Join(data, "mime", "aliases"), "audio/x-midi audio/midi\ntext/x-python3 text/x-python\n")
	liste := filepath.Join(conf, "mimeapps.list")
	prova := func(kind, atteso string) {
		t.Helper()
		if id := ForFile(desktop.All(), kind); id != atteso {
			t.Errorf("%s: %q invece di %q", kind, id, atteso)
		}
	}
	prova("audio/midi", "")
	prova("text/html", "firefox.desktop")
	prova("text/plain", "ed.desktop")
	prova("text/x-python", "py.desktop")
	// predefinito per tutto, anche per ciò che non sa aprire
	scrivi(liste, "[Default Applications]\naudio/midi=firefox.desktop;\nimage/png=firefox.desktop;\napplication/x-boh=firefox.desktop;\n")
	prova("audio/midi", "")
	prova("audio/x-midi", "")
	prova("application/x-boh", "")
	prova("image/png", "firefox.desktop")
	// un lettore che lo dichiara vince, anche con il nome alternativo del tipo
	scrivi(filepath.Join(app, "lettore.desktop"), "[Desktop Entry]\nType=Application\nName=Lettore\nExec=sh %f\nMimeType=audio/x-midi;\n")
	prova("audio/midi", "lettore.desktop")
	prova("audio/x-midi", "lettore.desktop")
}
