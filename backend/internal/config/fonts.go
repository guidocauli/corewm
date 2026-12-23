// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// I caratteri delle zone dell'interfaccia: tabella [fonts] di corewm.toml,
// due chiavi per zona, la famiglia (ZONA) e il corpo (ZONA_size).
//
//	[fonts]
//	titles = "Inter"
//	titles_size = "13"
//
// Una voce assente vale la zona di base e poi il tema.

package config

import (
	"strconv"
	"strings"

	"corewm/internal/i18n"
)

// FontZone è una zona con il suo carattere.
type FontZone struct {
	ID string `json:"id"`
	// Base: la zona da cui eredita ("" = il tema o l'app)
	Base string `json:"base"`
	// Default: il corpo di partenza; Min e Max i limiti
	Default float64 `json:"default"`
	Min     float64 `json:"min"`
	Max     float64 `json:"max"`
	// Unit: px (Core:WM, pixel logici) o pt (le altre app)
	Unit string `json:"unit"`
	// Mono: serve un carattere a larghezza fissa
	Mono bool `json:"mono"`
}

// FontZones: le zone, nell'ordine delle Impostazioni. Per quelle di Core:WM
// il corpo è quello del testo normale: gli altri testi della zona (titoli,
// note) mantengono le proporzioni.
var FontZones = []FontZone{
	{ID: "windows", Default: 13, Min: 9, Max: 18, Unit: "px"},
	{ID: "titles", Default: 12, Min: 9, Max: 18, Unit: "px"},
	{ID: "text", Default: 12, Min: 9, Max: 18, Unit: "px"},
	{ID: "bar", Base: "titles", Default: 12, Min: 9, Max: 16, Unit: "px"},
	{ID: "menu", Base: "titles", Default: 12, Min: 9, Max: 18, Unit: "px"},
	{ID: "notifications", Base: "text", Default: 12, Min: 9, Max: 18, Unit: "px"},
	{ID: "terminal", Default: 10, Min: 6, Max: 32, Unit: "pt", Mono: true},
	{ID: "apps", Default: 11, Min: 6, Max: 32, Unit: "pt"},
	{ID: "apps_mono", Default: 11, Min: 6, Max: 32, Unit: "pt", Mono: true},
}

// Font è il carattere di una zona: vuoto o zero = non scelto.
type Font struct {
	Family string  `json:"family"`
	Size   float64 `json:"size"`
}

// ValidateFonts controlla una chiave di [fonts] e ne restituisce il valore pulito.
func ValidateFonts(key, value string) (string, error) {
	value = strings.TrimSpace(value)
	id, isSize := strings.CutSuffix(key, "_size")
	for _, z := range FontZones {
		if z.ID != id {
			continue
		}
		if isSize {
			f, err := strconv.ParseFloat(value, 64)
			if err != nil || !(f >= z.Min && f <= z.Max) {
				return "", i18n.Errorf("fonts.%s: a size from %g to %g", key, z.Min, z.Max)
			}
			return strconv.FormatFloat(f, 'f', -1, 64), nil
		}
		// il nome finisce in un modello di fontconfig e nelle righe di
		// comando dei terminali: niente caratteri che lì hanno un significato
		if value == "" || len(value) > 100 || strings.HasPrefix(value, "-") || strings.ContainsFunc(value, func(r rune) bool {
			return r < 0x20 || r == 0x7f || strings.ContainsRune("\"'\\:,=<>&{}", r)
		}) {
			return "", i18n.Errorf("fonts.%s: a font family name", key)
		}
		return value, nil
	}
	ids := make([]string, len(FontZones))
	for i, z := range FontZones {
		ids[i] = z.ID
	}
	return "", i18n.Errorf("fonts: a zone (%s), with _size for the size", strings.Join(ids, ", "))
}

// FontsByZone: i caratteri scelti, zona per zona, con le voci non valide
// (scritte a mano) scartate. Le zone senza scelte non ci sono.
func (g General) FontsByZone() map[string]Font {
	out := map[string]Font{}
	for _, z := range FontZones {
		var f Font
		if v, err := ValidateFonts(z.ID, g.Fonts[z.ID]); err == nil {
			f.Family = v
		}
		if v, err := ValidateFonts(z.ID+"_size", g.Fonts[z.ID+"_size"]); err == nil {
			f.Size, _ = strconv.ParseFloat(v, 64)
		}
		if f != (Font{}) {
			out[z.ID] = f
		}
	}
	return out
}
