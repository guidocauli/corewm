// Core:view — Guido Cauli <guido.cauli@gmail.com>
//
// I formati che Qt non legge da sé (HEIC/HEIF, AVIF, JPEG XL, RAW delle
// fotocamere): convertiti in PNG nella cache con il primo strumento che
// c'è. Se Qt ha già il plugin (kimageformats), la vista non chiede nulla.

package vista

import (
	"context"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"time"

	"corewm/internal/i18n"
)

// CopiaLocale: il file copiato nella cache (una volta), per i volumi lenti:
// un telefono via Bluetooth. L'estensione resta, dice il formato.
func CopiaLocale(file string) (string, error) {
	dir, err := Cartella(file)
	if err != nil {
		return "", err
	}
	dst := filepath.Join(dir, "locale"+strings.ToLower(filepath.Ext(file)))
	if _, err := os.Stat(dst); err == nil {
		return dst, nil
	}
	in, err := os.Open(file)
	if err != nil {
		return "", err
	}
	defer in.Close()
	out, err := os.CreateTemp(dir, "copia-*")
	if err != nil {
		return "", err
	}
	defer os.Remove(out.Name())
	st, _ := in.Stat()
	n, err := io.Copy(out, in)
	if e := out.Close(); err == nil {
		err = e
	}
	if err == nil && st != nil && n != st.Size() {
		err = io.ErrUnexpectedEOF
	}
	if err != nil {
		return "", err
	}
	return dst, os.Rename(out.Name(), dst)
}

// i RAW più comuni
var estRaw = map[string]bool{".cr2": true, ".cr3": true, ".nef": true, ".nrw": true, ".arw": true, ".srf": true,
	".sr2": true, ".dng": true, ".orf": true, ".rw2": true, ".raf": true, ".pef": true, ".srw": true, ".x3f": true,
	".erf": true, ".kdc": true, ".mrw": true, ".3fr": true, ".iiq": true, ".raw": true}

// Converti: il PNG (o JPEG per i RAW, più leggero) di un'immagine.
func Converti(file string) (string, error) {
	dir, err := Cartella(file)
	if err != nil {
		return "", err
	}
	est := strings.ToLower(filepath.Ext(file))
	dst := filepath.Join(dir, "img.png")
	if _, err := os.Stat(dst); err == nil {
		return dst, nil
	}
	ctx, stop := context.WithTimeout(context.Background(), 2*time.Minute)
	defer stop()
	tmp := filepath.Join(dir, "conv.png")
	prove := [][]string{}
	switch {
	case est == ".heic" || est == ".heif" || est == ".hif":
		prove = [][]string{{"heif-dec", file, tmp}, {"heif-convert", file, tmp}}
	case est == ".avif":
		prove = [][]string{{"avifdec", file, tmp}}
	case est == ".jxl":
		prove = [][]string{{"djxl", file, tmp}}
	case estRaw[est]:
		// dcraw_emu (LibRaw) e dcraw scrivono un TIFF/PPM accanto o su stdout:
		// si passa da darktable-cli o ImageMagick quando ci sono
		prove = [][]string{{"darktable-cli", file, tmp}}
	}
	prove = append(prove, []string{"magick", file + "[0]", tmp}, []string{"convert", file + "[0]", tmp},
		[]string{"vips", "copy", file, tmp})
	if estRaw[est] {
		prove = append(prove, []string{"dcraw-png"})
	}
	ultimo := ""
	for _, p := range prove {
		if p[0] == "dcraw-png" {
			if err := daDcraw(ctx, file, tmp); err == nil {
				return sposta(tmp, dst)
			} else if err != ErrManca {
				ultimo = err.Error()
			}
			continue
		}
		if _, err := exec.LookPath(p[0]); err != nil {
			continue
		}
		os.Remove(tmp)
		if _, err := esegui(ctx, p[0], p[1:]...); err != nil {
			ultimo = err.Error()
			continue
		}
		if st, err := os.Stat(tmp); err == nil && st.Size() > 0 {
			return sposta(tmp, dst)
		}
	}
	if ultimo != "" {
		return "", i18n.Errorf("cannot convert the image: %s", ultimo)
	}
	return "", i18n.Errorf("to show this format install libheif (heif-dec), libavif (avifdec), libjxl (djxl), darktable or ImageMagick")
}

// dcraw o dcraw_emu: PPM su stdout, che Qt legge (lo si salva come .ppm)
func daDcraw(ctx context.Context, file, tmp string) error {
	for _, d := range []string{"dcraw", "dcraw_emu"} {
		if _, err := exec.LookPath(d); err != nil {
			continue
		}
		args := []string{"-c", "-w", file}
		if d == "dcraw_emu" {
			args = []string{"-Z", "-", "-w", file}
		}
		out, err := esegui(ctx, d, args...)
		if err != nil {
			return err
		}
		return os.WriteFile(tmp, out, 0o600) // un PPM con estensione .png: Qt guarda il contenuto
	}
	return ErrManca
}

func sposta(tmp, dst string) (string, error) {
	if err := os.Rename(tmp, dst); err != nil {
		return "", err
	}
	return dst, nil
}
