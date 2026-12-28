// tabelle.go — Guido Cauli <guido.cauli@gmail.com>
//
// Tabelle di corewm.toml con chiavi libere: [input], [spazi], [scorciatoie],
// [ssh] e [notifiche]. Si cambiano con config-set SEZIONE.CHIAVE VALORE;
// senza valore la chiave torna a quella di corewm.toml (o sparisce).

package config

import (
	"fmt"
	"regexp"
	"slices"
	"strconv"
	"strings"

	"corewm/internal/compat"
	"corewm/internal/i18n"
	"corewm/internal/sfondi"

	"corewm/internal/keymap"
	"corewm/internal/tunnel"
)

// Tabelle sono i nomi delle sezioni a chiavi libere.
var Tables = []string{"input", "workspaces", "shortcuts", "ssh", "notifications", "file", "wallpapers", "instances", "notification_colors", "theme_colors", "rules", "services", "power", "audio", "accessibility", "fonts", "tunnel", "snippet"}

// LivelliNotifiche sono i livelli (come le priorità di syslog) a cui si può
// dare un colore del titolo.
var NotificationLevels = []string{"emerg", "alert", "crit", "err", "warning", "notice", "info", "debug"}

// ChiaviFile: opzioni di Core:File (il file manager) con i valori ammessi.
var FileKeys = map[string][]string{
	"view":            {"list", "icons", "compact", "columns"},
	"icons":           {"16", "24", "32", "48", "64", "96", "128"},
	"hidden":          {"true", "false"},
	"order":           {"name", "size", "date", "created", "type"},
	"descending":      {"true", "false"},
	"folders_first":   {"true", "false"},
	"dual":            {"true", "false"},
	"preview":         {"true", "false"},
	"thumbnails":      {"true", "false"},
	"click":           {"double", "single"},
	"confirm":         {"true", "false"},
	"trash":           {"true", "false"},
	"date":            {"relative", "full_date", "iso"},
	"sizes":           {"readable", "byte"},
	"col_size":        {"true", "false"},
	"col_date":        {"true", "false"},
	"col_permissions": {"true", "false"},
	"col_owner":       {"true", "false"},
	"col_type":        {"true", "false"},
	"sidebar":         {"true", "false"},
	// ogni finestra in un processo suo invece che nel Core:File già avviato
	"separate_process": {"true", "false"},
}

// ChiaviInput sono le voci di [input] con il loro tipo.
var InputKeys = map[string]string{
	"keyboard_layout":         "text",     // it, us, "it,us"
	"keyboard_variant":        "text",     // nodeadkeys…
	"keyboard_options":        "text",     // caps:escape,grp:alt_shift_toggle
	"keyboard_model":          "text",     // pc105
	"keyboard_delay":          "100-1000", // ms prima della ripetizione
	"keyboard_rate":           "5-100",    // ripetizioni al secondo
	"num_lock":                "bool",     // tastierino numerico acceso all'avvio
	"mouse_speed":             "speed",    // -1…1
	"mouse_profile":           "profile",  // adattivo | piatto
	"mouse_left_handed":       "bool",
	"mouse_natural":           "bool",
	"touchpad_speed":          "speed",
	"touchpad_profile":        "profile",
	"touchpad_tap":            "bool",
	"touchpad_natural":        "bool",
	"touchpad_dwt":            "bool",  // disattivo mentre si scrive
	"touchpad_off_with_mouse": "bool",  // spento con un mouse esterno collegato
	"touchpad_click":          "click", // aree | dita
	"touchpad_drag":           "bool",  // tocca e trascina
	"touchpad_gestures":       "bool",  // gesture a tre e quattro dita
	"touchpad_left_handed":    "bool",
	"touchpad_scroll":         "scroll", // dita | bordo
}

// AzioniScorciatoie: le azioni di ION a cui si può legare una combinazione
// (valore "action:NOME"); "-" toglie una scorciatoia di serie.
var ShortcutActions = []string{
	"terminal", "close", "float", "fullscreen", "maximize", "exit", "ring", "launcher",
	"expose", "expose-select", "expose-close", "nest", "scratch", "restart-shell", "reload", "release", "group", "clear-group",
	"width", "full-column", "center", "stack", "extract", "layout", "minimize",
	"focus-left", "focus-right", "focus-up", "focus-down",
	"move-left", "move-right", "move-up", "move-down",
	"widen", "narrow", "taller", "shorter",
	"workspace-1", "workspace-2", "workspace-3", "workspace-4", "workspace-5", "workspace-6", "workspace-7",
	"send-1", "send-2", "send-3", "send-4", "send-5", "send-6", "send-7",
	"task-1", "task-2", "task-3", "task-4", "task-5", "task-6", "task-7", "task-8", "task-9",
	"notifications", "clipboard", "host", "notes", "lock",
	"search", "keyboard-layout", "volume-up", "volume-down", "mute", "mic-mute", "mixer",
	"play-pause", "media-next", "media-previous", "media-stop",
	"brightness-up", "brightness-down", "kbd-brightness-up", "kbd-brightness-down",
	"display-mode", "airplane", "bluetooth", "screenshot", "screenshot-screen", "screenshot-window", "screen-record",
	"zoom-in", "zoom-out", "zoom-reset", "color-filter", "screen-reader", "on-screen-keyboard",
}

