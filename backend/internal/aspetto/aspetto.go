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
	"errors"
	"io/fs"
	"os"
	"os/exec"
	"path/filepath"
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
	fatti := []string{}
	// GTK3 legge anche settings.ini: vale pure senza gsettings/dconf
	if ok, err := preferenzaGtk3(schema == "scuro"); err == nil && ok {
		fatti = append(fatti, "gtk-3.0/settings.ini")
	}
	if !gsettingsDisponibile() {
		return fatti, nil
	}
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

// preferenzaGtk3 scrive gtk-application-prefer-dark-theme in
// ~/.config/gtk-3.0/settings.ini, lasciando com'è il resto del file.
// (GTK4/libadwaita la ignorano e seguono il portale.)
func preferenzaGtk3(scuro bool) (bool, error) {
	valore := "0"
	if scuro {
		valore = "1"
	}
	return impostaGtk3("gtk-application-prefer-dark-theme", valore)
}

// impostaGtk3 scrive chiave=valore nella sezione [Settings] di
// ~/.config/gtk-3.0/settings.ini, lasciando com'è il resto del file.
func impostaGtk3(chiave, valore string) (bool, error) {
	percorso := filepath.Join(DirGtk(), "gtk-3.0", "settings.ini")
	b, err := os.ReadFile(percorso)
	if err != nil && !errors.Is(err, fs.ErrNotExist) {
		return false, err
	}
	riga := chiave + "=" + valore
	righe := []string{}
	if len(b) > 0 {
		righe = strings.Split(strings.TrimRight(string(b), "\n"), "\n")
	}
	sezione, trovata, messa := false, false, false
	out := []string{}
	for _, r := range righe {
		t := strings.TrimSpace(r)
		if strings.HasPrefix(t, "[") {
			if sezione && !messa {
				out = append(out, riga)
				messa = true
			}
			sezione = strings.EqualFold(t, "[Settings]")
			trovata = trovata || sezione
		}
		if sezione && strings.HasPrefix(strings.ReplaceAll(t, " ", ""), chiave+"=") {
			if !messa {
				out = append(out, riga)
				messa = true
			}
			continue
		}
		out = append(out, r)
	}
	if !trovata {
		out = append(out, "[Settings]")
	}
	if !messa {
		out = append(out, riga)
	}
	return scriviSeDiverso(percorso, strings.Join(out, "\n")+"\n")
}

// TemaIcone porta il tema di icone alle app: gsettings (GTK4, portale) e
// settings.ini di GTK3. Nome vuoto: non si tocca nulla.
func TemaIcone(nome string) ([]string, error) {
	if nome == "" {
		return nil, nil
	}
	fatti := []string{}
	if ok, err := impostaGtk3("gtk-icon-theme-name", nome); err != nil {
		return fatti, err
	} else if ok {
		fatti = append(fatti, "gtk-3.0/settings.ini icone")
	}
	if !gsettingsDisponibile() {
		return fatti, nil
	}
	if v, err := esegui("gsettings", "get", schemaGnome, "icon-theme"); err == nil && pulisci(v) == nome {
		return fatti, nil
	}
	if _, err := esegui("gsettings", "set", schemaGnome, "icon-theme", nome); err != nil {
		return fatti, err
	}
	return append(fatti, "icon-theme="+nome), nil
}
