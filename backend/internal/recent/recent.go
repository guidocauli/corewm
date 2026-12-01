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
type Documento struct {
	Nome     string    `json:"nome"`
	Percorso string    `json:"percorso"`
	Cartella string    `json:"cartella"`
	Data     time.Time `json:"data"`
}

type xbel struct {
	Bookmarks []struct {
		Href     string `xml:"href,attr"`
		Modified string `xml:"modified,attr"`
		Visited  string `xml:"visited,attr"`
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
func Leggi(path string, limite int) ([]Documento, error) {
	data, err := os.ReadFile(path)
	if err != nil {
		if os.IsNotExist(err) {
			return []Documento{}, nil
		}
		return nil, err
	}
	var x xbel
	if err := xml.Unmarshal(data, &x); err != nil {
		return nil, err
	}
	out := []Documento{}
	visti := map[string]bool{}
	for _, b := range x.Bookmarks {
		if !strings.HasPrefix(b.Href, "file://") {
			continue
		}
		u, err := url.Parse(b.Href)
		if err != nil || u.Path == "" || visti[u.Path] {
			continue
		}
		if st, err := os.Stat(u.Path); err != nil || st.IsDir() {
			continue
		}
		visti[u.Path] = true
		t := parseData(b.Visited)
		if m := parseData(b.Modified); m.After(t) {
			t = m
		}
		out = append(out, Documento{
			Nome:     filepath.Base(u.Path),
			Percorso: u.Path,
			Cartella: filepath.Dir(u.Path),
			Data:     t,
		})
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Data.After(out[j].Data) })
	if limite > 0 && len(out) > limite {
		out = out[:limite]
	}
	return out, nil
}

func parseData(s string) time.Time {
	for _, f := range []string{time.RFC3339Nano, time.RFC3339} {
		if t, err := time.Parse(f, s); err == nil {
			return t
		}
	}
	return time.Time{}
}
