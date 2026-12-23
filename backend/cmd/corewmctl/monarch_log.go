// corewmctl — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// corewmctl monarch logs-serve: i log di più host insieme per Monarch
// (internal/registri): richieste JSON su stdin, eventi JSON su stdout.
package main

import (
	"context"
	"os"

	"corewm/internal/registri"
	"corewm/internal/remoto"
)

func logsServe(dir string) error {
	return registri.Servi(context.Background(), os.Stdin, os.Stdout, func(nome string) (*remoto.Host, error) { return remoto.Apri(dir, nome) })
}