var freeName = regexp.MustCompile(`^[A-Za-z0-9][A-Za-z0-9_.-]{0,40}$`)
var colorHex = regexp.MustCompile(`^#[0-9A-Fa-f]{6}$`)

func truth(v string) (string, error) {
	switch strings.ToLower(v) {
	case "1", "true", "si", "sì", "on", "yes", "vero":
		return "true", nil
	case "0", "false", "no", "off", "falso":
		return "false", nil
	}
	return "", i18n.Errorf("yes or no required (true/false), not %q", v)
}

func interval(v string, min, max int) (string, error) {
	n, err := strconv.Atoi(strings.TrimSpace(v))
	if err != nil || n < min || n > max {
		return "", i18n.Errorf("a number from %d to %d required, not %q", min, max, v)
	}
	return strconv.Itoa(n), nil
}

// ValidaTabella controlla (e normalizza) una voce di una tabella.
func ValidateTable(table, key, value string) (string, string, error) {
	if p, v := Schema.Entry(table+"."+key, value); strings.Count(p, ".") >= 1 {
		table, key, _ = strings.Cut(p, ".")
		value = v
	}
	switch table {
	case "input":
		kind, ok := InputKeys[key]
		if !ok {
			return "", "", i18n.Errorf("input: unknown key %q", key)
		}
		switch kind {
		case "bool":
			v, err := truth(value)
			return key, v, err
		case "speed":
			f, err := strconv.ParseFloat(value, 64)
			if err != nil || f < -1 || f > 1 {
				return "", "", i18n.Errorf("%s: a number from -1 to 1, not %q", key, value)
			}
			return key, strconv.FormatFloat(f, 'f', -1, 64), nil
		case "profile":
			if value != "adaptive" && value != "flat" {
				return "", "", i18n.Errorf("%s: adaptive or flat", key)
			}
		case "click":
			if value != "areas" && value != "fingers" {
				return "", "", i18n.Errorf("%s: areas or fingers", key)
			}
		case "scroll":
			if value != "fingers" && value != "edge" {
				return "", "", i18n.Errorf("%s: fingers or edge", key)
			}
		case "text":
			if strings.ContainsAny(value, "\n\"'`$;") {
				return "", "", i18n.Errorf("%s: invalid value", key)
			}
		default:
			var a, b int
			fmt.Sscanf(kind, "%d-%d", &a, &b)
			v, err := interval(value, a, b)
			return key, v, err
		}
		return key, value, nil
	case "workspaces":
		if key == "monitor" {
			if value != "rows" && value != "separate" {
				return "", "", i18n.Errorf("workspaces.monitor: rows or separate")
			}
			return key, value, nil
		}
		if key == "middle_click" {
			switch value {
			case "always", "background", "super", "off":
				return key, value, nil
			}
			return "", "", i18n.Errorf("workspaces.middle_click: always, background, super or off")
		}
		n, field, ok := strings.Cut(key, ".")
		if !ok || len(n) != 1 || n < "1" || n > "7" {
			return "", "", i18n.Errorf("workspaces: keys N.name, N.layout, N.monitor (N from 1 to 7), monitor or middle_click")
		}
		switch field {
		case "name":
			if len([]rune(value)) > 24 || strings.ContainsAny(value, "\n\"") {
				return "", "", i18n.Errorf("workspaces.%s: a short name (24 characters)", key)
			}
		case "layout":
			if value != "columns" && value != "stack" {
				return "", "", i18n.Errorf("workspaces.%s: columns or stack", key)
			}
		case "monitor":
			if strings.ContainsAny(value, " \n\"") {
				return "", "", i18n.Errorf("workspaces.%s: the name of a monitor (DP-1, HDMI-A-1…)", key)
			}
		default:
			return "", "", i18n.Errorf("workspaces: unknown field %q", field)
		}
		return key, value, nil
	case "shortcuts":
		c, err := keymap.Parse(key)
		if err != nil {
			return "", "", err
		}
		if c.Key == "" {
			return "", "", i18n.Errorf("shortcuts: a key besides the modifiers is required (%s)", key)
		}
		if strings.HasPrefix(value, "action:") {
			a := strings.TrimPrefix(value, "action:")
			ok := false
			for _, x := range ShortcutActions {
				ok = ok || x == a
			}
			if !ok {
				return "", "", i18n.Errorf("shortcuts: unknown action %q", a)
			}
		}
		return c.String(), value, nil
	case "ssh":
		switch key {
		case "user", "key", "jump", "options":
			if strings.ContainsAny(value, "\n\"") {
				return "", "", i18n.Errorf("ssh.%s: invalid value", key)
			}
		case "port":
			v, err := interval(value, 1, 65535)
			return key, v, err
		case "keepalive":
			v, err := interval(value, 0, 3600)
			return key, v, err
		case "forward_agent", "agent", "multiplex":
			v, err := truth(value)
			return key, v, err
		default:
			return "", "", i18n.Errorf("ssh: keys user, port, key, jump, keepalive, forward_agent, agent, multiplex, options")
		}
		return key, value, nil
	case "file":
		switch key {
		case "font":
			// famiglia del carattere di elenchi e percorsi (vuoto = quello del tema)
			if strings.ContainsAny(value, "\n\"") || len(value) > 100 {
				return "", "", i18n.Errorf("file.font: a font family name")
			}
			return key, strings.TrimSpace(value), nil
		case "font_size":
			v, err := strconv.Atoi(strings.TrimSpace(strings.TrimSuffix(value, "px")))
			if err != nil || v < 8 || v > 32 {
				return "", "", i18n.Errorf("file.font_size: from 8 to 32 (px)")
			}
			return key, strconv.Itoa(v), nil
		case "preview_width":
			v, err := strconv.Atoi(strings.TrimSpace(strings.TrimSuffix(value, "px")))
			if err != nil || v < 160 || v > 2000 {
				return "", "", i18n.Errorf("file.preview_width: from 160 to 2000 (px)")
			}
			return key, strconv.Itoa(v), nil
		}
		allowed, ok := FileKeys[key]
		if !ok {
			return "", "", i18n.Errorf("file: unknown key %q", key)
		}
		if len(allowed) == 2 && allowed[0] == "true" {
			v, err := truth(value)
			return key, v, err
		}
		for _, a := range allowed {
			if a == value {
				return key, value, nil
			}
		}
		return "", "", fmt.Errorf("file.%s: %s", key, strings.Join(allowed, ", "))
	case "instances":
		if !freeName.MatchString(key) {
			return "", "", i18n.Errorf("instances: the app id (firefox, org.mozilla.firefox…)")
		}
		switch value {
		case "close", "separate", "ask":
			return key, value, nil
		}
		return "", "", i18n.Errorf("instances.%s: close, separate or ask", key)
	case "snippet":
		if !freeName.MatchString(key) {
			return "", "", i18n.Errorf("snippet: name with letters, digits, . _ -")
		}
		if strings.TrimSpace(value) == "" || strings.ContainsAny(value, "\n\r") {
			return "", "", i18n.Errorf("snippet.%s: a one-line command", key)
		}
		return key, value, nil
	case "tunnel":
		if err := ValidateTunnel(key, value); err != nil {
			return "", "", fmt.Errorf("tunnel.%s: %v", key, err)
		}
		return key, value, nil
	case "services":
		if err := ValidateService(key, value); err != nil {
			return "", "", err
		}
		return key, value, nil
	case "power":
		if err := ValidatePower(key, value); err != nil {
			return "", "", err
		}
		return key, value, nil
	case "audio":
		if err := ValidateAudio(key, value); err != nil {
			return "", "", err
		}
		return key, value, nil
	case "accessibility":
		if err := ValidateAccessibility(key, value); err != nil {
			return "", "", err
		}
		return key, strings.TrimSpace(value), nil
	case "fonts":
		v, err := ValidateFonts(key, value)
		if err != nil {
			return "", "", err
		}
		return key, v, nil
	case "rules":
		if key == "" || strings.ContainsAny(key, " \n\"=") {
			return "", "", i18n.Errorf("rules: the app id or the title (with * and ?)")
		}
		if err := ValidateRule(value); err != nil {
			return "", "", i18n.Errorf("rules.%s: %v", key, err)
		}
		return key, value, nil
	case "theme_colors":
		// un colore della tavolozza del tema, sopra il tema scelto
		ok := false
		for _, c := range PaletteColors {
			ok = ok || c == key
		}
		if !ok {
			return "", "", i18n.Errorf("theme_colors: a palette color (%s)", strings.Join(PaletteColors, ", "))
		}
		v := strings.ToLower(value)
		if !colorHex.MatchString(v) {
			return "", "", i18n.Errorf("theme_colors.%s: #rrggbb", key)
		}
		return key, v, nil
	case "notification_colors":
		ok := false
		for _, l := range NotificationLevels {
			ok = ok || l == key
		}
		if !ok {
			return "", "", i18n.Errorf("notification_colors: a level (%s)", strings.Join(NotificationLevels, ", "))
		}
		if value != "none" && !colorHex.MatchString(value) {
			return "", "", i18n.Errorf("notification_colors.%s: #rrggbb or none", key)
		}
		return key, value, nil
	case "wallpapers":
		if key != "tutti" && (strings.ContainsAny(key, " \n\"") || key == "") {
			return "", "", i18n.Errorf("wallpapers: all or the name of a monitor (DP-1, HDMI-A-1…)")
		}
		if err := ValidateWallpaper(value); err != nil {
			return "", "", err
		}
		return key, value, nil
	case "notifications":
		if !freeName.MatchString(key) {
			return "", "", i18n.Errorf("notifications: the source name (letters, digits, - _ .)")
		}
		if err := ValidateSource(value); err != nil {
			return "", "", err
		}
		return key, value, nil
	}
	return "", "", ErrKey
}

