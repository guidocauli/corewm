// luoghi.go — Core:WM — Guido Cauli <guido.cauli@gmail.com>
//
// I luoghi del selettore di file: la home, le cartelle dell'utente
// (user-dirs.dirs), i segnalibri GTK, i file system montati che servono
// (dischi, rimovibili, rete; non quelli del sistema) e la radice.
package portal

import (
	"bufio"
	"net/url"
	"os"
	"path/filepath"
	"strings"

	"corewm/internal/fm"
)

// Place è un luogo: nome, percorso e gruppo (vuoto per quelli dell'utente;
// bookmarks, drives, system).
type Place struct {
	Name  string `json:"name"`
	Path  string `json:"path"`
	Group string `json:"group"`
}

// cartelle del sistema: i montaggi qui sotto non sono luoghi
var sistema = []string{"/boot", "/efi", "/usr", "/var", "/opt", "/nix", "/gnu", "/snap", "/tmp", "/proc", "/sys", "/dev", "/run", "/etc", "/root"}

func configHome(home string) string {
	if d := os.Getenv("XDG_CONFIG_HOME"); d != "" {
		return d
	}
	return filepath.Join(home, ".config")
}

// Places raccoglie i luoghi; mountinfo è il contenuto di
// /proc/self/mountinfo (vuoto: si legge).
func Places(mountinfo string) []Place {
	home, _ := os.UserHomeDir()
	r := []Place{{Name: "Home", Path: home}}
	visti := map[string]bool{home: true}
	agg := func(p Place) {
		if p.Path == "" || visti[p.Path] {
			return
		}
		if st, err := os.Stat(p.Path); err != nil || !st.IsDir() {
			return
		}
		visti[p.Path] = true
		r = append(r, p)
	}
	// cartelle dell'utente (non Modelli e Pubblici)
	if f, err := os.Open(filepath.Join(configHome(home), "user-dirs.dirs")); err == nil {
		s := bufio.NewScanner(f)
		for s.Scan() {
			k, v, ok := strings.Cut(strings.TrimSpace(s.Text()), "=")
			if !ok || !strings.HasPrefix(k, "XDG_") || !strings.HasSuffix(k, "_DIR") || k == "XDG_TEMPLATES_DIR" || k == "XDG_PUBLICSHARE_DIR" {
				continue
			}
			v = strings.Trim(v, `"`)
			v = strings.Replace(v, "$HOME", home, 1)
			agg(Place{Name: filepath.Base(v), Path: v})
		}
		f.Close()
	}
	// segnalibri GTK: file:///percorso Nome
	for _, b := range []string{filepath.Join(configHome(home), "gtk-3.0", "bookmarks"), filepath.Join(home, ".gtk-bookmarks")} {
		f, err := os.Open(b)
		if err != nil {
			continue
		}
		s := bufio.NewScanner(f)
		for s.Scan() {
			u, nome, _ := strings.Cut(strings.TrimSpace(s.Text()), " ")
			if !strings.HasPrefix(u, "file://") {
				continue
			}
			x, err := url.Parse(u)
			if err != nil {
				continue
			}
			if nome == "" {
				nome = filepath.Base(x.Path)
			}
			agg(Place{Name: nome, Path: x.Path, Group: "bookmarks"})
		}
		f.Close()
		break
	}
	// file system montati
	if mountinfo == "" {
		if b, err := os.ReadFile("/proc/self/mountinfo"); err == nil {
			mountinfo = string(b)
		}
	}
	for _, m := range fm.ParseMountinfo(mountinfo, nil, nil) {
		if m.Point == "/" || (m.Category != "disk" && m.Category != "removable" && m.Category != "network") {
			continue
		}
		// sotto la home sì; sotto le cartelle del sistema no (tranne /run/media)
		escluso := false
		for _, s := range sistema {
			if m.Point == s || strings.HasPrefix(m.Point, s+"/") {
				escluso = !strings.HasPrefix(m.Point, "/run/media/")
				break
			}
		}
		if strings.HasPrefix(m.Point, home+"/") {
			escluso = false
		}
		if escluso || m.Point == home || strings.HasPrefix(home, m.Point+"/") {
			continue
		}
		agg(Place{Name: filepath.Base(m.Point), Path: m.Point, Group: "drives"})
	}
	r = append(r, Place{Name: "/", Path: "/", Group: "system"})
	return r
}
