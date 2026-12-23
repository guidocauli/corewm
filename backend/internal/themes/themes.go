// Package temi: temi di Core:WM come file TOML.
//
// I temi di serie sono incorporati nel programma; quelli dell'utente stanno
// in ~/.config/corewm/temi/<nome>.toml e, a parità di nome, vincono.
//
// Core:WM — Guido Cauli <guido.cauli@gmail.com>
// Licenza GPL-3.0
package themes

import (
	"embed"
	"errors"
	"fmt"
	"io/fs"
	"math"
	"os"
	"path/filepath"
	"sort"
	"strconv"
	"strings"

	"corewm/internal/compat"
	"corewm/internal/config"
	"corewm/internal/fonts"
	"corewm/internal/i18n"

	"github.com/BurntSushi/toml"
)

//go:embed themes/*.toml
var builtin embed.FS

// Tema descrive l'aspetto di Core:WM.
type Theme struct {
	Name  string `toml:"name" json:"name"`
	Title string `toml:"title" json:"title"`
	// Schema: "chiaro" o "scuro". Se il tema non lo dichiara, lo si
	// riconosce dalla luminosità del colore di fondo.
	Scheme string `toml:"scheme" json:"scheme"`
	// Gemello: il tema da usare passando allo schema opposto.
	Twin string `toml:"twin" json:"twin"`
	// Autore e Descrizione: facoltativi, per i temi scambiati (Inti).
	Author      string `toml:"author,omitempty" json:"author"`
	Description string `toml:"description,omitempty" json:"description"`
	// Utente: il tema sta in ~/.config/corewm/temi (si può eliminare).
	User bool `toml:"-" json:"user"`
	// DiSerie: esiste un tema di serie con questo nome (un tema dell'utente
	// con lo stesso nome lo nasconde).
	Builtin bool `toml:"-" json:"builtin"`
	Colors  struct {
		// Primario e Secondario: da questi due (e dal fondo) si ricava il
		// resto della tavolozza; i colori scritti esplicitamente nel tema
		// vincono. Primario: accento, test, linee e pannelli; secondario:
		// critico e produzione.
		Primary      string `toml:"primary" json:"primary"`
		Secondary    string `toml:"secondary" json:"secondary"`
		Background   string `toml:"background" json:"background"`
		Surface      string `toml:"surface" json:"surface"`
		Panel        string `toml:"panel" json:"panel"`
		InactiveLine string `toml:"inactive_line" json:"inactive_line"`
		Text         string `toml:"text" json:"text"`
		DimText      string `toml:"dim_text" json:"dim_text"`
		Accent       string `toml:"accent" json:"accent"`
		Critical     string `toml:"critical" json:"critical"`
		Maintenance  string `toml:"maintenance" json:"maintenance"`
		Production   string `toml:"production" json:"production"`
		Test         string `toml:"test" json:"test"`
	} `toml:"colors" json:"colors"`
	Shapes struct {
		Gap          int     `toml:"gap" json:"gap"`
		Line         int     `toml:"line" json:"line"`
		Bevel        int     `toml:"bevel" json:"bevel"`
		AnimationMs  int     `toml:"animation_ms" json:"animation_ms"`
		Transparency float64 `toml:"transparency" json:"transparency"`
		Particles    bool    `toml:"particles" json:"particles"`
	} `toml:"shapes" json:"shapes"`
	Chars struct {
		Titles string `toml:"titles" json:"titles"`
		Mono   string `toml:"mono" json:"mono"`
	} `toml:"fonts" json:"fonts"`
	// Zones: i caratteri scelti dall'utente per zona ([fonts] di corewm.toml);
	// non fanno parte del tema e non si salvano con lui
	Zones map[string]config.Font `toml:"-" json:"zones"`
	// Grid: CoreHack Mono sulla griglia dei pixel, per le app QML (nil = non
	// installato); neanche questo fa parte del tema
	Grid *fonts.Grid `toml:"-" json:"grid,omitempty"`
}

// Nomi elenca i temi disponibili (di serie e dell'utente), ordinati.
func Names(userDir string) []string {
	set := map[string]bool{}
	entries, _ := fs.ReadDir(builtin, "themes")
	for _, v := range entries {
		set[strings.TrimSuffix(v.Name(), ".toml")] = true
	}
	if m, _ := filepath.Glob(filepath.Join(userDir, "*.toml")); m != nil {
		for _, p := range m {
			set[strings.TrimSuffix(filepath.Base(p), ".toml")] = true
		}
	}
	out := make([]string, 0, len(set))
	for n := range set {
		out = append(out, n)
	}
	sort.Strings(out)
	return out
}

