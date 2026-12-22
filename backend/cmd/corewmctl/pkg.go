// corewmctl — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Aggiornamenti e pacchetti (internal/pacchetti), per Impostazioni →
// Aggiornamenti:
//
//	corewmctl pkg info                      gestore, AUR, Flatpak, riavvio
//	corewmctl pkg updates                   aggiornamenti di sistema, AUR, Flatpak
//	corewmctl pkg search TESTO              repository e Flatpak
//	corewmctl pkg refresh|upgrade           indici e aggiornamento (root)
//	corewmctl pkg install|remove NOME…      pacchetti di sistema (root)
//	corewmctl pkg flatpak-upgrade
//	corewmctl pkg flatpak-install REMOTO ID…
//	corewmctl pkg flatpak-remove ID…
//	corewmctl pkg aur-upgrade               paru/yay -Sua nel terminale
//
// Le operazioni da root rilanciano corewmctl con pkexec; l'uscita del
// gestore dei pacchetti passa riga per riga.
package main

import (
	"context"
	"os"
	"os/exec"

	"corewm/internal/config"
	"corewm/internal/i18n"
	"corewm/internal/pacchetti"
)

const pkgForm = "pkg info|updates|search|refresh|upgrade|install|remove|flatpak-upgrade|flatpak-install|flatpak-remove|aur-upgrade …"

func cmdPkg(args []string) error {
	if len(args) == 0 {
		return i18n.Errorf("usage: corewmctl %s", pkgForm)
	}
	ctx := context.Background()
	g := pacchetti.Rileva()
	switch args[0] {
	case "info":
		return printJSON(struct {
			pacchetti.Gestore
			Riavvio bool `json:"reboot"`
		}{g, pacchetti.Riavvio(ctx, g)})
	case "updates":
		a, avvisi := pacchetti.Aggiornamenti(ctx, g)
		if a == nil {
			a = []pacchetti.Aggiornamento{}
		}
		return printJSON(map[string]any{"updates": a, "warnings": avvisi, "reboot": pacchetti.Riavvio(ctx, g)})
	case "search":
		if len(args) < 2 {
			return i18n.Errorf("usage: corewmctl pkg search TEXT")
		}
		p, avvisi, err := pacchetti.Cerca(ctx, g, args[1], 200)
		if err != nil {
			return err
		}
		if p == nil {
			p = []pacchetti.Pacchetto{}
		}
		return printJSON(map[string]any{"packages": p, "warnings": avvisi})
	case "refresh", "upgrade", "install", "remove":
		argv, env, err := pacchetti.Comando(g, args[0], args[1:])
		if err != nil {
			return err
		}
		if os.Geteuid() != 0 {
			return comeRoot("pkg", args)
		}
		if args[0] == "upgrade" && g.Sistema == "apt" {
			// apt aggiorna prima gli indici
			if err := passa([]string{"apt-get", "update"}, env); err != nil {
				return err
			}
		}
		return passa(argv, env)
	case "flatpak-upgrade", "flatpak-install", "flatpak-remove":
		if !g.Flatpak {
			return i18n.Errorf("flatpak not found")
		}
		op := args[0][len("flatpak-"):]
		remoto, nomi := "", args[1:]
		if op == "install" && len(nomi) > 0 {
			remoto, nomi = nomi[0], nomi[1:]
		}
		argv, err := pacchetti.ComandoFlatpak(op, remoto, nomi)
		if err != nil {
			return err
		}
		return passa(argv, nil)
	case "aur-upgrade":
		if g.AUR == "" {
			return i18n.Errorf("no AUR helper (paru or yay)")
		}
		cfg, err := config.Load()
		if err != nil {
			return err
		}
		// paru e yay chiedono conferme e sudo: nel terminale
		return inTerminal(cfg, "AUR", g.AUR, "-Sua")
	}
	return i18n.Errorf("usage: corewmctl %s", pkgForm)
}

// passa esegue il comando con l'uscita e lo stdin di corewmctl
func passa(argv, env []string) error {
	c := exec.Command(argv[0], argv[1:]...)
	c.Env = append(os.Environ(), env...)
	c.Stdin, c.Stdout, c.Stderr = nil, os.Stdout, os.Stderr
	if err := c.Run(); err != nil {
		if ee, ok := err.(*exec.ExitError); ok {
			return i18n.Errorf("%s exited with code %d", argv[0], ee.ExitCode())
		}
		return err
	}
	return nil
}
