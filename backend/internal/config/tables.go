// tabelle.go — Guido Cauli <guido.cauli@gmail.com>
//
// Tabelle di corewm.toml con chiavi libere: [input], [spazi], [scorciatoie],
// [ssh] e [notifiche]. Si cambiano con config-set SEZIONE.CHIAVE VALORE;
// senza valore la chiave torna a quella di corewm.toml (o sparisce).

package config

import (
	"corewm/internal/compat"
	"fmt"
	"regexp"
	"strconv"
	"strings"

	"corewm/internal/keymap"
	"corewm/internal/tunnel"
)

// Tabelle sono i nomi delle sezioni a chiavi libere.
var Tables = []string{"input", "workspaces", "shortcuts", "ssh", "notifications", "file", "wallpapers", "instances", "notification_colors", "theme_colors", "rules", "services", "power", "tunnel", "snippet"}

// LivelliNotifiche sono i livelli (come le priorità di syslog) a cui si può
// dare un colore del titolo.
var NotificationLevels = []string{"emerg", "alert", "crit", "err", "warning", "notice", "info", "debug"}

// ChiaviFile: opzioni di Core:File (il file manager) con i valori ammessi.
var FileKeys = map[string][]string{
	"view":            {"list", "icons", "compact"},
	"icons":           {"16", "24", "32", "48", "64", "96", "128"},
	"hidden":          {"true", "false"},
	"order":           {"name", "size", "date", "type"},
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
}

// ChiaviInput sono le voci di [input] con il loro tipo.
var InputKeys = map[string]string{
	"keyboard_layout":      "text",     // it, us, "it,us"
	"keyboard_variant":     "text",     // nodeadkeys…
	"keyboard_options":     "text",     // caps:escape,grp:alt_shift_toggle
	"keyboard_model":       "text",     // pc105
	"keyboard_delay":       "100-1000", // ms prima della ripetizione
	"keyboard_rate":        "5-100",    // ripetizioni al secondo
	"num_lock":             "bool",     // tastierino numerico acceso all'avvio
	"mouse_speed":          "speed",    // -1…1
	"mouse_profile":        "profile",  // adattivo | piatto
	"mouse_left_handed":    "bool",
	"mouse_natural":        "bool",
	"touchpad_speed":       "speed",
	"touchpad_profile":     "profile",
	"touchpad_tap":         "bool",
	"touchpad_natural":     "bool",
	"touchpad_dwt":         "bool",  // disattivo mentre si scrive
	"touchpad_click":       "click", // aree | dita
	"touchpad_drag":        "bool",  // tocca e trascina
	"touchpad_gestures":    "bool",  // gesture a tre e quattro dita
	"touchpad_left_handed": "bool",
	"touchpad_scroll":      "scroll", // dita | bordo
}

// AzioniScorciatoie: le azioni di ION a cui si può legare una combinazione
// (valore "azione:NOME"); "-" toglie una scorciatoia di serie.
var ShortcutActions = []string{
	"terminal", "close", "float", "fullscreen", "maximize", "exit", "ring", "launcher",
	"expose", "nest", "scratch", "restart-shell", "reload", "release", "group", "clear-group",
	"width", "full-column", "center", "stack", "extract", "layout", "minimize",
	"focus-left", "focus-right", "focus-up", "focus-down",
	"move-left", "move-right", "move-up", "move-down",
	"widen", "narrow", "taller", "shorter",
	"workspace-1", "workspace-2", "workspace-3", "workspace-4", "workspace-5", "workspace-6", "workspace-7",
	"send-1", "send-2", "send-3", "send-4", "send-5", "send-6", "send-7",
	"notifications", "clipboard", "host", "notes",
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
	return "", fmt.Errorf("serve sì o no (true/false), non %q", v)
}

