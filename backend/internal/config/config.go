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
	"os/exec"
	"path/filepath"
	"slices"
	"strconv"
	"strings"

	"corewm/internal/compat"
	"corewm/internal/i18n"

	"corewm/internal/keymap"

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
type General struct {
	Terminal    string `toml:"terminal" json:"terminal"`
	Monitor     string `toml:"monitor" json:"monitor"`
	FileManager string `toml:"file_manager" json:"file_manager"`
	Lock        string `toml:"lock" json:"lock"`
	Theme       string `toml:"theme" json:"theme"`
	// Lingua: codice (it, en…); vuoto = dalla variabile LANG.
	Language string `toml:"language" json:"language"`
	// Preferiti: id delle app (nome del file .desktop senza estensione).
	Favorites []string `toml:"favorites" json:"favorites"`
	// TastoAnello apre e chiude l'anello: "Super" (da solo), "Super+Space", "Menu"…
	RingKey string `toml:"ring_key" json:"ring_key"`
	// BloccoDopo: minuti di inattività prima del blocco (0 = mai). Lo usa ION.
	LockAfter int `toml:"lock_after" json:"lock_after"`
	// Fluttuanti: finestre che ION apre sempre fluttuanti, per app_id o
	// titolo, con * e ? (es. "soffice*", "*splash*"). Vedi corewmctl finestre.
	FloatingRules []string `toml:"floating" json:"floating"`
	// Disposizione predefinita degli spazi: "colonne" (come Niri) o "pila"
	// (principale + pila). Mod+T la cambia per lo spazio attivo.
	Layout string `toml:"layout" json:"layout"`
	// Decorazioni: "auto" (le app con la barra propria, come quelle
	// libadwaita, la tengono e ION non aggiunge la barra Next) o "next"
	// (barra Next sempre).
	Decorations string `toml:"decorations" json:"decorations"`
	// Dialogs: "attached" (i dialoghi stanno agganciati alla finestra che li
	// ha aperti) o "free" (al centro dello schermo).
	Dialogs string `toml:"dialogs" json:"dialogs"`
	// Adwaita: i colori del tema passano alle app GTK3/GTK4 (libadwaita).
	Adwaita bool `toml:"adwaita" json:"adwaita"`
	// Scala dei monitor: "auto" (dai DPI dichiarati dal monitor o dalla
	// risoluzione) o un numero (1, 1.25, 1.5, 2…). monitor.toml vince.
	Scale string `toml:"-" json:"scale"`
	// LarghezzaColonne: larghezza delle colonne nuove: "piena" (tutto lo
	// schermo), "auto" (piena da sola, metà con altre) o una frazione/percentuale.
	ColumnWidth string `toml:"-" json:"column_width"`
	// RaggruppaTask: finestre della stessa app in un tassello della barra:
	// "auto" (quando non stanno), "sempre" o "mai".
	GroupTasks string `toml:"group_tasks" json:"group_tasks"`
	// Icone: tema di icone per la shell e per le app (gsettings, GTK3);
	// vuoto = si lascia quello del sistema.
	Icons string `toml:"icons" json:"icons"`
	// IconeApp: "original" = l'icona che il programma installa da sé
	// (hicolor, pixmaps, percorso nel .desktop), quella del tema solo se manca;
	// "theme" = sempre quella del tema di icone.
	AppIcons string `toml:"app_icons" json:"app_icons"`
	// ColorePrimario e ColoreSecondario ("#rrggbb"): i colori principali del
	// tema, qualunque tema sia scelto; il resto della tavolozza si ricava da
	// loro. Vuoti = quelli del tema.
	PrimaryColor   string `toml:"primary_color" json:"primary_color"`
	SecondaryColor string `toml:"secondary_color" json:"secondary_color"`
	// Animazioni delle finestre: "spente", "veloci", "normali", "lente" o ms.
	Animations string `toml:"-" json:"animations"`
	// Barra: componenti della barra in basso, nelle tre zone, e lanciatori.
	Bar Bar `toml:"bar" json:"bar"`
	// Gradiente: intensità del gradiente chiaro-scuro di decorazioni,
	// etichette e pulsanti, in percentuale (0 = spento, 100 = di serie, 200).
	Gradient int `toml:"-" json:"gradient"`
	// GradientePulsanti e GradienteFinestre: lo stesso per i pulsanti (shell
	// e finestre) e per le barre del titolo; -1 = come Gradiente.
	ButtonGradient int `toml:"-" json:"button_gradient"`
	WindowGradient int `toml:"-" json:"window_gradient"`
	// Fessura: distanza tra le finestre in tessera, "tema" o pixel (0…64).
	Gap string `toml:"-" json:"gap"`
	// Margine: distanza delle tessere dai bordi dello schermo, pixel (0…200).
	Margin int `toml:"-" json:"margin"`
	// NoteDir: cartella delle note (vuota = Documenti/Note).
	NotesDir string `toml:"notes_dir" json:"notes_dir"`
	// Tabelle a chiavi libere (vedi tabelle.go).
	Input         map[string]string `toml:"input" json:"input"`
	Workspaces    map[string]string `toml:"workspaces" json:"workspaces"`
	Shortcuts     map[string]string `toml:"shortcuts" json:"shortcuts"`
	SSH           map[string]string `toml:"ssh" json:"ssh"`
	Notifications map[string]string `toml:"notifications" json:"notifications"`
	File          map[string]string `toml:"file" json:"file"`
	Wallpapers    map[string]string `toml:"wallpapers" json:"wallpapers"`
	// Istanze: app aperta in un'altra sessione (console): chiudi | separato | chiedi
	Instances map[string]string `toml:"instances" json:"instances"`
	// ColoriNotifiche: colore del titolo delle notifiche per livello
	// (emerg, alert, crit, err, warning, notice, info, debug): "#rrggbb" o
	// "nessuno"; senza voce valgono quelli di serie (errori rossi, avvisi gialli).
	NotificationColors map[string]string `toml:"notification_colors" json:"notification_colors"`
	// ColoriTema: colori della tavolozza scelti uno per uno ("accento" =
	// "#39ff88"…): vincono sul tema e sui colori primario e secondario.
	ThemeColors map[string]string `toml:"theme_colors" json:"theme_colors"`
	// Regole: app_id (o titolo, con * e ?) → "spazio=3, monitor=DP-1,
	// fluttuante|tessera, larghezza=0.5, massimizzata"
	Rules map[string]string `toml:"rules" json:"rules"`
	// Servizi: controllo degli host, non disturbare, livello minimo delle
	// notifiche, cartella delle registrazioni (vedi ValidaServizio).
	Services map[string]string `toml:"services" json:"services"`
	// Alimentazione: inattività (attenua, spegni_schermo, sospendi in
	// minuti, anche _batteria), batteria e coperchio (vedi ValidaAlimentazione).
	// Le usa ION; i default sono in compositor/src/alimentazione.rs.
	Power map[string]string `toml:"power" json:"power"`
	// Audio: passo del volume (step), volume massimo (max, 100 o 150) e
	// indicatore a schermo (osd) per i tasti multimediali (vedi ValidateAudio).
	Audio map[string]string `toml:"audio" json:"audio"`
	// Accessibilità: lente, filtri colore, cursore, testo, tasti permanenti,
	// lenti e antirimbalzo, avvisi visivi, lettore, tastiera a schermo
	// (vedi ValidateAccessibility). Le legge ION.
	Accessibility map[string]string `toml:"accessibility" json:"accessibility"`
	// Fonts: famiglia e corpo del carattere per zona (vedi FontZones)
	Fonts map[string]string `toml:"fonts" json:"fonts"`
	// Tunnel: NOME = "HOST|L|8006:localhost:8006" (L, R o D|1080)
	Tunnel map[string]string `toml:"tunnel" json:"tunnel"`
	// Snippet: NOME = "comando ricorrente" (dalla ricerca: copia o esegui,
	// anche sull'host della finestra attiva)
	Snippet map[string]string `toml:"snippet" json:"snippet"`
}