// Fonte è una fonte di notifiche oltre al servizio D-Bus. Il valore in
// [notifiche] è "tipo|parametro|parametro…":
//
//	journal|err[|unità]             righe del journal fino a quella priorità
//	comando|SECONDI|comando         ogni riga nuova dell'uscita è una notifica
//	file|PERCORSO[|espressione]     righe nuove del file (che corrispondono)
//	ntfy|URL                        argomento ntfy (https://ntfy.sh/argomento)
type Source struct {
	Name   string
	Kind   string
	Params []string
}

// ValidaFonte controlla la descrizione di una fonte.
func ValidateSource(v string) error {
	p := strings.Split(v, "|")
	switch p[0] {
	case "journal":
		if len(p) < 2 || len(p) > 3 {
			return i18n.Errorf("journal|PRIORITY[|UNIT] (priority: emerg, alert, crit, err, warning, notice, info)")
		}
		switch p[1] {
		case "emerg", "alert", "crit", "err", "warning", "notice", "info", "0", "1", "2", "3", "4", "5", "6":
		default:
			return i18n.Errorf("journal: unknown priority %q", p[1])
		}
	case "command":
		if len(p) < 3 {
			return i18n.Errorf("command|SECONDS|COMMAND")
		}
		if _, err := interval(p[1], 5, 86400); err != nil {
			return i18n.Errorf("command: seconds from 5 to 86400")
		}
		if strings.TrimSpace(strings.Join(p[2:], "|")) == "" {
			return i18n.Errorf("command: command missing")
		}
	case "file":
		if len(p) < 2 || !strings.HasPrefix(p[1], "/") && !strings.HasPrefix(p[1], "~/") {
			return i18n.Errorf("file|PATH[|REGEX]: an absolute path")
		}
		if len(p) > 2 && p[2] != "" {
			if _, err := regexp.Compile(strings.Join(p[2:], "|")); err != nil {
				return i18n.Errorf("file: invalid regular expression: %v", err)
			}
		}
	case "ntfy":
		if len(p) != 2 || !(strings.HasPrefix(p[1], "https://") || strings.HasPrefix(p[1], "http://")) {
			return i18n.Errorf("ntfy|URL (https://ntfy.sh/topic)")
		}
	case "webhook":
		if len(p) < 2 || len(p) > 3 {
			return i18n.Errorf("webhook|PORT[|TOKEN] (or ADDRESS:PORT)")
		}
		port := p[1]
		if i := strings.LastIndex(port, ":"); i >= 0 {
			if !strings.Contains(port[:i], ".") && port[:i] != "" && !strings.Contains(port[:i], "[") && port[:i] != "localhost" {
				return i18n.Errorf("webhook: ADDRESS:PORT (127.0.0.1:9099)")
			}
			port = port[i+1:]
		}
		if _, err := interval(port, 1024, 65535); err != nil {
			return i18n.Errorf("webhook: port from 1024 to 65535")
		}
		if len(p) == 3 && strings.ContainsAny(p[2], " \"'") {
			return i18n.Errorf("webhook: token without spaces or quotes")
		}
		if strings.Contains(p[1], ":") && !strings.HasPrefix(p[1], "127.") && !strings.HasPrefix(p[1], "localhost") && (len(p) < 3 || len(p[2]) < 12) {
			return i18n.Errorf("webhook: a non-local address requires a token of at least 12 characters")
		}
	case "imap":
		if len(p) < 4 || p[1] == "" || p[2] == "" || strings.TrimSpace(p[3]) == "" {
			return i18n.Errorf("imap|SERVER[:PORT]|USER|PASSWORD_COMMAND[|FOLDER[|FILTER]]")
		}
		if len(p) > 5 && p[5] != "" {
			if _, err := regexp.Compile(strings.Join(p[5:], "|")); err != nil {
				return i18n.Errorf("imap: invalid filter: %v", err)
			}
		}
	default:
		return i18n.Errorf("notifications: types journal, command, file, ntfy, webhook, imap")
	}
	return nil
}

