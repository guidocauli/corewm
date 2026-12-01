// Package desktop legge e lancia le voci .desktop secondo la specifica
// freedesktop "Desktop Entry" (1.5) e gestisce l'avvio automatico XDG
// ("Desktop Application Autostart").
//
// Core:WM — Guido Cauli <guido.cauli@gmail.com>
// Licenza GPL-3.0
package desktop

import (
	"bufio"
	"errors"
	"fmt"
	"io/fs"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strings"
)

// Desktop è il valore di XDG_CURRENT_DESKTOP per Core:WM.
const Desktop = "CoreWM"

// Voce è una voce .desktop già risolta nella lingua corrente.
type Voce struct {
	ID          string            `json:"id"`
	File        string            `json:"file"`
	Tipo        string            `json:"tipo"`
	Nome        string            `json:"nome"`
	Generico    string            `json:"generico,omitempty"`
	Icona       string            `json:"icona,omitempty"`
	Exec        string            `json:"exec,omitempty"`
	TryExec     string            `json:"try_exec,omitempty"`
	Percorso    string            `json:"percorso,omitempty"`
	Terminale   bool              `json:"terminale"`
	Nascosta    bool              `json:"nascosta"`
	NonMostrare bool              `json:"non_mostrare"`
	SoloIn      []string          `json:"solo_in,omitempty"`
	NonIn       []string          `json:"non_in,omitempty"`
	DBus        bool              `json:"dbus"`
	Mime        []string          `json:"mime,omitempty"`
	Categorie   []string          `json:"categorie,omitempty"`
	Azioni      []Azione          `json:"azioni,omitempty"`
	Autostart   bool              `json:"-"`
	grezzo      map[string]string // chiavi del gruppo [Desktop Entry]
}

// Azione è un gruppo [Desktop Action ID].
type Azione struct {
	ID    string `json:"id"`
	Nome  string `json:"nome"`
	Icona string `json:"icona,omitempty"`
	Exec  string `json:"exec"`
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
func lingue() []string {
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
	lingua, paese, mod := l, "", ""
	if i := strings.Index(lingua, "@"); i >= 0 {
		lingua, mod = lingua[:i], lingua[i+1:]
	}
	if i := strings.Index(lingua, "_"); i >= 0 {
		lingua, paese = lingua[:i], lingua[i+1:]
	}
	var v []string
	if paese != "" && mod != "" {
		v = append(v, lingua+"_"+paese+"@"+mod)
	}
	if paese != "" {
		v = append(v, lingua+"_"+paese)
	}
	if mod != "" {
		v = append(v, lingua+"@"+mod)
	}
	return append(v, lingua)
}

// sfuggi interpreta \s \n \t \r \\ dei valori di tipo stringa.
func sfuggi(s string) string {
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
func elenco(s string) []string {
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
				v = append(v, sfuggi(cur.String()))
			}
			cur.Reset()
			continue
		}
		cur.WriteByte(s[i])
	}
	if cur.Len() > 0 {
		v = append(v, sfuggi(cur.String()))
	}
	return v
}

func vero(s string) bool { return strings.TrimSpace(s) == "true" }

