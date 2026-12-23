// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0

package fonts

import (
	"os"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
)

// Grid: CoreHack Mono disegnato sulla griglia dei pixel, un font per corpo
// fisico (CHM-18.ttf e CHM-18b.ttf per 18 pixel reali). Alle scale frazionarie
// le app QML lo usano al posto del font normale, che lì risulta sfocato.
type Grid struct {
	Dir string `json:"dir"`
	// Scale: la scala dei monitor accesi, 0 se sono diverse o non si sa
	Scale float64 `json:"scale"`
	// Sizes: i corpi con Regular e Bold
	Sizes []float64 `json:"sizes"`
}

// gridDirs: dove può stare la cartella, a partire dall'eseguibile
// (PREFIX/bin/corewmctl; quello di Seraph è in SISTEMA/lib/corewm).
func gridDirs() []string {
	if d := os.Getenv("COREWM_GRIGLIA"); d != "" {
		return []string{d}
	}
	var out []string
	if exe, err := os.Executable(); err == nil {
		if real, err := filepath.EvalSymlinks(exe); err == nil {
			exe = real
		}
		d := filepath.Dir(exe)
		out = append(out,
			filepath.Join(d, "../share/corewm/griglia"),
			filepath.Join(d, "../../share/corewm/seraph/griglia"),
			filepath.Join(d, "../../share/corewm/griglia"))
	}
	return append(out, "/usr/local/share/corewm/griglia", "/usr/share/corewm/griglia")
}

// FindGrid cerca i font sulla griglia; nil se non ci sono.
func FindGrid() *Grid {
	for _, d := range gridDirs() {
		if s := gridSizes(d); len(s) > 0 {
			return &Grid{Dir: filepath.Clean(d), Sizes: s}
		}
	}
	return nil
}

func gridSizes(dir string) []float64 {
	entries, err := os.ReadDir(dir)
	if err != nil {
		return nil
	}
	names := map[string]bool{}
	for _, e := range entries {
		names[e.Name()] = true
	}
	var out []float64
	for n := range names {
		s, ok := strings.CutPrefix(n, "CHM-")
		if s, ok2 := strings.CutSuffix(s, ".ttf"); ok && ok2 && names["CHM-"+s+"b.ttf"] {
			if v, err := strconv.ParseFloat(s, 64); err == nil {
				out = append(out, v)
			}
		}
	}
	sort.Float64s(out)
	return out
}
