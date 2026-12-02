// fm.go — corewmctl — Guido Cauli <guido.cauli@gmail.com>
//
// fm-serve: il motore di Core:File (il file manager di Core:WM), a righe
// JSON su stdin e stdout.

package main

import (
	"os"
	"os/exec"

	"corewm/internal/config"
	"corewm/internal/fm"
	"corewm/internal/hosts"
	"corewm/internal/ssh"
)

func fmServi(dir string) error {
	amb := fm.Ambiente{
		SSH: func(nome string) ([]string, error) {
			inv, err := hosts.Carica(dir)
			if err != nil {
				return nil, err
			}
			g, _ := config.Carica()
			return ssh.Argomenti(inv.Risolvi(nome), g.SSH), nil
		},
		Terminale: func(titolo, cartella string, argv ...string) error {
			g, _ := config.Carica()
			if len(argv) == 0 || argv[0] == "" {
				argv = []string{"sh"}
			}
			c := config.TerminaleCon(g.Terminale, titolo, argv...)
			return staccatoIn(cartella, c[0], c[1:]...)
		},
		Apri: func(p string) error {
			if _, err := exec.LookPath("xdg-open"); err != nil {
				return err
			}
			return staccato("xdg-open", p)
		},
		ApriCon: func(app, p string) error { return lancia(app, "", []string{p}) },
		Host: func() []map[string]string {
			inv, err := hosts.Carica(dir)
			if err != nil {
				return nil
			}
			out := []map[string]string{}
			for _, h := range inv.Elenco() {
				// Core:File li apre via SFTP: niente host web o ftp
				if h.Protocollo != "ssh" && h.Protocollo != "sftp" {
					continue
				}
				out = append(out, map[string]string{"nome": h.Nome, "gruppo": h.Gruppo, "indirizzo": h.Indirizzo, "stato": h.Stato, "tipo": h.Tipo})
			}
			return out
		},
	}
	s := fm.NuovoServer(amb, os.Stdout)
	s.Servi(os.Stdin)
	return nil
}
