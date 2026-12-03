// Integrazione con Adwaita/libadwaita: i colori del tema Core:WM passano
// alle app GTK4 (libadwaita) e GTK3 tramite un foglio corewm.css importato
// da gtk.css, e l'accento più vicino va in gsettings (accent-color, GNOME 47+).
//
// Core:WM — Guido Cauli <guido.cauli@gmail.com>
// Licenza GPL-3.0
package appearance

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
	Background, Surface, Panel, Line string
	Text, DimText, Accent, Critical  string
}

// FoglioCSS è il nome del foglio generato in gtk-3.0 e gtk-4.0.
const CSSSheet = "corewm.css"

// rigaImport è la riga aggiunta a gtk.css: il commento la rende riconoscibile.
const importLine = `@import url("` + CSSSheet + `"); /* Core:WM */`

// DirGtk restituisce ~/.config (o XDG_CONFIG_HOME): lì stanno gtk-3.0 e gtk-4.0.
var DirGtk = func() string {
	if d := os.Getenv("XDG_CONFIG_HOME"); d != "" {
		return d
	}
	homeDir, _ := os.UserHomeDir()
	return filepath.Join(homeDir, ".config")
}

type rgb struct{ r, g, b float64 }

func readColor(h string) (rgb, bool) {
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

func (c rgb) luminance() float64 {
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
func (c rgb) tint() (float64, float64) {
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
var gnomeAccents = []struct {
	name  string
	color string
}{
	{"blue", "#3584e4"}, {"teal", "#2190a4"}, {"green", "#3a944a"},
	{"yellow", "#c88800"}, {"orange", "#ed5b00"}, {"red", "#e62d42"},
	{"pink", "#d56199"}, {"purple", "#9141ac"},
}

// AccentoGnome sceglie l'accento GNOME più vicino (per tonalità) al colore;
// un colore quasi grigio diventa "slate".
func GnomeAccent(color string) string {
	c, ok := readColor(color)
	if !ok {
		return "blue"
	}
	h, s := c.tint()
	if s < 0.15 {
		return "slate"
	}
	best, distance := "blue", 999.0
	for _, a := range gnomeAccents {
		ca, _ := readColor(a.color)
		ha, _ := ca.tint()
		d := math.Abs(h - ha)
		if d > 180 {
			d = 360 - d
		}
		if d < distance {
			best, distance = a.name, d
		}
	}
	return best
}

// testoSu sceglie il colore del testo leggibile sopra uno sfondo.
func textOn(bottom string, p Palette) string {
	c, ok := readColor(bottom)
	if !ok {
		return "#ffffff"
	}
	if c.luminance() > 0.35 {
		// sfondo chiaro: il più scuro tra fondo e testo del tema
		if t, ok := readColor(p.Text); ok && t.luminance() < 0.2 {
			return p.Text
		}
		if f, ok := readColor(p.Background); ok && f.luminance() < 0.2 {
			return p.Background
		}
		return "#000000"
	}
	return "#ffffff"
}

// voci: nome libadwaita → colore. L'ordine è fisso per un file stabile.
func entries(p Palette) [][2]string {
	return [][2]string{
		{"accent_color", p.Accent},
		{"accent_bg_color", p.Accent},
		{"accent_fg_color", textOn(p.Accent, p)},
		{"destructive_color", p.Critical},
		{"destructive_bg_color", p.Critical},
		{"destructive_fg_color", textOn(p.Critical, p)},
		{"error_color", p.Critical},
		{"error_bg_color", p.Critical},
		{"error_fg_color", textOn(p.Critical, p)},
		{"window_bg_color", p.Surface},
		{"window_fg_color", p.Text},
		{"view_bg_color", p.Background},
		{"view_fg_color", p.Text},
		{"headerbar_bg_color", p.Panel},
		{"headerbar_fg_color", p.Text},
		{"headerbar_border_color", p.Line},
		{"headerbar_backdrop_color", p.Surface},
		{"sidebar_bg_color", p.Background},
		{"sidebar_fg_color", p.Text},
		{"sidebar_backdrop_color", p.Background},
		{"secondary_sidebar_bg_color", p.Surface},
		{"secondary_sidebar_fg_color", p.Text},
		{"card_bg_color", p.Background},
		{"card_fg_color", p.Text},
		{"dialog_bg_color", p.Surface},
		{"dialog_fg_color", p.Text},
		{"popover_bg_color", p.Background},
		{"popover_fg_color", p.Text},
		{"thumbnail_bg_color", p.Background},
		{"thumbnail_fg_color", p.Text},
	}
}

// gtk3: i vecchi nomi dei colori di Adwaita in GTK3 (e di adw-gtk3).
func gtk3(p Palette) [][2]string {
	return [][2]string{
		{"theme_bg_color", p.Surface},
		{"theme_fg_color", p.Text},
		{"theme_base_color", p.Background},
		{"theme_text_color", p.Text},
		{"theme_selected_bg_color", p.Accent},
		{"theme_selected_fg_color", textOn(p.Accent, p)},
		{"theme_unfocused_bg_color", p.Surface},
		{"theme_unfocused_fg_color", p.DimText},
		{"borders", p.Line},
		{"insensitive_fg_color", p.DimText},
	}
}

func headerLine() string {
	return "/* Core:WM — Guido Cauli <guido.cauli@gmail.com>\n" +
		" * Colori del tema per Adwaita/libadwaita. File generato da corewmctl:\n" +
		" * si riscrive a ogni cambio di tema (corewm.toml: adwaita = false per toglierlo). */\n\n"
}

// CSS4 è il foglio per GTK4: variabili CSS (libadwaita 1.6+) e colori con
// nome (versioni precedenti).
func CSS4(p Palette) string {
	var b strings.Builder
	b.WriteString(headerLine())
	b.WriteString(":root {\n")
	for _, v := range entries(p) {
		fmt.Fprintf(&b, "  --%s: %s;\n", strings.ReplaceAll(v[0], "_", "-"), v[1])
	}
	// angoli vivi come le tessere: il contorno di Core:WM combacia
	b.WriteString("  --window-radius: 0px;\n")
	b.WriteString("}\n\n")
	for _, v := range entries(p) {
		fmt.Fprintf(&b, "@define-color %s %s;\n", v[0], v[1])
	}
	return b.String()
}

// CSS3 è il foglio per GTK3: solo colori con nome (GTK3 non conosce le variabili).
func CSS3(p Palette) string {
	var b strings.Builder
	b.WriteString(headerLine())
	for _, v := range append(entries(p), gtk3(p)...) {
		fmt.Fprintf(&b, "@define-color %s %s;\n", v[0], v[1])
	}
	return b.String()
}

// scriviSeDiverso evita di toccare i file (e far ricaricare le app) se non cambia nulla.
func writeIfDifferent(path, text string) (bool, error) {
	if b, err := os.ReadFile(path); err == nil && string(b) == text {
		return false, nil
	}
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return false, err
	}
	tmp := path + ".tmp"
	if err := os.WriteFile(tmp, []byte(text), 0o644); err != nil {
		return false, err
	}
	return true, os.Rename(tmp, path)
}

// aggiungiImport mette la riga di import in gtk.css (una volta sola); il
// resto del file è dell'utente e non si tocca.
func addImport(path string) (bool, error) {
	b, err := os.ReadFile(path)
	if err != nil && !errors.Is(err, fs.ErrNotExist) {
		return false, err
	}
	text := string(b)
	for _, r := range strings.Split(text, "\n") {
		if strings.Contains(r, `"`+CSSSheet+`"`) || strings.Contains(r, "'"+CSSSheet+"'") {
			return false, nil
		}
	}
	// @import deve stare in cima: le regole dell'utente, dopo, vincono
	fresh := importLine + "\n" + text
	_, err = writeIfDifferent(path, fresh)
	return err == nil, err
}

// togliImport rimuove la riga aggiunta da Core:WM.
func removeImport(path string) (bool, error) {
	b, err := os.ReadFile(path)
	if errors.Is(err, fs.ErrNotExist) {
		return false, nil
	}
	if err != nil {
		return false, err
	}
	rows := strings.Split(string(b), "\n")
	kept := rows[:0]
	removedOne := false
	for _, r := range rows {
		if strings.TrimSpace(r) == importLine {
			removedOne = true
			continue
		}
		kept = append(kept, r)
	}
	if !removedOne {
		return false, nil
	}
	rest := strings.Join(kept, "\n")
	if strings.TrimSpace(rest) == "" {
		// il file l'aveva creato Core:WM
		return true, os.Remove(path)
	}
	_, err = writeIfDifferent(path, rest)
	return true, err
}

// Adwaita applica (attivo) o toglie (non attivo) i colori del tema alle app
// GTK3/GTK4. Restituisce cosa ha cambiato.
func Adwaita(p Palette, isActive bool) ([]string, error) {
	dir := DirGtk()
	done := []string{}
	for _, v := range []struct {
		under string
		css   string
	}{{"gtk-4.0", CSS4(p)}, {"gtk-3.0", CSS3(p)}} {
		sheet := filepath.Join(dir, v.under, CSSSheet)
		gtkcss := filepath.Join(dir, v.under, "gtk.css")
		if !isActive {
			if ok, err := removeImport(gtkcss); err != nil {
				return done, err
			} else if ok {
				done = append(done, gtkcss+" -import")
			}
			if err := os.Remove(sheet); err == nil {
				done = append(done, sheet+" -")
			}
			continue
		}
		if ok, err := writeIfDifferent(sheet, v.css); err != nil {
			return done, err
		} else if ok {
			done = append(done, sheet)
		}
		if ok, err := addImport(gtkcss); err != nil {
			return done, err
		} else if ok {
			done = append(done, gtkcss+" +import")
		}
	}
	if isActive && gsettingsAvailable() {
		a := GnomeAccent(p.Accent)
		// la chiave c'è solo da GNOME 47: se manca non è un errore
		if _, err := run("gsettings", "set", gnomeScheme, "accent-color", a); err == nil {
			done = append(done, "accent-color="+a)
		}
	}
	return done, nil
}
