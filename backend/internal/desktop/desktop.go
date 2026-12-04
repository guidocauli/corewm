// Package desktop legge e lancia le voci .desktop secondo la specifica
// freedesktop "Desktop Entry" (1.5) e gestisce l'avvio automatico XDG
// ("Desktop Application Autostart").
//
// Core:WM — Guido Cauli <guido.cauli@gmail.com>
// Licenza GPL-3.0
package desktop

import (
	"bufio"
	"fmt"
	"io/fs"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strings"

	"corewm/internal/i18n"
)

// Desktop è il valore di XDG_CURRENT_DESKTOP per Core:WM.
const Desktop = "CoreWM"

// Voce è una voce .desktop già risolta nella lingua corrente.
type Entry struct {
	ID         string            `json:"id"`
	File       string            `json:"file"`
	Kind       string            `json:"type"`
	Name       string            `json:"name"`
	Generic    string            `json:"generic,omitempty"`
	Icon       string            `json:"icon,omitempty"`
	Exec       string            `json:"exec,omitempty"`
	TryExec    string            `json:"try_exec,omitempty"`
	Path       string            `json:"path,omitempty"`
	Terminal   bool              `json:"terminal"`
	Hidden     bool              `json:"hidden"`
	NoDisplay  bool              `json:"no_display"`
	OnlyIn     []string          `json:"only_in,omitempty"`
	NotIn      []string          `json:"not_in,omitempty"`
	DBus       bool              `json:"dbus"`
	Mime       []string          `json:"mime,omitempty"`
	Categories []string          `json:"categories,omitempty"`
	Actions    []Action          `json:"actions,omitempty"`
	Autostart  bool              `json:"-"`
	raw        map[string]string // chiavi del gruppo [Desktop Entry]
}

// Azione è un gruppo [Desktop Action ID].
type Action struct {
	ID   string `json:"id"`
	Name string `json:"name"`
	Icon string `json:"icon,omitempty"`
	Exec string `json:"exec"`
}

// --------------------------------------------------------------- cartelle

func home() string { h, _ := os.UserHomeDir(); return h }

// DataHome, DataDirs, ConfigHome, ConfigDirs: XDG Base Directory.
func DataHome() string {
	if x := os.Getenv("XDG_DATA_HOME"); x != "" {
		return x
	}
	return filepath.Join(home(), ".local", "share")
}

func DataDirs() []string {
	x := os.Getenv("XDG_DATA_DIRS")
	if x == "" {
		x = "/usr/local/share:/usr/share"
	}
	return filepath.SplitList(x)
}

func ConfigHome() string {
	if x := os.Getenv("XDG_CONFIG_HOME"); x != "" {
		return x
	}
	return filepath.Join(home(), ".config")
}

func ConfigDirs() []string {
	x := os.Getenv("XDG_CONFIG_DIRS")
	if x == "" {
		x = "/etc/xdg"
	}
	return filepath.SplitList(x)
}

// ---------------------------------------------------------------- lettura

// lingue restituisce le varianti di LC_MESSAGES nell'ordine della specifica:
// lang_COUNTRY@MODIFIER, lang_COUNTRY, lang@MODIFIER, lang.
func languages() []string {
	l := os.Getenv("LC_ALL")
	if l == "" {
		l = os.Getenv("LC_MESSAGES")
	}
	if l == "" {
		l = os.Getenv("LANG")
	}
	if i := strings.Index(l, "."); i >= 0 {
		// la codifica va tolta, il modificatore resta
		mod := ""
		if j := strings.Index(l, "@"); j > i {
			mod = l[j:]
		}
		l = l[:i] + mod
	}
	if l == "" || l == "C" || l == "POSIX" {
		return nil
	}
	language, country, mod := l, "", ""
	if i := strings.Index(language, "@"); i >= 0 {
		language, mod = language[:i], language[i+1:]
	}
	if i := strings.Index(language, "_"); i >= 0 {
		language, country = language[:i], language[i+1:]
	}
	var v []string
	if country != "" && mod != "" {
		v = append(v, language+"_"+country+"@"+mod)
	}
	if country != "" {
		v = append(v, language+"_"+country)
	}
	if mod != "" {
		v = append(v, language+"@"+mod)
	}
	return append(v, language)
}

