// Package i18n: testi di Core:WM per chiave, un file TOML per lingua.
//
// I cataloghi di serie sono incorporati (lang/*.toml). Un utente può
// aggiungere o correggere una lingua in ~/.config/corewm/lang/<codice>.toml:
// le sue chiavi vincono su quelle di serie. Se una chiave manca nella lingua
// scelta si usa l'inglese, poi la chiave stessa.
//
// Core:WM — Guido Cauli <guido.cauli@gmail.com>
// Licenza GPL-3.0
package i18n

import (
	"embed"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"sync"

	"github.com/BurntSushi/toml"
)

//go:embed lang/*.toml
var diSerie embed.FS

// Riserva è la lingua usata quando una chiave manca.
const Riserva = "en"

var (
	mu        sync.RWMutex
	lingua    = Riserva
	cataloghi = map[string]map[string]string{}
	dirUtente string
)

// appiattisci trasforma tabelle annidate in chiavi puntate: [ui] a = "x" -> "ui.a".
func appiattisci(prefisso string, m map[string]any, out map[string]string) {
	for k, v := range m {
		chiave := k
		if prefisso != "" {
			chiave = prefisso + "." + k
		}
		switch t := v.(type) {
		case string:
			out[chiave] = t
		case map[string]any:
			appiattisci(chiave, t, out)
		}
	}
}

func decodifica(testo string) (map[string]string, error) {
	var m map[string]any
	if _, err := toml.Decode(testo, &m); err != nil {
		return nil, err
	}
	out := map[string]string{}
	appiattisci("", m, out)
	return out, nil
}

func codiceValido(c string) bool {
	if len(c) < 2 || len(c) > 8 {
		return false
	}
	for _, r := range c {
		if !(r >= 'a' && r <= 'z' || r == '_') {
			return false
		}
	}
	return true
}

// catalogo carica (una volta) la lingua indicata, unendo serie e utente.
func catalogo(codice string) map[string]string {
	mu.RLock()
	c, ok := cataloghi[codice]
	mu.RUnlock()
	if ok {
		return c
	}
	c = map[string]string{}
	if b, err := diSerie.ReadFile("lang/" + codice + ".toml"); err == nil {
		if m, err := decodifica(string(b)); err == nil {
			for k, v := range m {
				c[k] = v
			}
		}
	}
	if dirUtente != "" && codiceValido(codice) {
		if b, err := os.ReadFile(filepath.Join(dirUtente, codice+".toml")); err == nil {
			if m, err := decodifica(string(b)); err == nil {
				for k, v := range m {
					c[k] = v
				}
			}
		}
	}
	mu.Lock()
	cataloghi[codice] = c
	mu.Unlock()
	return c
}

// DaAmbiente ricava il codice lingua da LC_ALL, LC_MESSAGES o LANG
// (es. "it_IT.UTF-8" -> "it").
func DaAmbiente() string {
	for _, v := range []string{"LC_ALL", "LC_MESSAGES", "LANG"} {
		s := os.Getenv(v)
		if s == "" || s == "C" || s == "POSIX" {
			continue
		}
		s = strings.ToLower(s)
		if i := strings.IndexAny(s, "_.@"); i > 0 {
			s = s[:i]
		}
		if codiceValido(s) {
			return s
		}
	}
	return Riserva
}

// Imposta sceglie la lingua attiva e la cartella delle lingue utente.
// Se la lingua non esiste si usa la riserva.
func Imposta(codice, dirLingueUtente string) {
	mu.Lock()
	dirUtente = dirLingueUtente
	cataloghi = map[string]map[string]string{}
	mu.Unlock()
	if !Esiste(codice) {
		codice = Riserva
	}
	mu.Lock()
	lingua = codice
	mu.Unlock()
}

// Attiva restituisce il codice della lingua in uso.
func Attiva() string {
	mu.RLock()
	defer mu.RUnlock()
	return lingua
}

// Esiste dice se per il codice c'è almeno un catalogo.
func Esiste(codice string) bool {
	if !codiceValido(codice) {
		return false
	}
	return len(catalogo(codice)) > 0
}

// Disponibili elenca le lingue di serie e dell'utente.
func Disponibili() []string {
	set := map[string]bool{}
	voci, _ := fs.ReadDir(diSerie, "lang")
	for _, v := range voci {
		set[strings.TrimSuffix(v.Name(), ".toml")] = true
	}
	mu.RLock()
	d := dirUtente
	mu.RUnlock()
	if d != "" {
		m, _ := filepath.Glob(filepath.Join(d, "*.toml"))
		for _, p := range m {
			c := strings.TrimSuffix(filepath.Base(p), ".toml")
			if codiceValido(c) {
				set[c] = true
			}
		}
	}
	out := make([]string, 0, len(set))
	for c := range set {
		out = append(out, c)
	}
	sort.Strings(out)
	return out
}

// T restituisce il testo della chiave nella lingua attiva, con i segnaposto
// riempiti da args.
func T(chiave string, args ...any) string {
	testo, ok := catalogo(Attiva())[chiave]
	if !ok {
		testo, ok = catalogo(Riserva)[chiave]
	}
	if !ok {
		testo = chiave
	}
	if len(args) > 0 {
		return fmt.Sprintf(testo, args...)
	}
	return testo
}

// E è T che restituisce un errore.
func E(chiave string, args ...any) error {
	return fmt.Errorf("%s", T(chiave, args...))
}

// Tutti restituisce il catalogo completo di una lingua, con le chiavi mancanti
// riempite dalla riserva: è quello che la shell carica all'avvio.
func Tutti(codice string) map[string]string {
	out := map[string]string{}
	for k, v := range catalogo(Riserva) {
		out[k] = v
	}
	for k, v := range catalogo(codice) {
		out[k] = v
	}
	return out
}

// Nome restituisce il nome di una lingua scritto in quella lingua
// (chiave lingua.nome del suo catalogo), oppure il codice.
func Nome(codice string) string {
	if n, ok := catalogo(codice)["lingua.nome"]; ok {
		return n
	}
	return codice
}