// Leggi interpreta un file .desktop; id è il suo ID (vedi IDDa).
func Leggi(percorso, id string) (*Voce, error) {
	f, err := os.Open(percorso)
	if err != nil {
		return nil, err
	}
	defer f.Close()
	gruppi := map[string]map[string]string{}
	var gruppo map[string]string
	nomeGruppo := ""
	sc := bufio.NewScanner(f)
	sc.Buffer(make([]byte, 64*1024), 1024*1024)
	for sc.Scan() {
		riga := strings.TrimSpace(sc.Text())
		if riga == "" || strings.HasPrefix(riga, "#") {
			continue
		}
		if strings.HasPrefix(riga, "[") && strings.HasSuffix(riga, "]") {
			nomeGruppo = riga[1 : len(riga)-1]
			if gruppi[nomeGruppo] == nil {
				gruppi[nomeGruppo] = map[string]string{}
			}
			gruppo = gruppi[nomeGruppo]
			continue
		}
		if gruppo == nil {
			continue
		}
		k, v, ok := strings.Cut(riga, "=")
		if !ok {
			continue
		}
		k = strings.TrimSpace(k)
		if _, gia := gruppo[k]; !gia {
			gruppo[k] = strings.TrimSpace(v)
		}
	}
	if err := sc.Err(); err != nil {
		return nil, err
	}
	g := gruppi["Desktop Entry"]
	if g == nil {
		return nil, fmt.Errorf("%s: manca il gruppo [Desktop Entry]", percorso)
	}
	locale := func(grp map[string]string, k string) string {
		for _, l := range lingue() {
			if v, ok := grp[k+"["+l+"]"]; ok {
				return sfuggi(v)
			}
		}
		return sfuggi(grp[k])
	}
	v := &Voce{
		ID:          id,
		File:        percorso,
		Tipo:        g["Type"],
		Nome:        locale(g, "Name"),
		Generico:    locale(g, "GenericName"),
		Icona:       locale(g, "Icon"),
		Exec:        g["Exec"],
		TryExec:     sfuggi(g["TryExec"]),
		Percorso:    sfuggi(g["Path"]),
		Terminale:   vero(g["Terminal"]),
		Nascosta:    vero(g["Hidden"]),
		NonMostrare: vero(g["NoDisplay"]),
		SoloIn:      elenco(g["OnlyShowIn"]),
		NonIn:       elenco(g["NotShowIn"]),
		DBus:        vero(g["DBusActivatable"]),
		Mime:        elenco(g["MimeType"]),
		Categorie:   elenco(g["Categories"]),
		Autostart:   g["X-GNOME-Autostart-enabled"] != "false",
		grezzo:      g,
	}
	for _, a := range elenco(g["Actions"]) {
		ga := gruppi["Desktop Action "+a]
		if ga == nil {
			continue
		}
		v.Azioni = append(v.Azioni, Azione{ID: a, Nome: locale(ga, "Name"), Icona: locale(ga, "Icon"), Exec: ga["Exec"]})
	}
	return v, nil
}

// Visibile in Core:WM secondo OnlyShowIn/NotShowIn (e XDG_CURRENT_DESKTOP).
func (v *Voce) Visibile() bool {
	desktop := strings.Split(os.Getenv("XDG_CURRENT_DESKTOP"), ":")
	if os.Getenv("XDG_CURRENT_DESKTOP") == "" {
		desktop = []string{Desktop}
	}
	contiene := func(l []string) bool {
		for _, d := range desktop {
			for _, x := range l {
				if strings.EqualFold(x, d) {
					return true
				}
			}
		}
		return false
	}
	if len(v.SoloIn) > 0 && !contiene(v.SoloIn) {
		return false
	}
	return !contiene(v.NonIn)
}

