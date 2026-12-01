// Integrazione con Adwaita/libadwaita: i colori del tema Core:WM passano
// alle app GTK4 (libadwaita) e GTK3 tramite un foglio corewm.css importato
// da gtk.css, e l'accento più vicino va in gsettings (accent-color, GNOME 47+).
//
// Core:WM — Guido Cauli <guido.cauli@gmail.com>
// Licenza GPL-3.0
package aspetto

import (
	"errors"
	"fmt"
	"io/fs"
	"math"
	"os"
	"path/filepath"
	"strconv"
	"strings"
)

// Palette: i colori del tema che servono ad Adwaita.
type Palette struct {
	Fondo, Superficie, Pannello, Linea  string
	Testo, TestoTenue, Accento, Critico string
}

// FoglioCSS è il nome del foglio generato in gtk-3.0 e gtk-4.0.
const FoglioCSS = "corewm.css"

// rigaImport è la riga aggiunta a gtk.css: il commento la rende riconoscibile.
const rigaImport = `@import url("` + FoglioCSS + `"); /* Core:WM */`

// DirGtk restituisce ~/.config (o XDG_CONFIG_HOME): lì stanno gtk-3.0 e gtk-4.0.
var DirGtk = func() string {
	if d := os.Getenv("XDG_CONFIG_HOME"); d != "" {
		return d
	}
	casa, _ := os.UserHomeDir()
	return filepath.Join(casa, ".config")
}

type rgb struct{ r, g, b float64 }

func leggiColore(h string) (rgb, bool) {
	h = strings.TrimPrefix(strings.TrimSpace(h), "#")
	if len(h) == 3 {
		h = string([]byte{h[0], h[0], h[1], h[1], h[2], h[2]})
	}
	if len(h) != 6 {
		return rgb{}, false
	}
	v, err := strconv.ParseUint(h, 16, 32)
	if err != nil {
		return rgb{}, false
	}
	return rgb{float64(v >> 16 & 0xff), float64(v >> 8 & 0xff), float64(v & 0xff)}, true
}

func (c rgb) luminanza() float64 {
	lin := func(x float64) float64 {
		x /= 255
		if x <= 0.03928 {
			return x / 12.92
		}
		return math.Pow((x+0.055)/1.055, 2.4)
	}
	return 0.2126*lin(c.r) + 0.7152*lin(c.g) + 0.0722*lin(c.b)
}

// tinta restituisce tonalità (gradi) e saturazione (0…1) in HSL.
func (c rgb) tinta() (float64, float64) {
	r, g, b := c.r/255, c.g/255, c.b/255
	mx, mn := math.Max(r, math.Max(g, b)), math.Min(r, math.Min(g, b))
	d := mx - mn
	if d == 0 {
		return 0, 0
	}
	l := (mx + mn) / 2
	s := d / (1 - math.Abs(2*l-1))
	var h float64
	switch mx {
	case r:
		h = math.Mod((g-b)/d, 6)
	case g:
		h = (b-r)/d + 2
	default:
		h = (r-g)/d + 4
	}
	h *= 60
	if h < 0 {
		h += 360
	}
	return h, s
}

// accentiGnome: i colori d'accento di GNOME (org.gnome.desktop.interface accent-color).
var accentiGnome = []struct {
	nome   string
	colore string
}{
	{"blue", "#3584e4"}, {"teal", "#2190a4"}, {"green", "#3a944a"},
	{"yellow", "#c88800"}, {"orange", "#ed5b00"}, {"red", "#e62d42"},
	{"pink", "#d56199"}, {"purple", "#9141ac"},
}

// AccentoGnome sceglie l'accento GNOME più vicino (per tonalità) al colore;
// un colore quasi grigio diventa "slate".
func AccentoGnome(colore string) string {
	c, ok := leggiColore(colore)
	if !ok {
		return "blue"
	}
	h, s := c.tinta()
	if s < 0.15 {
		return "slate"
	}
	migliore, distanza := "blue", 999.0
	for _, a := range accentiGnome {
		ca, _ := leggiColore(a.colore)
		ha, _ := ca.tinta()
		d := math.Abs(h - ha)
		if d > 180 {
			d = 360 - d
		}
		if d < distanza {
			migliore, distanza = a.nome, d
		}
	}
	return migliore
}