// Fonti restituisce le fonti di notifiche valide della configurazione.
func (g General) Sources() []Source {
	var l []Source
	for name, v := range g.Notifications {
		if ValidateSource(v) != nil {
			continue
		}
		p := strings.Split(v, "|")
		f := Source{Name: name, Kind: p[0], Params: p[1:]}
		// comando e espressione possono contenere "|"
		if (f.Kind == "command" || f.Kind == "file") && len(p) > 3 {
			f.Params = []string{p[1], strings.Join(p[2:], "|")}
		}
		if f.Kind == "imap" && len(p) > 6 {
			f.Params = append(append([]string{}, p[1:5]...), strings.Join(p[5:], "|"))
		}
		l = append(l, f)
	}
	return l
}

// tabella dà la mappa di una sezione della configurazione.
func (g *General) table(name string) *map[string]string {
	switch name {
	case "input":
		return &g.Input
	case "workspaces":
		return &g.Workspaces
	case "shortcuts":
		return &g.Shortcuts
	case "ssh":
		return &g.SSH
	case "notifications":
		return &g.Notifications
	case "file":
		return &g.File
	case "wallpapers":
		return &g.Wallpapers
	case "instances":
		return &g.Instances
	case "notification_colors":
		return &g.NotificationColors
	case "theme_colors":
		return &g.ThemeColors
	case "rules":
		return &g.Rules
	case "services":
		return &g.Services
	case "power":
		return &g.Power
	case "audio":
		return &g.Audio
	case "accessibility":
		return &g.Accessibility
	case "fonts":
		return &g.Fonts
	case "tunnel":
		return &g.Tunnel
	case "snippet":
		return &g.Snippet
	}
	return nil
}

