// fm.go — corewmctl — Guido Cauli <guido.cauli@gmail.com>
//
// fm-serve: il motore di Core:File (il file manager di Core:WM), a righe
// JSON su stdin e stdout.

package main

import (
	"os"
	"os/exec"
	"path/filepath"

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
		Run: func(folder string, argv ...string) error {
			return detachedIn(folder, argv[0], argv[1:]...)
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
				// solo gli host con un file system da sfogliare: SFTP (nel
				// pannello) e FTP (GVfs); niente ssh, http, https
				if h.Protocol != "sftp" && h.Protocol != "ftp" {
					continue
				}
				out = append(out, map[string]string{"name": h.Name, "group": h.Group, "address": h.Address, "state": h.State,
					"type": h.Kind, "protocol": h.Protocol, "url": h.URL})
			}
			return out
		},
	}
	envVal.MountsFile = filepath.Join(config.Dir(), "mounts.toml")
	s := fm.NewServer(envVal, os.Stdout)
	s.Serve(os.Stdin)
	return nil
}