// sfuggi interpreta \s \n \t \r \\ dei valori di tipo stringa.
func escape(s string) string {
	if !strings.Contains(s, `\`) {
		return s
	}
	var b strings.Builder
	for i := 0; i < len(s); i++ {
		if s[i] == '\\' && i+1 < len(s) {
			i++
			switch s[i] {
			case 's':
				b.WriteByte(' ')
			case 'n':
				b.WriteByte('\n')
			case 't':
				b.WriteByte('\t')
			case 'r':
				b.WriteByte('\r')
			case '\\':
				b.WriteByte('\\')
			default:
				b.WriteByte('\\')
				b.WriteByte(s[i])
			}
			continue
		}
		b.WriteByte(s[i])
	}
	return b.String()
}

// elenco divide un valore a più stringhe (separate da ';', con \; letterale).
func items(s string) []string {
	var v []string
	var cur strings.Builder
	for i := 0; i < len(s); i++ {
		if s[i] == '\\' && i+1 < len(s) && s[i+1] == ';' {
			cur.WriteByte(';')
			i++
			continue
		}
		if s[i] == ';' {
			if cur.Len() > 0 {
				v = append(v, escape(cur.String()))
			}
			cur.Reset()
			continue
		}
		cur.WriteByte(s[i])
	}
	if cur.Len() > 0 {
		v = append(v, escape(cur.String()))
	}
	return v
}

func truth(s string) bool { return strings.TrimSpace(s) == "true" }

// Leggi interpreta un file .desktop; id è il suo ID (vedi IDDa).
func Read(path, id string) (*Entry, error) {
	f, err := os.Open(path)
	if err != nil {
		return nil, err
	}
	defer f.Close()
	groups := map[string]map[string]string{}
	var group map[string]string
	groupName := ""
	sc := bufio.NewScanner(f)
	sc.Buffer(make([]byte, 64*1024), 1024*1024)
	for sc.Scan() {
		row := strings.TrimSpace(sc.Text())
		if row == "" || strings.HasPrefix(row, "#") {
			continue
		}
		if strings.HasPrefix(row, "[") && strings.HasSuffix(row, "]") {
			groupName = row[1 : len(row)-1]
			if groups[groupName] == nil {
				groups[groupName] = map[string]string{}
			}
			group = groups[groupName]
			continue
		}
		if group == nil {
			continue
		}
		k, v, ok := strings.Cut(row, "=")
		if !ok {
			continue
		}
		k = strings.TrimSpace(k)
		if _, already := group[k]; !already {
			group[k] = strings.TrimSpace(v)
		}
	}
	if err := sc.Err(); err != nil {
		return nil, err
	}
	g := groups["Desktop Entry"]
	if g == nil {
		return nil, i18n.Errorf("%s: the [Desktop Entry] group is missing", path)
	}
	locale := func(grp map[string]string, k string) string {
		for _, l := range languages() {
			if v, ok := grp[k+"["+l+"]"]; ok {
				return escape(v)
			}
		}
		return escape(grp[k])
	}
	v := &Entry{
		ID:         id,
		File:       path,
		Kind:       g["Type"],
		Name:       locale(g, "Name"),
		Generic:    locale(g, "GenericName"),
		Icon:       locale(g, "Icon"),
		Exec:       g["Exec"],
		TryExec:    escape(g["TryExec"]),
		Path:       escape(g["Path"]),
		Terminal:   truth(g["Terminal"]),
		Hidden:     truth(g["Hidden"]),
		NoDisplay:  truth(g["NoDisplay"]),
		OnlyIn:     items(g["OnlyShowIn"]),
		NotIn:      items(g["NotShowIn"]),
		DBus:       truth(g["DBusActivatable"]),
		Mime:       items(g["MimeType"]),
		Categories: items(g["Categories"]),
		Autostart:  g["X-GNOME-Autostart-enabled"] != "false",
		raw:        g,
	}
	for _, a := range items(g["Actions"]) {
		ga := groups["Desktop Action "+a]
		if ga == nil {
			continue
		}
		v.Actions = append(v.Actions, Action{ID: a, Name: locale(ga, "Name"), Icon: locale(ga, "Icon"), Exec: ga["Exec"]})
	}
	return v, nil
}

// Visibile in Core:WM secondo OnlyShowIn/NotShowIn (e XDG_CURRENT_DESKTOP).
func (v *Entry) Visible() bool {
	desktop := strings.Split(os.Getenv("XDG_CURRENT_DESKTOP"), ":")
	if os.Getenv("XDG_CURRENT_DESKTOP") == "" {
		desktop = []string{Desktop}
	}
	contains := func(l []string) bool {
		for _, d := range desktop {
			for _, x := range l {
				if strings.EqualFold(x, d) {
					return true
				}
			}
		}
		return false
	}
	if len(v.OnlyIn) > 0 && !contains(v.OnlyIn) {
		return false
	}
	return !contains(v.NotIn)
}

// Key restituisce il valore grezzo di una chiave del gruppo [Desktop Entry]
// (per chiavi non previste dalla struttura, come DesktopNames delle sessioni).
func (v *Entry) Key(k string) string { return v.raw[k] }

// Installata: TryExec, se c'è, deve esistere ed essere eseguibile.
func (v *Entry) Installed() bool {
	if v.TryExec == "" {
		return true
	}
	if filepath.IsAbs(v.TryExec) {
		st, err := os.Stat(v.TryExec)
		return err == nil && !st.IsDir() && st.Mode()&0o111 != 0
	}
	_, err := exec.LookPath(v.TryExec)
	return err == nil
}

// --------------------------------------------------------------- ricerca

// IDDa calcola l'ID di un file sotto una cartella applications: il percorso
// relativo con '/' sostituito da '-' ("kde/foo.desktop" -> "kde-foo.desktop").
func IDFrom(base, path string) string {
	rel, err := filepath.Rel(base, path)
	if err != nil {
		return filepath.Base(path)
	}
	return strings.ReplaceAll(rel, string(filepath.Separator), "-")
}

// cartelleApp: prima la propria, poi quelle di sistema (la prima vince).
func appFolders() []string {
	v := []string{filepath.Join(DataHome(), "applications")}
	for _, d := range DataDirs() {
		v = append(v, filepath.Join(d, "applications"))
	}
	return v
}

// Trova cerca una voce per ID ("firefox", "firefox.desktop", "kde-foo").
// La prima cartella che la contiene vince (XDG_DATA_HOME prima del sistema).
func Find(id string) (*Entry, error) {
	if !strings.HasSuffix(id, ".desktop") {
		id += ".desktop"
	}
	for _, base := range appFolders() {
		if p := filepath.Join(base, id); fileExists(p) {
			return Read(p, id)
		}
		foundIt := ""
		_ = filepath.WalkDir(base, func(p string, d fs.DirEntry, err error) error {
			if err != nil || foundIt != "" {
				return nil
			}
			if !d.IsDir() && strings.HasSuffix(p, ".desktop") && IDFrom(base, p) == id {
				foundIt = p
			}
			return nil
		})
		if foundIt != "" {
			return Read(foundIt, id)
		}
	}
	return nil, i18n.Errorf("no application %q", strings.TrimSuffix(id, ".desktop"))
}

func fileExists(p string) bool {
	st, err := os.Stat(p)
	return err == nil && !st.IsDir()
}

// ---------------------------------------------------------------- Exec

// Dividi applica le regole di virgolette della chiave Exec: argomenti
// separati da spazi, tra virgolette doppie con \" \` \$ \\ come sequenze.
func Split(exec string) ([]string, error) {
	exec = escape(exec)
	var arg []string
	var cur strings.Builder
	inside, begin := false, false
	for i := 0; i < len(exec); i++ {
		c := exec[i]
		switch {
		case inside && c == '\\' && i+1 < len(exec) && strings.IndexByte("\"`$\\", exec[i+1]) >= 0:
			cur.WriteByte(exec[i+1])
			i++
		case c == '"':
			inside = !inside
			begin = true
		case !inside && (c == ' ' || c == '\t'):
			if cur.Len() > 0 || begin {
				arg = append(arg, cur.String())
			}
			cur.Reset()
			begin = false
		default:
			cur.WriteByte(c)
		}
	}
	if inside {
		return nil, i18n.Errorf("Exec: unclosed quotes")
	}
	if cur.Len() > 0 || begin {
		arg = append(arg, cur.String())
	}
	return arg, nil
}