// Barra descrive la barra in basso: quali componenti, in che zona e in che
// ordine; i lanciatori sono id di app (.desktop senza estensione).
type Bar struct {
	Left      []string `toml:"left" json:"left"`
	Center    []string `toml:"center" json:"center"`
	Right     []string `toml:"right" json:"right"`
	Launchers []string `toml:"launchers" json:"launchers"`
	// Resources: il blocco di cpu, memoria e dischi su una riga ("row", di
	// serie) o su più righe ("rows").
	Resources string `toml:"resources,omitempty" json:"resources"`
	// Tasks: aspetto delle finestre nella barra: "tiles" (tasselli con il
	// titolo, di serie) o "icons" (icone grandi).
	Tasks string `toml:"tasks,omitempty" json:"tasks"`
	// Drawers: i cassetti dei task (nomi); le finestre ci si trascinano dalla barra.
	Drawers []string `toml:"drawers,omitempty" json:"drawers"`
	// Position: "bottom" (Default) o "top".
	Position string `toml:"position,omitempty" json:"position"`
	// Previews: anteprime delle finestre al passaggio sui task ("" = sì, "off").
	Previews string `toml:"previews,omitempty" json:"previews"`
	// PreviewDelay: dopo quanto compaiono, in ms (0 = 500).
	PreviewDelay int `toml:"preview_delay,omitempty" json:"preview_delay"`
	// RingClick: il clic sull'esagono della barra apre l'anello ("" o "hex")
	// o il menu classico a elenco con sottomenu ("classic").
	RingClick string `toml:"ring_click,omitempty" json:"ring_click"`
	// Subbar: i task raggruppati e, passando sopra un gruppo, una sottobarra
	// con le sue finestre ("on"; "" = no).
	Subbar string `toml:"subbar,omitempty" json:"subbar"`
	// SubbarDelay: dopo quanto si apre, in ms (nil = 80; 0 = subito).
	SubbarDelay *int `toml:"subbar_delay,omitempty" json:"subbar_delay"`
	// AlertWords: parole del titolo che segnalano un task (di serie nessuna).
	AlertWords []string `toml:"alert_words,omitempty" json:"alert_words"`
}

// ComponentiBarra sono i pezzi che si possono mettere nella barra.
var BarComponents = []string{"ring", "workspaces", "launchers", "tray", "task", "alarm", "resources", "keyboard", "audio", "volumes", "network", "clock"}

// BarraPredefinita: la disposizione di serie.
func DefaultBar() Bar {
	return Bar{
		Left:      []string{"ring", "launchers"},
		Center:    []string{"task"},
		Right:     []string{"tray", "alarm", "resources", "keyboard", "audio", "volumes", "network", "clock"},
		Launchers: []string{"foot", "firefox", "corewm-file"},
	}
}

