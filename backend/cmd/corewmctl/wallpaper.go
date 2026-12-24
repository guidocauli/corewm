// corewmctl — Guido Cauli <guido.cauli@gmail.com>
//
// wallpaper VOCE: uno sfondo al neon (neon:network…) disegnato con i colori
// del tema alla misura dello schermo. Il PNG sta in ~/.cache/corewm/sfondi:
// si rifà solo se cambiano voce, colori o misura.

package main

import (
	"crypto/sha256"
	"encoding/hex"
	"fmt"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"

	"corewm/internal/config"
	"corewm/internal/i18n"
	"corewm/internal/sfondi"
	"corewm/internal/themes"
)

// quanti disegni restano nella cache (monitor e temi usati di recente) e
// quante miniature di Inti
const (
	sfondiTenuti    = 10
	miniatureTenute = 60
)

func cmdWallpaper(dir string, args []string) error {
	if err := atLeast(args, 1, "wallpaper neon:network|cells|horizon|nodes[|cell=N][|seed=N][|glow=N] [--size WxH] [--colors BG,PANEL,LINE,PRIMARY,SECONDARY] [--out FILE]"); err != nil {
		return err
	}
	v, err := sfondi.Leggi(args[0])
	if err != nil {
		return err
	}
	var w, h int
	if _, err := fmt.Sscanf(flagValue(args, "--size", "1920x1080"), "%dx%d", &w, &h); err != nil {
		return i18n.Errorf("size: WIDTHxHEIGHT")
	}
	var c sfondi.Colori
	if s := flagValue(args, "--colors", ""); s != "" {
		p := strings.Split(s, ",")
		if len(p) != 5 {
			return i18n.Errorf("colors: five #rrggbb values separated by commas")
		}
		c = sfondi.Colori{Fondo: p[0], Pannello: p[1], Linea: p[2], Primo: p[3], Secondo: p[4]}
	} else {
		g, _ := config.Load()
		t, err := loadTheme(g, themes.Active(dir, g.Theme))
		if err != nil {
			return err
		}
		c = sfondi.Colori{Fondo: t.Colors.Background, Pannello: t.Colors.Panel, Linea: t.Colors.InactiveLine, Primo: t.Colors.Accent, Secondo: t.Colors.Critical}
	}
	out := flagValue(args, "--out", "")
	cache := ""
	if out == "" {
		base, err := os.UserCacheDir()
		if err != nil {
			return err
		}
		tenuti := sfondiTenuti
		cache = filepath.Join(base, "corewm", "sfondi")
		if h <= 400 {
			cache, tenuti = filepath.Join(cache, "mini"), miniatureTenute
		}
		k := sha256.Sum256([]byte(fmt.Sprintf("2 %+v %+v %dx%d", v, c, w, h)))
		out = filepath.Join(cache, v.Trama+"-"+hex.EncodeToString(k[:8])+".png")
		if _, err := os.Stat(out); err == nil {
			// usato adesso: la pulizia toglie i più vecchi
			now := time.Now()
			_ = os.Chtimes(out, now, now)
			fmt.Println(out)
			return nil
		}
		if err := os.MkdirAll(cache, 0o755); err != nil {
			return err
		}
		defer sfoltisci(cache, tenuti)
	}
	im, err := sfondi.Disegna(v, c, w, h)
	if err != nil {
		return err
	}
	// prima in un file a parte: chi legge non trova mai un'immagine a metà
	f, err := os.CreateTemp(filepath.Dir(out), ".sfondo-*")
	if err != nil {
		return err
	}
	defer os.Remove(f.Name())
	if err := sfondi.Scrivi(f, im); err != nil {
		f.Close()
		return err
	}
	if err := f.Close(); err != nil {
		return err
	}
	_ = os.Chmod(f.Name(), 0o644)
	if err := os.Rename(f.Name(), out); err != nil {
		return err
	}
	fmt.Println(out)
	return nil
}

func sfoltisci(dir string, tenuti int) {
	l, _ := filepath.Glob(filepath.Join(dir, "*.png"))
	if len(l) <= tenuti {
		return
	}
	eta := func(p string) time.Time {
		if i, err := os.Stat(p); err == nil {
			return i.ModTime()
		}
		return time.Time{}
	}
	sort.Slice(l, func(i, j int) bool { return eta(l[i]).After(eta(l[j])) })
	for _, p := range l[tenuti:] {
		_ = os.Remove(p)
	}
}
