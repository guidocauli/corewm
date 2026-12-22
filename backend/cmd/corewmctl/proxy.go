// corewmctl — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Il proxy di sistema (internal/proxy):
//
//	corewmctl net proxy                       la configurazione
//	corewmctl net proxy-set none
//	corewmctl net proxy-set manual [--http H] [--https H] [--ftp H] [--socks H] [--no-proxy LISTA]
//	corewmctl net proxy-set auto --pac URL
package main

import (
	"fmt"

	"corewm/internal/i18n"
	"corewm/internal/proxy"
)

func cmdProxy(args []string) error {
	if args[0] == "proxy" {
		p := proxy.Leggi()
		if jsonOut {
			return printJSON(p)
		}
		fmt.Printf("%s %s %s %s %s %s %s\n", p.Modo, p.HTTP, p.HTTPS, p.FTP, p.SOCKS, p.Esclusi, p.PAC)
		return nil
	}
	if len(args) < 2 {
		return i18n.Errorf("usage: corewmctl net proxy-set none|manual|auto [--http H] [--https H] [--ftp H] [--socks H] [--no-proxy LIST] [--pac URL]")
	}
	p := proxy.Proxy{Modo: args[1]}
	for i := 2; i < len(args); i++ {
		if i+1 >= len(args) {
			return i18n.Errorf("%s: value missing", args[i])
		}
		v := args[i+1]
		switch args[i] {
		case "--http":
			p.HTTP = v
		case "--https":
			p.HTTPS = v
		case "--ftp":
			p.FTP = v
		case "--socks":
			p.SOCKS = v
		case "--no-proxy":
			p.Esclusi = v
		case "--pac":
			p.PAC = v
		default:
			return i18n.Errorf("unknown option: %s", args[i])
		}
		i++
	}
	avvisi, err := proxy.Salva(p)
	if err != nil {
		return err
	}
	if jsonOut {
		return printJSON(map[string]any{"ok": true, "warnings": avvisi})
	}
	for _, a := range avvisi {
		fmt.Println(a)
	}
	return nil
}
