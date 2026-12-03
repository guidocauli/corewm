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

func fmServe(dir string) error {
	envVal := fm.Environment{
		SSH: func(name string) ([]string, error) {
			inv, err := hosts.Load(dir)
			if err != nil {
				return nil, err
			}
			g, _ := config.Load()
			return ssh.Args(inv.Resolve(name), g.SSH), nil
		},
		Terminal: func(title, folder string, argv ...string) error {
			g, _ := config.Load()
			if len(argv) == 0 || argv[0] == "" {
				argv = []string{"sh"}
			}
			c := config.TerminalWith(g.Terminal, title, argv...)
			return detachedIn(folder, c[0], c[1:]...)
		},
		Open: func(p string) error {
			if _, err := exec.LookPath("xdg-open"); err != nil {
				return err
			}
			return detached("xdg-open", p)
		},
		OpenWith: func(app, p string) error { return launch(app, "", []string{p}) },
		Host: func() []map[string]string {
			inv, err := hosts.Load(dir)
			if err != nil {
				return nil
			}
			out := []map[string]string{}
			for _, h := range inv.List() {
				// Core:File li apre via SFTP: niente host web o ftp
				if h.Protocol != "ssh" && h.Protocol != "sftp" {
					continue
				}
				out = append(out, map[string]string{"nome": h.Name, "gruppo": h.Group, "indirizzo": h.Address, "stato": h.State, "tipo": h.Kind})
			}
			return out
		},
	}
	s := fm.NewServer(envVal, os.Stdout)
	s.Serve(os.Stdin)
	return nil
}
