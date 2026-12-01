// Package temi: temi di Core:WM come file TOML.
//
// I temi di serie sono incorporati nel programma; quelli dell'utente stanno
// in ~/.config/corewm/temi/<nome>.toml e, a parità di nome, vincono.
//
// Core:WM — Guido Cauli <guido.cauli@gmail.com>
// Licenza GPL-3.0
package temi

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
var diSerie embed.FS

// Tema descrive l'aspetto di Core:WM.
type Tema struct {
	Nome   string `toml:"nome" json:"nome"`
	Titolo string `toml:"titolo" json:"titolo"`
	// Schema: "chiaro" o "scuro". Se il tema non lo dichiara, lo si
	// riconosce dalla luminosità del colore di fondo.
	Schema string `toml:"schema" json:"schema"`
	// Gemello: il tema da usare passando allo schema opposto.
	Gemello string `toml:"gemello" json:"gemello"`
	Colori  struct {
		Fondo         string `toml:"fondo" json:"fondo"`
		Superficie    string `toml:"superficie" json:"superficie"`
		Pannello      string `toml:"pannello" json:"pannello"`
		LineaInattiva string `toml:"linea_inattiva" json:"lineaInattiva"`
		Testo         string `toml:"testo" json:"testo"`
		TestoTenue    string `toml:"testo_tenue" json:"testoTenue"`
		Accento       string `toml:"accento" json:"accento"`
		Critico       string `toml:"critico" json:"critico"`
		Manutenzione  string `toml:"manutenzione" json:"manutenzione"`
		Produzione    string `toml:"produzione" json:"produzione"`
		Test          string `toml:"test" json:"test"`
	} `toml:"colori" json:"colori"`
	Forme struct {
		Fessura      int     `toml:"fessura" json:"fessura"`
		Linea        int     `toml:"linea" json:"linea"`
		Smusso       int     `toml:"smusso" json:"smusso"`
		AnimazioneMs int     `toml:"animazione_ms" json:"animazioneMs"`
		Trasparenza  float64 `toml:"trasparenza" json:"trasparenza"`
		Particelle   bool    `toml:"particelle" json:"particelle"`
	} `toml:"forme" json:"forme"`
	Caratteri struct {
		Titoli string `toml:"titoli" json:"titoli"`
		Mono   string `toml:"mono" json:"mono"`
	} `toml:"caratteri" json:"caratteri"`
}

// Nomi elenca i temi disponibili (di serie e dell'utente), ordinati.
func Nomi(dirUtente string) []string {
	set := map[string]bool{}
	voci, _ := fs.ReadDir(diSerie, "temi")
	for _, v := range voci {
		set[strings.TrimSuffix(v.Name(), ".toml")] = true
	}
	if m, _ := filepath.Glob(filepath.Join(dirUtente, "*.toml")); m != nil {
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

func nomeValido(n string) bool {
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
func Carica(dirUtente, nome string) (Tema, error) {
	if !nomeValido(nome) {
		return Tema{}, i18n.E("temi.nome_non_valido", nome)
	}
	var t Tema
	base, err := diSerie.ReadFile("temi/next.toml")
	if err != nil {
		return t, err
	}
	if _, err := toml.Decode(string(base), &t); err != nil {
		return t, err
	}
	// schema e gemello non si ereditano da "next": vanno dichiarati o riconosciuti
	t.Schema, t.Gemello = "", ""
	if b, err := os.ReadFile(filepath.Join(dirUtente, nome+".toml")); err == nil {
		_, err = toml.Decode(string(b), &t)
		if err != nil {
			return t, fmt.Errorf("tema %s: %w", nome, err)
		}
		if t.Nome == "next" && nome != "next" {
			t.Nome = nome
		}
		t.Schema = Riconosci(t)
		return t, nil
	} else if !errors.Is(err, fs.ErrNotExist) {
		return t, err
	}
	b, err := diSerie.ReadFile("temi/" + nome + ".toml")
	if err != nil {
		return t, i18n.E("temi.non_trovato", nome)
	}
	_, err = toml.Decode(string(b), &t)
	t.Schema = Riconosci(t)
	return t, err
}

const (
	Chiaro = "chiaro"
	Scuro  = "scuro"
)

// Luminanza relativa (sRGB, WCAG) di un colore "#rrggbb"; -1 se non valido.
func Luminanza(esadecimale string) float64 {
	s := strings.TrimPrefix(strings.TrimSpace(esadecimale), "#")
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
func Riconosci(t Tema) string {
	switch strings.ToLower(strings.TrimSpace(t.Schema)) {
	case Chiaro, "light":
		return Chiaro
	case Scuro, "dark":
		return Scuro
	}
	// 0,179 è la soglia in cui il testo nero e quello bianco hanno lo stesso contrasto
	if Luminanza(t.Colori.Fondo) > 0.179 {
		return Chiaro
	}
	return Scuro
}

// PerSchema sceglie il tema da usare per lo schema richiesto partendo da
// quello attuale: l'attuale se è già di quello schema, poi il suo gemello,
// poi il primo tema disponibile di quello schema (di serie: next e chiaro).
func PerSchema(dirUtente string, attuale Tema, schema string) (string, error) {
	if schema != Chiaro && schema != Scuro {
		return "", i18n.E("temi.schema_non_valido", schema)
	}
	if attuale.Schema == schema {
		return attuale.Nome, nil
	}
	if attuale.Gemello != "" {
		if g, err := Carica(dirUtente, attuale.Gemello); err == nil && g.Schema == schema {
			return g.Nome, nil
		}
	}
	predefinito := map[string]string{Chiaro: "chiaro", Scuro: "next"}[schema]
	if g, err := Carica(dirUtente, predefinito); err == nil && g.Schema == schema {
		return predefinito, nil
	}
	for _, n := range Nomi(dirUtente) {
		if g, err := Carica(dirUtente, n); err == nil && g.Schema == schema {
			return n, nil
		}
	}
	return "", i18n.E("temi.nessuno_per_schema", schema)
}

// Attivo legge il nome del tema scelto (file "tema" nella cartella di
// configurazione), altrimenti restituisce predefinito.
func Attivo(dirConfig, predefinito string) string {
	b, err := os.ReadFile(filepath.Join(dirConfig, "tema"))
	if err == nil {
		if n := strings.TrimSpace(string(b)); nomeValido(n) {
			return n
		}
	}
	return predefinito
}

// ImpostaAttivo salva il tema scelto, dopo aver verificato che esista.
func ImpostaAttivo(dirConfig, dirUtente, nome string) error {
	if _, err := Carica(dirUtente, nome); err != nil {
		return err
	}
	if err := os.MkdirAll(dirConfig, 0o755); err != nil {
		return err
	}
	return os.WriteFile(filepath.Join(dirConfig, "tema"), []byte(nome+"\n"), 0o644)
}
