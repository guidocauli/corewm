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
type Categoria struct {
	ID   string   `json:"id"`
	Tipi []string `json:"tipi"`
}

// Categorie proposte nelle Impostazioni.
var Categorie = []Categoria{
	{"browser", []string{"x-scheme-handler/http", "x-scheme-handler/https", "text/html", "application/xhtml+xml"}},
	{"posta", []string{"x-scheme-handler/mailto", "message/rfc822"}},
	{"file", []string{"inode/directory"}},
	{"testo", []string{"text/plain", "text/markdown", "text/x-log", "application/x-shellscript", "text/x-python", "application/json", "application/x-yaml", "application/toml"}},
	{"pdf", []string{"application/pdf"}},
	{"immagini", []string{"image/png", "image/jpeg", "image/gif", "image/webp", "image/bmp", "image/tiff", "image/svg+xml"}},
	{"video", []string{"video/mp4", "video/x-matroska", "video/webm", "video/quicktime", "video/x-msvideo"}},
	{"audio", []string{"audio/mpeg", "audio/flac", "audio/ogg", "audio/x-wav", "audio/aac", "audio/mp4"}},
	{"archivi", []string{"application/zip", "application/x-tar", "application/gzip", "application/x-compressed-tar", "application/x-7z-compressed", "application/x-xz-compressed-tar", "application/vnd.rar"}},
	{"documenti", []string{"application/vnd.oasis.opendocument.text", "application/vnd.openxmlformats-officedocument.wordprocessingml.document", "application/msword", "application/rtf"}},
	{"fogli", []string{"application/vnd.oasis.opendocument.spreadsheet", "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", "application/vnd.ms-excel", "text/csv"}},
	{"presentazioni", []string{"application/vnd.oasis.opendocument.presentation", "application/vnd.openxmlformats-officedocument.presentationml.presentation", "application/vnd.ms-powerpoint"}},
}

// File di mimeapps.list scritto da Core:WM.
func File() string { return filepath.Join(desktop.ConfigHome(), "mimeapps.list") }

// letture: i file mimeapps.list in ordine di precedenza (il primo vince).
func letture() []string {
	l := []string{
		filepath.Join(desktop.ConfigHome(), "corewm-mimeapps.list"),
		File(),
	}
	for _, d := range desktop.ConfigDirs() {
		l = append(l, filepath.Join(d, "corewm-mimeapps.list"), filepath.Join(d, "mimeapps.list"))
	}
	l = append(l, filepath.Join(desktop.DataHome(), "applications", "mimeapps.list"))
	for _, d := range desktop.DataDirs() {
		l = append(l, filepath.Join(d, "applications", "mimeapps.list"))
	}
	return l
}

func sezione(path, nome string) map[string][]string {
	m := map[string][]string{}
	f, err := os.Open(path)
	if err != nil {
		return m
	}
	defer f.Close()
	dentro := false
	sc := bufio.NewScanner(f)
	for sc.Scan() {
		r := strings.TrimSpace(sc.Text())
		if strings.HasPrefix(r, "[") {
			dentro = r == "["+nome+"]"
			continue
		}
		if !dentro || r == "" || strings.HasPrefix(r, "#") {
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
func Predefinita(tipo string) string {
	for _, p := range letture() {
		if l := sezione(p, "Default Applications")[tipo]; len(l) > 0 {
			for _, id := range l {
				if _, err := desktop.Trova(id); err == nil {
					return id
				}
			}
		}
	}
	return ""
}

// App che dichiarano di saper aprire almeno uno dei tipi.
type App struct {
	ID    string `json:"id"`
	Nome  string `json:"nome"`
	Icona string `json:"icona"`
	Tipi  int    `json:"tipi"` // quanti dei tipi della categoria apre
}

// Candidate per un elenco di tipi, prima quelle che ne aprono di più.
func Candidate(tutte []*desktop.Voce, tipi []string) []App {
	var out []App
	for _, v := range tutte {
		n := 0
		for _, t := range tipi {
			for _, m := range v.Mime {
				if m == t {
					n++
					break
				}
			}
		}
		if n > 0 && v.Installata() {
			out = append(out, App{ID: v.ID, Nome: v.Nome, Icona: v.Icona, Tipi: n})
		}
	}
	sort.Slice(out, func(i, j int) bool {
		if out[i].Tipi != out[j].Tipi {
			return out[i].Tipi > out[j].Tipi
		}
		return strings.ToLower(out[i].Nome) < strings.ToLower(out[j].Nome)
	})
	return out
}

// Imposta scrive l'app predefinita per i tipi in ~/.config/mimeapps.list,
// lasciando il resto del file com'è. id vuoto toglie la scelta.
func Imposta(tipi []string, id string) error {
	if id != "" && !strings.HasSuffix(id, ".desktop") {
		id += ".desktop"
	}
	path := File()
	b, err := os.ReadFile(path)
	if err != nil && !os.IsNotExist(err) {
		return err
	}
	righe := strings.Split(strings.TrimRight(string(b), "\n"), "\n")
	if len(b) == 0 {
		righe = nil
	}
	da := map[string]bool{}
	for _, t := range tipi {
		da[t] = true
	}
	var out []string
	inizio, dentro, fatto := -1, false, false
	for _, r := range righe {
		t := strings.TrimSpace(r)
		if strings.HasPrefix(t, "[") {
			if dentro && !fatto {
				// prima delle righe vuote che chiudono la sezione
				vuote := 0
				for len(out) > inizio+1 && strings.TrimSpace(out[len(out)-1]) == "" {
					out = out[:len(out)-1]
					vuote++
				}
				out = append(out, nuove(tipi, id)...)
				for ; vuote > 0; vuote-- {
					out = append(out, "")
				}
				fatto = true
			}
			dentro = t == "[Default Applications]"
			if dentro {
				inizio = len(out)
			}
			out = append(out, r)
			continue
		}
		if dentro {
			if k, _, ok := strings.Cut(t, "="); ok && da[strings.TrimSpace(k)] {
				continue // sostituita
			}
		}
		out = append(out, r)
	}
	if dentro && !fatto {
		// la sezione è l'ultima: si toglie una eventuale riga vuota finale
		for len(out) > inizio+1 && strings.TrimSpace(out[len(out)-1]) == "" {
			out = out[:len(out)-1]
		}
		out = append(out, nuove(tipi, id)...)
		fatto = true
	}
	if !fatto && id != "" {
		if len(out) > 0 {
			out = append(out, "")
		}
		out = append(out, "[Default Applications]")
		out = append(out, nuove(tipi, id)...)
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

func nuove(tipi []string, id string) []string {
	if id == "" {
		return nil
	}
	l := make([]string, 0, len(tipi))
	for _, t := range tipi {
		l = append(l, t+"="+id+";")
	}
	return l
}
