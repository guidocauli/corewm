// Comandi per Inti (il centro di controllo dell'aspetto): scrittura dei
// temi dall'editor, importazione ed esportazione, avviso alla shell.
//
// corewmctl — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
package main

import (
	"encoding/json"
	"io"
	"os"
	"os/exec"
	"strings"

	"corewm/internal/comp"
	"corewm/internal/config"
	"corewm/internal/i18n"
	"corewm/internal/themes"
)

func cmdThemeEdit(dir, cmd string, args []string) error {
	userDir := config.Path("themes")
	switch cmd {
	case "theme-raw":
		// il tema com'è scritto, senza i colori scelti nelle impostazioni
		if err := atLeast(args, 1, "theme-raw NAME"); err != nil {
			return err
		}
		t, err := themes.Load(userDir, args[0])
		if err != nil {
			return err
		}
		return printJSON(t)

	case "theme-put":
		// il tema in JSON: da --data o dallo standard input; NAME vuoto = dal titolo
		name, data, activate := "", "", false
		for i := 0; i < len(args); i++ {
			switch a := args[i]; {
			case a == "--apply":
				activate = true
			case a == "--data" && i+1 < len(args):
				i++
				data = args[i]
			case strings.HasPrefix(a, "--"):
				return i18n.Errorf("theme-put: unknown argument: %s", a)
			case name == "":
				name = a
			default:
				return i18n.Errorf("theme-put: unknown argument: %s", a)
			}
		}
		if data == "" {
			b, err := io.ReadAll(io.LimitReader(os.Stdin, 256<<10))
			if err != nil {
				return err
			}
			data = string(b)
		}
		var t themes.Theme
		if err := json.Unmarshal([]byte(data), &t); err != nil {
			return i18n.Errorf("theme-put: invalid JSON: %w", err)
		}
		t, err := themes.Put(userDir, name, t)
		if err != nil {
			return err
		}
		g, _ := config.Load()
		if activate || themes.Active(dir, g.Theme) == t.Name {
			if err := activateEdited(dir, userDir, t.Name); err != nil {
				return err
			}
			// il tema attivo, con i colori ricalcolati
			if t2, err := loadTheme(g, t.Name); err == nil {
				t = t2
			}
		} else {
			// un tema nuovo: la shell aggiorna l'elenco
			notifyShellTheme()
		}
		return printJSON(t)

	case "theme-export":
		if err := atLeast(args, 1, "theme-export NAME [FILE]"); err != nil {
			return err
		}
		path := "-"
		if len(args) > 1 {
			path = args[1]
		}
		return themes.Export(userDir, args[0], path, os.Stdout)

	case "theme-import":
		if err := atLeast(args, 1, "theme-import FILE [--replace]"); err != nil {
			return err
		}
		t, err := themes.Import(userDir, args[0], len(args) > 1 && args[1] == "--replace")
		if err != nil {
			return err
		}
		g, _ := config.Load()
		if themes.Active(dir, g.Theme) == t.Name {
			if err := activateEdited(dir, userDir, t.Name); err != nil {
				return err
			}
		}
		if themes.Active(dir, g.Theme) != t.Name {
			notifyShellTheme()
		}
		return printJSON(t)
	}
	return i18n.E("cli.unknown", cmd)
}

// attivaModificato: il tema scritto dall'editor diventa (o resta) quello
// attivo. I colori scelti nelle impostazioni (primario, secondario, singoli)
// si tolgono: l'editor li ha già nel tema, e sopra lo nasconderebbero.
func activateEdited(dir, userDir, name string) error {
	g, _ := config.Load()
	if g.PrimaryColor != "" {
		_ = config.Set("primary_color", "")
	}
	if g.SecondaryColor != "" {
		_ = config.Set("secondary_color", "")
	}
	for k := range g.ThemeColors {
		_ = config.Set("colori_tema."+k, "")
	}
	// riscrivere il file "theme" fa rileggere il tema a ION
	if err := themes.SetActive(dir, userDir, name); err != nil {
		return err
	}
	g, _ = config.Load()
	if t, err := loadTheme(g, name); err == nil {
		harmonize(t)
	}
	return nil
}

// avvisaShellTema: la shell di questa sessione rilegge tema e temi (Inti e
// corewmctl cambiano il tema senza passare dalla shell). Non si aspetta:
// senza shell la chiamata fallisce da sola.
func notifyShellTheme() { notifyShell("theme", "reload") }

// avvisaShell chiama una funzione IPC della shell di questa sessione, senza
// aspettarla.
func notifyShell(call ...string) {
	// fuori da una sessione grafica non c'è una shell da avvisare
	if comp.Socket() == "" && os.Getenv("WAYLAND_DISPLAY") == "" {
		return
	}
	q, err := exec.LookPath("qs")
	if err != nil {
		return
	}
	c := exec.Command(q, comp.ShellArgs(call...)...)
	_ = c.Start()
}
