// Package config: percorsi e impostazioni generali di Core:WM.
//
// Core:WM — Guido Cauli <guido.cauli@gmail.com>
// Licenza GPL-3.0
package config

import (
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"strconv"
	"strings"

	"corewm/internal/tasti"

	"github.com/BurntSushi/toml"
)

// Dir restituisce la cartella di configurazione di Core:WM.
// Ordine: $COREWM_CONFIG, $XDG_CONFIG_HOME/corewm, ~/.config/corewm.
func Dir() string {
	if d := os.Getenv("COREWM_CONFIG"); d != "" {
		return d
	}
	if x := os.Getenv("XDG_CONFIG_HOME"); x != "" {
		return filepath.Join(x, "corewm")
	}
	home, _ := os.UserHomeDir()
	return filepath.Join(home, ".config", "corewm")
}

// Path unisce un nome di file alla cartella di configurazione.
func Path(name string) string { return filepath.Join(Dir(), name) }

// Generale è il contenuto di corewm.toml.
type Generale struct {
	Terminale   string `toml:"terminale" json:"terminale"`
	Monitor     string `toml:"monitor" json:"monitor"`
	FileManager string `toml:"file_manager" json:"file_manager"`
	Blocco      string `toml:"blocco" json:"blocco"`
	Tema        string `toml:"tema" json:"tema"`
	// Lingua: codice (it, en…); vuoto = dalla variabile LANG.
	Lingua string `toml:"lingua" json:"lingua"`
	// Preferiti: id delle app (nome del file .desktop senza estensione).
	Preferiti []string `toml:"preferiti" json:"preferiti"`
	// TastoAnello apre e chiude l'anello: "Super" (da solo), "Super+Space", "Menu"…
	TastoAnello string `toml:"tasto_anello" json:"tasto_anello"`
	// BloccoDopo: minuti di inattività prima del blocco (0 = mai). Lo usa ION.
	BloccoDopo int `toml:"blocco_dopo" json:"blocco_dopo"`
	// Fluttuanti: finestre che ION apre sempre fluttuanti, per app_id o
	// titolo, con * e ? (es. "soffice*", "*splash*"). Vedi corewmctl finestre.
	Fluttuanti []string `toml:"fluttuanti" json:"fluttuanti"`
	// Disposizione predefinita degli spazi: "colonne" (come Niri) o "pila"
	// (principale + pila). Mod+T la cambia per lo spazio attivo.
	Disposizione string `toml:"disposizione" json:"disposizione"`
	// Decorazioni: "auto" (le app con la barra propria, come quelle
	// libadwaita, la tengono e ION non aggiunge la barra Next) o "next"
	// (barra Next sempre).
	Decorazioni string `toml:"decorazioni" json:"decorazioni"`
	// Adwaita: i colori del tema passano alle app GTK3/GTK4 (libadwaita).
	Adwaita bool `toml:"adwaita" json:"adwaita"`
}

// Predefiniti restituisce i valori usati quando corewm.toml manca o è incompleto.
func Predefiniti() Generale {
	return Generale{
		Terminale:    "foot",
		Monitor:      "btop",
		FileManager:  "thunar",
		Blocco:       "swaylock",
		Tema:         "next",
		Preferiti:    []string{"foot", "firefox", "thunar", "org.gnome.TextEditor"},
		TastoAnello:  tasti.Predefinito,
		BloccoDopo:   10,
		Fluttuanti:   []string{},
		Disposizione: "colonne",
		Decorazioni:  "auto",
		Adwaita:      true,
	}
}

// locale è corewm.local.toml: le scelte fatte dalla finestra Impostazioni.
// I puntatori distinguono "non impostato" da "vuoto".
type locale struct {
	Terminale    *string   `toml:"terminale,omitempty"`
	Monitor      *string   `toml:"monitor,omitempty"`
	FileManager  *string   `toml:"file_manager,omitempty"`
	Blocco       *string   `toml:"blocco,omitempty"`
	Preferiti    *[]string `toml:"preferiti,omitempty"`
	TastoAnello  *string   `toml:"tasto_anello,omitempty"`
	BloccoDopo   *int      `toml:"blocco_dopo,omitempty"`
	Disposizione *string   `toml:"disposizione,omitempty"`
	Decorazioni  *string   `toml:"decorazioni,omitempty"`
	Adwaita      *bool     `toml:"adwaita,omitempty"`
}

