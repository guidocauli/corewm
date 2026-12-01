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
	"os"
	"path/filepath"
	"sort"
	"strings"

	"github.com/BurntSushi/toml"
)

//go:embed temi/*.toml
var diSerie embed.FS

// Tema descrive l'aspetto di Core:WM.
type Tema struct {
	Nome   string `toml:"nome" json:"nome"`
	Titolo string `toml:"titolo" json:"titolo"`
	Colori struct {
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
	if b, err := os.ReadFile(filepath.Join(dirUtente, nome+".toml")); err == nil {
		_, err = toml.Decode(string(b), &t)
		if err != nil {
			return t, fmt.Errorf("tema %s: %w", nome, err)
		}
		if t.Nome == "next" && nome != "next" {
			t.Nome = nome
		}
		return t, nil
	} else if !errors.Is(err, fs.ErrNotExist) {
		return t, err
	}
	b, err := diSerie.ReadFile("temi/" + nome + ".toml")
	if err != nil {
		return t, i18n.E("temi.non_trovato", nome)
	}
	_, err = toml.Decode(string(b), &t)
	return t, err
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