// Installata: TryExec, se c'è, deve esistere ed essere eseguibile.
func (v *Voce) Installata() bool {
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
func IDDa(base, percorso string) string {
	rel, err := filepath.Rel(base, percorso)
	if err != nil {
		return filepath.Base(percorso)
	}
	return strings.ReplaceAll(rel, string(filepath.Separator), "-")
}

// cartelleApp: prima la propria, poi quelle di sistema (la prima vince).
func cartelleApp() []string {
	v := []string{filepath.Join(DataHome(), "applications")}
	for _, d := range DataDirs() {
		v = append(v, filepath.Join(d, "applications"))
	}
	return v
}

// Trova cerca una voce per ID ("firefox", "firefox.desktop", "kde-foo").
// La prima cartella che la contiene vince (XDG_DATA_HOME prima del sistema).
func Trova(id string) (*Voce, error) {
	if !strings.HasSuffix(id, ".desktop") {
		id += ".desktop"
	}
	for _, base := range cartelleApp() {
		if p := filepath.Join(base, id); fileEsiste(p) {
			return Leggi(p, id)
		}
		trovato := ""
		_ = filepath.WalkDir(base, func(p string, d fs.DirEntry, err error) error {
			if err != nil || trovato != "" {
				return nil
			}
			if !d.IsDir() && strings.HasSuffix(p, ".desktop") && IDDa(base, p) == id {
				trovato = p
			}
			return nil
		})
		if trovato != "" {
			return Leggi(trovato, id)
		}
	}
	return nil, fmt.Errorf("nessuna applicazione %q", strings.TrimSuffix(id, ".desktop"))
}

func fileEsiste(p string) bool {
	st, err := os.Stat(p)
	return err == nil && !st.IsDir()
}

// ---------------------------------------------------------------- Exec

// Dividi applica le regole di virgolette della chiave Exec: argomenti
// separati da spazi, tra virgolette doppie con \" \` \$ \\ come sequenze.
func Dividi(exec string) ([]string, error) {
	exec = sfuggi(exec)
	var arg []string
	var cur strings.Builder
	dentro, inizio := false, false
	for i := 0; i < len(exec); i++ {
		c := exec[i]
		switch {
		case dentro && c == '\\' && i+1 < len(exec) && strings.IndexByte("\"`$\\", exec[i+1]) >= 0:
			cur.WriteByte(exec[i+1])
			i++
		case c == '"':
			dentro = !dentro
			inizio = true
		case !dentro && (c == ' ' || c == '\t'):
			if cur.Len() > 0 || inizio {
				arg = append(arg, cur.String())
			}
			cur.Reset()
			inizio = false
		default:
			cur.WriteByte(c)
		}
	}
	if dentro {
		return nil, errors.New("Exec: virgolette non chiuse")
	}
	if cur.Len() > 0 || inizio {
		arg = append(arg, cur.String())
	}
	return arg, nil
}

// Espandi sostituisce i codici di campo: %f %u (un file/URL: con più
// argomenti si lancia più volte), %F %U (tutti), %i (--icon ICONA),
// %c (nome), %k (file della voce), %% (%). I codici deprecati spariscono.
// Restituisce una o più righe di comando.
func Espandi(v *Voce, exec string, file []string) ([][]string, error) {
	arg, err := Dividi(exec)
	if err != nil {
		return nil, err
	}
	if len(arg) == 0 {
		return nil, errors.New("Exec vuoto")
	}
	singolo := false
	for _, a := range arg {
		if a == "%f" || a == "%u" {
			singolo = true
		}
	}
	giri := [][]string{file}
	if singolo && len(file) > 1 {
		giri = nil
		for _, f := range file {
			giri = append(giri, []string{f})
		}
	}
	var out [][]string
	for _, fl := range giri {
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
				if v.Icona != "" {
					cmd = append(cmd, "--icon", v.Icona)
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
					b.WriteString(v.Nome)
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
func Comandi(v *Voce, azione string, file []string, term func(string, ...string) []string) ([][]string, error) {
	if v.Tipo != "" && v.Tipo != "Application" {
		return nil, fmt.Errorf("%s: tipo %q, non un'applicazione", v.ID, v.Tipo)
	}
	execStr := v.Exec
	if azione != "" {
		trovata := false
		for _, a := range v.Azioni {
			if a.ID == azione {
				execStr, trovata = a.Exec, true
			}
		}
		if !trovata {
			return nil, fmt.Errorf("%s: nessuna azione %q", v.ID, azione)
		}
	}
	if execStr == "" {
		return nil, fmt.Errorf("%s: manca Exec", v.ID)
	}
	cmds, err := Espandi(v, execStr, file)
	if err != nil {
		return nil, fmt.Errorf("%s: %w", v.ID, err)
	}
	if v.Terminale && term != nil {
		for i, c := range cmds {
			cmds[i] = term(v.Nome, c...)
		}
	}
	return cmds, nil
}

// --------------------------------------------------------------- autostart

// Autostart restituisce le voci da avviare all'accesso: XDG_CONFIG_HOME/
// autostart vince su XDG_CONFIG_DIRS/*/autostart a parità di nome; si
// saltano Hidden, quelle per altri desktop, quelle senza TryExec e quelle
// disattivate (X-GNOME-Autostart-enabled=false).
func Autostart() []*Voce {
	cartelle := []string{filepath.Join(ConfigHome(), "autostart")}
	for _, d := range ConfigDirs() {
		cartelle = append(cartelle, filepath.Join(d, "autostart"))
	}
	viste := map[string]bool{}
	var v []*Voce
	for _, c := range cartelle {
		file, _ := filepath.Glob(filepath.Join(c, "*.desktop"))
		sort.Strings(file)
		for _, f := range file {
			nome := filepath.Base(f)
			if viste[nome] {
				continue
			}
			viste[nome] = true
			voce, err := Leggi(f, nome)
			if err != nil || voce.Nascosta || !voce.Autostart || !voce.Visibile() || !voce.Installata() {
				continue
			}
			v = append(v, voce)
		}
	}
	return v
}

// Tutte elenca le applicazioni installate e visibili (per ID, la prima
// cartella vince).
func Tutte() []*Voce {
	viste := map[string]bool{}
	var out []*Voce
	for _, base := range cartelleApp() {
		_ = filepath.WalkDir(base, func(p string, d fs.DirEntry, err error) error {
			if err != nil || d.IsDir() || !strings.HasSuffix(p, ".desktop") {
				return nil
			}
			id := IDDa(base, p)
			if viste[id] {
				return nil
			}
			viste[id] = true
			v, err := Leggi(p, id)
			if err != nil || v.Tipo != "Application" || v.Nascosta {
				return nil
			}
			out = append(out, v)
			return nil
		})
	}
	return out
}