func validName(n string) bool {
	if n == "" || len(n) > 64 {
		return false
	}
	for _, r := range n {
		if !(r >= 'a' && r <= 'z' || r >= '0' && r <= '9' || r == '-' || r == '_') {
			return false
		}
	}
	return true
}

// Carica legge un tema: prima tra quelli dell'utente, poi tra quelli di serie.
// I campi mancanti in un tema utente prendono i valori del tema "next".
func Load(userDir, name string) (Theme, error) {
	if !validName(name) {
		return Theme{}, i18n.E("themes.invalid_name", name)
	}
	var t Theme
	base, err := builtin.ReadFile("themes/next.toml")
	if err != nil {
		return t, err
	}
	if _, err := compat.Decode(string(base), Schema, &t); err != nil {
		return t, err
	}
	// schema e gemello non si ereditano da "next": vanno dichiarati o riconosciuti
	t.Scheme, t.Twin = "", ""
	// i colori primario e secondario vengono solo dal tema scelto
	t.Colors.Primary, t.Colors.Secondary = "", ""
	if b, err := os.ReadFile(filepath.Join(userDir, name+".toml")); err == nil {
		md, err := compat.Decode(string(b), Schema, &t)
		if err != nil {
			return t, i18n.Errorf("theme %s: %w", name, err)
		}
		if t.Name == "next" && name != "next" {
			t.Name = name
		}
		t.Scheme = DetectScheme(t)
		t.User = true
		t.Builtin = IsBuiltin(name)
		deriveFromFile(&t, md)
		return t, nil
	} else if !errors.Is(err, fs.ErrNotExist) {
		return t, err
	}
	// nomi dei temi di serie nelle versioni precedenti
	if n, ok := oldBuiltin[name]; ok {
		name = n
	}
	b, err := builtin.ReadFile("themes/" + name + ".toml")
	if err != nil {
		return t, i18n.E("themes.not_found", name)
	}
	md, err := compat.Decode(string(b), Schema, &t)
	t.Scheme = DetectScheme(t)
	t.Builtin = true
	deriveFromFile(&t, md)
	return t, err
}

// DiSerie: name è uno dei temi incorporati.
func IsBuiltin(name string) bool {
	if !validName(name) {
		return false
	}
	_, err := builtin.ReadFile("themes/" + name + ".toml")
	return err == nil
}

// derivaDalFile: un tema che dichiara primario o secondario ricava da loro
// i colori che non scrive esplicitamente.
func deriveFromFile(t *Theme, md toml.MetaData) {
	if t.Colors.Primary == "" && t.Colors.Secondary == "" {
		return
	}
	derive(t, t.Colors.Primary, t.Colors.Secondary, func(k string) bool { return md.IsDefined("colors", k) })
}

// Personalizza applica i colori primario e secondario scelti dall'utente
// (impostazioni colore_primario e colore_secondario) a qualunque tema: tutti
// i colori che ne dipendono si ricalcolano. Vuoti = quelli del tema.
func Customize(t *Theme, primary, secondary string) {
	if !ValidColor(primary) {
		primary = ""
	}
	if !ValidColor(secondary) {
		secondary = ""
	}
	if primary == "" && secondary == "" {
		return
	}
	derive(t, primary, secondary, func(string) bool { return false })
	if primary != "" {
		t.Colors.Primary = primary
	}
	if secondary != "" {
		t.Colors.Secondary = secondary
	}
}

// Sovrascrivi applica i colori scelti uno per uno (colori_tema): vincono
// su tutto il resto. Chiavi come nei file di tema (linea_inattiva…).
func Override(t *Theme, colors map[string]string) {
	c := &t.Colors
	fields := map[string]*string{
		"background": &c.Background, "surface": &c.Surface, "panel": &c.Panel,
		"inactive_line": &c.InactiveLine, "text": &c.Text, "dim_text": &c.DimText,
		"accent": &c.Accent, "critical": &c.Critical, "maintenance": &c.Maintenance,
		"production": &c.Production, "test": &c.Test,
	}
	changed := false
	for k, v := range colors {
		if p, ok := fields[k]; ok && ValidColor(v) {
			*p = strings.ToLower(v)
			changed = changed || k == "background"
		}
	}
	// un fondo scelto può cambiare lo schema (chiaro/scuro)
	if changed {
		t.Scheme = ""
		t.Scheme = DetectScheme(*t)
	}
}

