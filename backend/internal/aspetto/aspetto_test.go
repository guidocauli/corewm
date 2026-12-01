// Core:WM — Guido Cauli <guido.cauli@gmail.com>
package aspetto

import (
	"errors"
	"strings"
	"testing"
)

// finto gsettings in memoria
func finto(t *testing.T, valori map[string]string) *[]string {
	t.Helper()
	chiamate := &[]string{}
	vecchioE, vecchioC := esegui, cerca
	t.Cleanup(func() { esegui, cerca = vecchioE, vecchioC })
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
	if v["color-scheme"] != "prefer-dark" || v["gtk-theme"] != "Adwaita-dark" || len(fatti) != 2 {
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
	Applica("chiaro")
	if v["gtk-theme"] != "Arc-Dark" {
		t.Fatalf("il tema GTK dell'utente è stato cambiato: %v", v)
	}
}

func TestSenzaGsettings(t *testing.T) {
	vecchio := cerca
	t.Cleanup(func() { cerca = vecchio })
	cerca = func(string) (string, error) { return "", errors.New("assente") }
	if f, err := Applica("scuro"); err != nil || f != nil {
		t.Fatalf("senza gsettings non deve fare nulla: %v %v", f, err)
	}
	if Sistema() != "" {
		t.Fatal("senza gsettings la preferenza è sconosciuta")
	}
}