// Normalizza toglie i componenti sconosciuti e i doppioni (vince la prima
// zona, nell'ordine sinistra, centro, destra).
func (b Bar) Normalize() Bar {
	seen := map[string]bool{}
	clean := func(l []string) []string {
		out := []string{}
		for _, c := range l {
			c = strings.ToLower(strings.TrimSpace(c))
			isValid := false
			for _, k := range BarComponents {
				isValid = isValid || k == c
			}
			if isValid && !seen[c] {
				seen[c] = true
				out = append(out, c)
			}
		}
		return out
	}
	launchers := []string{}
	for _, l := range b.Launchers {
		if l = strings.TrimSpace(l); l != "" {
			launchers = append(launchers, l)
		}
	}
	res := ""
	if b.Resources == "rows" {
		res = "rows"
	}
	tasks := ""
	if b.Tasks == "icons" {
		tasks = "icons"
	}
	// cassetti: nomi non vuoti, senza doppioni, al massimo 32 caratteri
	drawers := []string{}
	visti := map[string]bool{}
	for _, d := range b.Drawers {
		d = strings.TrimSpace(d)
		if r := []rune(d); len(r) > 32 {
			d = string(r[:32])
		}
		if d != "" && !visti[strings.ToLower(d)] {
			visti[strings.ToLower(d)] = true
			drawers = append(drawers, d)
		}
	}
	pos := ""
	if b.Position == "top" {
		pos = "top"
	}
	prev := ""
	if b.Previews == "off" {
		prev = "off"
	}
	ritardo := b.PreviewDelay
	if ritardo < 0 {
		ritardo = 0
	} else if ritardo > 3000 {
		ritardo = 3000
	}
	clic := ""
	if b.RingClick == "classic" {
		clic = "classic"
	}
	sotto := ""
	if b.Subbar == "on" {
		sotto = "on"
	}
	attesa := b.SubbarDelay
	if attesa != nil {
		n := min(max(*attesa, 0), 2000)
		attesa = &n
	}
	var parole []string
	for _, p := range b.AlertWords {
		if p = strings.TrimSpace(p); p != "" && !slices.ContainsFunc(parole, func(x string) bool { return strings.EqualFold(x, p) }) {
			parole = append(parole, p)
		}
	}
	return Bar{Subbar: sotto, SubbarDelay: attesa, AlertWords: parole, Left: clean(b.Left), Center: clean(b.Center), Right: clean(b.Right), Launchers: launchers, Resources: res,
		Tasks: tasks, Drawers: drawers, Position: pos, Previews: prev, PreviewDelay: ritardo, RingClick: clic}
}

// DefaultTerminal: foot, o il primo terminale installato se foot manca
// (RHEL 9 e derivate non hanno foot nei repository).
func DefaultTerminal() string {
	for _, t := range []string{"foot", "kitty", "alacritty", "wezterm", "ghostty", "konsole", "ptyxis",
		"gnome-terminal", "xfce4-terminal", "qterminal", "tilix", "xterm"} {
		if _, err := exec.LookPath(t); err == nil {
			return t
		}
	}
	return "foot"
}

// Predefiniti restituisce i valori usati quando corewm.toml manca o è incompleto.
func Defaults() General {
	return General{
		Terminal:       DefaultTerminal(),
		Monitor:        "corewm-monarch",
		FileManager:    "corewm-file",
		Lock:           "corewm",
		Theme:          "next",
		Favorites:      []string{"foot", "firefox", "corewm-file", "corewm-edit", "corewm-calendar", "corewm-zettel", "corewm-view", "corewm-monarch"},
		RingKey:        keymap.Default,
		LockAfter:      10,
		FloatingRules:  []string{},
		Layout:         "columns",
		Decorations:    "auto",
		Dialogs:        "attached",
		Adwaita:        true,
		Scale:          "auto",
		ColumnWidth:    "full",
		GroupTasks:     "auto",
		Bar:            DefaultBar(),
		Icons:          "CoreHack-Neon",
		AppIcons:       "original",
		Animations:     "normal",
		Gap:            "theme",
		Gradient:       100,
		ButtonGradient: -1,
		WindowGradient: -1,
	}
}

// locale è corewm.local.toml: le scelte fatte dalla finestra Impostazioni.
// I puntatori distinguono "non impostato" da "vuoto".
type locale struct {
	Terminal           *string           `toml:"terminal,omitempty"`
	Monitor            *string           `toml:"monitor,omitempty"`
	FileManager        *string           `toml:"file_manager,omitempty"`
	Lock               *string           `toml:"lock,omitempty"`
	Favorites          *[]string         `toml:"favorites,omitempty"`
	RingKey            *string           `toml:"ring_key,omitempty"`
	LockAfter          *int              `toml:"lock_after,omitempty"`
	Layout             *string           `toml:"layout,omitempty"`
	Decorations        *string           `toml:"decorations,omitempty"`
	Dialogs            *string           `toml:"dialogs,omitempty"`
	Adwaita            *bool             `toml:"adwaita,omitempty"`
	Scale              *string           `toml:"scale,omitempty"`
	ColumnWidth        *string           `toml:"column_width,omitempty"`
	GroupTasks         *string           `toml:"group_tasks,omitempty"`
	Bar                *Bar              `toml:"bar,omitempty"`
	Icons              *string           `toml:"icons,omitempty"`
	AppIcons           *string           `toml:"app_icons,omitempty"`
	PrimaryColor       *string           `toml:"primary_color,omitempty"`
	SecondaryColor     *string           `toml:"secondary_color,omitempty"`
	Animations         *string           `toml:"animations,omitempty"`
	Gap                *string           `toml:"gap,omitempty"`
	Gradient           *string           `toml:"gradient,omitempty"`
	ButtonGradient     *string           `toml:"button_gradient,omitempty"`
	WindowGradient     *string           `toml:"window_gradient,omitempty"`
	Margin             *string           `toml:"margin,omitempty"`
	NotesDir           *string           `toml:"notes_dir,omitempty"`
	Input              map[string]string `toml:"input,omitempty"`
	Workspaces         map[string]string `toml:"workspaces,omitempty"`
	Shortcuts          map[string]string `toml:"shortcuts,omitempty"`
	SSH                map[string]string `toml:"ssh,omitempty"`
	Notifications      map[string]string `toml:"notifications,omitempty"`
	File               map[string]string `toml:"file,omitempty"`
	Wallpapers         map[string]string `toml:"wallpapers,omitempty"`
	Instances          map[string]string `toml:"instances,omitempty"`
	NotificationColors map[string]string `toml:"notification_colors,omitempty"`
	ThemeColors        map[string]string `toml:"theme_colors,omitempty"`
	Rules              map[string]string `toml:"rules,omitempty"`
	Services           map[string]string `toml:"services,omitempty"`
	Power              map[string]string `toml:"power,omitempty"`
	Audio              map[string]string `toml:"audio,omitempty"`
	Accessibility      map[string]string `toml:"accessibility,omitempty"`
	Fonts              map[string]string `toml:"fonts,omitempty"`
	Tunnel             map[string]string `toml:"tunnel,omitempty"`
	Snippet            map[string]string `toml:"snippet,omitempty"`
}