// ColoreValido: "#rrggbb".
func ValidColor(s string) bool {
	_, ok := rgb(s)
	return ok
}

func rgb(s string) ([3]float64, bool) {
	s = strings.TrimSpace(s)
	if len(s) != 7 || s[0] != '#' {
		return [3]float64{}, false
	}
	v, err := strconv.ParseUint(s[1:], 16, 32)
	if err != nil {
		return [3]float64{}, false
	}
	return [3]float64{float64(v >> 16 & 0xff), float64(v >> 8 & 0xff), float64(v & 0xff)}, true
}

// mescola: a verso b per la frazione f (0 = a, 1 = b).
func mix(a, b string, f float64) string {
	x, ok1 := rgb(a)
	y, ok2 := rgb(b)
	if !ok1 || !ok2 {
		return a
	}
	var o [3]int
	for i := range o {
		o[i] = int(math.Round(x[i] + (y[i]-x[i])*f))
	}
	return fmt.Sprintf("#%02x%02x%02x", o[0], o[1], o[2])
}

// deriva calcola la tavolozza da primario e secondario sul fondo del tema.
// tieni(chiave) = true lascia com'è un colore scritto nel tema.
func derive(t *Theme, primary, secondary string, keep func(string) bool) {
	c := &t.Colors
	put := func(key string, where *string, value string) {
		if !keep(key) {
			*where = value
		}
	}
	light := DetectScheme(*t) == Light
	if ValidColor(primary) {
		put("accent", &c.Accent, primary)
		put("test", &c.Test, primary)
		if light {
			put("surface", &c.Surface, mix(c.Background, "#ffffff", 0.5))
			put("panel", &c.Panel, mix(c.Background, primary, 0.10))
			put("inactive_line", &c.InactiveLine, mix(c.Background, primary, 0.38))
			put("text", &c.Text, mix("#050a10", primary, 0.12))
		} else {
			put("surface", &c.Surface, mix(c.Background, primary, 0.03))
			put("panel", &c.Panel, mix(c.Background, primary, 0.15))
			put("inactive_line", &c.InactiveLine, mix(mix(c.Background, primary, 0.12), "#8090a0", 0.12))
			put("text", &c.Text, mix("#ffffff", primary, 0.15))
		}
		put("dim_text", &c.DimText, mix(c.Text, c.Background, 0.42))
	}
	if ValidColor(secondary) {
		put("critical", &c.Critical, secondary)
		put("production", &c.Production, secondary)
	}
}

const (
	Light = "light"
	Dark  = "dark"
)

// Luminanza relativa (sRGB, WCAG) di un colore "#rrggbb"; -1 se non valido.
func Luminance(hexadecimal string) float64 {
	s := strings.TrimPrefix(strings.TrimSpace(hexadecimal), "#")
	if len(s) != 6 {
		return -1
	}
	v, err := strconv.ParseUint(s, 16, 32)
	if err != nil {
		return -1
	}
	lin := func(c uint64) float64 {
		x := float64(c) / 255
		if x <= 0.04045 {
			return x / 12.92
		}
		return math.Pow((x+0.055)/1.055, 2.4)
	}
	return 0.2126*lin(v>>16&0xff) + 0.7152*lin(v>>8&0xff) + 0.0722*lin(v&0xff)
}

// Riconosci restituisce lo schema del tema: quello dichiarato se valido,
// altrimenti chiaro quando il fondo è luminoso.
func DetectScheme(t Theme) string {
	switch strings.ToLower(strings.TrimSpace(t.Scheme)) {
	case Light, "chiaro":
		return Light
	case Dark, "scuro":
		return Dark
	}
	// 0,179 è la soglia in cui il testo nero e quello bianco hanno lo stesso contrasto
	if Luminance(t.Colors.Background) > 0.179 {
		return Light
	}
	return Dark
}

// PerSchema sceglie il tema da usare per lo schema richiesto partendo da
// quello attuale: l'attuale se è già di quello schema, poi il suo gemello,
// poi il primo tema disponibile di quello schema (di serie: next e chiaro).
func ForScheme(userDir string, current Theme, scheme string) (string, error) {
	if scheme != Light && scheme != Dark {
		return "", i18n.E("themes.invalid_scheme", scheme)
	}
	if current.Scheme == scheme {
		return current.Name, nil
	}
	if current.Twin != "" {
		if g, err := Load(userDir, current.Twin); err == nil && g.Scheme == scheme {
			return g.Name, nil
		}
	}
	defaultValue := map[string]string{Light: "light", Dark: "next"}[scheme]
	if g, err := Load(userDir, defaultValue); err == nil && g.Scheme == scheme {
		return defaultValue, nil
	}
	for _, n := range Names(userDir) {
		if g, err := Load(userDir, n); err == nil && g.Scheme == scheme {
			return n, nil
		}
	}
	return "", i18n.E("themes.none_for_scheme", scheme)
}