func interval(v string, min, max int) (string, error) {
	n, err := strconv.Atoi(strings.TrimSpace(v))
	if err != nil || n < min || n > max {
		return "", fmt.Errorf("serve un numero da %d a %d, non %q", min, max, v)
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
			return "", "", fmt.Errorf("input: chiave sconosciuta %q", key)
		}
		switch kind {
		case "bool":
			v, err := truth(value)
			return key, v, err
		case "speed":
			f, err := strconv.ParseFloat(value, 64)
			if err != nil || f < -1 || f > 1 {
				return "", "", fmt.Errorf("%s: un numero da -1 a 1, non %q", key, value)
			}
			return key, strconv.FormatFloat(f, 'f', -1, 64), nil
		case "profile":
			if value != "adaptive" && value != "flat" {
				return "", "", fmt.Errorf("%s: adattivo o piatto", key)
			}
		case "click":
			if value != "areas" && value != "fingers" {
				return "", "", fmt.Errorf("%s: aree o dita", key)
			}
		case "scroll":
			if value != "fingers" && value != "edge" {
				return "", "", fmt.Errorf("%s: dita o bordo", key)
			}
		case "text":
			if strings.ContainsAny(value, "\n\"'`$;") {
				return "", "", fmt.Errorf("%s: valore non valido", key)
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
				return "", "", fmt.Errorf("spazi.monitor: righe o separati")
			}
			return key, value, nil
		}
		if key == "middle_click" {
			switch value {
			case "always", "background", "super", "off":
				return key, value, nil
			}
			return "", "", fmt.Errorf("spazi.tasto_centrale: sempre, sfondo, super o spento")
		}
		n, field, ok := strings.Cut(key, ".")
		if !ok || len(n) != 1 || n < "1" || n > "7" {
			return "", "", fmt.Errorf("spazi: chiavi N.nome, N.disposizione, N.monitor (N da 1 a 7), monitor o tasto_centrale")
		}
		switch field {
		case "name":
			if len([]rune(value)) > 24 || strings.ContainsAny(value, "\n\"") {
				return "", "", fmt.Errorf("spazi.%s: un nome breve (24 caratteri)", key)
			}
		case "layout":
			if value != "columns" && value != "stack" {
				return "", "", fmt.Errorf("spazi.%s: colonne o pila", key)
			}
		case "monitor":
			if strings.ContainsAny(value, " \n\"") {
				return "", "", fmt.Errorf("spazi.%s: il nome di un monitor (DP-1, HDMI-A-1…)", key)
			}
		default:
			return "", "", fmt.Errorf("spazi: campo sconosciuto %q", field)
		}
		return key, value, nil
	case "shortcuts":
		c, err := keymap.Parse(key)
		if err != nil {
			return "", "", err
		}
		if c.Key == "" {
			return "", "", fmt.Errorf("scorciatoie: serve un tasto oltre ai modificatori (%s)", key)
		}
		if strings.HasPrefix(value, "action:") {
			a := strings.TrimPrefix(value, "action:")
			ok := false
			for _, x := range ShortcutActions {
				ok = ok || x == a
			}
			if !ok {
				return "", "", fmt.Errorf("scorciatoie: azione sconosciuta %q", a)
			}
		}
		return c.String(), value, nil
	case "ssh":
		switch key {
		case "user", "key", "jump", "options":
			if strings.ContainsAny(value, "\n\"") {
				return "", "", fmt.Errorf("ssh.%s: valore non valido", key)
			}
		case "port":
			v, err := interval(value, 1, 65535)
			return key, v, err
		case "keepalive":
			v, err := interval(value, 0, 3600)
			return key, v, err
		case "forward_agent", "agente", "multiplex":
			v, err := truth(value)
			return key, v, err
		default:
			return "", "", fmt.Errorf("ssh: chiavi utente, porta, chiave, salto, keepalive, inoltro_agente, agente, multiplex, opzioni")
		}
		return key, value, nil
	case "file":
		allowed, ok := FileKeys[key]
		if !ok {
			return "", "", fmt.Errorf("file: chiave sconosciuta %q", key)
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
			return "", "", fmt.Errorf("istanze: l'id dell'app (firefox, org.mozilla.firefox…)")
		}
		switch value {
		case "close", "separate", "ask":
			return key, value, nil
		}
		return "", "", fmt.Errorf("istanze.%s: chiudi, separato o chiedi", key)
	case "snippet":
		if !freeName.MatchString(key) {
			return "", "", fmt.Errorf("snippet: nome con lettere, cifre, . _ -")
		}
		if strings.TrimSpace(value) == "" || strings.ContainsAny(value, "\n\r") {
			return "", "", fmt.Errorf("snippet.%s: un comando su una riga", key)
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
	case "rules":
		if key == "" || strings.ContainsAny(key, " \n\"=") {
			return "", "", fmt.Errorf("regole: l'id dell'app o il titolo (con * e ?)")
		}
		if err := ValidateRule(value); err != nil {
			return "", "", fmt.Errorf("regole.%s: %v", key, err)
		}
		return key, value, nil
	case "theme_colors":
		// un colore della tavolozza del tema, sopra il tema scelto
		ok := false
		for _, c := range PaletteColors {
			ok = ok || c == key
		}
		if !ok {
			return "", "", fmt.Errorf("colori_tema: un colore della tavolozza (%s)", strings.Join(PaletteColors, ", "))
		}
		v := strings.ToLower(value)
		if !colorHex.MatchString(v) {
			return "", "", fmt.Errorf("colori_tema.%s: #rrggbb", key)
		}
		return key, v, nil
	case "notification_colors":
		ok := false
		for _, l := range NotificationLevels {
			ok = ok || l == key
		}
		if !ok {
			return "", "", fmt.Errorf("colori_notifiche: un livello (%s)", strings.Join(NotificationLevels, ", "))
		}
		if value != "none" && !colorHex.MatchString(value) {
			return "", "", fmt.Errorf("colori_notifiche.%s: #rrggbb o nessuno", key)
		}
		return key, value, nil
	case "wallpapers":
		if key != "tutti" && (strings.ContainsAny(key, " \n\"") || key == "") {
			return "", "", fmt.Errorf("sfondi: tutti o il nome di un monitor (DP-1, HDMI-A-1…)")
		}
		if err := ValidateWallpaper(value); err != nil {
			return "", "", err
		}
		return key, value, nil
	case "notifications":
		if !freeName.MatchString(key) {
			return "", "", fmt.Errorf("notifiche: il nome della fonte (lettere, cifre, - _ .)")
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
			return fmt.Errorf("journal|PRIORITÀ[|UNITÀ] (priorità: emerg, alert, crit, err, warning, notice, info)")
		}
		switch p[1] {
		case "emerg", "alert", "crit", "err", "warning", "notice", "info", "0", "1", "2", "3", "4", "5", "6":
		default:
			return fmt.Errorf("journal: priorità sconosciuta %q", p[1])
		}
	case "command":
		if len(p) < 3 {
			return fmt.Errorf("comando|SECONDI|COMANDO")
		}
		if _, err := interval(p[1], 5, 86400); err != nil {
			return fmt.Errorf("comando: secondi da 5 a 86400")
		}
		if strings.TrimSpace(strings.Join(p[2:], "|")) == "" {
			return fmt.Errorf("comando: manca il comando")
		}
	case "file":
		if len(p) < 2 || !strings.HasPrefix(p[1], "/") && !strings.HasPrefix(p[1], "~/") {
			return fmt.Errorf("file|PERCORSO[|ESPRESSIONE]: un percorso assoluto")
		}
		if len(p) > 2 && p[2] != "" {
			if _, err := regexp.Compile(strings.Join(p[2:], "|")); err != nil {
				return fmt.Errorf("file: espressione non valida: %v", err)
			}
		}
	case "ntfy":
		if len(p) != 2 || !(strings.HasPrefix(p[1], "https://") || strings.HasPrefix(p[1], "http://")) {
			return fmt.Errorf("ntfy|URL (https://ntfy.sh/argomento)")
		}
	case "webhook":
		if len(p) < 2 || len(p) > 3 {
			return fmt.Errorf("webhook|PORTA[|TOKEN] (o INDIRIZZO:PORTA)")
		}
		port := p[1]
		if i := strings.LastIndex(port, ":"); i >= 0 {
			if !strings.Contains(port[:i], ".") && port[:i] != "" && !strings.Contains(port[:i], "[") && port[:i] != "localhost" {
				return fmt.Errorf("webhook: INDIRIZZO:PORTA (127.0.0.1:9099)")
			}
			port = port[i+1:]
		}
		if _, err := interval(port, 1024, 65535); err != nil {
			return fmt.Errorf("webhook: porta da 1024 a 65535")
		}
		if len(p) == 3 && strings.ContainsAny(p[2], " \"'") {
			return fmt.Errorf("webhook: token senza spazi né virgolette")
		}
		if strings.Contains(p[1], ":") && !strings.HasPrefix(p[1], "127.") && !strings.HasPrefix(p[1], "localhost") && (len(p) < 3 || len(p[2]) < 12) {
			return fmt.Errorf("webhook: su un indirizzo non locale serve un token di almeno 12 caratteri")
		}
	case "imap":
		if len(p) < 4 || p[1] == "" || p[2] == "" || strings.TrimSpace(p[3]) == "" {
			return fmt.Errorf("imap|SERVER[:PORTA]|UTENTE|COMANDO_PASSWORD[|CARTELLA[|FILTRO]]")
		}
		if len(p) > 5 && p[5] != "" {
			if _, err := regexp.Compile(strings.Join(p[5:], "|")); err != nil {
				return fmt.Errorf("imap: filtro non valido: %v", err)
			}
		}
	default:
		return fmt.Errorf("notifiche: tipi journal, comando, file, ntfy, webhook, imap")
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

// ValidaSfondo controlla uno sfondo di [sfondi]: "#rrggbb" (tinta unita) o
// "PERCORSO[|modo]" con un percorso assoluto (o ~/…) a un'immagine, o
// "tema" (solo il colore di fondo del tema, senza lo sfondo di serie).
func ValidateWallpaper(v string) error {
	v = compat.Last(compat.Value(v))
	if v == "theme" {
		return nil
	}
	if strings.HasPrefix(v, "#") {
		if !regexp.MustCompile(`^#[0-9A-Fa-f]{6}$`).MatchString(v) {
			return fmt.Errorf("sfondi: colore #rrggbb, non %q", v)
		}
		return nil
	}
	path, mode, with := strings.Cut(v, "|")
	if !strings.HasPrefix(path, "/") && !strings.HasPrefix(path, "~/") {
		return fmt.Errorf("sfondi: un percorso assoluto a un'immagine (o ~/…), oppure #rrggbb")
	}
	if strings.ContainsAny(path, "\n\"") {
		return fmt.Errorf("sfondi: percorso non valido")
	}
	if with {
		for _, m := range WallpaperModes {
			if m == mode {
				return nil
			}
		}
		return fmt.Errorf("sfondi: modo %s", strings.Join(WallpaperModes, ", "))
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
				return fmt.Errorf("spazio da 1 a 99")
			}
		case "monitor":
			if val == "" || strings.ContainsAny(val, " \n\"") {
				return fmt.Errorf("monitor=NOME (DP-1, HDMI-A-1…)")
			}
		case "floating", "tile", "maximized":
			if val != "" && val != "true" && val != "false" {
				return fmt.Errorf("%s senza valore (o true/false)", k)
			}
		case "width":
			f, err := strconv.ParseFloat(strings.TrimSuffix(val, "%"), 64)
			if strings.HasSuffix(val, "%") || f > 1 {
				f /= 100
			}
			if err != nil || f < 0.1 || f > 1 {
				return fmt.Errorf("larghezza da 0.1 a 1 (o da 10%% a 100%%)")
			}
		default:
			return fmt.Errorf("voce sconosciuta %q (spazio, monitor, fluttuante, tessera, larghezza, massimizzata)", k)
		}
	}
	if entries == 0 {
		return fmt.Errorf("almeno una voce: spazio, monitor, fluttuante, tessera, larghezza, massimizzata")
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
func ValidateService(key, value string) error {
	switch key {
	case "host_check":
		n, err := strconv.Atoi(value)
		if err != nil || (n != 0 && (n < 15 || n > 3600)) {
			return fmt.Errorf("servizi.host_controllo: secondi da 15 a 3600, o 0 per spento")
		}
	case "do_not_disturb":
		if value == "off" || value == "always" {
			return nil
		}
		from, a, ok := strings.Cut(value, "-")
		if !ok || !clock.MatchString(strings.TrimSpace(from)) || !clock.MatchString(strings.TrimSpace(a)) {
			return fmt.Errorf("servizi.non_disturbare: HH:MM-HH:MM (es. 22:00-07:00), sempre o spento")
		}
	case "min_level":
		for _, l := range NotificationLevels {
			if l == value {
				return nil
			}
		}
		return fmt.Errorf("servizi.livello_minimo: %s", strings.Join(NotificationLevels, ", "))
	case "recordings":
		if !strings.HasPrefix(value, "/") && !strings.HasPrefix(value, "~/") {
			return fmt.Errorf("servizi.registrazioni: un percorso assoluto (o ~/…)")
		}
	case "session":
		if value != "restore" && value != "off" {
			return fmt.Errorf("servizi.sessione: ripristina o spento")
		}
	default:
		return fmt.Errorf("servizi: host_controllo, non_disturbare, livello_minimo, registrazioni o sessione")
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
			return fmt.Errorf("alimentazione.%s: un numero da %d a %d", key, min, max)
		}
		return nil
	}
	in := func(valid ...string) error {
		for _, v := range valid {
			if v == value {
				return nil
			}
		}
		return fmt.Errorf("alimentazione.%s: %s", key, strings.Join(valid, ", "))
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
	return fmt.Errorf("alimentazione: attenua, spegni_schermo, sospendi (anche _batteria), azione_inattivita, batteria_bassa, batteria_critica, azione_critica, coperchio o coperchio_alimentato")
}

// ValidaTunnel controlla una voce di [tunnel]: "HOST|L|8006:localhost:8006".
func ValidateTunnel(name, value string) error { return tunnel.Validate(name, value) }

// ColoriTavolozza: i colori di un tema modificabili uno per uno (colori_tema).
var PaletteColors = []string{"background", "surface", "panel", "inactive_line", "text", "dim_text",
	"accent", "critical", "maintenance", "production", "test"}
