// Package temi: temi di Core:WM come file TOML.
//
// I temi di serie sono incorporati nel programma; quelli dell'utente stanno
// in ~/.config/corewm/temi/<nome>.toml e, a parità di nome, vincono.
//
// Core:WM — Guido Cauli <guido.cauli@gmail.com>
// Licenza GPL-3.0
package themes

import (
	"corewm/internal/i18n"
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

	"github.com/BurntSushi/toml"
)

//go:embed temi/*.toml
var builtin embed.FS

// Tema descrive l'aspetto di Core:WM.
type Theme struct {
	Name  string `toml:"nome" json:"nome"`
	Title string `toml:"titolo" json:"titolo"`
	// Schema: "chiaro" o "scuro". Se il tema non lo dichiara, lo si
	// riconosce dalla luminosità del colore di fondo.
	Scheme string `toml:"schema" json:"schema"`
	// Gemello: il tema da usare passando allo schema opposto.
	Twin string `toml:"gemello" json:"gemello"`
	// Utente: il tema sta in ~/.config/corewm/temi (si può eliminare).
	User   bool `toml:"-" json:"utente"`
	Colors struct {
		// Primario e Secondario: da questi due (e dal fondo) si ricava il
		// resto della tavolozza; i colori scritti esplicitamente nel tema
		// vincono. Primario: accento, test, linee e pannelli; secondario:
		// critico e produzione.
		Primary      string `toml:"primario" json:"primario"`
		Secondary    string `toml:"secondario" json:"secondario"`
		Background   string `toml:"fondo" json:"fondo"`
		Surface      string `toml:"superficie" json:"superficie"`
		Panel        string `toml:"pannello" json:"pannello"`
		InactiveLine string `toml:"linea_inattiva" json:"lineaInattiva"`
		Text         string `toml:"testo" json:"testo"`
		DimText      string `toml:"testo_tenue" json:"testoTenue"`
		Accent       string `toml:"accento" json:"accento"`
		Critical     string `toml:"critico" json:"critico"`
		Maintenance  string `toml:"manutenzione" json:"manutenzione"`
		Production   string `toml:"produzione" json:"produzione"`
		Test         string `toml:"test" json:"test"`
	} `toml:"colori" json:"colori"`
	Shapes struct {
		Gap          int     `toml:"fessura" json:"fessura"`
		Line         int     `toml:"linea" json:"linea"`
		Bevel        int     `toml:"smusso" json:"smusso"`
		AnimationMs  int     `toml:"animazione_ms" json:"animazioneMs"`
		Transparency float64 `toml:"trasparenza" json:"trasparenza"`
		Particles    bool    `toml:"particelle" json:"particelle"`
	} `toml:"forme" json:"forme"`
	Chars struct {
		Titles string `toml:"titoli" json:"titoli"`
		Mono   string `toml:"mono" json:"mono"`
	} `toml:"caratteri" json:"caratteri"`
}

// Nomi elenca i temi disponibili (di serie e dell'utente), ordinati.
func Names(userDir string) []string {
	set := map[string]bool{}
	entries, _ := fs.ReadDir(builtin, "temi")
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
		return Theme{}, i18n.E("temi.nome_non_valido", name)
	}
	var t Theme
	base, err := builtin.ReadFile("temi/next.toml")
	if err != nil {
		return t, err
	}
	if _, err := toml.Decode(string(base), &t); err != nil {
		return t, err
	}
	// schema e gemello non si ereditano da "next": vanno dichiarati o riconosciuti
	t.Scheme, t.Twin = "", ""
	// i colori primario e secondario vengono solo dal tema scelto
	t.Colors.Primary, t.Colors.Secondary = "", ""
	if b, err := os.ReadFile(filepath.Join(userDir, name+".toml")); err == nil {
		md, err := toml.Decode(string(b), &t)
		if err != nil {
			return t, fmt.Errorf("tema %s: %w", name, err)
		}
		if t.Name == "next" && name != "next" {
			t.Name = name
		}
		t.Scheme = DetectScheme(t)
		t.User = true
		deriveFromFile(&t, md)
		return t, nil
	} else if !errors.Is(err, fs.ErrNotExist) {
		return t, err
	}
	b, err := builtin.ReadFile("temi/" + name + ".toml")
	if err != nil {
		return t, i18n.E("temi.non_trovato", name)
	}
	md, err := toml.Decode(string(b), &t)
	t.Scheme = DetectScheme(t)
	deriveFromFile(&t, md)
	return t, err
}