func (l *locale) table(name string) *map[string]string {
	switch name {
	case "input":
		return &l.Input
	case "workspaces":
		return &l.Workspaces
	case "shortcuts":
		return &l.Shortcuts
	case "ssh":
		return &l.SSH
	case "notifications":
		return &l.Notifications
	case "file":
		return &l.File
	case "wallpapers":
		return &l.Wallpapers
	case "instances":
		return &l.Instances
	case "notification_colors":
		return &l.NotificationColors
	case "theme_colors":
		return &l.ThemeColors
	case "rules":
		return &l.Rules
	case "services":
		return &l.Services
	case "power":
		return &l.Power
	case "audio":
		return &l.Audio
	case "accessibility":
		return &l.Accessibility
	case "fonts":
		return &l.Fonts
	case "tunnel":
		return &l.Tunnel
	case "snippet":
		return &l.Snippet
	}
	return nil
}

// unisciTabelle porta in g le tabelle di corewm.toml e poi di corewm.local.toml.
func mergeTables(g *General, readOne General, loc locale) {
	for _, t := range Tables {
		dst := g.table(t)
		if *dst == nil {
			*dst = map[string]string{}
		}
		for k, v := range *readOne.table(t) {
			(*dst)[k] = v
		}
		for k, v := range *loc.table(t) {
			if v == "" {
				delete(*dst, k)
				continue
			}
			(*dst)[k] = v
		}
	}
}

// impostaTabella gestisce config-set SEZIONE.CHIAVE [VALORE].
func setTable(l *locale, key, value string) (bool, error) {
	sect, k, ok := strings.Cut(key, ".")
	if !ok {
		return false, nil
	}
	m := l.table(sect)
	if m == nil {
		return false, nil
	}
	if *m == nil {
		*m = map[string]string{}
	}
	if value == "" {
		// via dal locale; per le fonti e le scorciatoie scritte a mano in
		// corewm.toml si può spegnere con "-"
		if sect == "shortcuts" {
			if c, err := keymap.Parse(k); err == nil {
				k = c.String()
			}
		}
		delete(*m, k)
		return true, nil
	}
	k2, v2, err := ValidateTable(sect, k, value)
	if err != nil {
		return true, err
	}
	(*m)[k2] = v2
	return true, nil
}