// ChiaviModificabili sono le voci che Imposta accetta.
var EditableKeys = []string{"terminal", "monitor", "file_manager", "lock", "favorites", "ring_key", "lock_after", "layout", "decorations", "dialogs", "adwaita", "scale", "column_width", "group_tasks", "primary_color", "secondary_color", "gradient", "button_gradient", "window_gradient", "bar", "bar.left", "bar.center", "bar.right", "bar.launchers", "bar.resources", "bar.tasks", "bar.drawers", "bar.position", "bar.previews", "bar.preview_delay", "bar.ring_click", "bar.subbar", "bar.subbar_delay", "bar.alert_words", "icons", "app_icons", "animations", "gap", "margin", "notes_dir", "input.KEY", "workspaces.KEY", "shortcuts.COMBO", "ssh.KEY", "notifications.NAME", "file.KEY", "wallpapers.MONITOR", "instances.APP", "notification_colors.LEVEL", "theme_colors.COLOR", "rules.APP", "services.KEY", "power.KEY", "audio.KEY", "accessibility.KEY", "fonts.ZONE", "fonts.ZONE_size", "tunnel.NAME", "snippet.NAME"}

// Carica legge corewm.toml e poi corewm.local.toml, che vince; i campi
// assenti prendono i valori predefiniti.
func Load() (General, error) {
	g := Defaults()
	var readOne General
	if _, err := compat.DecodeFile(Path("corewm.toml"), Schema, &readOne); err != nil && !errors.Is(err, fs.ErrNotExist) {
		return g, err
	}
	// i booleani: assente è diverso da false
	var toggles struct {
		Adwaita        *bool `toml:"adwaita"`
		Scale          any   `toml:"scale"`
		ColumnWidth    any   `toml:"column_width"`
		Animations     any   `toml:"animations"`
		Gap            any   `toml:"gap"`
		Gradient       any   `toml:"gradient"`
		ButtonGradient any   `toml:"button_gradient"`
		WindowGradient any   `toml:"window_gradient"`
		Margin         any   `toml:"margin"`
	}
	if _, err := compat.DecodeFile(Path("corewm.toml"), Schema, &toggles); err == nil {
		if toggles.Adwaita != nil {
			g.Adwaita = *toggles.Adwaita
		}
		// numeri o testo: scala = 1.5 e scala = "1.5" valgono uguale
		if v := textOf(toggles.Scale); v != "" {
			g.Scale = v
		}
		if v := textOf(toggles.ColumnWidth); v != "" {
			g.ColumnWidth = v
		}
		if v := textOf(toggles.Animations); v != "" {
			g.Animations = v
		}
		if v := textOf(toggles.Gradient); v != "" {
			if n, err := ValidGradient(v); err == nil {
				g.Gradient = n
			}
		}
		if v := textOf(toggles.ButtonGradient); v != "" {
			if n, err := ValidGradient(v); err == nil {
				g.ButtonGradient = n
			}
		}
		if v := textOf(toggles.WindowGradient); v != "" {
			if n, err := ValidGradient(v); err == nil {
				g.WindowGradient = n
			}
		}
		if v := textOf(toggles.Gap); v != "" {
			g.Gap = v
		}
		if v := textOf(toggles.Margin); v != "" {
			if n, err := ValidMargin(v); err == nil {
				g.Margin = n
			}
		}
	}
	if readOne.Bar.Left != nil {
		g.Bar.Left = readOne.Bar.Left
	}
	if readOne.Bar.Center != nil {
		g.Bar.Center = readOne.Bar.Center
	}
	if readOne.Bar.Right != nil {
		g.Bar.Right = readOne.Bar.Right
	}
	if readOne.Bar.Resources != "" {
		g.Bar.Resources = readOne.Bar.Resources
	}
	if readOne.Bar.Launchers != nil {
		g.Bar.Launchers = readOne.Bar.Launchers
	}
	if readOne.Bar.Tasks != "" {
		g.Bar.Tasks = readOne.Bar.Tasks
	}
	if readOne.Bar.Drawers != nil {
		g.Bar.Drawers = readOne.Bar.Drawers
	}
	if readOne.Bar.Position != "" {
		g.Bar.Position = readOne.Bar.Position
	}
	if readOne.Bar.Previews != "" {
		g.Bar.Previews = readOne.Bar.Previews
	}
	if readOne.Bar.PreviewDelay != 0 {
		g.Bar.PreviewDelay = readOne.Bar.PreviewDelay
	}
	if readOne.Bar.Subbar != "" {
		g.Bar.Subbar = readOne.Bar.Subbar
	}
	if readOne.Bar.SubbarDelay != nil {
		g.Bar.SubbarDelay = readOne.Bar.SubbarDelay
	}
	if readOne.Bar.AlertWords != nil {
		g.Bar.AlertWords = readOne.Bar.AlertWords
	}
	if readOne.Bar.RingClick != "" {
		g.Bar.RingClick = readOne.Bar.RingClick
	}
	if readOne.Icons != "" {
		g.Icons = readOne.Icons
	}
	if readOne.AppIcons != "" {
		g.AppIcons = readOne.AppIcons
	}
	if readOne.PrimaryColor != "" {
		g.PrimaryColor = readOne.PrimaryColor
	}
	if readOne.SecondaryColor != "" {
		g.SecondaryColor = readOne.SecondaryColor
	}
	if readOne.GroupTasks != "" {
		g.GroupTasks = readOne.GroupTasks
	}
	if readOne.Dialogs != "" {
		g.Dialogs = readOne.Dialogs
	}
	if readOne.Decorations != "" {
		g.Decorations = readOne.Decorations
	}
	if readOne.Terminal != "" {
		g.Terminal = readOne.Terminal
	}
	if readOne.Monitor != "" {
		g.Monitor = readOne.Monitor
	}
	if readOne.FileManager != "" {
		g.FileManager = readOne.FileManager
	}
	if readOne.Lock != "" {
		g.Lock = readOne.Lock
	}
	if readOne.Theme != "" {
		g.Theme = readOne.Theme
	}
	g.Language = readOne.Language
	if readOne.Favorites != nil {
		g.Favorites = readOne.Favorites
	}
	if readOne.RingKey != "" {
		g.RingKey = readOne.RingKey
	}
	if readOne.LockAfter != 0 {
		g.LockAfter = readOne.LockAfter
	}
	if readOne.Layout != "" {
		g.Layout = readOne.Layout
	}
	loc, err := readLocal()
	if err != nil {
		return g, err
	}
	mergeTables(&g, readOne, loc)
	if readOne.NotesDir != "" {
		g.NotesDir = readOne.NotesDir
	}
	if loc.NotesDir != nil {
		g.NotesDir = *loc.NotesDir
	}
	if loc.Terminal != nil {
		g.Terminal = *loc.Terminal
	}
	if loc.Monitor != nil {
		g.Monitor = *loc.Monitor
	}
	if loc.FileManager != nil {
		g.FileManager = *loc.FileManager
	}
	if loc.Lock != nil {
		g.Lock = *loc.Lock
	}
	if loc.Favorites != nil {
		g.Favorites = *loc.Favorites
	}
	if loc.RingKey != nil {
		g.RingKey = *loc.RingKey
	}
	if loc.LockAfter != nil {
		g.LockAfter = *loc.LockAfter
	}
	if loc.Layout != nil {
		g.Layout = *loc.Layout
	}
	if loc.Dialogs != nil {
		g.Dialogs = *loc.Dialogs
	}
	if loc.Decorations != nil {
		g.Decorations = *loc.Decorations
	}
	if loc.Bar != nil {
		if loc.Bar.Left != nil {
			g.Bar.Left = loc.Bar.Left
		}
		if loc.Bar.Center != nil {
			g.Bar.Center = loc.Bar.Center
		}
		if loc.Bar.Right != nil {
			g.Bar.Right = loc.Bar.Right
		}
		// la barra locale è una copia intera: vale anche la sua scelta delle righe
		g.Bar.Resources = loc.Bar.Resources
		g.Bar.Tasks = loc.Bar.Tasks
		g.Bar.Position = loc.Bar.Position
		g.Bar.Previews = loc.Bar.Previews
		g.Bar.PreviewDelay = loc.Bar.PreviewDelay
		g.Bar.RingClick = loc.Bar.RingClick
		g.Bar.Subbar = loc.Bar.Subbar
		g.Bar.SubbarDelay = loc.Bar.SubbarDelay
		g.Bar.AlertWords = loc.Bar.AlertWords
		if loc.Bar.Drawers != nil {
			g.Bar.Drawers = loc.Bar.Drawers
		}
		if loc.Bar.Launchers != nil {
			g.Bar.Launchers = loc.Bar.Launchers
		}
	}
	g.Bar = g.Bar.Normalize()
	if loc.GroupTasks != nil {
		g.GroupTasks = *loc.GroupTasks
	}
	if loc.Icons != nil {
		g.Icons = *loc.Icons
	}
	if loc.AppIcons != nil {
		g.AppIcons = *loc.AppIcons
	}
	if g.AppIcons != "theme" {
		g.AppIcons = "original"
	}
	if loc.PrimaryColor != nil {
		g.PrimaryColor = *loc.PrimaryColor
	}
	if loc.SecondaryColor != nil {
		g.SecondaryColor = *loc.SecondaryColor
	}
	if loc.Animations != nil {
		g.Animations = *loc.Animations
	}
	if _, err := ValidAnimations(g.Animations); err != nil {
		g.Animations = "normal"
	}
	if loc.Gradient != nil {
		if n, err := ValidGradient(*loc.Gradient); err == nil {
			g.Gradient = n
		}
	}
	if loc.ButtonGradient != nil {
		if n, err := ValidGradient(*loc.ButtonGradient); err == nil {
			g.ButtonGradient = n
		}
	}
	if loc.WindowGradient != nil {
		if n, err := ValidGradient(*loc.WindowGradient); err == nil {
			g.WindowGradient = n
		}
	}
	if loc.Gap != nil {
		g.Gap = *loc.Gap
	}
	if v, err := ValidGap(g.Gap); err == nil {
		g.Gap = v
	} else {
		g.Gap = "theme"
	}
	if loc.Margin != nil {
		if n, err := ValidMargin(*loc.Margin); err == nil {
			g.Margin = n
		}
	}
	if g.GroupTasks != "auto" && g.GroupTasks != "always" && g.GroupTasks != "never" && g.GroupTasks != "category" &&
		g.GroupTasks != "host" && g.GroupTasks != "environment" {
		g.GroupTasks = "auto"
	}
	if loc.Scale != nil {
		g.Scale = *loc.Scale
	}
	if loc.ColumnWidth != nil {
		g.ColumnWidth = *loc.ColumnWidth
	}
	if _, err := ValidScale(g.Scale); err != nil {
		g.Scale = "auto"
	}
	if _, err := ValidWidth(g.ColumnWidth); err != nil {
		g.ColumnWidth = "full"
	}
	if loc.Adwaita != nil {
		g.Adwaita = *loc.Adwaita
	}
	if g.Dialogs != "attached" && g.Dialogs != "free" {
		g.Dialogs = "attached"
	}
	if g.Decorations != "auto" && g.Decorations != "next" {
		g.Decorations = "auto"
	}
	if g.Layout != "columns" && g.Layout != "stack" {
		g.Layout = "columns"
	}
	if g.LockAfter < 0 {
		g.LockAfter = 0
	}
	// una combinazione sbagliata scritta a mano non deve lasciare senza anello
	if c, err := keymap.Parse(g.RingKey); err == nil {
		g.RingKey = c.String()
	} else {
		g.RingKey = keymap.Default
	}
	if b, err := os.ReadFile(Path("language")); err == nil {
		if c := strings.TrimSpace(string(b)); c != "" {
			g.Language = c
		}
	}
	g.Lock = EffectiveLock(g.Lock)
	return g, nil
}