// derivaDalFile: un tema che dichiara primario o secondario ricava da loro
// i colori che non scrive esplicitamente.
func deriveFromFile(t *Theme, md toml.MetaData) {
	if t.Colors.Primary == "" && t.Colors.Secondary == "" {
		return
	}
	derive(t, t.Colors.Primary, t.Colors.Secondary, func(k string) bool { return md.IsDefined("colori", k) })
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
		"fondo": &c.Background, "superficie": &c.Surface, "pannello": &c.Panel,
		"linea_inattiva": &c.InactiveLine, "testo": &c.Text, "testo_tenue": &c.DimText,
		"accento": &c.Accent, "critico": &c.Critical, "manutenzione": &c.Maintenance,
		"produzione": &c.Production, "test": &c.Test,
	}
	changed := false
	for k, v := range colors {
		if p, ok := fields[k]; ok && ValidColor(v) {
			*p = strings.ToLower(v)
			changed = changed || k == "fondo"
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
		put("accento", &c.Accent, primary)
		put("test", &c.Test, primary)
		if light {
			put("superficie", &c.Surface, mix(c.Background, "#ffffff", 0.5))
			put("pannello", &c.Panel, mix(c.Background, primary, 0.10))
			put("linea_inattiva", &c.InactiveLine, mix(c.Background, primary, 0.38))
			put("testo", &c.Text, mix("#050a10", primary, 0.12))
		} else {
			put("superficie", &c.Surface, mix(c.Background, primary, 0.03))
			put("pannello", &c.Panel, mix(c.Background, primary, 0.15))
			put("linea_inattiva", &c.InactiveLine, mix(mix(c.Background, primary, 0.12), "#8090a0", 0.12))
			put("testo", &c.Text, mix("#ffffff", primary, 0.15))
		}
		put("testo_tenue", &c.DimText, mix(c.Text, c.Background, 0.42))
	}
	if ValidColor(secondary) {
		put("critico", &c.Critical, secondary)
		put("produzione", &c.Production, secondary)
	}
}

const (
	Light = "chiaro"
	Dark  = "scuro"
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
	case Light, "light":
		return Light
	case Dark, "dark":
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
		return "", i18n.E("temi.schema_non_valido", scheme)
	}
	if current.Scheme == scheme {
		return current.Name, nil
	}
	if current.Twin != "" {
		if g, err := Load(userDir, current.Twin); err == nil && g.Scheme == scheme {
			return g.Name, nil
		}
	}
	defaultValue := map[string]string{Light: "chiaro", Dark: "next"}[scheme]
	if g, err := Load(userDir, defaultValue); err == nil && g.Scheme == scheme {
		return defaultValue, nil
	}
	for _, n := range Names(userDir) {
		if g, err := Load(userDir, n); err == nil && g.Scheme == scheme {
			return n, nil
		}
	}
	return "", i18n.E("temi.nessuno_per_schema", scheme)
}

// Attivo legge il nome del tema scelto (file "tema" nella cartella di
// configurazione), altrimenti restituisce predefinito.
func Active(configDir, defaultValue string) string {
	b, err := os.ReadFile(filepath.Join(configDir, "tema"))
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
	return os.WriteFile(filepath.Join(configDir, "tema"), []byte(name+"\n"), 0o644)
}

// Salva scrive un tema dell'utente (~/.config/corewm/temi/<nome>.toml) con
// tutti i colori di t già calcolati: il tema non dipende più dalle
// impostazioni colore_primario e colore_secondario. Un tema di serie non si
// sovrascrive (stesso nome).
func Save(userDir, name, title string, t Theme) error {
	if !validName(name) {
		return i18n.E("temi.nome_non_valido", name)
	}
	if _, err := builtin.ReadFile("temi/" + name + ".toml"); err == nil {
		return i18n.E("temi.nome_di_serie", name)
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
	fmt.Fprintf(f, "# Tema %s — salvato da Core:WM (Guido Cauli <guido.cauli@gmail.com>)\n", t.Title)
	fmt.Fprintln(f, "# primario e secondario: da loro si ricavano i colori non scritti qui")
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
		return i18n.E("temi.nome_non_valido", name)
	}
	err := os.Remove(filepath.Join(userDir, name+".toml"))
	if errors.Is(err, fs.ErrNotExist) {
		return i18n.E("temi.non_trovato", name)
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