// ModiSfondo: come l'immagine riempie lo schermo.
var WallpaperModes = []string{"fill", "fit", "stretch", "center", "tile"}

// ValidaSfondo controlla uno sfondo di [sfondi]:
//   - "theme": solo il colore di fondo del tema, senza lo sfondo di serie;
//   - "default": lo sfondo di serie (per un monitor, anche se "all" dice altro);
//   - "#rrggbb": tinta unita;
//   - "gradient:#rrggbb,#rrggbb[,ANGOLO]": sfumatura (angolo 0-359, 0 = dall'alto);
//   - "PERCORSO[|modo][|every=MINUTI][|shuffle]": un'immagine, o una cartella
//     (percorso che finisce con /) le cui immagini si alternano ogni MINUTI
//     (predefinito 30), in ordine o a caso.
func ValidateWallpaper(v string) error {
	v = compat.Last(compat.Value(v))
	if v == "theme" || v == "default" {
		return nil
	}
	hex := regexp.MustCompile(`^#[0-9A-Fa-f]{6}$`)
	if strings.HasPrefix(v, "#") {
		if !hex.MatchString(v) {
			return i18n.Errorf("wallpapers: color #rrggbb, not %q", v)
		}
		return nil
	}
	if g, ok := strings.CutPrefix(v, "gradient:"); ok {
		p := strings.Split(g, ",")
		if len(p) < 2 || len(p) > 3 || !hex.MatchString(p[0]) || !hex.MatchString(p[1]) {
			return i18n.Errorf("wallpapers: gradient:#rrggbb,#rrggbb[,ANGLE]")
		}
		if len(p) == 3 {
			if a, err := strconv.Atoi(p[2]); err != nil || a < 0 || a > 359 {
				return i18n.Errorf("wallpapers: gradient angle from 0 to 359")
			}
		}
		return nil
	}
	if strings.HasPrefix(v, "neon:") {
		_, err := sfondi.Leggi(v)
		return err
	}
	parts := strings.Split(v, "|")
	path := parts[0]
	if !strings.HasPrefix(path, "/") && !strings.HasPrefix(path, "~/") {
		return i18n.Errorf("wallpapers: an absolute path to an image (or ~/…), or #rrggbb")
	}
	if strings.ContainsAny(path, "\n\"") {
		return i18n.Errorf("wallpapers: invalid path")
	}
	mode := false
	for _, o := range parts[1:] {
		switch {
		case slices.Contains(WallpaperModes, o):
			if mode {
				return i18n.Errorf("wallpapers: mode %s", strings.Join(WallpaperModes, ", "))
			}
			mode = true
		case strings.HasPrefix(o, "every="):
			m, err := strconv.Atoi(strings.TrimPrefix(o, "every="))
			if err != nil || m < 1 || m > 7*24*60 {
				return i18n.Errorf("wallpapers: every=MINUTES (1-10080)")
			}
		case o == "shuffle":
		default:
			return i18n.Errorf("wallpapers: mode %s", strings.Join(WallpaperModes, ", "))
		}
	}
	return nil
}

// ValidaRegola controlla una regola di [regole]: voci separate da virgole,
// spazio=1…99, monitor=NOME, fluttuante, tessera, larghezza=0.1…1 (o 10%…100%),
// massimizzata.
func ValidateRule(v string) error {
	v = compat.Rule(v)
	entries := 0
	for _, p := range strings.Split(v, ",") {
		p = strings.TrimSpace(p)
		if p == "" {
			continue
		}
		entries++
		k, val, _ := strings.Cut(p, "=")
		k, val = strings.TrimSpace(k), strings.TrimSpace(val)
		switch k {
		case "workspace":
			n, err := strconv.Atoi(val)
			if err != nil || n < 1 || n > 99 {
				return i18n.Errorf("workspace from 1 to 99")
			}
		case "monitor":
			if val == "" || strings.ContainsAny(val, " \n\"") {
				return i18n.Errorf("monitor=NAME (DP-1, HDMI-A-1…)")
			}
		case "floating", "tile", "maximized":
			if val != "" && val != "true" && val != "false" {
				return i18n.Errorf("%s without a value (or true/false)", k)
			}
		case "width":
			f, err := strconv.ParseFloat(strings.TrimSuffix(val, "%"), 64)
			if strings.HasSuffix(val, "%") || f > 1 {
				f /= 100
			}
			if err != nil || f < 0.1 || f > 1 {
				return i18n.Errorf("width from 0.1 to 1 (or from 10%% to 100%%)")
			}
		default:
			return i18n.Errorf("unknown entry %q (workspace, monitor, floating, tile, width, maximized)", k)
		}
	}
	if entries == 0 {
		return i18n.Errorf("at least one entry: workspace, monitor, floating, tile, width, maximized")
	}
	return nil
}

