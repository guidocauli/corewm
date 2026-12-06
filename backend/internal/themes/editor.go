// Funzioni per l'editor dei temi (Inti): controllo dei valori, scrittura,
// importazione ed esportazione.
//
// Core:WM — Guido Cauli <guido.cauli@gmail.com>
// Licenza GPL-3.0
package themes

import (
	"bytes"
	"errors"
	"io"
	"os"
	"path/filepath"
	"strconv"
	"strings"

	"corewm/internal/compat"
	"corewm/internal/i18n"

	"github.com/BurntSushi/toml"
)

// Limiti delle forme: valori fuori misura rendono l'interfaccia inusabile.
const (
	MaxGap          = 64
	MaxLine         = 8
	MaxBevel        = 32
	MaxAnimationMs  = 1000
	MaxTransparency = 0.9
)

func clamp(v, lo, hi int) int {
	if v < lo {
		return lo
	}
	if v > hi {
		return hi
	}
	return v
}

// Normalizza porta un tema arrivato da fuori (editor, file importato) a
// valori validi: i colori non validi o mancanti prendono quelli di Next,
// le forme restano nei limiti, i testi senza spazi superflui.
func Normalize(t *Theme) {
	var base Theme
	if b, err := builtin.ReadFile("themes/next.toml"); err == nil {
		_, _ = compat.Decode(string(b), Schema, &base)
	}
	c, d := &t.Colors, base.Colors
	pairs := []struct {
		v   *string
		def string
	}{
		{&c.Background, d.Background}, {&c.Surface, d.Surface}, {&c.Panel, d.Panel},
		{&c.InactiveLine, d.InactiveLine}, {&c.Text, d.Text}, {&c.DimText, d.DimText},
		{&c.Accent, d.Accent}, {&c.Critical, d.Critical}, {&c.Maintenance, d.Maintenance},
		{&c.Production, d.Production}, {&c.Test, d.Test},
	}
	for _, p := range pairs {
		if ValidColor(*p.v) {
			*p.v = strings.ToLower(strings.TrimSpace(*p.v))
		} else {
			*p.v = p.def
		}
	}
	for _, p := range []*string{&c.Primary, &c.Secondary} {
		if ValidColor(*p) {
			*p = strings.ToLower(strings.TrimSpace(*p))
		} else {
			*p = ""
		}
	}
	s := &t.Shapes
	s.Gap = clamp(s.Gap, 0, MaxGap)
	s.Line = clamp(s.Line, 1, MaxLine)
	s.Bevel = clamp(s.Bevel, 0, MaxBevel)
	s.AnimationMs = clamp(s.AnimationMs, 0, MaxAnimationMs)
	if !(s.Transparency >= 0) { // anche NaN
		s.Transparency = 0
	}
	if s.Transparency > MaxTransparency {
		s.Transparency = MaxTransparency
	}
	t.Chars.Titles = strings.TrimSpace(t.Chars.Titles)
	t.Chars.Mono = strings.TrimSpace(t.Chars.Mono)
	if t.Chars.Titles == "" {
		t.Chars.Titles = base.Chars.Titles
	}
	if t.Chars.Mono == "" {
		t.Chars.Mono = base.Chars.Mono
	}
	t.Title = strings.TrimSpace(t.Title)
	t.Author = strings.TrimSpace(t.Author)
	t.Description = strings.TrimSpace(t.Description)
	switch strings.ToLower(strings.TrimSpace(t.Scheme)) {
	case Light, "chiaro":
		t.Scheme = Light
	case Dark, "scuro":
		t.Scheme = Dark
	default:
		t.Scheme = ""
		t.Scheme = DetectScheme(*t)
	}
	if !validName(t.Twin) {
		t.Twin = ""
	}
}

// Codifica scrive il tema in TOML, con l'intestazione di Core:WM.
func Encode(w io.Writer, t Theme) error {
	var b bytes.Buffer
	i18n.Fprintf(&b, "# Theme %s — Core:WM (Guido Cauli <guido.cauli@gmail.com>)\n", t.Title)
	if err := toml.NewEncoder(&b).Encode(t); err != nil {
		return err
	}
	_, err := w.Write(b.Bytes())
	return err
}

// Esporta scrive il tema name in un file (o sullo standard output con "-").
func Export(userDir, name, path string, out io.Writer) error {
	t, err := Load(userDir, name)
	if err != nil {
		return err
	}
	if path == "-" || path == "" {
		return Encode(out, t)
	}
	var b bytes.Buffer
	if err := Encode(&b, t); err != nil {
		return err
	}
	return os.WriteFile(path, b.Bytes(), 0o644)
}

// Importa legge un file di tema e lo salva tra quelli dell'utente. Il nome
// viene dal file (campo name, poi titolo, poi nome del file); se è quello di
// un tema di serie o di uno esistente e replace è falso, si aggiunge un
// numero (-2, -3…). Restituisce il tema salvato.
func Import(userDir, path string, replace bool) (Theme, error) {
	b, err := os.ReadFile(path)
	if err != nil {
		return Theme{}, err
	}
	if len(b) > 256<<10 {
		return Theme{}, i18n.E("themes.too_large", path)
	}
	var t Theme
	if _, err := compat.Decode(string(b), Schema, &t); err != nil {
		return Theme{}, i18n.Errorf("theme %s: %w", filepath.Base(path), err)
	}
	name := t.Name
	if !validName(name) {
		name = NameFrom(t.Title)
	}
	if !validName(name) {
		name = NameFrom(strings.TrimSuffix(filepath.Base(path), filepath.Ext(path)))
	}
	if !validName(name) {
		return Theme{}, i18n.E("themes.invalid_name", t.Name)
	}
	if t.Title == "" {
		t.Title = name
	}
	name = freeName(userDir, name, replace)
	Normalize(&t)
	if err := Save(userDir, name, t.Title, t); err != nil {
		return Theme{}, err
	}
	return Load(userDir, name)
}

// nomeLibero: name se si può usare, altrimenti name-2, name-3…
func freeName(userDir, name string, replace bool) string {
	used := func(n string) bool {
		if IsBuiltin(n) {
			return true
		}
		if replace {
			return false
		}
		_, err := os.Stat(filepath.Join(userDir, n+".toml"))
		return !errors.Is(err, os.ErrNotExist)
	}
	if !used(name) {
		return name
	}
	for i := 2; ; i++ {
		n := name
		suffix := "-" + strconv.Itoa(i)
		if len(n)+len(suffix) > 64 {
			n = n[:64-len(suffix)]
		}
		if !used(n + suffix) {
			return n + suffix
		}
	}
}

// Scrivi salva un tema arrivato dall'editor (JSON già decodificato): se name
// è vuoto lo si ricava dal titolo e, se occupato, si numera; un tema di serie
// non si sovrascrive mai.
func Put(userDir, name string, t Theme) (Theme, error) {
	if name == "" {
		name = NameFrom(t.Title)
		if !validName(name) {
			return Theme{}, i18n.E("themes.invalid_name", t.Title)
		}
		name = freeName(userDir, name, false)
	}
	if IsBuiltin(name) {
		return Theme{}, i18n.E("themes.builtin_name", name)
	}
	Normalize(&t)
	if err := Save(userDir, name, t.Title, t); err != nil {
		return Theme{}, err
	}
	return Load(userDir, name)
}
