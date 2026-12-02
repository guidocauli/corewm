// pdf.go — Core:File, Guido Cauli <guido.cauli@gmail.com>
//
// Anteprima dei PDF: una pagina alla volta, disegnata in PNG con pdftoppm
// (poppler-utils) o, se manca, con mutool (mupdf-tools). Le pagine stanno
// nella cache e si rifanno solo se il PDF cambia.

package fm

import (
	"context"
	"crypto/sha1"
	"encoding/hex"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"time"
)

// larghezza delle pagine disegnate, in pixel
const larghezzaPDF = 900

var righePagine = regexp.MustCompile(`(?m)^Pages:\s+(\d+)`)

// "mutool info" scrive anche lui "Pages: N"
var righeMutool = righePagine

// anteprimaPDF disegna la pagina (da 1) di un PDF locale.
func anteprimaPDF(pdf string, pagina int) (map[string]any, error) {
	st, err := os.Stat(pdf)
	if err != nil {
		return nil, err
	}
	pagine := contaPagine(pdf)
	if pagina < 1 {
		pagina = 1
	}
	if pagine > 0 && pagina > pagine {
		pagina = pagine
	}
	h := sha1.Sum([]byte(fmt.Sprintf("%s|%d|%d", pdf, st.Size(), st.ModTime().UnixNano())))
	dir := filepath.Join(cartellaCache("pdf"), hex.EncodeToString(h[:8]))
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return nil, err
	}
	png := filepath.Join(dir, fmt.Sprintf("p%d.png", pagina))
	if _, err := os.Stat(png); err != nil {
		if err := disegnaPagina(pdf, pagina, png); err != nil {
			return nil, err
		}
	}
	return map[string]any{"tipo": "pdf", "locale": png, "pagina": pagina, "pagine": pagine, "mime": "application/pdf"}, nil
}

func contaPagine(pdf string) int {
	ctx, ferma := context.WithTimeout(context.Background(), 10*time.Second)
	defer ferma()
	if out, err := exec.CommandContext(ctx, "pdfinfo", pdf).Output(); err == nil {
		if m := righePagine.FindSubmatch(out); m != nil {
			n, _ := strconv.Atoi(string(m[1]))
			return n
		}
	}
	if out, err := exec.CommandContext(ctx, "mutool", "info", pdf).Output(); err == nil {
		if m := righeMutool.FindSubmatch(out); m != nil {
			n, _ := strconv.Atoi(string(m[1]))
			return n
		}
	}
	return 0
}

func disegnaPagina(pdf string, pagina int, png string) error {
	ctx, ferma := context.WithTimeout(context.Background(), 30*time.Second)
	defer ferma()
	n := strconv.Itoa(pagina)
	if _, err := exec.LookPath("pdftoppm"); err == nil {
		base := strings.TrimSuffix(png, ".png")
		out, err := exec.CommandContext(ctx, "pdftoppm", "-png", "-f", n, "-l", n, "-singlefile",
			"-scale-to-x", strconv.Itoa(larghezzaPDF), "-scale-to-y", "-1", pdf, base).CombinedOutput()
		if err != nil {
			return fmt.Errorf("pdftoppm: %s", primaRiga(out, err))
		}
		return nil
	}
	if _, err := exec.LookPath("mutool"); err == nil {
		out, err := exec.CommandContext(ctx, "mutool", "draw", "-q", "-w", strconv.Itoa(larghezzaPDF), "-o", png, pdf, n).CombinedOutput()
		if err != nil {
			return fmt.Errorf("mutool: %s", primaRiga(out, err))
		}
		return nil
	}
	return errors.New("per l'anteprima dei PDF serve pdftoppm (pacchetto poppler-utils o poppler) o mutool")
}

func primaRiga(out []byte, err error) string {
	if r := strings.TrimSpace(strings.SplitN(string(out), "\n", 2)[0]); r != "" {
		return r
	}
	return err.Error()
}
