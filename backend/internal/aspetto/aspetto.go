// Package aspetto: porta lo schema chiaro/scuro di Core:WM alle app.
//
// Le app GTK4/libadwaita, Firefox, Chromium e le app Qt recenti seguono la
// preferenza "color-scheme" esposta dal portale xdg-desktop-portal, che la
// legge da gsettings (org.gnome.desktop.interface). Le app GTK3 (Thunar,
// Nemo, Pluma…) seguono solo il tema GTK: si passa alla variante scura o
// chiara del tema in uso (Adwaita ↔ Adwaita-dark, Arc ↔ Arc-Dark,
// Mint-Y ↔ Mint-Y-Dark…) se è installata; altrimenti il tema resta com'è.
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
		if nuovo := Variante(attuale, schema == "scuro"); nuovo != attuale {
			if _, err := esegui("gsettings", "set", schemaGnome, "gtk-theme", nuovo); err == nil {
				fatti = append(fatti, "gtk-theme="+nuovo)
				// GTK3 sotto XWayland e senza gsettings legge settings.ini
				if ok, _ := impostaGtk3("gtk-theme-name", nuovo); ok {
					fatti = append(fatti, "gtk-3.0/settings.ini tema")
				}
			}
		}
	}
	return fatti, nil
}

// CartelleTemi: dove stanno i temi GTK (sostituibile nei test).
var CartelleTemi = func() []string {
	h, _ := os.UserHomeDir()
	l := []string{filepath.Join(h, ".themes"), filepath.Join(h, ".local", "share", "themes")}
	dati := os.Getenv("XDG_DATA_DIRS")
	if dati == "" {
		dati = "/usr/local/share:/usr/share"
	}
	for _, d := range strings.Split(dati, ":") {
		if d != "" {
			l = append(l, filepath.Join(d, "themes"))
		}
	}
	return l
}

func temaInstallato(nome string) bool {
	if nome == "Adwaita" || nome == "Adwaita-dark" {
		return true // dentro GTK
	}
	for _, d := range CartelleTemi() {
		if st, err := os.Stat(filepath.Join(d, nome, "gtk-3.0")); err == nil && st.IsDir() {
			return true
		}
	}
	return false
}

// Variante restituisce la variante scura o chiara di un tema GTK, se
// installata; altrimenti il tema stesso.
func Variante(tema string, scuro bool) string {
	if tema == "" {
		tema = "Adwaita"
	}
	l := strings.ToLower(tema)
	èScuro := strings.Contains(l, "dark") || strings.Contains(l, "scuro")
	var candidati []string
	if scuro {
		if èScuro {
			return tema
		}
		for _, c := range [][2]string{{"-Light", "-Dark"}, {"-light", "-dark"}, {"Light", "Dark"}} {
			if strings.Contains(tema, c[0]) {
				candidati = append(candidati, strings.Replace(tema, c[0], c[1], 1))
			}
		}
		candidati = append(candidati, tema+"-dark", tema+"-Dark", tema+"-Darker", tema+"Dark")
	} else {
		if !èScuro {
			return tema
		}
		for _, s := range []string{"-Darker", "-darker", "-Dark", "-dark", "Dark"} {
			if strings.HasSuffix(tema, s) {
				base := strings.TrimSuffix(tema, s)
				candidati = append(candidati, base, base+"-Light", base+"-light")
			}
		}
		for _, c := range [][2]string{{"-Dark", "-Light"}, {"-dark", "-light"}} {
			if strings.Contains(tema, c[0]) {
				candidati = append(candidati, strings.Replace(tema, c[0], c[1], 1))
			}
		}
	}
	for _, c := range candidati {
		if c != tema && temaInstallato(c) {
			return c
		}
	}
	return tema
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