// EffectiveLock: il programma di blocco da usare. "corewm" (o vuoto) è il
// blocco integrato; un comando il cui programma non è installato (swaylock,
// default delle versioni precedenti, tolto dalle dipendenze) ripiega sul
// blocco integrato invece di lasciare la sessione senza blocco.
func EffectiveLock(lock string) string {
	f := strings.Fields(lock)
	if len(f) == 0 || f[0] == "corewm" {
		return "corewm"
	}
	if _, err := exec.LookPath(f[0]); err != nil {
		return "corewm"
	}
	return lock
}

func readLocal() (locale, error) {
	var l locale
	_, err := compat.DecodeFile(Path("corewm.local.toml"), Schema, &l)
	if err != nil && !errors.Is(err, fs.ErrNotExist) {
		return l, err
	}
	return l, nil
}

// ErrChiave è restituito per una chiave non modificabile.
var ErrKey = errors.New("key")

// Imposta salva una voce in corewm.local.toml. valore vuoto = torna al valore
// di corewm.toml o al predefinito. preferiti è un elenco separato da virgole.
func Set(key, value string, headerLine ...string) error {
	l, err := readLocal()
	if err != nil {
		return err
	}
	value = strings.TrimSpace(value)
	// chiavi e valori delle versioni precedenti (in italiano)
	key, value = Schema.Entry(key, value)
	var s *string
	if value != "" {
		s = &value
	}
	if handled, err := setTable(&l, key, value); handled {
		if err != nil {
			return err
		}
		return writeLocal(l, headerLine...)
	}
	switch key {
	case "notes_dir":
		if s != nil && !strings.HasPrefix(*s, "/") && !strings.HasPrefix(*s, "~/") {
			return i18n.Errorf("notes_dir: an absolute path or one starting with ~/")
		}
		l.NotesDir = s
	case "terminal":
		l.Terminal = s
	case "monitor":
		l.Monitor = s
	case "file_manager":
		l.FileManager = s
	case "lock":
		l.Lock = s
	case "lock_after":
		if s == nil {
			l.LockAfter = nil
			break
		}
		n, err := strconv.Atoi(*s)
		if err != nil || n < 0 || n > 1440 {
			return i18n.Errorf("lock_after: minutes from 0 (never) to 1440, not %q", *s)
		}
		l.LockAfter = &n
	case "layout":
		if s != nil && *s != "columns" && *s != "stack" {
			return i18n.Errorf("layout: columns or stack, not %q", *s)
		}
		l.Layout = s
	case "gap":
		if s != nil {
			v, err := ValidGap(*s)
			if err != nil {
				return err
			}
			s = &v
		}
		l.Gap = s
	case "margin":
		if s != nil {
			n, err := ValidMargin(*s)
			if err != nil {
				return err
			}
			v := strconv.Itoa(n)
			s = &v
		}
		l.Margin = s
	case "animations":
		if s != nil {
			v, err := ValidAnimations(*s)
			if err != nil {
				return err
			}
			s = &v
		}
		l.Animations = s
	case "icons":
		// "sistema" = non toccare il tema di icone del sistema
		if s != nil && strings.ContainsAny(*s, "/\\") {
			return i18n.Errorf("icons: the name of an icon theme, not a path")
		}
		if s != nil && *s == "system" {
			empty := ""
			s = &empty
		}
		l.Icons = s
	case "app_icons":
		if s != nil && *s != "original" && *s != "theme" {
			return i18n.Errorf("app_icons: original or theme, not %q", *s)
		}
		l.AppIcons = s
	case "primary_color", "secondary_color":
		if s != nil {
			v := strings.ToLower(*s)
			if !hexColor(v) {
				return i18n.Errorf("%s: a #rrggbb color, not %q", key, *s)
			}
			s = &v
		}
		if key == "primary_color" {
			l.PrimaryColor = s
		} else {
			l.SecondaryColor = s
		}
	case "gradient", "button_gradient", "window_gradient":
		if s != nil {
			n, err := ValidGradient(*s)
			if err != nil {
				return err
			}
			v := strconv.Itoa(n)
			s = &v
		}
		switch key {
		case "gradient":
			l.Gradient = s
		case "button_gradient":
			l.ButtonGradient = s
		default:
			l.WindowGradient = s
		}
	case "group_tasks":
		if s != nil && *s != "auto" && *s != "always" && *s != "never" && *s != "category" && *s != "host" && *s != "environment" {
			return i18n.Errorf("group_tasks: auto, always, category, host, environment or never, not %q", *s)
		}
		l.GroupTasks = s
	case "scale":
		if s != nil {
			v, err := ValidScale(*s)
			if err != nil {
				return err
			}
			s = &v
		}
		l.Scale = s
	case "column_width":
		if s != nil {
			v, err := ValidWidth(*s)
			if err != nil {
				return err
			}
			s = &v
		}
		l.ColumnWidth = s
	case "dialogs":
		if s != nil && *s != "attached" && *s != "free" {
			return i18n.Errorf("dialogs: attached or free, not %q", *s)
		}
		l.Dialogs = s
	case "decorations":
		if s != nil && *s != "auto" && *s != "next" {
			return i18n.Errorf("decorations: auto or next, not %q", *s)
		}
		l.Decorations = s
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
			return i18n.Errorf("adwaita: true or false, not %q", *s)
		}
		l.Adwaita = &b
	case "ring_key":
		if s != nil {
			c, err := keymap.Parse(*s)
			if err != nil {
				return err
			}
			v := c.String()
			s = &v
		}
		l.RingKey = s
	case "bar":
		// valore vuoto: la barra torna quella di corewm.toml o di serie
		if value != "" {
			return i18n.Errorf("bar: only without a value (reset); for the zones use bar.left, bar.center, bar.right, bar.launchers")
		}
		l.Bar = nil
	case "bar.left", "bar.center", "bar.right", "bar.launchers":
		if l.Bar == nil {
			current, _ := Load()
			b := current.Bar
			l.Bar = &b
		}
		items := []string{}
		for _, p := range strings.Split(value, ",") {
			if p = strings.TrimSpace(p); p != "" {
				items = append(items, p)
			}
		}
		switch key {
		case "bar.left":
			l.Bar.Left = items
		case "bar.center":
			l.Bar.Center = items
		case "bar.right":
			l.Bar.Right = items
		default:
			l.Bar.Launchers = items
		}
		if key != "bar.launchers" {
			// un componente sta in una zona sola: lo si toglie dalle altre
			for _, c := range items {
				for _, z := range []*[]string{&l.Bar.Left, &l.Bar.Center, &l.Bar.Right} {
					if z == zoneOf(l.Bar, key) {
						continue
					}
					*z = remove(*z, c)
				}
			}
		}
		n := l.Bar.Normalize()
		l.Bar = &n
	case "bar.tasks", "bar.drawers", "bar.position", "bar.previews", "bar.preview_delay", "bar.ring_click", "bar.subbar", "bar.subbar_delay", "bar.alert_words":
		if key == "bar.subbar" && value != "" && value != "on" && value != "off" {
			return i18n.Errorf("bar.subbar: on or off")
		}
		var attesa *int
		if key == "bar.subbar_delay" && value != "" {
			n, err := strconv.Atoi(value)
			if err != nil || n < 0 || n > 2000 {
				return i18n.Errorf("bar.subbar_delay: milliseconds from 0 to 2000")
			}
			attesa = &n
		}
		if key == "bar.tasks" && value != "" && value != "tiles" && value != "icons" {
			return i18n.Errorf("bar.tasks: tiles or icons")
		}
		if key == "bar.position" && value != "" && value != "bottom" && value != "top" {
			return i18n.Errorf("bar.position: bottom or top")
		}
		if key == "bar.previews" && value != "" && value != "on" && value != "off" {
			return i18n.Errorf("bar.previews: on or off")
		}
		if key == "bar.ring_click" && value != "" && value != "hex" && value != "classic" {
			return i18n.Errorf("bar.ring_click: hex or classic")
		}
		ritardo := 0
		if key == "bar.preview_delay" && value != "" {
			n, err := strconv.Atoi(value)
			if err != nil || n < 0 || n > 3000 {
				return i18n.Errorf("bar.preview_delay: milliseconds from 0 to 3000")
			}
			ritardo = n
		}
		if l.Bar == nil {
			current, _ := Load()
			b := current.Bar
			l.Bar = &b
		}
		switch key {
		case "bar.position":
			l.Bar.Position = value
		case "bar.previews":
			l.Bar.Previews = value
		case "bar.preview_delay":
			l.Bar.PreviewDelay = ritardo
		case "bar.ring_click":
			l.Bar.RingClick = value
		case "bar.subbar":
			l.Bar.Subbar = value
		case "bar.subbar_delay":
			l.Bar.SubbarDelay = attesa
		case "bar.alert_words":
			l.Bar.AlertWords = strings.Split(value, ",")
		}
		if key == "bar.tasks" {
			l.Bar.Tasks = value
		} else if key == "bar.drawers" {
			l.Bar.Drawers = nil
			for _, p := range strings.Split(value, ",") {
				l.Bar.Drawers = append(l.Bar.Drawers, p)
			}
		}
		n := l.Bar.Normalize()
		l.Bar = &n
	case "bar.resources":
		if value != "" && value != "row" && value != "rows" {
			return i18n.Errorf("bar.resources: row or rows")
		}
		if l.Bar == nil {
			current, _ := Load()
			b := current.Bar
			l.Bar = &b
		}
		l.Bar.Resources = value
		n := l.Bar.Normalize()
		l.Bar = &n
	case "favorites":
		if value == "" {
			l.Favorites = nil
			break
		}
		items := []string{}
		for _, p := range strings.Split(value, ",") {
			if p = strings.TrimSpace(p); p != "" {
				items = append(items, p)
			}
		}
		l.Favorites = &items
	default:
		return ErrKey
	}
	return writeLocal(l, headerLine...)
}

