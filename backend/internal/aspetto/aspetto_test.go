// Core:WM — Guido Cauli <guido.cauli@gmail.com>
package aspetto

import (
	"errors"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

// finto gsettings in memoria
func finto(t *testing.T, valori map[string]string) *[]string {
	t.Helper()
	chiamate := &[]string{}
	vecchioE, vecchioC, vecchioD := esegui, cerca, DirGtk
	t.Cleanup(func() { esegui, cerca, DirGtk = vecchioE, vecchioC, vecchioD })
	dir := t.TempDir()
	DirGtk = func() string { return dir }
	cerca = func(string) (string, error) { return "/usr/bin/gsettings", nil }
	esegui = func(nome string, arg ...string) (string, error) {
		*chiamate = append(*chiamate, strings.Join(arg, " "))
		switch arg[0] {
		case "get":
			v, ok := valori[arg[2]]
			if !ok {
				return "", errors.New("chiave assente")
			}
			return "'" + v + "'", nil
		case "set":
			valori[arg[2]] = arg[3]
		}
		return "", nil
	}
	return chiamate
}

func TestSistema(t *testing.T) {
	v := map[string]string{"color-scheme": "prefer-dark"}
	finto(t, v)
	if s := Sistema(); s != "scuro" {
		t.Fatalf("atteso scuro, ho %q", s)
	}
	v["color-scheme"] = "default"
	if s := Sistema(); s != "" {
		t.Fatalf("atteso vuoto, ho %q", s)
	}
}

func TestApplicaAdwaita(t *testing.T) {
	v := map[string]string{"color-scheme": "default", "gtk-theme": "Adwaita"}
	finto(t, v)
	fatti, err := Applica("scuro")
	if err != nil {
		t.Fatal(err)
	}
	if v["color-scheme"] != "prefer-dark" || v["gtk-theme"] != "Adwaita-dark" || len(fatti) != 4 {
		t.Fatalf("stato inatteso: %v %v", v, fatti)
	}
	Applica("chiaro")
	if v["color-scheme"] != "prefer-light" || v["gtk-theme"] != "Adwaita" {
		t.Fatalf("stato inatteso: %v", v)
	}
}

func TestTemaGtkPersonaleNonSiTocca(t *testing.T) {
	v := map[string]string{"color-scheme": "default", "gtk-theme": "Arc-Dark"}
	finto(t, v)
	// senza la variante chiara installata il tema resta com'è
	vecchio := CartelleTemi
	t.Cleanup(func() { CartelleTemi = vecchio })
	CartelleTemi = func() []string { return []string{t.TempDir()} }
	Applica("chiaro")
	if v["gtk-theme"] != "Arc-Dark" {
		t.Fatalf("il tema GTK dell'utente è stato cambiato: %v", v)
	}
}

func TestSenzaGsettings(t *testing.T) {
	vecchio, vecchioD := cerca, DirGtk
	t.Cleanup(func() { cerca, DirGtk = vecchio, vecchioD })
	cerca = func(string) (string, error) { return "", errors.New("assente") }
	dir := t.TempDir()
	DirGtk = func() string { return dir }
	// senza gsettings resta solo settings.ini di GTK3
	if f, err := Applica("scuro"); err != nil || len(f) != 1 || f[0] != "gtk-3.0/settings.ini" {
		t.Fatalf("senza gsettings: %v %v", f, err)
	}
	if Sistema() != "" {
		t.Fatal("senza gsettings la preferenza è sconosciuta")
	}
}

func TestSettingsIniGtk3(t *testing.T) {
	dir := t.TempDir()
	vecchio := DirGtk
	t.Cleanup(func() { DirGtk = vecchio })
	DirGtk = func() string { return dir }
	p := filepath.Join(dir, "gtk-3.0", "settings.ini")
	os.MkdirAll(filepath.Dir(p), 0o755)
	os.WriteFile(p, []byte("[Settings]\ngtk-font-name=Sans 10\ngtk-application-prefer-dark-theme = 0\n[Altro]\nx=1\n"), 0o644)
	if _, err := preferenzaGtk3(true); err != nil {
		t.Fatal(err)
	}
	b, _ := os.ReadFile(p)
	atteso := "[Settings]\ngtk-font-name=Sans 10\ngtk-application-prefer-dark-theme=1\n[Altro]\nx=1\n"
	if string(b) != atteso {
		t.Fatalf("%q", b)
	}
	os.Remove(p)
	preferenzaGtk3(false)
	b, _ = os.ReadFile(p)
	if string(b) != "[Settings]\ngtk-application-prefer-dark-theme=0\n" {
		t.Fatalf("%q", b)
	}
}

func TestTemaIcone(t *testing.T) {
	v := map[string]string{"icon-theme": "Adwaita"}
	finto(t, v)
	fatti, err := TemaIcone("CoreHack-Neon")
	if err != nil || v["icon-theme"] != "CoreHack-Neon" || len(fatti) != 2 {
		t.Fatalf("%v %v %v", fatti, err, v)
	}
	b, _ := os.ReadFile(filepath.Join(DirGtk(), "gtk-3.0", "settings.ini"))
	if !strings.Contains(string(b), "gtk-icon-theme-name=CoreHack-Neon") {
		t.Fatalf("%q", b)
	}
	if f, _ := TemaIcone(""); f != nil {
		t.Fatal("nome vuoto: non si tocca nulla")
	}
}

func TestVariante(t *testing.T) {
	dir := t.TempDir()
	for _, n := range []string{"Arc", "Arc-Dark", "Mint-Y", "Mint-Y-Dark", "Qogir-Light", "Qogir-Dark", "Solo"} {
		os.MkdirAll(filepath.Join(dir, n, "gtk-3.0"), 0o755)
	}
	vecchio := CartelleTemi
	t.Cleanup(func() { CartelleTemi = vecchio })
	CartelleTemi = func() []string { return []string{dir} }
	casi := []struct {
		tema   string
		scuro  bool
		atteso string
	}{
		{"Adwaita", true, "Adwaita-dark"}, {"Adwaita-dark", false, "Adwaita"}, {"", true, "Adwaita-dark"},
		{"Arc", true, "Arc-Dark"}, {"Arc-Dark", false, "Arc"}, {"Mint-Y", true, "Mint-Y-Dark"},
		{"Qogir-Light", true, "Qogir-Dark"}, {"Qogir-Dark", false, "Qogir-Light"},
		{"Solo", true, "Solo"}, {"Arc-Dark", true, "Arc-Dark"},
	}
	for _, c := range casi {
		if v := Variante(c.tema, c.scuro); v != c.atteso {
			t.Errorf("Variante(%q, %v) = %q, atteso %q", c.tema, c.scuro, v, c.atteso)
		}
	}
}
