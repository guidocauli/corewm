// Scanner (SANE, scanimage) — Core:WM — Guido Cauli <guido.cauli@gmail.com>
package stampa

import (
	"context"
	"os"
	"path/filepath"
	"regexp"
	"slices"
	"strconv"
	"strings"
	"time"
	"unicode"
	"unicode/utf8"

	"corewm/internal/i18n"
)

// Scanner: un dispositivo SANE.
type Scanner struct {
	Dispositivo string `json:"device"`
	Marca       string `json:"vendor"`
	Modello     string `json:"model"`
	Tipo        string `json:"type"`
}

// OpzioniScanner: le scelte principali di uno scanner (modo, risoluzione, sorgente).
type OpzioniScanner struct {
	Modi        []string `json:"modes"`
	Modo        string   `json:"mode"`
	Risoluzioni []int    `json:"resolutions"`
	Risoluzione int      `json:"resolution"`
	Sorgenti    []string `json:"sources"`
	Sorgente    string   `json:"source"`
}

// ScanimagePresente: SANE installato
func ScanimagePresente() bool { _, err := trova("scanimage"); return err == nil }

// Scanners: gli scanner collegati o in rete (con sane-airscan anche quelli
// eSCL/WSD senza driver).
func Scanners(ctx context.Context) ([]Scanner, error) {
	out, err := esegui(ctx, "scanimage", "-f", "%d\t%v\t%m\t%t%n")
	if err != nil {
		return nil, err
	}
	return leggiScanner(out), nil
}

func leggiScanner(out string) []Scanner {
	r := []Scanner{}
	for _, riga := range strings.Split(out, "\n") {
		c := strings.Split(riga, "\t")
		if len(c) < 4 || c[0] == "" {
			continue
		}
		r = append(r, Scanner{Dispositivo: c[0], Marca: c[1], Modello: c[2], Tipo: c[3]})
	}
	return r
}

// DispositivoValido: un nome di dispositivo SANE (backend:…). Quelli di
// airscan portano il nome in rete dello scanner, con spazi, parentesi e
// virgolette ("airscan:e0:HP OfficeJet (Ufficio)"): va bene tutto ciò che
// si stampa, purché non sembri un'opzione di scanimage (la shell non c'è).
func DispositivoValido(d string) bool {
	if d == "" || len(d) > 512 || d[0] == '-' || d[0] == ' ' || !utf8.ValidString(d) {
		return false
	}
	return strings.IndexFunc(d, unicode.IsControl) < 0
}

// LeggiOpzioniScanner: modo, risoluzioni e sorgenti (scanimage -A).
func LeggiOpzioniScanner(ctx context.Context, dispositivo string) (OpzioniScanner, error) {
	if !DispositivoValido(dispositivo) {
		return OpzioniScanner{}, i18n.Errorf("invalid scanner: %s", dispositivo)
	}
	out, err := esegui(ctx, "scanimage", "-d", dispositivo, "-A")
	if err != nil {
		return OpzioniScanner{}, err
	}
	return leggiOpzioniScanner(out), nil
}

// "    --mode Gray|Color [Gray]"; "--resolution 75|150|300dpi [150]" o
// "--resolution 1..1200dpi (in steps of 1) [50]"
var rigaOpz = regexp.MustCompile(`^\s+--(mode|resolution|source) (.+?)(?: \(in steps of \d+\))? \[([^\]]*)\]`)

func leggiOpzioniScanner(out string) OpzioniScanner {
	var o OpzioniScanner
	for _, riga := range strings.Split(out, "\n") {
		m := rigaOpz.FindStringSubmatch(riga)
		if m == nil {
			continue
		}
		switch m[1] {
		case "mode":
			o.Modi, o.Modo = strings.Split(m[2], "|"), m[3]
		case "source":
			o.Sorgenti, o.Sorgente = strings.Split(m[2], "|"), m[3]
		case "resolution":
			o.Risoluzioni = risoluzioni(strings.TrimSuffix(m[2], "dpi"))
			o.Risoluzione, _ = strconv.Atoi(strings.TrimSuffix(m[3], "dpi"))
		}
	}
	// la risoluzione in uso tra quelle offerte, anche se fuori dalle solite
	if o.Risoluzione > 0 && !slices.Contains(o.Risoluzioni, o.Risoluzione) {
		o.Risoluzioni = append(o.Risoluzioni, o.Risoluzione)
		slices.Sort(o.Risoluzioni)
	}
	return o
}

// le risoluzioni da offrire: quelle dell'elenco, o le solite dentro l'intervallo
func risoluzioni(s string) []int {
	var r []int
	if a, b, ok := strings.Cut(s, ".."); ok {
		lo, e1 := strconv.Atoi(a)
		hi, e2 := strconv.Atoi(b)
		if e1 != nil || e2 != nil {
			return nil
		}
		for _, v := range []int{75, 100, 150, 200, 300, 600, 1200, 2400} {
			if v >= lo && v <= hi {
				r = append(r, v)
			}
		}
		return r
	}
	for _, x := range strings.Split(s, "|") {
		if v, err := strconv.Atoi(strings.TrimSpace(x)); err == nil {
			r = append(r, v)
		}
	}
	return r
}

// Formati di scansione e loro estensioni
var Formati = map[string]string{"pdf": ".pdf", "png": ".png", "jpeg": ".jpg", "tiff": ".tif"}

// ArgScansione: la riga di scanimage per una scansione, con il file di
// uscita nuovo in cartella (Scansione AAAA-MM-GG HH.MM.SS.ext).
func ArgScansione(dispositivo, modo string, ris int, sorgente, formato, cartella string) ([]string, string, error) {
	if !DispositivoValido(dispositivo) {
		return nil, "", i18n.Errorf("invalid scanner: %s", dispositivo)
	}
	ext, ok := Formati[formato]
	if !ok {
		return nil, "", i18n.Errorf("invalid format: %s (pdf, png, jpeg, tiff)", formato)
	}
	for _, v := range []string{modo, sorgente} {
		if strings.HasPrefix(v, "-") || strings.ContainsAny(v, "\n\x00") {
			return nil, "", i18n.Errorf("invalid scanner option: %s", v)
		}
	}
	if ris < 0 || ris > 9600 {
		return nil, "", i18n.Errorf("invalid resolution: %d", ris)
	}
	if err := os.MkdirAll(cartella, 0o755); err != nil {
		return nil, "", err
	}
	base := i18n.T("cli.scan_name") + " " + time.Now().Format("2006-01-02 15.04.05")
	file := filepath.Join(cartella, base+ext)
	for i := 2; ; i++ {
		if _, err := os.Stat(file); os.IsNotExist(err) {
			break
		}
		file = filepath.Join(cartella, base+" ("+strconv.Itoa(i)+")"+ext)
	}
	a := []string{"-d", dispositivo, "--format=" + formato, "-p", "-o", file}
	if modo != "" {
		a = append(a, "--mode", modo)
	}
	if ris > 0 {
		a = append(a, "--resolution", strconv.Itoa(ris))
	}
	if sorgente != "" {
		a = append(a, "--source", sorgente)
	}
	return a, file, nil
}