// ChiaviModificabili sono le voci che Imposta accetta.
var ChiaviModificabili = []string{"terminale", "monitor", "file_manager", "blocco", "preferiti", "tasto_anello", "blocco_dopo", "disposizione", "decorazioni", "adwaita"}

// Carica legge corewm.toml e poi corewm.local.toml, che vince; i campi
// assenti prendono i valori predefiniti.
func Carica() (Generale, error) {
	g := Predefiniti()
	var letto Generale
	if _, err := toml.DecodeFile(Path("corewm.toml"), &letto); err != nil && !errors.Is(err, fs.ErrNotExist) {
		return g, err
	}
	// i booleani: assente è diverso da false
	var interruttori struct {
		Adwaita *bool `toml:"adwaita"`
	}
	if _, err := toml.DecodeFile(Path("corewm.toml"), &interruttori); err == nil && interruttori.Adwaita != nil {
		g.Adwaita = *interruttori.Adwaita
	}
	if letto.Decorazioni != "" {
		g.Decorazioni = letto.Decorazioni
	}
	if letto.Terminale != "" {
		g.Terminale = letto.Terminale
	}
	if letto.Monitor != "" {
		g.Monitor = letto.Monitor
	}
	if letto.FileManager != "" {
		g.FileManager = letto.FileManager
	}
	if letto.Blocco != "" {
		g.Blocco = letto.Blocco
	}
	if letto.Tema != "" {
		g.Tema = letto.Tema
	}
	g.Lingua = letto.Lingua
	if letto.Preferiti != nil {
		g.Preferiti = letto.Preferiti
	}
	if letto.TastoAnello != "" {
		g.TastoAnello = letto.TastoAnello
	}
	if letto.BloccoDopo != 0 {
		g.BloccoDopo = letto.BloccoDopo
	}
	if letto.Disposizione != "" {
		g.Disposizione = letto.Disposizione
	}
	loc, err := leggiLocale()
	if err != nil {
		return g, err
	}
	if loc.Terminale != nil {
		g.Terminale = *loc.Terminale
	}
	if loc.Monitor != nil {
		g.Monitor = *loc.Monitor
	}
	if loc.FileManager != nil {
		g.FileManager = *loc.FileManager
	}
	if loc.Blocco != nil {
		g.Blocco = *loc.Blocco
	}
	if loc.Preferiti != nil {
		g.Preferiti = *loc.Preferiti
	}
	if loc.TastoAnello != nil {
		g.TastoAnello = *loc.TastoAnello
	}
	if loc.BloccoDopo != nil {
		g.BloccoDopo = *loc.BloccoDopo
	}
	if loc.Disposizione != nil {
		g.Disposizione = *loc.Disposizione
	}
	if loc.Decorazioni != nil {
		g.Decorazioni = *loc.Decorazioni
	}
	if loc.Adwaita != nil {
		g.Adwaita = *loc.Adwaita
	}
	if g.Decorazioni != "auto" && g.Decorazioni != "next" {
		g.Decorazioni = "auto"
	}
	if g.Disposizione != "colonne" && g.Disposizione != "pila" {
		g.Disposizione = "colonne"
	}
	if g.BloccoDopo < 0 {
		g.BloccoDopo = 0
	}
	// una combinazione sbagliata scritta a mano non deve lasciare senza anello
	if c, err := tasti.Analizza(g.TastoAnello); err == nil {
		g.TastoAnello = c.String()
	} else {
		g.TastoAnello = tasti.Predefinito
	}
	if b, err := os.ReadFile(Path("lingua")); err == nil {
		if c := strings.TrimSpace(string(b)); c != "" {
			g.Lingua = c
		}
	}
	return g, nil
}

func leggiLocale() (locale, error) {
	var l locale
	_, err := toml.DecodeFile(Path("corewm.local.toml"), &l)
	if err != nil && !errors.Is(err, fs.ErrNotExist) {
		return l, err
	}
	return l, nil
}

// ErrChiave è restituito per una chiave non modificabile.
var ErrChiave = errors.New("chiave")

