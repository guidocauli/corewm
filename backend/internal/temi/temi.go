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
	// Utente: il tema sta in ~/.config/corewm/temi (si può eliminare).
	Utente bool `toml:"-" json:"utente"`
	Colori struct {
		// Primario e Secondario: da questi due (e dal fondo) si ricava il
		// resto della tavolozza; i colori scritti esplicitamente nel tema
		// vincono. Primario: accento, test, linee e pannelli; secondario:
		// critico e produzione.
		Primario      string `toml:"primario" json:"primario"`
		Secondario    string `toml:"secondario" json:"secondario"`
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
	// i colori primario e secondario vengono solo dal tema scelto
	t.Colori.Primario, t.Colori.Secondario = "", ""
	if b, err := os.ReadFile(filepath.Join(dirUtente, nome+".toml")); err == nil {
		md, err := toml.Decode(string(b), &t)
		if err != nil {
			return t, fmt.Errorf("tema %s: %w", nome, err)
		}
		if t.Nome == "next" && nome != "next" {
			t.Nome = nome
		}
		t.Schema = Riconosci(t)
		t.Utente = true
		derivaDalFile(&t, md)
		return t, nil
	} else if !errors.Is(err, fs.ErrNotExist) {
		return t, err
	}
	b, err := diSerie.ReadFile("temi/" + nome + ".toml")
	if err != nil {
		return t, i18n.E("temi.non_trovato", nome)
	}
	md, err := toml.Decode(string(b), &t)
	t.Schema = Riconosci(t)
	derivaDalFile(&t, md)
	return t, err
}

// derivaDalFile: un tema che dichiara primario o secondario ricava da loro
// i colori che non scrive esplicitamente.
func derivaDalFile(t *Tema, md toml.MetaData) {
	if t.Colori.Primario == "" && t.Colori.Secondario == "" {
		return
	}
	deriva(t, t.Colori.Primario, t.Colori.Secondario, func(k string) bool { return md.IsDefined("colori", k) })
}

// Personalizza applica i colori primario e secondario scelti dall'utente
// (impostazioni colore_primario e colore_secondario) a qualunque tema: tutti
// i colori che ne dipendono si ricalcolano. Vuoti = quelli del tema.
func Personalizza(t *Tema, primario, secondario string) {
	if !ColoreValido(primario) {
		primario = ""
	}
	if !ColoreValido(secondario) {
		secondario = ""
	}
	if primario == "" && secondario == "" {
		return
	}
	deriva(t, primario, secondario, func(string) bool { return false })
	if primario != "" {
		t.Colori.Primario = primario
	}
	if secondario != "" {
		t.Colori.Secondario = secondario
	}
}

// Sovrascrivi applica i colori scelti uno per uno (colori_tema): vincono
// su tutto il resto. Chiavi come nei file di tema (linea_inattiva…).
func Sovrascrivi(t *Tema, colori map[string]string) {
	c := &t.Colori
	campi := map[string]*string{
		"fondo": &c.Fondo, "superficie": &c.Superficie, "pannello": &c.Pannello,
		"linea_inattiva": &c.LineaInattiva, "testo": &c.Testo, "testo_tenue": &c.TestoTenue,
		"accento": &c.Accento, "critico": &c.Critico, "manutenzione": &c.Manutenzione,
		"produzione": &c.Produzione, "test": &c.Test,
	}
	cambiato := false
	for k, v := range colori {
		if p, ok := campi[k]; ok && ColoreValido(v) {
			*p = strings.ToLower(v)
			cambiato = cambiato || k == "fondo"
		}
	}
	// un fondo scelto può cambiare lo schema (chiaro/scuro)
	if cambiato {
		t.Schema = ""
		t.Schema = Riconosci(*t)
	}
}