// scriviLocale riscrive corewm.local.toml in modo atomico.
func writeLocal(l locale, headerLine ...string) error {
	if err := os.MkdirAll(Dir(), 0o755); err != nil {
		return err
	}
	tmp, err := os.CreateTemp(Dir(), ".corewm.local.*.toml")
	if err != nil {
		return err
	}
	defer os.Remove(tmp.Name())
	for _, row := range headerLine {
		fmt.Fprintln(tmp, "# "+row)
	}
	if len(headerLine) > 0 {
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
func AppIDWith(term, appID string, argv ...string) []string {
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
func TerminalWith(term, title string, argv ...string) []string {
	switch filepath.Base(term) {
	case "xdg-terminal-exec":
		// terminale predefinito secondo la proposta XDG (xdg-terminal-exec)
		return append([]string{term}, argv...)
	case "foot", "alacritty", "xterm", "st":
		return append([]string{term, "-T", title, "-e"}, argv...)
	case "kitty":
		return append([]string{term, "--title", title}, argv...)
	case "wezterm":
		return append([]string{term, "start", "--"}, argv...)
	case "gnome-terminal", "kgx":
		return append([]string{term, "--title", title, "--"}, argv...)
	case "konsole":
		return append([]string{term, "-p", "tabtitle=" + title, "-e"}, argv...)
	default:
		return append([]string{term, "-e"}, argv...)
	}
}

// testoDi rende testo un valore TOML (numero o stringa).
func textOf(v any) string {
	switch x := v.(type) {
	case string:
		return strings.TrimSpace(x)
	case int64:
		return strconv.FormatInt(x, 10)
	case float64:
		return strconv.FormatFloat(x, 'f', -1, 64)
	}
	return ""
}

func number(v string) (float64, bool) {
	v = strings.ReplaceAll(strings.TrimSpace(v), ",", ".")
	isPercent := strings.HasSuffix(v, "%")
	n, err := strconv.ParseFloat(strings.TrimSpace(strings.TrimSuffix(v, "%")), 64)
	if err != nil {
		return 0, false
	}
	if isPercent {
		n /= 100
	}
	return n, true
}

// ScalaValida normalizza la scala: "auto" o un numero da 0.5 a 4.
func ValidScale(v string) (string, error) {
	v = strings.ToLower(strings.TrimSpace(v))
	if v == "" || v == "auto" {
		return "auto", nil
	}
	n, ok := number(v)
	if ok && n > 10 {
		n /= 100 // 125 = 125%
	}
	if !ok || n < 0.5 || n > 4 {
		return "", i18n.Errorf("scale: auto or a number from 0.5 to 4 (1.25, 150%%), not %q", v)
	}
	return strconv.FormatFloat(n, 'f', -1, 64), nil
}

// LarghezzaValida normalizza larghezza_colonne: piena, auto o una frazione.
func ValidWidth(v string) (string, error) {
	v = strings.ToLower(strings.TrimSpace(v))
	switch v {
	case "", "full", "piena":
		return "full", nil
	case "auto", "automatica":
		return "auto", nil
	}
	n, ok := number(v)
	if !ok || n < 0.1 || n > 1 {
		return "", i18n.Errorf("column_width: full, auto or a fraction from 0.1 to 1 (0.5, 50%%), not %q", v)
	}
	return strconv.FormatFloat(n, 'f', -1, 64), nil
}

func zoneOf(b *Bar, key string) *[]string {
	switch key {
	case "bar.left":
		return &b.Left
	case "bar.center":
		return &b.Center
	case "bar.right":
		return &b.Right
	}
	return nil
}

func remove(l []string, x string) []string {
	out := []string{}
	for _, v := range l {
		if v != x {
			out = append(out, v)
		}
	}
	return out
}

// AnimazioniValide: spente, veloci, normali, lente o una durata in ms (0…2000).
func ValidAnimations(v string) (string, error) {
	v = strings.ToLower(strings.TrimSpace(v))
	switch v {
	case "", "normal", "normali":
		return "normal", nil
	case "off", "fast", "slow":
		return v, nil
	case "spente", "veloci", "lente":
		return map[string]string{"spente": "off", "veloci": "fast", "lente": "slow"}[v], nil
	}
	n, err := strconv.Atoi(strings.TrimSuffix(v, "ms"))
	if err != nil || n < 0 || n > 2000 {
		return "", i18n.Errorf("animations: off, fast, normal, slow or milliseconds (0…2000), not %q", v)
	}
	return strconv.Itoa(n), nil
}

// GradienteValido: percentuale da 0 (spento) a 200; "spento"/"no" = 0.
func ValidGradient(v string) (int, error) {
	t := strings.ToLower(strings.TrimSpace(strings.TrimSuffix(strings.TrimSpace(v), "%")))
	switch t {
	case "off", "spento", "no", "false":
		return 0, nil
	case "", "si", "sì", "on", "true":
		return 100, nil
	}
	n, err := strconv.Atoi(t)
	if err != nil || n < 0 || n > 200 {
		return 0, i18n.Errorf("gradient: percentage from 0 (off) to 200, not %q", v)
	}
	return n, nil
}

// FessuraValida: "tema" (quella del tema) o pixel da 0 a 64.
func ValidGap(v string) (string, error) {
	v = strings.ToLower(strings.TrimSpace(strings.TrimSuffix(strings.TrimSpace(v), "px")))
	if v == "" || v == "theme" || v == "tema" {
		return "theme", nil
	}
	n, err := strconv.Atoi(v)
	if err != nil || n < 0 || n > 64 {
		return "", i18n.Errorf("gap: theme or pixels from 0 to 64, not %q", v)
	}
	return strconv.Itoa(n), nil
}

// MargineValido: pixel da 0 a 200 tra le tessere e i bordi dello schermo.
func ValidMargin(v string) (int, error) {
	t := strings.TrimSpace(strings.TrimSuffix(strings.TrimSpace(v), "px"))
	if t == "" {
		return 0, nil
	}
	n, err := strconv.Atoi(t)
	if err != nil || n < 0 || n > 200 {
		return 0, i18n.Errorf("margin: pixels from 0 to 200, not %q", v)
	}
	return n, nil
}

// coloreEsadecimale: "#rrggbb".
func hexColor(s string) bool {
	if len(s) != 7 || s[0] != '#' {
		return false
	}
	for _, r := range s[1:] {
		if !strings.ContainsRune("0123456789abcdef", r) {
			return false
		}
	}
	return true
}