// Imposta salva una voce in corewm.local.toml. valore vuoto = torna al valore
// di corewm.toml o al predefinito. preferiti è un elenco separato da virgole.
func Imposta(chiave, valore string, intestazione ...string) error {
	l, err := leggiLocale()
	if err != nil {
		return err
	}
	valore = strings.TrimSpace(valore)
	var s *string
	if valore != "" {
		s = &valore
	}
	switch chiave {
	case "terminale":
		l.Terminale = s
	case "monitor":
		l.Monitor = s
	case "file_manager":
		l.FileManager = s
	case "blocco":
		l.Blocco = s
	case "blocco_dopo":
		if s == nil {
			l.BloccoDopo = nil
			break
		}
		n, err := strconv.Atoi(*s)
		if err != nil || n < 0 || n > 1440 {
			return fmt.Errorf("blocco_dopo: minuti da 0 (mai) a 1440, non %q", *s)
		}
		l.BloccoDopo = &n
	case "disposizione":
		if s != nil && *s != "colonne" && *s != "pila" {
			return fmt.Errorf("disposizione: colonne o pila, non %q", *s)
		}
		l.Disposizione = s
	case "decorazioni":
		if s != nil && *s != "auto" && *s != "next" {
			return fmt.Errorf("decorazioni: auto o next, non %q", *s)
		}
		l.Decorazioni = s
	case "adwaita":
		if s == nil {
			l.Adwaita = nil
			break
		}
		b, err := strconv.ParseBool(*s)
		if err != nil {
			switch strings.ToLower(*s) {
			case "si", "sì", "on", "yes":
				b, err = true, nil
			case "no", "off":
				b, err = false, nil
			}
		}
		if err != nil {
			return fmt.Errorf("adwaita: true o false, non %q", *s)
		}
		l.Adwaita = &b
	case "tasto_anello":
		if s != nil {
			c, err := tasti.Analizza(*s)
			if err != nil {
				return err
			}
			v := c.String()
			s = &v
		}
		l.TastoAnello = s
	case "preferiti":
		if valore == "" {
			l.Preferiti = nil
			break
		}
		elenco := []string{}
		for _, p := range strings.Split(valore, ",") {
			if p = strings.TrimSpace(p); p != "" {
				elenco = append(elenco, p)
			}
		}
		l.Preferiti = &elenco
	default:
		return ErrChiave
	}
	if err := os.MkdirAll(Dir(), 0o755); err != nil {
		return err
	}
	tmp, err := os.CreateTemp(Dir(), ".corewm.local.*.toml")
	if err != nil {
		return err
	}
	defer os.Remove(tmp.Name())
	for _, riga := range intestazione {
		fmt.Fprintln(tmp, "# "+riga)
	}
	if len(intestazione) > 0 {
		fmt.Fprintln(tmp)
	}
	if err := toml.NewEncoder(tmp).Encode(l); err != nil {
		tmp.Close()
		return err
	}
	if err := tmp.Close(); err != nil {
		return err
	}
	return os.Rename(tmp.Name(), Path("corewm.local.toml"))
}

// AppIDCon costruisce la riga di comando per aprire il terminale con un
// app_id (classe Wayland) dato, usato per il terminale rapido.
func AppIDCon(term, appID string, argv ...string) []string {
	var out []string
	switch filepath.Base(term) {
	case "foot":
		out = []string{term, "--app-id", appID}
	case "alacritty", "kitty":
		out = []string{term, "--class", appID}
	case "wezterm":
		out = []string{term, "start", "--class", appID}
	default:
		out = []string{term}
	}
	if len(argv) > 0 {
		out = append(out, "-e")
		out = append(out, argv...)
	}
	return out
}

// TerminaleCon costruisce la riga di comando per aprire un terminale con un
// titolo dato che esegue argv. Il titolo serve al compositore per riconoscere
// l'host (formato utente@host).
func TerminaleCon(term, titolo string, argv ...string) []string {
	switch filepath.Base(term) {
	case "xdg-terminal-exec":
		// terminale predefinito secondo la proposta XDG (xdg-terminal-exec)
		return append([]string{term}, argv...)
	case "foot", "alacritty", "xterm", "st":
		return append([]string{term, "-T", titolo, "-e"}, argv...)
	case "kitty":
		return append([]string{term, "--title", titolo}, argv...)
	case "wezterm":
		return append([]string{term, "start", "--"}, argv...)
	case "gnome-terminal", "kgx":
		return append([]string{term, "--title", titolo, "--"}, argv...)
	case "konsole":
		return append([]string{term, "-p", "tabtitle=" + titolo, "-e"}, argv...)
	default:
		return append([]string{term, "-e"}, argv...)
	}
}
