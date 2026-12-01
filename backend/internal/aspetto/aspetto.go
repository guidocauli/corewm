// Package aspetto: porta lo schema chiaro/scuro di Core:WM alle app.
//
// Le app GTK4/libadwaita, Firefox, Chromium e le app Qt recenti seguono la
// preferenza "color-scheme" esposta dal portale xdg-desktop-portal, che la
// legge da gsettings (org.gnome.desktop.interface). Le app GTK3 seguono il
// tema GTK: se è Adwaita lo si allinea, un tema scelto dall'utente non si tocca.
//
// Core:WM — Guido Cauli <guido.cauli@gmail.com>
// Licenza GPL-3.0
package aspetto

import (
	"os/exec"
	"strings"
)

const schemaGnome = "org.gnome.desktop.interface"

// esegui è sostituibile nei test.
var esegui = func(nome string, arg ...string) (string, error) {
	out, err := exec.Command(nome, arg...).Output()
	return strings.TrimSpace(string(out)), err
}

var cerca = exec.LookPath

func gsettingsDisponibile() bool {
	_, err := cerca("gsettings")
	return err == nil
}

func pulisci(v string) string {
	return strings.Trim(strings.TrimSpace(v), "'\"")
}

// Sistema restituisce la preferenza attuale del sistema: "chiaro", "scuro"
// oppure "" se non è impostata o non si può leggere.
func Sistema() string {
	if !gsettingsDisponibile() {
		return ""
	}
	v, err := esegui("gsettings", "get", schemaGnome, "color-scheme")
	if err != nil {
		return ""
	}
	switch pulisci(v) {
	case "prefer-dark":
		return "scuro"
	case "prefer-light":
		return "chiaro"
	}
	return ""
}

// Applica imposta la preferenza del sistema. Restituisce cosa ha cambiato;
// senza gsettings non fa nulla (nessun errore: non tutte le macchine lo hanno).
func Applica(schema string) ([]string, error) {
	if !gsettingsDisponibile() {
		return nil, nil
	}
	fatti := []string{}
	valore := "prefer-light"
	if schema == "scuro" {
		valore = "prefer-dark"
	}
	if _, err := esegui("gsettings", "set", schemaGnome, "color-scheme", valore); err != nil {
		return fatti, err
	}
	fatti = append(fatti, "color-scheme="+valore)

	if gtk, err := esegui("gsettings", "get", schemaGnome, "gtk-theme"); err == nil {
		attuale := pulisci(gtk)
		if attuale == "Adwaita" || attuale == "Adwaita-dark" || attuale == "" {
			nuovo := "Adwaita"
			if schema == "scuro" {
				nuovo = "Adwaita-dark"
			}
			if nuovo != attuale {
				if _, err := esegui("gsettings", "set", schemaGnome, "gtk-theme", nuovo); err == nil {
					fatti = append(fatti, "gtk-theme="+nuovo)
				}
			}
		}
	}
	return fatti, nil
}