// Attivo legge il nome del tema scelto (file "tema" nella cartella di
// configurazione), altrimenti restituisce predefinito.
func Active(configDir, defaultValue string) string {
	b, err := os.ReadFile(filepath.Join(configDir, "theme"))
	if err == nil {
		if n := strings.TrimSpace(string(b)); validName(n) {
			return n
		}
	}
	return defaultValue
}

// ImpostaAttivo salva il tema scelto, dopo aver verificato che esista.
func SetActive(configDir, userDir, name string) error {
	if _, err := Load(userDir, name); err != nil {
		return err
	}
	if err := os.MkdirAll(configDir, 0o755); err != nil {
		return err
	}
	return os.WriteFile(filepath.Join(configDir, "theme"), []byte(name+"\n"), 0o644)
}

// Salva scrive un tema dell'utente (~/.config/corewm/temi/<nome>.toml) con
// tutti i colori di t già calcolati: il tema non dipende più dalle
// impostazioni colore_primario e colore_secondario. Un tema di serie non si
// sovrascrive (stesso nome).
func Save(userDir, name, title string, t Theme) error {
	if !validName(name) {
		return i18n.E("themes.invalid_name", name)
	}
	if _, err := builtin.ReadFile("themes/" + name + ".toml"); err == nil {
		return i18n.E("themes.builtin_name", name)
	}
	if strings.TrimSpace(title) == "" {
		title = name
	}
	t.Name, t.Title, t.User = name, strings.TrimSpace(title), false
	if t.Scheme == "" {
		t.Scheme = DetectScheme(t)
	}
	// il gemello resta solo se è un altro tema
	if t.Twin == name {
		t.Twin = ""
	}
	if err := os.MkdirAll(userDir, 0o755); err != nil {
		return err
	}
	f, err := os.CreateTemp(userDir, "."+name+".*.toml")
	if err != nil {
		return err
	}
	defer os.Remove(f.Name())
	i18n.Fprintf(f, "# Theme %s — saved by Core:WM (Guido Cauli <guido.cauli@gmail.com>)\n", t.Title)
	i18n.Fprintln(f, "# primary and secondary: the colors not written here are derived from them")
	if err := toml.NewEncoder(f).Encode(t); err != nil {
		f.Close()
		return err
	}
	if err := f.Close(); err != nil {
		return err
	}
	return os.Rename(f.Name(), filepath.Join(userDir, name+".toml"))
}

// Elimina toglie un tema dell'utente; quelli di serie non si toccano.
func Delete(userDir, name string) error {
	if !validName(name) {
		return i18n.E("themes.invalid_name", name)
	}
	err := os.Remove(filepath.Join(userDir, name+".toml"))
	if errors.Is(err, fs.ErrNotExist) {
		return i18n.E("themes.not_found", name)
	}
	return err
}

// NomeDa: un nome di file valido da un titolo ("Verde Notte" → "verde-notte").
func NameFrom(title string) string {
	var b strings.Builder
	dash := false
	for _, r := range strings.ToLower(strings.TrimSpace(title)) {
		switch {
		case r >= 'a' && r <= 'z' || r >= '0' && r <= '9':
			b.WriteRune(r)
			dash = false
		case strings.ContainsRune("àáâä", r):
			b.WriteRune('a')
		case strings.ContainsRune("èéêë", r):
			b.WriteRune('e')
		case strings.ContainsRune("ìíîï", r):
			b.WriteRune('i')
		case strings.ContainsRune("òóôö", r):
			b.WriteRune('o')
		case strings.ContainsRune("ùúûü", r):
			b.WriteRune('u')
		default:
			if !dash && b.Len() > 0 {
				b.WriteRune('-')
				dash = true
			}
		}
	}
	n := strings.Trim(b.String(), "-")
	if len(n) > 64 {
		n = n[:64]
	}
	return n
}

// Schema: temi delle versioni precedenti (chiavi, schema e gemello in italiano).
var Schema = &compat.Schema{Children: map[string]*compat.Schema{
	"scheme": {Values: true}, "twin": {Values: true}, "name": {Values: true},
}}

var oldBuiltin = map[string]string{"ambra": "amber", "contrasto": "contrast", "chiaro": "light"}
