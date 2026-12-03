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
package appearance

import (
	"errors"
	"io/fs"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
)

const gnomeScheme = "org.gnome.desktop.interface"

// esegui è sostituibile nei test.
var run = func(name string, arg ...string) (string, error) {
	out, err := exec.Command(name, arg...).Output()
	return strings.TrimSpace(string(out)), err
}

var find = exec.LookPath

func gsettingsAvailable() bool {
	_, err := find("gsettings")
	return err == nil
}

func clean(v string) string {
	return strings.Trim(strings.TrimSpace(v), "'\"")
}

// Sistema restituisce la preferenza attuale del sistema: "chiaro", "scuro"
// oppure "" se non è impostata o non si può leggere.
func System() string {
	if !gsettingsAvailable() {
		return ""
	}
	v, err := run("gsettings", "get", gnomeScheme, "color-scheme")
	if err != nil {
		return ""
	}
	switch clean(v) {
	case "prefer-dark":
		return "scuro"
	case "prefer-light":
		return "chiaro"
	}
	return ""
}

// Applica imposta la preferenza del sistema. Restituisce cosa ha cambiato;
// senza gsettings non fa nulla (nessun errore: non tutte le macchine lo hanno).
func Apply(scheme string) ([]string, error) {
	done := []string{}
	// GTK3 legge anche settings.ini: vale pure senza gsettings/dconf
	if ok, err := gtk3Preference(scheme == "scuro"); err == nil && ok {
		done = append(done, "gtk-3.0/settings.ini")
	}
	if !gsettingsAvailable() {
		return done, nil
	}
	value := "prefer-light"
	if scheme == "scuro" {
		value = "prefer-dark"
	}
	if _, err := run("gsettings", "set", gnomeScheme, "color-scheme", value); err != nil {
		return done, err
	}
	done = append(done, "color-scheme="+value)

	if gtk, err := run("gsettings", "get", gnomeScheme, "gtk-theme"); err == nil {
		current := clean(gtk)
		if fresh := Variant(current, scheme == "scuro"); fresh != current {
			if _, err := run("gsettings", "set", gnomeScheme, "gtk-theme", fresh); err == nil {
				done = append(done, "gtk-theme="+fresh)
				// GTK3 sotto XWayland e senza gsettings legge settings.ini
				if ok, _ := setGtk3("gtk-theme-name", fresh); ok {
					done = append(done, "gtk-3.0/settings.ini tema")
				}
			}
		}
	}
	return done, nil
}

// CartelleTemi: dove stanno i temi GTK (sostituibile nei test).
var ThemeFolders = func() []string {
	h, _ := os.UserHomeDir()
	l := []string{filepath.Join(h, ".themes"), filepath.Join(h, ".local", "share", "themes")}
	payload := os.Getenv("XDG_DATA_DIRS")
	if payload == "" {
		payload = "/usr/local/share:/usr/share"
	}
	for _, d := range strings.Split(payload, ":") {
		if d != "" {
			l = append(l, filepath.Join(d, "themes"))
		}
	}
	return l
}

func installedTheme(name string) bool {
	if name == "Adwaita" || name == "Adwaita-dark" {
		return true // dentro GTK
	}
	for _, d := range ThemeFolders() {
		if st, err := os.Stat(filepath.Join(d, name, "gtk-3.0")); err == nil && st.IsDir() {
			return true
		}
	}
	return false
}

// Variante restituisce la variante scura o chiara di un tema GTK, se
// installata; altrimenti il tema stesso.
func Variant(theme string, dark bool) string {
	if theme == "" {
		theme = "Adwaita"
	}
	l := strings.ToLower(theme)
	isDark := strings.Contains(l, "dark") || strings.Contains(l, "scuro")
	var candidates []string
	if dark {
		if isDark {
			return theme
		}
		for _, c := range [][2]string{{"-Light", "-Dark"}, {"-light", "-dark"}, {"Light", "Dark"}} {
			if strings.Contains(theme, c[0]) {
				candidates = append(candidates, strings.Replace(theme, c[0], c[1], 1))
			}
		}
		candidates = append(candidates, theme+"-dark", theme+"-Dark", theme+"-Darker", theme+"Dark")
	} else {
		if !isDark {
			return theme
		}
		for _, s := range []string{"-Darker", "-darker", "-Dark", "-dark", "Dark"} {
			if strings.HasSuffix(theme, s) {
				base := strings.TrimSuffix(theme, s)
				candidates = append(candidates, base, base+"-Light", base+"-light")
			}
		}
		for _, c := range [][2]string{{"-Dark", "-Light"}, {"-dark", "-light"}} {
			if strings.Contains(theme, c[0]) {
				candidates = append(candidates, strings.Replace(theme, c[0], c[1], 1))
			}
		}
	}
	for _, c := range candidates {
		if c != theme && installedTheme(c) {
			return c
		}
	}
	return theme
}

// preferenzaGtk3 scrive gtk-application-prefer-dark-theme in
// ~/.config/gtk-3.0/settings.ini, lasciando com'è il resto del file.
// (GTK4/libadwaita la ignorano e seguono il portale.)
func gtk3Preference(dark bool) (bool, error) {
	value := "0"
	if dark {
		value = "1"
	}
	return setGtk3("gtk-application-prefer-dark-theme", value)
}

// impostaGtk3 scrive chiave=valore nella sezione [Settings] di
// ~/.config/gtk-3.0/settings.ini, lasciando com'è il resto del file.
func setGtk3(key, value string) (bool, error) {
	path := filepath.Join(DirGtk(), "gtk-3.0", "settings.ini")
	b, err := os.ReadFile(path)
	if err != nil && !errors.Is(err, fs.ErrNotExist) {
		return false, err
	}
	row := key + "=" + value
	rows := []string{}
	if len(b) > 0 {
		rows = strings.Split(strings.TrimRight(string(b), "\n"), "\n")
	}
	section, foundOne, placed := false, false, false
	out := []string{}
	for _, r := range rows {
		t := strings.TrimSpace(r)
		if strings.HasPrefix(t, "[") {
			if section && !placed {
				out = append(out, row)
				placed = true
			}
			section = strings.EqualFold(t, "[Settings]")
			foundOne = foundOne || section
		}
		if section && strings.HasPrefix(strings.ReplaceAll(t, " ", ""), key+"=") {
			if !placed {
				out = append(out, row)
				placed = true
			}
			continue
		}
		out = append(out, r)
	}
	if !foundOne {
		out = append(out, "[Settings]")
	}
	if !placed {
		out = append(out, row)
	}
	return writeIfDifferent(path, strings.Join(out, "\n")+"\n")
}

// TemaIcone porta il tema di icone alle app: gsettings (GTK4, portale) e
// settings.ini di GTK3. Nome vuoto: non si tocca nulla.
func IconTheme(name string) ([]string, error) {
	if name == "" {
		return nil, nil
	}
	done := []string{}
	if ok, err := setGtk3("gtk-icon-theme-name", name); err != nil {
		return done, err
	} else if ok {
		done = append(done, "gtk-3.0/settings.ini icone")
	}
	if !gsettingsAvailable() {
		return done, nil
	}
	if v, err := run("gsettings", "get", gnomeScheme, "icon-theme"); err == nil && clean(v) == name {
		return done, nil
	}
	if _, err := run("gsettings", "set", gnomeScheme, "icon-theme", name); err != nil {
		return done, err
	}
	return append(done, "icon-theme="+name), nil
}
