// Package mime — Guido Cauli <guido.cauli@gmail.com>
//
// App predefinite per tipo di file (specifica XDG "mime-apps"): si leggono e
// si scrivono in ~/.config/mimeapps.list, [Default Applications].
package mime

import (
	"bufio"
	"os"
	"path/filepath"
	"sort"
	"strings"

	"corewm/internal/desktop"
)

// Categoria raggruppa i tipi che di solito si aprono con la stessa app.
type Category struct {
	ID    string   `json:"id"`
	Types []string `json:"types"`
}

// Categorie proposte nelle Impostazioni.
var Categories = []Category{
	{"browser", []string{"x-scheme-handler/http", "x-scheme-handler/https", "text/html", "application/xhtml+xml"}},
	{"mail", []string{"x-scheme-handler/mailto", "message/rfc822"}},
	{"file", []string{"inode/directory"}},
	{"text", []string{"text/plain", "text/markdown", "text/x-log", "application/x-shellscript", "text/x-python", "application/json", "application/x-yaml", "application/toml"}},
	{"pdf", []string{"application/pdf"}},
	{"images", []string{"image/png", "image/jpeg", "image/gif", "image/webp", "image/bmp", "image/tiff", "image/svg+xml"}},
	{"video", []string{"video/mp4", "video/x-matroska", "video/webm", "video/quicktime", "video/x-msvideo"}},
	{"audio", []string{"audio/mpeg", "audio/flac", "audio/ogg", "audio/x-wav", "audio/aac", "audio/mp4"}},
	{"archives", []string{"application/zip", "application/x-tar", "application/gzip", "application/x-compressed-tar", "application/x-7z-compressed", "application/x-xz-compressed-tar", "application/vnd.rar"}},
	{"documents", []string{"application/vnd.oasis.opendocument.text", "application/vnd.openxmlformats-officedocument.wordprocessingml.document", "application/msword", "application/rtf"}},
	{"spreadsheets", []string{"application/vnd.oasis.opendocument.spreadsheet", "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", "application/vnd.ms-excel", "text/csv"}},
	{"presentations", []string{"application/vnd.oasis.opendocument.presentation", "application/vnd.openxmlformats-officedocument.presentationml.presentation", "application/vnd.ms-powerpoint"}},
}

// File di mimeapps.list scritto da Core:WM.
func File() string { return filepath.Join(desktop.ConfigHome(), "mimeapps.list") }

// letture: i file mimeapps.list in ordine di precedenza (il primo vince).
func readings() []string {
	l := []string{
		filepath.Join(desktop.ConfigHome(), "corewm-mimeapps.list"),
		File(),
	}
	for _, d := range desktop.ConfigDirs() {
		l = append(l, filepath.Join(d, "corewm-mimeapps.list"), filepath.Join(d, "mimeapps.list"))
	}
	l = append(l, filepath.Join(desktop.DataHome(), "applications", "corewm-mimeapps.list"), filepath.Join(desktop.DataHome(), "applications", "mimeapps.list"))
	for _, d := range desktop.DataDirs() {
		// corewm-mimeapps.list: le app di Core:WM, installato con il desktop
		l = append(l, filepath.Join(d, "applications", "corewm-mimeapps.list"), filepath.Join(d, "applications", "mimeapps.list"))
	}
	return l
}

func section(path, name string) map[string][]string {
	m := map[string][]string{}
	f, err := os.Open(path)
	if err != nil {
		return m
	}
	defer f.Close()
	inside := false
	sc := bufio.NewScanner(f)
	for sc.Scan() {
		r := strings.TrimSpace(sc.Text())
		if strings.HasPrefix(r, "[") {
			inside = r == "["+name+"]"
			continue
		}
		if !inside || r == "" || strings.HasPrefix(r, "#") {
			continue
		}
		k, v, ok := strings.Cut(r, "=")
		if !ok {
			continue
		}
		for _, x := range strings.Split(v, ";") {
			if x = strings.TrimSpace(x); x != "" {
				m[strings.TrimSpace(k)] = append(m[strings.TrimSpace(k)], x)
			}
		}
	}
	return m
}

// Predefinita: l'app (id .desktop) che apre un tipo, o "".
func Default(kind string) string {
	for _, p := range readings() {
		if l := section(p, "Default Applications")[kind]; len(l) > 0 {
			for _, id := range l {
				if _, err := desktop.Find(id); err == nil {
					return id
				}
			}
		}
	}
	return ""
}

// ForFile: l'app che apre un file di quel tipo: la predefinita, altrimenti la
// prima compatibile (dichiarata, associata, di un tipo padre), o "". Un
// browser vale solo per ciò che sa mostrare, anche se è il predefinito: il
// resto lo ripasserebbe al sistema, cioè a sé stesso, all'infinito.
func ForFile(allOf []*desktop.Entry, kind string) string {
	byID := map[string]*desktop.Entry{}
	for _, v := range allOf {
		byID[v.ID] = v
	}
	good := func(id string) bool {
		v := byID[id]
		if v == nil {
			var err error
			if v, err = desktop.Find(id); err != nil {
				return false
			}
		}
		return !isBrowser(v) || Declares(v, kind) || browserShows(kind)
	}
	for _, k := range []string{kind, Canonical(kind)} {
		if id := Default(k); id != "" && good(id) {
			return id
		}
	}
	for _, a := range Compatible(allOf, kind) {
		if v := byID[a.ID]; v != nil && (!isBrowser(v) || a.Reason == ReasonDeclared || browserShows(kind)) {
			return a.ID
		}
	}
	return ""
}

