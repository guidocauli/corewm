// Core:WM — Guido Cauli <guido.cauli@gmail.com>
package appearance

import (
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// finto gsettings in memoria
func fake(t *testing.T, values map[string]string) *[]string {
	t.Helper()
	calls := &[]string{}
	oldE, oldC, oldD := run, find, DirGtk
	t.Cleanup(func() { run, find, DirGtk = oldE, oldC, oldD })
	dir := t.TempDir()
	DirGtk = func() string { return dir }
	find = func(string) (string, error) { return "/usr/bin/gsettings", nil }
	run = func(name string, arg ...string) (string, error) {
		*calls = append(*calls, strings.Join(arg, " "))
		switch arg[0] {
		case "get":
			v, ok := values[arg[2]]
			if !ok {
				return "", errors.New("chiave assente")
			}
			return "'" + v + "'", nil
		case "set":
			values[arg[2]] = arg[3]
		}
		return "", nil
	}
	return calls
}

func TestSystem(t *testing.T) {
	v := map[string]string{"color-scheme": "prefer-dark"}
	fake(t, v)
	if s := System(); s != "scuro" {
		t.Fatalf("atteso scuro, ho %q", s)
	}
	v["color-scheme"] = "default"
	if s := System(); s != "" {
		t.Fatalf("atteso vuoto, ho %q", s)
	}
}

func TestApplyAdwaita(t *testing.T) {
	v := map[string]string{"color-scheme": "default", "gtk-theme": "Adwaita"}
	fake(t, v)
	done, err := Apply("scuro")
	if err != nil {
		t.Fatal(err)
	}
	if v["color-scheme"] != "prefer-dark" || v["gtk-theme"] != "Adwaita-dark" || len(done) != 4 {
		t.Fatalf("stato inatteso: %v %v", v, done)
	}
	Apply("chiaro")
	if v["color-scheme"] != "prefer-light" || v["gtk-theme"] != "Adwaita" {
		t.Fatalf("stato inatteso: %v", v)
	}
}

func TestUserGtkThemeUntouched(t *testing.T) {
	v := map[string]string{"color-scheme": "default", "gtk-theme": "Arc-Dark"}
	fake(t, v)
	// senza la variante chiara installata il tema resta com'è
	oldOne := ThemeFolders
	t.Cleanup(func() { ThemeFolders = oldOne })
	ThemeFolders = func() []string { return []string{t.TempDir()} }
	Apply("chiaro")
	if v["gtk-theme"] != "Arc-Dark" {
		t.Fatalf("il tema GTK dell'utente è stato cambiato: %v", v)
	}
}

func TestWithoutGsettings(t *testing.T) {
	oldOne, oldD := find, DirGtk
	t.Cleanup(func() { find, DirGtk = oldOne, oldD })
	find = func(string) (string, error) { return "", errors.New("assente") }
	dir := t.TempDir()
	DirGtk = func() string { return dir }
	// senza gsettings resta solo settings.ini di GTK3
	if f, err := Apply("scuro"); err != nil || len(f) != 1 || f[0] != "gtk-3.0/settings.ini" {
		t.Fatalf("senza gsettings: %v %v", f, err)
	}
	if System() != "" {
		t.Fatal("senza gsettings la preferenza è sconosciuta")
	}
}

func TestSettingsIniGtk3(t *testing.T) {
	dir := t.TempDir()
	oldOne := DirGtk
	t.Cleanup(func() { DirGtk = oldOne })
	DirGtk = func() string { return dir }
	p := filepath.Join(dir, "gtk-3.0", "settings.ini")
	os.MkdirAll(filepath.Dir(p), 0o755)
	os.WriteFile(p, []byte("[Settings]\ngtk-font-name=Sans 10\ngtk-application-prefer-dark-theme = 0\n[Altro]\nx=1\n"), 0o644)
	if _, err := gtk3Preference(true); err != nil {
		t.Fatal(err)
	}
	b, _ := os.ReadFile(p)
	expected := "[Settings]\ngtk-font-name=Sans 10\ngtk-application-prefer-dark-theme=1\n[Altro]\nx=1\n"
	if string(b) != expected {
		t.Fatalf("%q", b)
	}
	os.Remove(p)
	gtk3Preference(false)
	b, _ = os.ReadFile(p)
	if string(b) != "[Settings]\ngtk-application-prefer-dark-theme=0\n" {
		t.Fatalf("%q", b)
	}
}

func TestIconTheme(t *testing.T) {
	v := map[string]string{"icon-theme": "Adwaita"}
	fake(t, v)
	done, err := IconTheme("CoreHack-Neon")
	if err != nil || v["icon-theme"] != "CoreHack-Neon" || len(done) != 2 {
		t.Fatalf("%v %v %v", done, err, v)
	}
	b, _ := os.ReadFile(filepath.Join(DirGtk(), "gtk-3.0", "settings.ini"))
	if !strings.Contains(string(b), "gtk-icon-theme-name=CoreHack-Neon") {
		t.Fatalf("%q", b)
	}
	if f, _ := IconTheme(""); f != nil {
		t.Fatal("nome vuoto: non si tocca nulla")
	}
}

func TestVariant(t *testing.T) {
	dir := t.TempDir()
	for _, n := range []string{"Arc", "Arc-Dark", "Mint-Y", "Mint-Y-Dark", "Qogir-Light", "Qogir-Dark", "Solo"} {
		os.MkdirAll(filepath.Join(dir, n, "gtk-3.0"), 0o755)
	}
	oldOne := ThemeFolders
	t.Cleanup(func() { ThemeFolders = oldOne })
	ThemeFolders = func() []string { return []string{dir} }
	cases := []struct {
		theme    string
		dark     bool
		expected string
	}{
		{"Adwaita", true, "Adwaita-dark"}, {"Adwaita-dark", false, "Adwaita"}, {"", true, "Adwaita-dark"},
		{"Arc", true, "Arc-Dark"}, {"Arc-Dark", false, "Arc"}, {"Mint-Y", true, "Mint-Y-Dark"},
		{"Qogir-Light", true, "Qogir-Dark"}, {"Qogir-Dark", false, "Qogir-Light"},
		{"Solo", true, "Solo"}, {"Arc-Dark", true, "Arc-Dark"},
	}
	for _, c := range cases {
		if v := Variant(c.theme, c.dark); v != c.expected {
			t.Errorf("Variante(%q, %v) = %q, atteso %q", c.theme, c.dark, v, c.expected)
		}
	}
}
