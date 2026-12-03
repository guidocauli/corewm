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
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"time"

	"corewm/internal/i18n"
)

// le pagine dei PDF non visti da una settimana si buttano (una volta per avvio)
var cleanup sync.Once

func cleanPages(base string) {
	entries, err := os.ReadDir(base)
	if err != nil {
		return
	}
	limit := time.Now().Add(-7 * 24 * time.Hour)
	for _, v := range entries {
		if i, err := v.Info(); err == nil && v.IsDir() && i.ModTime().Before(limit) {
			_ = os.RemoveAll(filepath.Join(base, v.Name()))
		}
	}
}

// larghezza delle pagine disegnate, in pixel
const pdfWidth = 900

var pageRows = regexp.MustCompile(`(?m)^Pages:\s+(\d+)`)

// "mutool info" scrive anche lui "Pages: N"
var mutoolLines = pageRows

// anteprimaPDF disegna la pagina (da 1) di un PDF locale.
func previewPDF(pdf string, page int) (map[string]any, error) {
	st, err := os.Stat(pdf)
	if err != nil {
		return nil, err
	}
	pages := countPages(pdf)
	if page < 1 {
		page = 1
	}
	if pages > 0 && page > pages {
		page = pages
	}
	h := sha1.Sum([]byte(fmt.Sprintf("%s|%d|%d", pdf, st.Size(), st.ModTime().UnixNano())))
	base := cacheFolder("pdf")
	cleanup.Do(func() { cleanPages(base) })
	dir := filepath.Join(base, hex.EncodeToString(h[:8]))
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return nil, err
	}
	png := filepath.Join(dir, fmt.Sprintf("p%d.png", page))
	// la cartella "vista adesso": la pulizia guarda la sua data
	_ = os.Chtimes(dir, time.Now(), time.Now())
	if _, err := os.Stat(png); err != nil {
		if err := renderPage(pdf, page, png); err != nil {
			return nil, err
		}
	}
	return map[string]any{"type": "pdf", "local": png, "page": page, "pages": pages, "mime": "application/pdf"}, nil
}

func countPages(pdf string) int {
	ctx, stop := context.WithTimeout(context.Background(), 10*time.Second)
	defer stop()
	if out, err := exec.CommandContext(ctx, "pdfinfo", pdf).Output(); err == nil {
		if m := pageRows.FindSubmatch(out); m != nil {
			n, _ := strconv.Atoi(string(m[1]))
			return n
		}
	}
	if out, err := exec.CommandContext(ctx, "mutool", "info", pdf).Output(); err == nil {
		if m := mutoolLines.FindSubmatch(out); m != nil {
			n, _ := strconv.Atoi(string(m[1]))
			return n
		}
	}
	return 0
}

func renderPage(pdf string, page int, png string) error {
	ctx, stop := context.WithTimeout(context.Background(), 30*time.Second)
	defer stop()
	n := strconv.Itoa(page)
	if _, err := exec.LookPath("pdftoppm"); err == nil {
		base := strings.TrimSuffix(png, ".png")
		out, err := exec.CommandContext(ctx, "pdftoppm", "-png", "-f", n, "-l", n, "-singlefile",
			"-scale-to-x", strconv.Itoa(pdfWidth), "-scale-to-y", "-1", pdf, base).CombinedOutput()
		if err != nil {
			return fmt.Errorf("pdftoppm: %s", firstLine(out, err))
		}
		return nil
	}
	if _, err := exec.LookPath("mutool"); err == nil {
		out, err := exec.CommandContext(ctx, "mutool", "draw", "-q", "-w", strconv.Itoa(pdfWidth), "-o", png, pdf, n).CombinedOutput()
		if err != nil {
			return fmt.Errorf("mutool: %s", firstLine(out, err))
		}
		return nil
	}
	return i18n.Errorf("PDF previews require pdftoppm (package poppler-utils or poppler) or mutool")
}

func firstLine(out []byte, err error) string {
	if r := strings.TrimSpace(strings.SplitN(string(out), "\n", 2)[0]); r != "" {
		return r
	}
	return err.Error()
}