func isBrowser(v *desktop.Entry) bool {
	for _, c := range v.Categories {
		if c == "WebBrowser" {
			return true
		}
	}
	return Declares(v, "x-scheme-handler/http")
}

// browserShows: i tipi che ogni browser apre da sé in una scheda
func browserShows(kind string) bool {
	switch kind {
	case "text/html", "application/xhtml+xml", "text/plain", "text/css", "text/xml", "text/javascript",
		"application/xml", "application/json", "application/pdf",
		"image/png", "image/jpeg", "image/gif", "image/webp", "image/svg+xml", "image/bmp", "image/avif", "image/x-icon", "image/vnd.microsoft.icon",
		"audio/mpeg", "audio/ogg", "audio/flac", "audio/wav", "audio/x-wav", "audio/webm", "audio/mp4", "audio/aac",
		"video/mp4", "video/webm", "video/ogg":
		return true
	}
	return false
}

// App che dichiarano di saper aprire almeno uno dei tipi.
type App struct {
	ID    string `json:"id"`
	Name  string `json:"name"`
	Icon  string `json:"icon"`
	Types int    `json:"types"` // quanti dei tipi della categoria apre
	Exec  string `json:"exec,omitempty"`
	// Compatible: perché l'app apre il tipo (declared, added, wildcard,
	// parent) e da dove (il jolly o il tipo padre)
	Reason string `json:"reason,omitempty"`
	Via    string `json:"via,omitempty"`
	Custom bool   `json:"custom,omitempty"`
}

// Candidate per un elenco di tipi, prima quelle che ne aprono di più.
func Candidate(allOf []*desktop.Entry, kinds []string) []App {
	var out []App
	for _, v := range allOf {
		n := 0
		for _, t := range kinds {
			for _, m := range v.Mime {
				if m == t {
					n++
					break
				}
			}
		}
		if n > 0 && v.Installed() {
			a := appOf(v)
			a.Types = n
			out = append(out, a)
		}
	}
	sort.Slice(out, func(i, j int) bool {
		if out[i].Types != out[j].Types {
			return out[i].Types > out[j].Types
		}
		return strings.ToLower(out[i].Name) < strings.ToLower(out[j].Name)
	})
	return out
}

// Imposta scrive l'app predefinita per i tipi in ~/.config/mimeapps.list,
// lasciando il resto del file com'è. id vuoto toglie la scelta.
func Set(kinds []string, id string) error {
	if id != "" && !strings.HasSuffix(id, ".desktop") {
		id += ".desktop"
	}
	// corewm-mimeapps.list in ~/.config ha la precedenza su mimeapps.list:
	// una scelta vecchia lì nasconderebbe la nuova
	if own := filepath.Join(desktop.ConfigHome(), "corewm-mimeapps.list"); fileExists(own) {
		for _, k := range kinds {
			if err := editListIn(own, "Default Applications", k, func([]string) []string { return nil }); err != nil {
				return err
			}
		}
	}
	path := File()
	b, err := os.ReadFile(path)
	if err != nil && !os.IsNotExist(err) {
		return err
	}
	rows := strings.Split(strings.TrimRight(string(b), "\n"), "\n")
	if len(b) == 0 {
		rows = nil
	}
	from := map[string]bool{}
	for _, t := range kinds {
		from[t] = true
	}
	var out []string
	begin, inside, doneOne := -1, false, false
	for _, r := range rows {
		t := strings.TrimSpace(r)
		if strings.HasPrefix(t, "[") {
			if inside && !doneOne {
				// prima delle righe vuote che chiudono la sezione
				empties := 0
				for len(out) > begin+1 && strings.TrimSpace(out[len(out)-1]) == "" {
					out = out[:len(out)-1]
					empties++
				}
				out = append(out, newOnes(kinds, id)...)
				for ; empties > 0; empties-- {
					out = append(out, "")
				}
				doneOne = true
			}
			inside = t == "[Default Applications]"
			if inside {
				begin = len(out)
			}
			out = append(out, r)
			continue
		}
		if inside {
			if k, _, ok := strings.Cut(t, "="); ok && from[strings.TrimSpace(k)] {
				continue // sostituita
			}
		}
		out = append(out, r)
	}
	if inside && !doneOne {
		// la sezione è l'ultima: si toglie una eventuale riga vuota finale
		for len(out) > begin+1 && strings.TrimSpace(out[len(out)-1]) == "" {
			out = out[:len(out)-1]
		}
		out = append(out, newOnes(kinds, id)...)
		doneOne = true
	}
	if !doneOne && id != "" {
		if len(out) > 0 {
			out = append(out, "")
		}
		out = append(out, "[Default Applications]")
		out = append(out, newOnes(kinds, id)...)
	}
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return err
	}
	tmp := path + ".corewm"
	if err := os.WriteFile(tmp, []byte(strings.Join(out, "\n")+"\n"), 0o644); err != nil {
		return err
	}
	return os.Rename(tmp, path)
}

func newOnes(kinds []string, id string) []string {
	if id == "" {
		return nil
	}
	l := make([]string, 0, len(kinds))
	for _, t := range kinds {
		l = append(l, t+"="+id+";")
	}
	return l
}

func fileExists(p string) bool { _, err := os.Stat(p); return err == nil }
