// clipin — da stdin agli appunti di sistema, e viceversa
// Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Eseguibile statico, senza dipendenze: lo stesso file va su qualunque
// distribuzione, anche sui server dove Core:WM non c'è. In Core:WM è anche
// "corewmctl clip". Il codice è in internal/clip.

package main

import (
	"os"

	"corewm/internal/clip"
	"corewm/internal/i18n"
)

var versione = "dev"

func main() {
	i18n.Set(i18n.FromEnv(), "")
	me, err := os.Executable()
	if err != nil {
		me = os.Args[0]
	}
	os.Exit(clip.Main(os.Args[1:], versione, me))
}