// Espandi sostituisce i codici di campo: %f %u (un file/URL: con più
// argomenti si lancia più volte), %F %U (tutti), %i (--icon ICONA),
// %c (nome), %k (file della voce), %% (%). I codici deprecati spariscono.
// Restituisce una o più righe di comando.
func Expand(v *Entry, exec string, file []string) ([][]string, error) {
	arg, err := Split(exec)
	if err != nil {
		return nil, err
	}
	if len(arg) == 0 {
		return nil, i18n.Errorf("empty Exec")
	}
	single := false
	for _, a := range arg {
		if a == "%f" || a == "%u" {
			single = true
		}
	}
	rounds := [][]string{file}
	if single && len(file) > 1 {
		rounds = nil
		for _, f := range file {
			rounds = append(rounds, []string{f})
		}
	}
	var out [][]string
	for _, fl := range rounds {
		var cmd []string
		for _, a := range arg {
			switch a {
			case "%f", "%u":
				if len(fl) > 0 {
					cmd = append(cmd, fl[0])
				}
				continue
			case "%F", "%U":
				cmd = append(cmd, fl...)
				continue
			case "%i":
				if v.Icon != "" {
					cmd = append(cmd, "--icon", v.Icon)
				}
				continue
			}
			// codici dentro un argomento
			var b strings.Builder
			for i := 0; i < len(a); i++ {
				if a[i] != '%' || i+1 >= len(a) {
					b.WriteByte(a[i])
					continue
				}
				i++
				switch a[i] {
				case '%':
					b.WriteByte('%')
				case 'c':
					b.WriteString(v.Name)
				case 'k':
					b.WriteString(v.File)
				case 'f', 'u':
					if len(fl) > 0 {
						b.WriteString(fl[0])
					}
				case 'd', 'D', 'n', 'N', 'v', 'm', 'F', 'U', 'i':
					// deprecati o non validi dentro un argomento
				default:
					b.WriteByte('%')
					b.WriteByte(a[i])
				}
			}
			if b.Len() > 0 || !strings.Contains(a, "%") {
				cmd = append(cmd, b.String())
			}
		}
		if len(cmd) > 0 {
			out = append(out, cmd)
		}
	}
	return out, nil
}

