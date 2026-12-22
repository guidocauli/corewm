// corewmctl — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Il motore di Core:view (internal/vista), sempre in JSON:
//
//	corewmctl view info FILE.pdf            pagine (misure, rotazione) e metadati
//	corewmctl view page FILE.pdf N LARGH    disegna la pagina N (PNG nella cache)
//	corewmctl view text FILE.pdf N          parole della pagina con le posizioni
//	corewmctl view search FILE.pdf TESTO    corrispondenze in tutto il documento
//	corewmctl view outline FILE.pdf         indice e collegamenti
//	corewmctl view exif FILE                dati EXIF di una foto
//	corewmctl view convert FILE             HEIC, AVIF, JPEG XL, RAW in PNG
//	corewmctl view file FILE                misura e data di modifica
//
// Gli errori: {"error": …} e uscita 1.
package main

import (
	"os"
	"strconv"

	"corewm/internal/i18n"
	"corewm/internal/vista"
)

const viewForm = "view info|page|text|search|outline|exif|convert|file FILE [N [WIDTH]|TEXT]"

func cmdView(args []string) error {
	if len(args) < 2 {
		return i18n.Errorf("usage: corewmctl %s", viewForm)
	}
	az, file := args[0], args[1]
	numero := func(i int) (int, error) {
		if len(args) <= i {
			return 0, i18n.Errorf("usage: corewmctl %s", viewForm)
		}
		n, err := strconv.Atoi(args[i])
		if err != nil || n < 1 {
			return 0, i18n.Errorf("%q is not a number", args[i])
		}
		return n, nil
	}
	var v any
	var err error
	switch az {
	case "info":
		v, err = vista.InfoPDF(file)
	case "page":
		var n, l int
		if n, err = numero(2); err == nil {
			if l, err = numero(3); err == nil {
				var p string
				p, err = vista.DisegnaPagina(file, n, l)
				v = map[string]string{"path": p}
			}
		}
	case "text":
		var n int
		if n, err = numero(2); err == nil {
			v, err = vista.TestoPagina(file, n)
		}
	case "search":
		if len(args) < 3 {
			return i18n.Errorf("usage: corewmctl %s", viewForm)
		}
		v, err = vista.Cerca(file, args[2], 2000)
	case "outline":
		v, err = vista.LeggiStruttura(file)
	case "exif":
		v, err = vista.LeggiExif(file)
	case "file":
		st, e := os.Stat(file)
		if e != nil {
			err = e
			break
		}
		v = map[string]any{"size": st.Size(), "mtime": st.ModTime().Format("2006-01-02 15:04"), "dir": st.IsDir()}
	case "convert":
		var p string
		p, err = vista.Converti(file)
		v = map[string]string{"path": p}
	default:
		return i18n.Errorf("usage: corewmctl %s", viewForm)
	}
	if err != nil {
		printJSON(map[string]string{"error": err.Error()})
		os.Exit(1)
	}
	return printJSON(v)
}
