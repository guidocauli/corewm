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
//	corewmctl view thumb FILE               miniatura in cache (la stessa di Core:File)
//	corewmctl view local FILE               il file, o la sua copia se sta su un telefono
//	corewmctl view exist FILE…              quali ci sono ancora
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
	"path/filepath"
	"strconv"
	"strings"
	"syscall"

	"corewm/internal/fm"
	"corewm/internal/i18n"
	"corewm/internal/vista"
)

const viewForm = "view info|page|text|search|outline|exif|thumb|local|exist|stat|crop|convert|file|export|workdir|copy|needs-password|pdf-… FILE …"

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
	case "thumb":
		var p string
		p, err = fm.MakeThumb(file, 256)
		v = map[string]string{"path": p}
	case "local":
		p := file
		if fm.Lento(file) {
			p, err = vista.CopiaLocale(file)
		}
		v = map[string]string{"path": p}
	case "exist":
		ci := []string{}
		for _, p := range args[1:] {
			// su un volume lento o caduto non si va a guardare
			if fm.Lento(p) {
				continue
			}
			if st, e := os.Stat(p); e == nil && !st.IsDir() {
				ci = append(ci, p)
			}
		}
		v = ci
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
	case "stat":
		_, e := os.Stat(file)
		v = map[string]bool{"exists": e == nil}
	case "crop":
		if len(args) < 5 {
			return i18n.Errorf("usage: corewmctl %s", viewForm)
		}
		l, _ := strconv.Atoi(args[2])
		a, _ := strconv.Atoi(args[3])
		attesa, _ := strconv.Atoi(args[4])
		var w int
		var fatto bool
		w, fatto, err = vista.Taglia(file, l, a, attesa)
		v = map[string]any{"width": w, "done": fatto}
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
		// (il testo può contenere dei %: non è un formato)
		testo := i18n.Msg(err.Error())
		if az != "pdf-compose" {
			if t := erroreFile(file); t != "" {
				testo = t
			}
		}
		printJSON(map[string]string{"error": testo, "code": code})
		os.Exit(1)
	}
	return printJSON(v)
}

// erroreFile: il file da leggere non c'è o non si apre, in parole; poppler e
// gli altri strumenti direbbero «I/O Error» o «stat …: no such file»
func erroreFile(p string) string {
	f, err := os.Open(p)
	if err == nil {
		_, err = f.Read(make([]byte, 1))
		f.Close()
		if err == io.EOF {
			return i18n.Sprintf("%s is empty", filepath.Base(p))
		}
	}
	switch {
	case err == nil:
		return ""
	case errors.Is(err, os.ErrNotExist):
		return i18n.Sprintf("%s: file not found", p)
	case errors.Is(err, os.ErrPermission):
		return i18n.Sprintf("%s: permission denied", p)
	case errors.Is(err, syscall.EIO), errors.Is(err, syscall.ENOTCONN), errors.Is(err, syscall.EHOSTDOWN), errors.Is(err, syscall.ETIMEDOUT), errors.Is(err, syscall.ESTALE):
		return i18n.Sprintf("%s: the volume does not answer (disconnected?)", p)
	}
	return ""
}

func leggiStdin(v any) error {
	b, err := io.ReadAll(io.LimitReader(os.Stdin, 64<<20))
	if err != nil {
		return err
	}
	return json.Unmarshal(b, v)
}
