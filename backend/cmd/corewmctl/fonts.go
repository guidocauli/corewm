// corewmctl — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// I caratteri dell'interfaccia (Impostazioni → Aspetto → Caratteri):
//
//	corewmctl fonts                      le zone con famiglia e corpo scelti
//	corewmctl fonts list [--mono]        le famiglie installate
//	corewmctl fonts set ZONA FAMIGLIA|- [CORPO|-]   «-» = default
//	corewmctl fonts reset [ZONA]         torna al default (una zona o tutte)
package main

import (
	"fmt"

	"corewm/internal/config"
	"corewm/internal/fonts"
	"corewm/internal/i18n"
	"corewm/internal/themes"
)

const fontsForm = "fonts [list [--mono] | set ZONE FAMILY|- [SIZE|-] | reset [ZONE]]"

func cmdFonts(dir string, args []string) error {
	usage := func() error { return i18n.Errorf("usage: corewmctl %s", fontsForm) }
	put := func(key, value string) error {
		return config.Set("fonts."+key, value, i18n.T("cli.local_config_1"), i18n.T("cli.local_config_2"))
	}
	known := func(id string) bool {
		for _, z := range config.FontZones {
			if z.ID == id {
				return true
			}
		}
		return false
	}
	if len(args) == 0 {
		g, err := config.Load()
		if err != nil {
			return err
		}
		chosen := g.FontsByZone()
		if jsonOut {
			return printJSON(map[string]any{"zones": config.FontZones, "fonts": chosen})
		}
		for _, z := range config.FontZones {
			f := chosen[z.ID]
			fam, size := f.Family, "default"
			if fam == "" {
				fam = "default"
			}
			if f.Size > 0 {
				size = fmt.Sprintf("%g %s", f.Size, z.Unit)
			}
			fmt.Printf("%-14s %-28s %s\n", z.ID, fam, size)
		}
		return nil
	}
	switch args[0] {
	case "list":
		l, err := fonts.Families()
		if err != nil {
			return err
		}
		mono := len(args) > 1 && args[1] == "--mono"
		out := []fonts.Family{}
		for _, f := range l {
			if !mono || f.Mono {
				out = append(out, f)
			}
		}
		if jsonOut {
			return printJSON(out)
		}
		for _, f := range out {
			fmt.Println(f.Name)
		}
		return nil
	case "set":
		if len(args) < 3 || len(args) > 4 || !known(args[1]) {
			return usage()
		}
		value := func(v string) string {
			if v == "-" {
				return ""
			}
			return v
		}
		// prima si controllano tutte e due: o si scrivono entrambe o nessuna
		fam, size := value(args[2]), ""
		if fam != "" {
			if _, err := config.ValidateFonts(args[1], fam); err != nil {
				return err
			}
		}
		if len(args) == 4 {
			if size = value(args[3]); size != "" {
				if _, err := config.ValidateFonts(args[1]+"_size", size); err != nil {
					return err
				}
			}
		}
		if err := put(args[1], fam); err != nil {
			return err
		}
		if len(args) == 4 {
			if err := put(args[1]+"_size", size); err != nil {
				return err
			}
		}
	case "reset":
		if len(args) > 2 || len(args) == 2 && !known(args[1]) {
			return usage()
		}
		for _, z := range config.FontZones {
			if len(args) == 2 && args[1] != z.ID {
				continue
			}
			for _, k := range []string{z.ID, z.ID + "_size"} {
				if err := put(k, ""); err != nil {
					return err
				}
			}
		}
	default:
		return usage()
	}
	g, err := config.Load()
	if err != nil {
		return err
	}
	if err := fontsChanged(dir, g); err != nil {
		return err
	}
	if !jsonOut {
		notifyShell("config", "reload")
		return nil
	}
	return printJSON(g)
}

// fontsChanged: ION rilegge il tema (con le zone) quando il file "theme"
// cambia, la shell quando glielo si dice; le app GTK da gsettings.
func fontsChanged(dir string, g config.General) error {
	if err := themes.SetActive(dir, config.Path("themes"), themes.Active(dir, g.Theme)); err != nil {
		return err
	}
	notifyShellTheme()
	return fonts.ApplyApps(g)
}