// Comandi prepara le righe di comando per lanciare la voce (o una sua
// azione), con terminale se Terminal=true. term costruisce la riga del
// terminale: term(titolo, argv...).
func Commands(v *Entry, action string, file []string, term func(string, ...string) []string) ([][]string, error) {
	if v.Kind != "" && v.Kind != "Application" {
		return nil, i18n.Errorf("%s: type %q, not an application", v.ID, v.Kind)
	}
	execStr := v.Exec
	if action != "" {
		foundOne := false
		for _, a := range v.Actions {
			if a.ID == action {
				execStr, foundOne = a.Exec, true
			}
		}
		if !foundOne {
			return nil, i18n.Errorf("%s: no action %q", v.ID, action)
		}
	}
	if execStr == "" {
		return nil, i18n.Errorf("%s: Exec missing", v.ID)
	}
	cmds, err := Expand(v, execStr, file)
	if err != nil {
		return nil, fmt.Errorf("%s: %w", v.ID, err)
	}
	if v.Terminal && term != nil {
		for i, c := range cmds {
			cmds[i] = term(v.Name, c...)
		}
	}
	return cmds, nil
}

// --------------------------------------------------------------- autostart

// Autostart restituisce le voci da avviare all'accesso: XDG_CONFIG_HOME/
// autostart vince su XDG_CONFIG_DIRS/*/autostart a parità di nome; si
// saltano Hidden, quelle per altri desktop, quelle senza TryExec e quelle
// disattivate (X-GNOME-Autostart-enabled=false).
func Autostart() []*Entry {
	folders := []string{filepath.Join(ConfigHome(), "autostart")}
	for _, d := range ConfigDirs() {
		folders = append(folders, filepath.Join(d, "autostart"))
	}
	seenItems := map[string]bool{}
	var v []*Entry
	for _, c := range folders {
		file, _ := filepath.Glob(filepath.Join(c, "*.desktop"))
		sort.Strings(file)
		for _, f := range file {
			name := filepath.Base(f)
			if seenItems[name] {
				continue
			}
			seenItems[name] = true
			entry, err := Read(f, name)
			if err != nil || entry.Hidden || !entry.Autostart || !entry.Visible() || !entry.Installed() {
				continue
			}
			v = append(v, entry)
		}
	}
	return v
}

// Tutte elenca le applicazioni installate e visibili (per ID, la prima
// cartella vince).
func All() []*Entry {
	seenItems := map[string]bool{}
	var out []*Entry
	for _, base := range appFolders() {
		_ = filepath.WalkDir(base, func(p string, d fs.DirEntry, err error) error {
			if err != nil || d.IsDir() || !strings.HasSuffix(p, ".desktop") {
				return nil
			}
			id := IDFrom(base, p)
			if seenItems[id] {
				return nil
			}
			seenItems[id] = true
			v, err := Read(p, id)
			if err != nil || v.Kind != "Application" || v.Hidden {
				return nil
			}
			out = append(out, v)
			return nil
		})
	}
	return out
}
