// corewmctl — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
//	corewmctl app-icons
//
// Le icone che le app installano da sé, per app_icons = "original": per ogni
// nome di icona delle voci .desktop (e delle loro azioni) il file nel tema
// hicolor (dove i programmi mettono la propria icona), in pixmaps o il
// percorso assoluto scritto nel .desktop. La shell le preferisce a quelle del
// tema di icone e usa il tema solo per i nomi che qui mancano.
//
// Scrive ~/.cache/corewm/icone-originali.json ({"firefox": "/usr/share/…"})
// solo se è cambiato; lo lancia la shell all'avvio e apps-refresh.
package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"

	"corewm/internal/desktop"
)

// dimensioni di hicolor, dalla più grande (le vettoriali prima di tutte)
var hicolorSizes = []string{"scalable", "1024x1024", "512x512", "256x256", "192x192", "128x128", "96x96", "72x72", "64x64", "48x48", "36x36", "32x32", "24x24", "22x22", "16x16"}

// iconBases: le cartelle dove cercare, la propria prima di quelle di sistema.
func iconBases() []string {
	v := []string{desktop.DataHome()}
	v = append(v, desktop.DataDirs()...)
	seen := map[string]bool{}
	out := v[:0]
	for _, d := range v {
		if d != "" && !seen[d] {
			seen[d] = true
			out = append(out, d)
		}
	}
	return out
}

func isFile(p string) bool {
	st, err := os.Stat(p)
	return err == nil && !st.IsDir() && st.Size() > 0
}

// originalIcon: il file dell'icona del programma, o "" se non ne installa una.
func originalIcon(name string, bases []string) string {
	if name == "" {
		return ""
	}
	if filepath.IsAbs(name) {
		if isFile(name) {
			return name
		}
		return ""
	}
	// "nome.png" nel .desktop: la specifica vuole il nome senza estensione
	name = strings.TrimSuffix(strings.TrimSuffix(strings.TrimSuffix(name, ".png"), ".svg"), ".xpm")
	if strings.ContainsRune(name, '/') {
		return ""
	}
	for _, b := range bases {
		for _, size := range hicolorSizes {
			exts := []string{".png", ".svg"}
			if size == "scalable" {
				exts = []string{".svg", ".svgz"}
			}
			for _, ext := range exts {
				if p := filepath.Join(b, "icons", "hicolor", size, "apps", name+ext); isFile(p) {
					return p
				}
			}
		}
	}
	for _, b := range bases {
		for _, ext := range []string{".svg", ".png", ".xpm"} {
			if p := filepath.Join(b, "pixmaps", name+ext); isFile(p) {
				return p
			}
		}
	}
	return ""
}

// originalIcons: nome dell'icona → file, per tutte le voci .desktop.
func originalIcons() map[string]string {
	bases := iconBases()
	out := map[string]string{}
	add := func(name string) {
		if name == "" {
			return
		}
		if _, done := out[name]; done {
			return
		}
		if p := originalIcon(name, bases); p != "" {
			out[name] = p
		}
	}
	for _, e := range desktop.All() {
		add(e.Icon)
		for _, a := range e.Actions {
			add(a.Icon)
		}
	}
	return out
}

func originalIconsFile() string {
	c := os.Getenv("XDG_CACHE_HOME")
	if c == "" {
		h, _ := os.UserHomeDir()
		c = filepath.Join(h, ".cache")
	}
	return filepath.Join(c, "corewm", "icone-originali.json")
}

// writeOriginalIcons scrive il file solo se il contenuto cambia (la shell lo
// osserva: riscriverlo uguale la farebbe rileggere per niente).
func writeOriginalIcons() (int, error) {
	m := originalIcons()
	keys := make([]string, 0, len(m))
	for k := range m {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	ordered := make(map[string]string, len(m))
	for _, k := range keys {
		ordered[k] = m[k]
	}
	data, err := json.MarshalIndent(ordered, "", " ")
	if err != nil {
		return 0, err
	}
	f := originalIconsFile()
	if old, err := os.ReadFile(f); err == nil && bytes.Equal(old, data) {
		return len(m), nil
	}
	if err := os.MkdirAll(filepath.Dir(f), 0o755); err != nil {
		return 0, err
	}
	tmp := f + ".nuovo"
	if err := os.WriteFile(tmp, data, 0o644); err != nil {
		return 0, err
	}
	return len(m), os.Rename(tmp, f)
}

func cmdAppIcons(args []string) error {
	n, err := writeOriginalIcons()
	if err != nil {
		return err
	}
	fmt.Println(n)
	return nil
}
