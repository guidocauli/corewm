// corewmctl — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
package main

import (
	"os"
	"path/filepath"
	"testing"
)

func scriviIcona(t *testing.T, p string) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(p, []byte("x"), 0o644); err != nil {
		t.Fatal(err)
	}
}

func TestOriginalIcon(t *testing.T) {
	casa, sis := t.TempDir(), t.TempDir()
	scriviIcona(t, filepath.Join(sis, "icons/hicolor/48x48/apps/editor.png"))
	scriviIcona(t, filepath.Join(sis, "icons/hicolor/256x256/apps/editor.png"))
	scriviIcona(t, filepath.Join(sis, "icons/hicolor/scalable/apps/vett.svg"))
	scriviIcona(t, filepath.Join(sis, "icons/hicolor/32x32/apps/vett.png"))
	scriviIcona(t, filepath.Join(casa, "icons/hicolor/64x64/apps/mia.png"))
	scriviIcona(t, filepath.Join(sis, "icons/hicolor/scalable/apps/mia.svg"))
	scriviIcona(t, filepath.Join(sis, "pixmaps/vecchia.xpm"))
	scriviIcona(t, filepath.Join(sis, "icons/CoreHack-Neon/scalable/apps/solotema.svg"))
	ass := filepath.Join(sis, "opt/app/logo.png")
	scriviIcona(t, ass)
	basi := []string{casa, sis}
	for nome, vuole := range map[string]string{
		"editor":     filepath.Join(sis, "icons/hicolor/256x256/apps/editor.png"), // la più grande
		"vett":       filepath.Join(sis, "icons/hicolor/scalable/apps/vett.svg"),  // vettoriale prima
		"mia":        filepath.Join(casa, "icons/hicolor/64x64/apps/mia.png"),     // la propria cartella vince
		"vecchia":    filepath.Join(sis, "pixmaps/vecchia.xpm"),
		"editor.png": filepath.Join(sis, "icons/hicolor/256x256/apps/editor.png"),
		ass:          ass,
		"solotema":   "", // solo in un tema di icone: non è del programma
		"assente":    "",
		"/non/c/e":   "",
	} {
		if got := originalIcon(nome, basi); got != vuole {
			t.Errorf("%s: %q, voleva %q", nome, got, vuole)
		}
	}
}