var clock = regexp.MustCompile(`^([01]?\d|2[0-3]):[0-5]\d$`)

// ValidaServizio controlla una voce di [servizi]:
//   - host_controllo: secondi tra due controlli degli host (0 = spento, 15…3600)
//   - non_disturbare: "22:00-07:00" (fascia di ogni giorno) o "" / "spento"
//   - livello_minimo: livello sotto cui le notifiche delle fonti non si mostrano
//   - registrazioni: cartella delle registrazioni dello schermo
//   - sessione: "ripristina" o "spento" (riapertura delle finestre al login)
//   - detachable_terminals: "on" (sessioni personali di ptscry), "server"
//     (il server ptscry di sistema) o "off" (terminali sganciabili)
func ValidateService(key, value string) error {
	switch key {
	case "host_check":
		n, err := strconv.Atoi(value)
		if err != nil || (n != 0 && (n < 15 || n > 3600)) {
			return i18n.Errorf("services.host_check: seconds from 15 to 3600, or 0 for off")
		}
	case "do_not_disturb":
		if value == "off" || value == "always" {
			return nil
		}
		from, a, ok := strings.Cut(value, "-")
		if !ok || !clock.MatchString(strings.TrimSpace(from)) || !clock.MatchString(strings.TrimSpace(a)) {
			return i18n.Errorf("services.do_not_disturb: HH:MM-HH:MM (e.g. 22:00-07:00), always or off")
		}
	case "min_level":
		for _, l := range NotificationLevels {
			if l == value {
				return nil
			}
		}
		return i18n.Errorf("services.min_level: %s", strings.Join(NotificationLevels, ", "))
	case "recordings", "screenshots":
		if !strings.HasPrefix(value, "/") && !strings.HasPrefix(value, "~/") {
			return i18n.Errorf("services.%s: an absolute path (or ~/…)", key)
		}
	case "session":
		if value != "restore" && value != "off" {
			return i18n.Errorf("services.session: restore or off")
		}
	case "detachable_terminals":
		if value != "on" && value != "server" && value != "off" {
			return i18n.Errorf("services.detachable_terminals: on, server or off")
		}
	case "update_check":
		if value != "daily" && value != "off" {
			return i18n.Errorf("services.update_check: daily or off")
		}
	default:
		return i18n.Errorf("services: host_check, do_not_disturb, min_level, recordings, screenshots, session, detachable_terminals or update_check")
	}
	return nil
}

// AzioniInattivita, AzioniCritiche, AzioniCoperchio: valori delle azioni di [alimentazione].
var (
	IdleActions     = []string{"suspend", "hibernate", "hybrid_sleep", "poweroff"}
	CriticalActions = []string{"none", "suspend", "hibernate", "hybrid_sleep", "poweroff"}
	LidActions      = []string{"default", "none", "lock", "screen_off", "suspend", "hibernate", "hybrid_sleep", "poweroff"}
)

// ValidaAlimentazione controlla una voce di [alimentazione]:
//   - attenua, spegni_schermo, sospendi: minuti di inattività (0 = mai, fino a 1440);
//     con _batteria i minuti a batteria (-1 = come con l'alimentatore)
//   - azione_inattivita: sospendi, iberna, ibrida, spegni
//   - batteria_bassa, batteria_critica: percentuali (0 = spento); azione_critica
//   - coperchio, coperchio_alimentato: default (logind) o un'azione; per
//     coperchio_alimentato anche eredita (come a batteria)
func ValidatePower(key, value string) error {
	value = strings.TrimSpace(value)
	between := func(min, max int) error {
		n, err := strconv.Atoi(value)
		if err != nil || n < min || n > max {
			return i18n.Errorf("power.%s: a number from %d to %d", key, min, max)
		}
		return nil
	}
	in := func(valid ...string) error {
		for _, v := range valid {
			if v == value {
				return nil
			}
		}
		return i18n.Errorf("power.%s: %s", key, strings.Join(valid, ", "))
	}
	switch key {
	case "dim", "screen_off", "suspend":
		return between(0, 1440)
	case "dim_battery", "screen_off_battery", "suspend_battery":
		return between(-1, 1440)
	case "battery_low", "battery_critical":
		return between(0, 100)
	case "idle_action":
		return in(IdleActions...)
	case "critical_action":
		return in(CriticalActions...)
	case "lid":
		return in(LidActions...)
	case "lid_ac":
		return in(append([]string{"inherit"}, LidActions...)...)
	}
	return i18n.Errorf("power: dim, screen_off, suspend (also _battery), idle_action, battery_low, battery_critical, critical_action, lid or lid_ac")
}