// ColoreValido: "#rrggbb".
func ColoreValido(s string) bool {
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
func mescola(a, b string, f float64) string {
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
func deriva(t *Tema, primario, secondario string, tieni func(string) bool) {
	c := &t.Colori
	metti := func(chiave string, dove *string, valore string) {
		if !tieni(chiave) {
			*dove = valore
		}
	}
	chiaro := Riconosci(*t) == Chiaro
	if ColoreValido(primario) {
		metti("accento", &c.Accento, primario)
		metti("test", &c.Test, primario)
		if chiaro {
			metti("superficie", &c.Superficie, mescola(c.Fondo, "#ffffff", 0.5))
			metti("pannello", &c.Pannello, mescola(c.Fondo, primario, 0.10))
			metti("linea_inattiva", &c.LineaInattiva, mescola(c.Fondo, primario, 0.38))
			metti("testo", &c.Testo, mescola("#050a10", primario, 0.12))
		} else {
			metti("superficie", &c.Superficie, mescola(c.Fondo, primario, 0.03))
			metti("pannello", &c.Pannello, mescola(c.Fondo, primario, 0.15))
			metti("linea_inattiva", &c.LineaInattiva, mescola(mescola(c.Fondo, primario, 0.12), "#8090a0", 0.12))
			metti("testo", &c.Testo, mescola("#ffffff", primario, 0.15))
		}
		metti("testo_tenue", &c.TestoTenue, mescola(c.Testo, c.Fondo, 0.42))
	}
	if ColoreValido(secondario) {
		metti("critico", &c.Critico, secondario)
		metti("produzione", &c.Produzione, secondario)
	}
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

// Salva scrive un tema dell'utente (~/.config/corewm/temi/<nome>.toml) con
// tutti i colori di t già calcolati: il tema non dipende più dalle
// impostazioni colore_primario e colore_secondario. Un tema di serie non si
// sovrascrive (stesso nome).
func Salva(dirUtente, nome, titolo string, t Tema) error {
	if !nomeValido(nome) {
		return i18n.E("temi.nome_non_valido", nome)
	}
	if _, err := diSerie.ReadFile("temi/" + nome + ".toml"); err == nil {
		return i18n.E("temi.nome_di_serie", nome)
	}
	if strings.TrimSpace(titolo) == "" {
		titolo = nome
	}
	t.Nome, t.Titolo, t.Utente = nome, strings.TrimSpace(titolo), false
	if t.Schema == "" {
		t.Schema = Riconosci(t)
	}
	// il gemello resta solo se è un altro tema
	if t.Gemello == nome {
		t.Gemello = ""
	}
	if err := os.MkdirAll(dirUtente, 0o755); err != nil {
		return err
	}
	f, err := os.CreateTemp(dirUtente, "."+nome+".*.toml")
	if err != nil {
		return err
	}
	defer os.Remove(f.Name())
	fmt.Fprintf(f, "# Tema %s — salvato da Core:WM (Guido Cauli <guido.cauli@gmail.com>)\n", t.Titolo)
	fmt.Fprintln(f, "# primario e secondario: da loro si ricavano i colori non scritti qui")
	if err := toml.NewEncoder(f).Encode(t); err != nil {
		f.Close()
		return err
	}
	if err := f.Close(); err != nil {
		return err
	}
	return os.Rename(f.Name(), filepath.Join(dirUtente, nome+".toml"))
}

// Elimina toglie un tema dell'utente; quelli di serie non si toccano.
func Elimina(dirUtente, nome string) error {
	if !nomeValido(nome) {
		return i18n.E("temi.nome_non_valido", nome)
	}
	err := os.Remove(filepath.Join(dirUtente, nome+".toml"))
	if errors.Is(err, fs.ErrNotExist) {
		return i18n.E("temi.non_trovato", nome)
	}
	return err
}

// NomeDa: un nome di file valido da un titolo ("Verde Notte" → "verde-notte").
func NomeDa(titolo string) string {
	var b strings.Builder
	trattino := false
	for _, r := range strings.ToLower(strings.TrimSpace(titolo)) {
		switch {
		case r >= 'a' && r <= 'z' || r >= '0' && r <= '9':
			b.WriteRune(r)
			trattino = false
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
			if !trattino && b.Len() > 0 {
				b.WriteRune('-')
				trattino = true
			}
		}
	}
	n := strings.Trim(b.String(), "-")
	if len(n) > 64 {
		n = n[:64]
	}
	return n
}