// testoSu sceglie il colore del testo leggibile sopra uno sfondo.
func testoSu(fondo string, p Palette) string {
	c, ok := leggiColore(fondo)
	if !ok {
		return "#ffffff"
	}
	if c.luminanza() > 0.35 {
		// sfondo chiaro: il più scuro tra fondo e testo del tema
		if t, ok := leggiColore(p.Testo); ok && t.luminanza() < 0.2 {
			return p.Testo
		}
		if f, ok := leggiColore(p.Fondo); ok && f.luminanza() < 0.2 {
			return p.Fondo
		}
		return "#000000"
	}
	return "#ffffff"
}

// voci: nome libadwaita → colore. L'ordine è fisso per un file stabile.
func voci(p Palette) [][2]string {
	return [][2]string{
		{"accent_color", p.Accento},
		{"accent_bg_color", p.Accento},
		{"accent_fg_color", testoSu(p.Accento, p)},
		{"destructive_color", p.Critico},
		{"destructive_bg_color", p.Critico},
		{"destructive_fg_color", testoSu(p.Critico, p)},
		{"error_color", p.Critico},
		{"error_bg_color", p.Critico},
		{"error_fg_color", testoSu(p.Critico, p)},
		{"window_bg_color", p.Superficie},
		{"window_fg_color", p.Testo},
		{"view_bg_color", p.Fondo},
		{"view_fg_color", p.Testo},
		{"headerbar_bg_color", p.Pannello},
		{"headerbar_fg_color", p.Testo},
		{"headerbar_border_color", p.Linea},
		{"headerbar_backdrop_color", p.Superficie},
		{"sidebar_bg_color", p.Fondo},
		{"sidebar_fg_color", p.Testo},
		{"sidebar_backdrop_color", p.Fondo},
		{"secondary_sidebar_bg_color", p.Superficie},
		{"secondary_sidebar_fg_color", p.Testo},
		{"card_bg_color", p.Fondo},
		{"card_fg_color", p.Testo},
		{"dialog_bg_color", p.Superficie},
		{"dialog_fg_color", p.Testo},
		{"popover_bg_color", p.Fondo},
		{"popover_fg_color", p.Testo},
		{"thumbnail_bg_color", p.Fondo},
		{"thumbnail_fg_color", p.Testo},
	}
}

// gtk3: i vecchi nomi dei colori di Adwaita in GTK3 (e di adw-gtk3).
func gtk3(p Palette) [][2]string {
	return [][2]string{
		{"theme_bg_color", p.Superficie},
		{"theme_fg_color", p.Testo},
		{"theme_base_color", p.Fondo},
		{"theme_text_color", p.Testo},
		{"theme_selected_bg_color", p.Accento},
		{"theme_selected_fg_color", testoSu(p.Accento, p)},
		{"theme_unfocused_bg_color", p.Superficie},
		{"theme_unfocused_fg_color", p.TestoTenue},
		{"borders", p.Linea},
		{"insensitive_fg_color", p.TestoTenue},
	}
}

func intestazione() string {
	return "/* Core:WM — Guido Cauli <guido.cauli@gmail.com>\n" +
		" * Colori del tema per Adwaita/libadwaita. File generato da corewmctl:\n" +
		" * si riscrive a ogni cambio di tema (corewm.toml: adwaita = false per toglierlo). */\n\n"
}

// CSS4 è il foglio per GTK4: variabili CSS (libadwaita 1.6+) e colori con
// nome (versioni precedenti).
func CSS4(p Palette) string {
	var b strings.Builder
	b.WriteString(intestazione())
	b.WriteString(":root {\n")
	for _, v := range voci(p) {
		fmt.Fprintf(&b, "  --%s: %s;\n", strings.ReplaceAll(v[0], "_", "-"), v[1])
	}
	// angoli vivi come le tessere: il contorno di Core:WM combacia
	b.WriteString("  --window-radius: 0px;\n")
	b.WriteString("}\n\n")
	for _, v := range voci(p) {
		fmt.Fprintf(&b, "@define-color %s %s;\n", v[0], v[1])
	}
	return b.String()
}

