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
//	corewmctl view export PNG DEST [QUALITÀ] immagine ritoccata in PNG o JPEG
//	corewmctl view workdir FILE             percorso per la copia di lavoro
//	corewmctl view copy SRC DEST            copia (salvare la copia di lavoro)
//	corewmctl view needs-password FILE.pdf  serve una password per aprirlo?
//	corewmctl view pdf-compose OUT < {"base": …, "pages": [{file, page, rot}]}
//	corewmctl view pdf-annotate IN OUT < [annotazioni]
//	corewmctl view pdf-annots IN            annotazioni che si possono togliere
//	corewmctl view pdf-unannotate IN OUT OGGETTO…
//	corewmctl view pdf-fields IN            campi dei moduli
//	corewmctl view pdf-fill IN OUT < {"campo": "valore"}
//	corewmctl view pdf-encrypt|pdf-decrypt IN OUT < password
//
// Gli errori: {"error": …} e uscita 1.
package main

import (
	"encoding/json"
	"errors"
	"io"
	"os"
	"strconv"
	"strings"

	"corewm/internal/i18n"
	"corewm/internal/vista"
)

const viewForm = "view info|page|text|search|outline|exif|convert|file|export|workdir|copy|needs-password|pdf-… FILE …"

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
	case "export":
		if len(args) < 3 {
			return i18n.Errorf("usage: corewmctl %s", viewForm)
		}
		q := 90
		if len(args) > 3 {
			q, _ = strconv.Atoi(args[3])
		}
		err = vista.Esporta(file, args[2], q)
		v = map[string]bool{"ok": err == nil}
	case "workdir":
		var p string
		p, err = vista.Lavoro(file)
		v = map[string]string{"path": p}
	case "copy":
		if len(args) < 3 {
			return i18n.Errorf("usage: corewmctl %s", viewForm)
		}
		err = vista.Copia(file, args[2])
		v = map[string]bool{"ok": err == nil}
	case "needs-password":
		v = map[string]bool{"password": vista.ServePassword(file)}
	case "pdf-compose":
		var r struct {
			Base   string           `json:"base"`
			Pagine []vista.PaginaDi `json:"pages"`
		}
		if err = leggiStdin(&r); err == nil {
			err = vista.Componi(r.Base, file, r.Pagine)
		}
		v = map[string]bool{"ok": err == nil}
	case "pdf-annotate":
		var a []vista.Annotazione
		if len(args) < 3 {
			return i18n.Errorf("usage: corewmctl %s", viewForm)
		}
		if err = leggiStdin(&a); err == nil {
			err = vista.Annota(file, args[2], a)
		}
		v = map[string]bool{"ok": err == nil}
	case "pdf-annots":
		v, err = vista.Annotazioni(file)
	case "pdf-unannotate":
		if len(args) < 4 {
			return i18n.Errorf("usage: corewmctl %s", viewForm)
		}
		err = vista.Togli(file, args[2], args[3:])
		v = map[string]bool{"ok": err == nil}
	case "pdf-fields":
		v, err = vista.Campi(file)
	case "pdf-fill":
		var m map[string]string
		if len(args) < 3 {
			return i18n.Errorf("usage: corewmctl %s", viewForm)
		}
		if err = leggiStdin(&m); err == nil {
			err = vista.Compila(file, args[2], m)
		}
		v = map[string]bool{"ok": err == nil}
	case "pdf-encrypt", "pdf-decrypt":
		if len(args) < 3 {
			return i18n.Errorf("usage: corewmctl %s", viewForm)
		}
		b, e := io.ReadAll(io.LimitReader(os.Stdin, 4096))
		if e != nil {
			err = e
			break
		}
		pw := strings.TrimRight(string(b), "\r\n")
		if az == "pdf-encrypt" {
			err = vista.Cifra(file, args[2], pw)
		} else {
			err = vista.Decifra(file, args[2], pw)
		}
		v = map[string]bool{"ok": err == nil}
	case "convert":
		var p string
		p, err = vista.Converti(file)
		v = map[string]string{"path": p}
	default:
		return i18n.Errorf("usage: corewmctl %s", viewForm)
	}
	if err != nil {
		code := "other"
		if errors.Is(err, vista.ErrPassword) {
			code = "password"
		}
		printJSON(map[string]string{"error": i18n.Sprintf(err.Error()), "code": code})
		os.Exit(1)
	}
	return printJSON(v)
}

func leggiStdin(v any) error {
	b, err := io.ReadAll(io.LimitReader(os.Stdin, 64<<20))
	if err != nil {
		return err
	}
	return json.Unmarshal(b, v)
}
