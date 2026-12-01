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
}

// Predefiniti restituisce i valori usati quando corewm.toml manca o è incompleto.
func Predefiniti() Generale {
	return Generale{
		Terminale:   "foot",
		Monitor:     "btop",
		FileManager: "thunar",
		Blocco:      "swaylock",
		Tema:        "next",
		Preferiti:   []string{"foot", "firefox", "thunar", "org.gnome.TextEditor"},
		TastoAnello: tasti.Predefinito,
	}
}

// locale è corewm.local.toml: le scelte fatte dalla finestra Impostazioni.
// I puntatori distinguono "non impostato" da "vuoto".
type locale struct {
	Terminale   *string   `toml:"terminale,omitempty"`
	Monitor     *string   `toml:"monitor,omitempty"`
	FileManager *string   `toml:"file_manager,omitempty"`
	Blocco      *string   `toml:"blocco,omitempty"`
	Preferiti   *[]string `toml:"preferiti,omitempty"`
	TastoAnello *string   `toml:"tasto_anello,omitempty"`
}

// ChiaviModificabili sono le voci che Imposta accetta.
var ChiaviModificabili = []string{"terminale", "monitor", "file_manager", "blocco", "preferiti", "tasto_anello"}

// Carica legge corewm.toml e poi corewm.local.toml, che vince; i campi
// assenti prendono i valori predefiniti.
func Carica() (Generale, error) {
	g := Predefiniti()
	var letto Generale
	if _, err := toml.DecodeFile(Path("corewm.toml"), &letto); err != nil && !errors.Is(err, fs.ErrNotExist) {
		return g, err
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