// ValidaTunnel controlla una voce di [tunnel]: "HOST|L|8006:localhost:8006".
func ValidateTunnel(name, value string) error { return tunnel.Validate(name, value) }

// ColoriTavolozza: i colori di un tema modificabili uno per uno (colori_tema).
var PaletteColors = []string{"background", "surface", "panel", "inactive_line", "text", "dim_text",
	"accent", "critical", "maintenance", "production", "test"}

// ValidateAudio controlla le chiavi di [audio]:
//   - step: passo dei tasti del volume e della rotella, da 1 a 25
//   - max: volume massimo, 100 o 150 (oltre 100 il suono viene amplificato)
//   - osd: true o false, l'indicatore a schermo dei tasti del volume
//   - width: larghezza del pannello Audio in pixel
func ValidateAudio(key, value string) error {
	value = strings.TrimSpace(value)
	switch key {
	case "step":
		if n, err := strconv.Atoi(value); err != nil || n < 1 || n > 25 {
			return i18n.Errorf("audio.step: a number from 1 to 25")
		}
		return nil
	case "max":
		if value != "100" && value != "150" {
			return i18n.Errorf("audio.max: 100 or 150")
		}
		return nil
	case "osd":
		if value != "true" && value != "false" {
			return i18n.Errorf("audio.osd: true or false")
		}
		return nil
	case "width":
		if n, err := strconv.Atoi(value); err != nil || n < 300 || n > 10000 {
			return i18n.Errorf("audio.width: a number from 300 to 10000")
		}
		return nil
	}
	return i18n.Errorf("audio: step, max, osd or width")
}

// FiltriColore: i filtri di [accessibility] color_filter.
var ColorFilters = []string{"none", "grayscale", "invert", "protanopia", "deuteranopia", "tritanopia"}

// ValidateAccessibility controlla le chiavi di [accessibility]:
//   - magnifier: true o false, la lente (zoom attorno al puntatore) con le sue scorciatoie
//   - zoom_step: passo della lente, da 0.1 a 1 (0.25 = +25% a ogni passo)
//   - color_filter: none, grayscale, invert, protanopia, deuteranopia, tritanopia
//   - cursor_size: lato del cursore in pixel logici, da 16 a 128
//   - text_scale: scala del testo delle app, da 0.8 a 3
//   - sticky_keys: true o false (i modificatori restano premuti fino al tasto dopo)
//   - slow_keys: ms che un tasto va tenuto prima di valere (0 = spento), fino a 2000
//   - bounce_keys: ms in cui la ripetizione dello stesso tasto si ignora (0 = spento), fino a 2000
//   - visual_bell: true o false (un lampo dello schermo per il campanello e i suoni)
//   - screen_reader: true o false (Orca all'avvio della sessione)
//   - prev_theme: il tema prima dell'alto contrasto (lo scrivono le Impostazioni)
func ValidateAccessibility(key, value string) error {
	value = strings.TrimSpace(value)
	booleano := func() error {
		if value != "true" && value != "false" {
			return i18n.Errorf("accessibility.%s: true or false", key)
		}
		return nil
	}
	numero := func(min, max float64) error {
		f, err := strconv.ParseFloat(value, 64)
		if err != nil || f < min || f > max {
			return i18n.Errorf("accessibility.%s: a number from %g to %g", key, min, max)
		}
		return nil
	}
	switch key {
	case "magnifier", "sticky_keys", "visual_bell", "screen_reader":
		return booleano()
	case "zoom_step":
		return numero(0.1, 1)
	case "cursor_size":
		return numero(16, 128)
	case "text_scale":
		return numero(0.8, 3)
	case "slow_keys", "bounce_keys":
		return numero(0, 2000)
	case "color_filter":
		for _, f := range ColorFilters {
			if f == value {
				return nil
			}
		}
		return i18n.Errorf("accessibility.color_filter: %s", strings.Join(ColorFilters, ", "))
	case "prev_theme":
		if strings.ContainsAny(value, "\n\"") {
			return i18n.Errorf("accessibility.prev_theme: invalid value")
		}
		return nil
	}
	return i18n.Errorf("accessibility: magnifier, zoom_step, color_filter, cursor_size, text_scale, sticky_keys, slow_keys, bounce_keys, visual_bell or screen_reader")
}
