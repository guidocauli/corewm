// Core:view — Guido Cauli <guido.cauli@gmail.com>
//
// L'immagine ritoccata: la finestra la disegna in un PNG (con ritaglio,
// rotazione, regolazioni e annotazioni) e qui diventa il file finale, PNG o
// JPEG con la qualità chiesta (la trasparenza del JPEG va su bianco). Gli
// altri formati li scrive la finestra stessa (Qt). Una cartella di lavoro
// tiene le copie dei PDF in modifica.

package vista

import (
	"image"
	"image/color"
	"image/draw"
	"image/jpeg"
	"image/png"
	"os"
	"path/filepath"
	"strings"

	"corewm/internal/i18n"
)

// Esporta: da un PNG a dst, con il formato dall'estensione.
func Esporta(src, dst string, qualita int) error {
	f, err := os.Open(src)
	if err != nil {
		return err
	}
	img, err := png.Decode(f)
	f.Close()
	if err != nil {
		return err
	}
	if qualita <= 0 || qualita > 100 {
		qualita = 90
	}
	est := strings.ToLower(filepath.Ext(dst))
	modo := os.FileMode(0o644)
	if st, err := os.Stat(dst); err == nil {
		modo = st.Mode().Perm()
	}
	return versoFile(dst, func(tmp string) error {
		o, err := os.OpenFile(tmp, os.O_CREATE|os.O_WRONLY|os.O_TRUNC, modo)
		if err != nil {
			return err
		}
		switch est {
		case ".png":
			err = (&png.Encoder{CompressionLevel: png.DefaultCompression}).Encode(o, img)
		case ".jpg", ".jpeg", ".jpe", ".jfif":
			// sotto la trasparenza, bianco
			b := img.Bounds()
			piatta := image.NewRGBA(b)
			draw.Draw(piatta, b, &image.Uniform{color.White}, image.Point{}, draw.Src)
			draw.Draw(piatta, b, img, b.Min, draw.Over)
			err = jpeg.Encode(o, piatta, &jpeg.Options{Quality: qualita})
		default:
			err = i18n.Errorf("unsupported format: %s", est)
		}
		if e := o.Close(); err == nil {
			err = e
		}
		return err
	})
}

// Taglia: il PNG ridotto all'angolo in alto a sinistra di l × a pixel, se è
// largo quanto atteso; altrimenti resta com'è. Torna la larghezza trovata.
func Taglia(file string, l, a, attesa int) (int, bool, error) {
	f, err := os.Open(file)
	if err != nil {
		return 0, false, err
	}
	img, err := png.Decode(f)
	f.Close()
	if err != nil {
		return 0, false, err
	}
	b := img.Bounds()
	if l <= 0 || a <= 0 || b.Dx() != attesa || b.Dx() < l || b.Dy() < a {
		return b.Dx(), false, nil
	}
	if b.Dx() == l && b.Dy() == a {
		return l, true, nil
	}
	s, ok := img.(interface {
		SubImage(image.Rectangle) image.Image
	})
	if !ok {
		return b.Dx(), false, nil
	}
	parte := s.SubImage(image.Rect(b.Min.X, b.Min.Y, b.Min.X+l, b.Min.Y+a))
	err = versoFile(file, func(tmp string) error {
		o, err := os.OpenFile(tmp, os.O_CREATE|os.O_WRONLY|os.O_TRUNC, 0o600)
		if err != nil {
			return err
		}
		err = (&png.Encoder{CompressionLevel: png.BestSpeed}).Encode(o, parte)
		if e := o.Close(); err == nil {
			err = e
		}
		return err
	})
	return b.Dx(), err == nil, err
}

// Lavoro: una cartella nuova per la copia di un documento in modifica.
func Lavoro(file string) (string, error) {
	base := filepath.Join(baseCache(), "lavoro")
	if err := os.MkdirAll(base, 0o700); err != nil {
		return "", err
	}
	pulizia.Do(func() { pulisci(filepath.Dir(base)) })
	pulisciLavoro(base)
	dir, err := os.MkdirTemp(base, "doc-")
	if err != nil {
		return "", err
	}
	return filepath.Join(dir, filepath.Base(file)), nil
}

// le cartelle di lavoro di più di un giorno (finestre chiuse)
func pulisciLavoro(base string) {
	v, _ := os.ReadDir(base)
	for _, e := range v {
		if i, err := e.Info(); err == nil && e.IsDir() && i.ModTime().Before(oraMeno(24)) {
			os.RemoveAll(filepath.Join(base, e.Name()))
		}
	}
}
