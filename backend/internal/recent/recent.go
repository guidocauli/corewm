// Package recent legge i documenti recenti dal file standard
// ~/.local/share/recently-used.xbel (usato da GTK, Qt/KDE e molte app).
//
// Core:WM — Guido Cauli <guido.cauli@gmail.com>
// Licenza GPL-3.0
package recent

import (
	"encoding/xml"
	"net/url"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"
)

// Documento è un file recente.
type Document struct {
	Name   string    `json:"name"`
	Path   string    `json:"path"`
	Folder string    `json:"folder"`
	Data   time.Time `json:"date"`
	// Apps: le app che l'hanno aperto (nome e programma di Exec, in minuscolo)
	Apps []string `json:"apps,omitempty"`
}

type xbel struct {
	Bookmarks []struct {
		Href     string `xml:"href,attr"`
		Modified string `xml:"modified,attr"`
		Visited  string `xml:"visited,attr"`
		Apps     []struct {
			Name string `xml:"name,attr"`
			Exec string `xml:"exec,attr"`
		} `xml:"info>metadata>applications>application"`
	} `xml:"bookmark"`
}

// File restituisce il percorso del file xbel.
func File() string {
	if x := os.Getenv("XDG_DATA_HOME"); x != "" {
		return filepath.Join(x, "recently-used.xbel")
	}
	home, _ := os.UserHomeDir()
	return filepath.Join(home, ".local", "share", "recently-used.xbel")
}

// Leggi restituisce al massimo limite documenti locali ancora esistenti,
// dal più recente.
func Read(path string, limit int) ([]Document, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		if os.IsNotExist(err) {
			return []Document{}, nil
		}
		return nil, err
	}
	var x xbel
	if err := xml.Unmarshal(data, &x); err != nil {
		return nil, err
	}
	out := []Document{}
	seen := map[string]bool{}
	for _, b := range x.Bookmarks {
		if !strings.HasPrefix(b.Href, "file://") {
			continue
		}
		u, err := url.Parse(b.Href)
		if err != nil || u.Path == "" || seen[u.Path] {
			continue
		}
		if st, err := os.Stat(u.Path); err != nil || st.IsDir() {
			continue
		}
		seen[u.Path] = true
		t := parseDate(b.Visited)
		if m := parseDate(b.Modified); m.After(t) {
			t = m
		}
		d := Document{
			Name:   filepath.Base(u.Path),
			Path:   u.Path,
			Folder: filepath.Dir(u.Path),
			Data:   t,
		}
		for _, a := range b.Apps {
			if n := strings.ToLower(strings.TrimSpace(a.Name)); n != "" {
				d.Apps = append(d.Apps, n)
			}
			if p := ExecProgram(a.Exec); p != "" {
				d.Apps = append(d.Apps, p)
			}
		}
		out = append(out, d)
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Data.After(out[j].Data) })
	if limit > 0 && len(out) > limit {
		out = out[:limit]
	}
	return out, nil
}

func parseDate(s string) time.Time {
	for _, f := range []string{time.RFC3339Nano, time.RFC3339} {
		if t, err := time.Parse(f, s); err == nil {
			return t
		}
	}
	return time.Time{}
}

// ExecProgram: il nome del programma di una riga Exec ("'mousepad %u'",
// "/usr/bin/gimp-2.10 %U", "flatpak run org.gimp.GIMP" → mousepad, gimp-2.10,
// org.gimp.gimp), in minuscolo
func ExecProgram(exec string) string {
	f := strings.Fields(strings.Trim(strings.TrimSpace(exec), `'"`))
	if len(f) == 0 {
		return ""
	}
	if filepath.Base(f[0]) == "flatpak" {
		for _, x := range f[1:] {
			if x != "run" && !strings.HasPrefix(x, "-") {
				return strings.ToLower(x)
			}
		}
	}
	if filepath.Base(f[0]) == "env" {
		for _, x := range f[1:] {
			if !strings.Contains(x, "=") && !strings.HasPrefix(x, "-") {
				return strings.ToLower(filepath.Base(x))
			}
		}
	}
	return strings.ToLower(filepath.Base(strings.Trim(f[0], `'"`)))
}

// ForApp: i documenti aperti con un'app (nome o programma, in minuscolo)
func ForApp(docs []Document, names ...string) []Document {
	out := []Document{}
	for _, d := range docs {
		trovato := false
		for _, a := range d.Apps {
			for _, n := range names {
				if n != "" && a == n {
					trovato = true
				}
			}
		}
		if trovato {
			out = append(out, d)
		}
	}
	return out
}
