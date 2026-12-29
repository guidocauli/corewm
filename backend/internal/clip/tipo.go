package clip

import (
	"bytes"
	"strings"
	"unicode/utf8"
)

const testoSemplice = "text/plain;charset=utf-8"

// indizio per i gestori della cronologia: non registrare (KDE, cliphist)
const indizioSegreto = "x-kde-passwordManagerHint"

// Riconosci dà il tipo MIME dal contenuto: immagini, PDF, HTML, SVG, testo.
func Riconosci(b []byte) string {
	for _, f := range []struct{ inizio, tipo string }{
		{"\x89PNG\r\n\x1a\n", "image/png"},
		{"\xff\xd8\xff", "image/jpeg"},
		{"GIF87a", "image/gif"},
		{"GIF89a", "image/gif"},
		{"II*\x00", "image/tiff"},
		{"MM\x00*", "image/tiff"},
		{"%PDF-", "application/pdf"},
	} {
		if bytes.HasPrefix(b, []byte(f.inizio)) {
			return f.tipo
		}
	}
	if len(b) >= 12 && string(b[:4]) == "RIFF" && string(b[8:12]) == "WEBP" {
		return "image/webp"
	}
	if len(b) >= 12 && string(b[4:8]) == "ftyp" && strings.HasPrefix(string(b[8:12]), "avi") {
		return "image/avif"
	}
	// BMP: due lettere sono poche, conta anche la lunghezza scritta dentro
	if len(b) >= 26 && b[0] == 'B' && b[1] == 'M' &&
		int(b[2])|int(b[3])<<8|int(b[4])<<16|int(b[5])<<24 == len(b) {
		return "image/bmp"
	}
	if !eTesto(b) {
		return "application/octet-stream"
	}
	t := bytes.TrimLeft(bytes.TrimPrefix(b, []byte("\xef\xbb\xbf")), " \t\r\n")
	if len(t) > 1024 {
		t = t[:1024]
	}
	t = bytes.ToLower(t)
	xml := bytes.HasPrefix(t, []byte("<?xml"))
	switch {
	case bytes.HasPrefix(t, []byte("<!doctype html")), elemento(t, "<html"):
		return "text/html"
	case elemento(t, "<svg"), xml && bytes.Contains(t, []byte("<svg")):
		return "image/svg+xml"
	case xml && bytes.Contains(t, []byte("<html")):
		return "text/html"
	}
	return testoSemplice
}

func elemento(t []byte, nome string) bool {
	r, ok := bytes.CutPrefix(t, []byte(nome))
	return ok && (len(r) == 0 || strings.ContainsRune(" \t\r\n>/", rune(r[0])))
}

// eTesto: UTF-8 senza byte nulli, o una codifica a 8 bit (latin-1) senza
// caratteri di controllo che non si usano nel testo.
func eTesto(b []byte) bool {
	if bytes.IndexByte(b, 0) >= 0 {
		return false
	}
	if utf8.Valid(b) {
		return true
	}
	for _, c := range b {
		if c < 0x20 && c != '\t' && c != '\n' && c != '\r' && c != '\f' && c != 0x1b {
			return false
		}
	}
	return true
}

// comeTesto: un tipo che si può incollare anche come testo.
func comeTesto(tipo string) bool {
	t, _, _ := strings.Cut(strings.ToLower(tipo), ";")
	t = strings.TrimSpace(t)
	return strings.HasPrefix(t, "text/") || strings.HasSuffix(t, "+xml") || strings.HasSuffix(t, "+json") ||
		t == "application/json" || t == "application/xml" || t == "application/yaml" || t == "application/toml" ||
		tipo == "UTF8_STRING" || tipo == "STRING" || tipo == "TEXT"
}

// offerti: i tipi con cui si offre un contenuto. Il testo ha anche i nomi
// che chiedono le app X11 e quelle più vecchie.
func offerti(tipo string, segreto bool) []string {
	v := []string{tipo}
	if comeTesto(tipo) {
		for _, t := range []string{testoSemplice, "text/plain", "UTF8_STRING", "STRING", "TEXT"} {
			if t != tipo {
				v = append(v, t)
			}
		}
	}
	if segreto {
		v = append(v, indizioSegreto)
	}
	return v
}

// scegliTipo: quale dei tipi offerti incollare. chiesto vuoto: il testo se
// c'è, altrimenti il primo. Il secondo valore è falso se non c'è.
func scegliTipo(tipi []string, chiesto string) (string, bool) {
	cerca := []string{testoSemplice, "text/plain;charset=UTF-8", "UTF8_STRING", "text/plain", "STRING", "TEXT"}
	if chiesto != "" {
		cerca = []string{chiesto}
	}
	for _, c := range cerca {
		for _, t := range tipi {
			if t == c {
				return t, true
			}
		}
	}
	if chiesto != "" {
		// "image" o "text/html" anche con parametri dopo
		for _, t := range tipi {
			if strings.HasPrefix(t, chiesto+"/") || strings.HasPrefix(t, chiesto+";") {
				return t, true
			}
		}
		return "", false
	}
	for _, t := range tipi {
		if t != indizioSegreto && strings.Contains(t, "/") {
			return t, true
		}
	}
	return "", false
}
