// corewmctl — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Accessibilità (internal/accessibilita e ION), per Impostazioni →
// Accessibilità e le scorciatoie:
//
//	corewmctl a11y status
//	corewmctl a11y apply                 app GTK/Qt/X11: cursore, testo, contrasto, animazioni, lettore
//	corewmctl a11y set CHIAVE [VALORE]   [accessibility] e poi apply
//	corewmctl a11y zoom in|out|reset|N   la lente di ION
//	corewmctl a11y filter                spegne e riaccende il filtro colore
//	corewmctl a11y flash                 un lampo dello schermo
//	corewmctl a11y reader on|off|toggle  Orca
//	corewmctl a11y keys                  tasti da stdin ("press 30", "release 30"; codici evdev)
package main

import (
	"bufio"
	"os"
	"strconv"
	"strings"

	"corewm/internal/accessibilita"
	"corewm/internal/comp"
	"corewm/internal/config"
	"corewm/internal/i18n"
)

const a11yForm = "a11y status|apply|set|zoom|filter|flash|reader|keys …"

func cmdA11y(args []string) error {
	if len(args) == 0 {
		return i18n.Errorf("usage: corewmctl %s", a11yForm)
	}
	arg := func(i int) string {
		if i < len(args) {
			return args[i]
		}
		return ""
	}
	applica := func() error {
		g, err := config.Load()
		if err != nil {
			return err
		}
		avvisi := accessibilita.Applica(g)
		if avvisi == nil {
			avvisi = []string{}
		}
		return printJSON(map[string]any{"ok": true, "warnings": avvisi})
	}
	switch args[0] {
	case "status":
		g, err := config.Load()
		if err != nil {
			return err
		}
		c := g.Accessibility
		if c == nil {
			c = map[string]string{}
		}
		return printJSON(map[string]any{"state": accessibilita.Leggi(), "config": c})
	case "apply":
		return applica()
	case "set":
		if arg(1) == "" {
			return i18n.Errorf("usage: corewmctl a11y set KEY [VALUE]")
		}
		if err := config.Set("accessibility."+arg(1), strings.Join(args[2:], " "), i18n.T("cli.local_config_1"), i18n.T("cli.local_config_2")); err != nil {
			return err
		}
		// ION rilegge la configurazione da sé (controlla i file ogni secondo)
		return applica()
	case "zoom":
		r := map[string]any{"cmd": "zoom"}
		switch v := arg(1); v {
		case "in", "out", "reset":
			r["action"] = v
		case "":
		default:
			f, err := strconv.ParseFloat(v, 64)
			if err != nil {
				return i18n.Errorf("usage: corewmctl a11y zoom in|out|reset|N")
			}
			r["action"], r["value"] = "set", f
		}
		var z map[string]any
		if err := comp.Ask(r, &z); err != nil {
			return err
		}
		return printJSON(z)
	case "filter":
		var z map[string]any
		if err := comp.Ask(map[string]any{"cmd": "color-filter", "action": "toggle"}, &z); err != nil {
			return err
		}
		return printJSON(z)
	case "flash":
		return comp.Command("flash", map[string]any{"always": true})
	case "reader":
		attivo := accessibilita.Leggi().OrcaAttivo
		acceso := !attivo
		switch arg(1) {
		case "on":
			acceso = true
		case "off":
			acceso = false
		}
		if err := accessibilita.Lettore(acceso); err != nil {
			return err
		}
		// il lettore acceso resta acceso alle sessioni dopo (scritto solo se è partito)
		_ = config.Set("accessibility.screen_reader", map[bool]string{true: "true", false: ""}[acceso], i18n.T("cli.local_config_1"), i18n.T("cli.local_config_2"))
		if g, err := config.Load(); err == nil {
			accessibilita.Applica(g)
		}
		return printJSON(map[string]bool{"running": acceso})
	case "keys":
		// la tastiera a schermo della shell: un processo, molti tasti
		sc := bufio.NewScanner(os.Stdin)
		for sc.Scan() {
			c := strings.Fields(sc.Text())
			if len(c) != 2 || (c[0] != "press" && c[0] != "release") {
				continue
			}
			n, err := strconv.Atoi(c[1])
			if err != nil || n < 1 || n > 767 {
				continue
			}
			if err := comp.Command("key", map[string]any{"code": n, "state": c[0]}); err != nil {
				return err
			}
		}
		return sc.Err()
	}
	return i18n.Errorf("usage: corewmctl %s", a11yForm)
}