// CSS3 è il foglio per GTK3: solo colori con nome (GTK3 non conosce le variabili).
func CSS3(p Palette) string {
	var b strings.Builder
	b.WriteString(intestazione())
	for _, v := range append(voci(p), gtk3(p)...) {
		fmt.Fprintf(&b, "@define-color %s %s;\n", v[0], v[1])
	}
	return b.String()
}

// scriviSeDiverso evita di toccare i file (e far ricaricare le app) se non cambia nulla.
func scriviSeDiverso(percorso, testo string) (bool, error) {
	if b, err := os.ReadFile(percorso); err == nil && string(b) == testo {
		return false, nil
	}
	if err := os.MkdirAll(filepath.Dir(percorso), 0o755); err != nil {
		return false, err
	}
	tmp := percorso + ".tmp"
	if err := os.WriteFile(tmp, []byte(testo), 0o644); err != nil {
		return false, err
	}
	return true, os.Rename(tmp, percorso)
}

// aggiungiImport mette la riga di import in gtk.css (una volta sola); il
// resto del file è dell'utente e non si tocca.
func aggiungiImport(percorso string) (bool, error) {
	b, err := os.ReadFile(percorso)
	if err != nil && !errors.Is(err, fs.ErrNotExist) {
		return false, err
	}
	testo := string(b)
	for _, r := range strings.Split(testo, "\n") {
		if strings.Contains(r, `"`+FoglioCSS+`"`) || strings.Contains(r, "'"+FoglioCSS+"'") {
			return false, nil
		}
	}
	// @import deve stare in cima: le regole dell'utente, dopo, vincono
	nuovo := rigaImport + "\n" + testo
	_, err = scriviSeDiverso(percorso, nuovo)
	return err == nil, err
}

// togliImport rimuove la riga aggiunta da Core:WM.
func togliImport(percorso string) (bool, error) {
	b, err := os.ReadFile(percorso)
	if errors.Is(err, fs.ErrNotExist) {
		return false, nil
	}
	if err != nil {
		return false, err
	}
	righe := strings.Split(string(b), "\n")
	tenute := righe[:0]
	tolta := false
	for _, r := range righe {
		if strings.TrimSpace(r) == rigaImport {
			tolta = true
			continue
		}
		tenute = append(tenute, r)
	}
	if !tolta {
		return false, nil
	}
	resto := strings.Join(tenute, "\n")
	if strings.TrimSpace(resto) == "" {
		// il file l'aveva creato Core:WM
		return true, os.Remove(percorso)
	}
	_, err = scriviSeDiverso(percorso, resto)
	return true, err
}

// Adwaita applica (attivo) o toglie (non attivo) i colori del tema alle app
// GTK3/GTK4. Restituisce cosa ha cambiato.
func Adwaita(p Palette, attivo bool) ([]string, error) {
	dir := DirGtk()
	fatti := []string{}
	for _, v := range []struct {
		sotto string
		css   string
	}{{"gtk-4.0", CSS4(p)}, {"gtk-3.0", CSS3(p)}} {
		foglio := filepath.Join(dir, v.sotto, FoglioCSS)
		gtkcss := filepath.Join(dir, v.sotto, "gtk.css")
		if !attivo {
			if ok, err := togliImport(gtkcss); err != nil {
				return fatti, err
			} else if ok {
				fatti = append(fatti, gtkcss+" -import")
			}
			if err := os.Remove(foglio); err == nil {
				fatti = append(fatti, foglio+" -")
			}
			continue
		}
		if ok, err := scriviSeDiverso(foglio, v.css); err != nil {
			return fatti, err
		} else if ok {
			fatti = append(fatti, foglio)
		}
		if ok, err := aggiungiImport(gtkcss); err != nil {
			return fatti, err
		} else if ok {
			fatti = append(fatti, gtkcss+" +import")
		}
	}
	if attivo && gsettingsDisponibile() {
		a := AccentoGnome(p.Accento)
		// la chiave c'è solo da GNOME 47: se manca non è un errore
		if _, err := esegui("gsettings", "set", schemaGnome, "accent-color", a); err == nil {
			fatti = append(fatti, "accent-color="+a)
		}
	}
	return fatti, nil
}
