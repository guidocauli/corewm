// thumbs.go — Core:File, Guido Cauli <guido.cauli@gmail.com>
//
// Miniature delle immagini per la vista a icone: si fanno in parallelo su
// tutti i core (Qt decodifica le immagini su un solo thread) e restano in
// cache, così le cartelle già viste si aprono subito. Il nome nella cache è
// l'md5 di "percorso\nmodifica\nlato", che la shell calcola da sé (Qt.md5)
// per mostrare la miniatura senza chiederla.

package fm

import (
	"context"
	"crypto/md5"
	"encoding/hex"
	"fmt"
	"image"
	"image/color"
	"image/draw"
	_ "image/gif"
	_ "image/jpeg"
	"image/png"
	"os"
	"path/filepath"
	"runtime"
	"sync"
	"time"

)

// reduce rimpicciolisce src in dst facendo la media dei pixel di ogni
// riquadro (filtro a scatola: niente seghettature anche riducendo molto).
// Accesso diretto ai pixel per JPEG (YCbCr) e PNG (RGBA, NRGBA, grigi);
// gli altri formati passano da At, più lento.
func reduce(dst *image.NRGBA, src image.Image) {
	sb := src.Bounds()
	sw, sh := sb.Dx(), sb.Dy()
	dw, dh := dst.Bounds().Dx(), dst.Bounds().Dy()
	pixel := func(x, y int) (r, g, b, a uint32) {
		switch m := src.(type) {
		case *image.YCbCr:
			yi, ci := m.YOffset(x, y), m.COffset(x, y)
			cr, cg, cb := color.YCbCrToRGB(m.Y[yi], m.Cb[ci], m.Cr[ci])
			return uint32(cr), uint32(cg), uint32(cb), 255
		case *image.NRGBA:
			i := m.PixOffset(x, y)
			return uint32(m.Pix[i]), uint32(m.Pix[i+1]), uint32(m.Pix[i+2]), uint32(m.Pix[i+3])
		case *image.RGBA:
			i := m.PixOffset(x, y)
			a := uint32(m.Pix[i+3])
			if a == 0 {
				return 0, 0, 0, 0
			}
			return uint32(m.Pix[i]) * 255 / a, uint32(m.Pix[i+1]) * 255 / a, uint32(m.Pix[i+2]) * 255 / a, a
		case *image.Gray:
			v := uint32(m.Pix[m.PixOffset(x, y)])
			return v, v, v, 255
		}
		c := color.NRGBAModel.Convert(src.At(x, y)).(color.NRGBA)
		return uint32(c.R), uint32(c.G), uint32(c.B), uint32(c.A)
	}
	for dy := 0; dy < dh; dy++ {
		y0, y1 := sb.Min.Y+dy*sh/dh, sb.Min.Y+(dy+1)*sh/dh
		if y1 <= y0 {
			y1 = y0 + 1
		}
		for dx := 0; dx < dw; dx++ {
			x0, x1 := sb.Min.X+dx*sw/dw, sb.Min.X+(dx+1)*sw/dw
			if x1 <= x0 {
				x1 = x0 + 1
			}
			// riquadri grandi: un pixel ogni passo (al massimo 8×8 campioni)
			px, py := max(1, (x1-x0)/8), max(1, (y1-y0)/8)
			var r, g, b, a, n uint32
			for y := y0; y < y1; y += py {
				for x := x0; x < x1; x += px {
					cr, cg, cb, ca := pixel(x, y)
					// media pesata sull'alfa: i bordi trasparenti non scuriscono
					r, g, b, a, n = r+cr*ca, g+cg*ca, b+cb*ca, a+ca, n+1
				}
			}
			i := dst.PixOffset(dx, dy)
			if a > 0 {
				dst.Pix[i], dst.Pix[i+1], dst.Pix[i+2] = uint8(r/a), uint8(g/a), uint8(b/a)
			}
			dst.Pix[i+3] = uint8(a / n)
		}
	}
}

// lati delle miniature: 128 fino alle icone da 64 px, 256 oltre
func thumbSide(side int) int {
	if side <= 128 {
		return 128
	}
	return 256
}

// ThumbsDir: la cartella delle miniature (XDG_CACHE_HOME/corewm/file-thumbs).
func ThumbsDir() string {
	return filepath.Join(filepath.Dir(cacheFolder("x")), "file-thumbs")
}

// ThumbName: il file della miniatura di p (modifica in secondi Unix).
func ThumbName(p string, changed int64, side int) string {
	h := md5.Sum([]byte(fmt.Sprintf("%s\n%d\n%d", p, changed, thumbSide(side))))
	return filepath.Join(ThumbsDir(), hex.EncodeToString(h[:])+".png")
}

// immagini più grandi di così (in pixel) non si decodificano: troppa memoria
const maxPixels = 80_000_000

// MakeThumb crea la miniatura di un'immagine locale, se non c'è già.
func MakeThumb(p string, side int) (string, error) {
	st, err := os.Stat(p)
	if err != nil {
		return "", err
	}
	out := ThumbName(p, st.ModTime().Unix(), side)
	if _, err := os.Stat(out); err == nil {
		return out, nil
	}
	f, err := os.Open(p)
	if err != nil {
		return "", err
	}
	defer f.Close()
	cfg, _, err := image.DecodeConfig(f)
	if err != nil {
		return "", err
	}
	if cfg.Width*cfg.Height > maxPixels || cfg.Width <= 0 || cfg.Height <= 0 {
		return "", fmt.Errorf("%dx%d: too large", cfg.Width, cfg.Height)
	}
	if _, err := f.Seek(0, 0); err != nil {
		return "", err
	}
	src, _, err := image.Decode(f)
	if err != nil {
		return "", err
	}
	lato := thumbSide(side)
	w, h := cfg.Width, cfg.Height
	// mai ingrandita; il lato lungo diventa quello della miniatura
	if w > lato || h > lato {
		if w >= h {
			w, h = lato, max(1, cfg.Height*lato/cfg.Width)
		} else {
			w, h = max(1, cfg.Width*lato/cfg.Height), lato
		}
	}
	dst := image.NewNRGBA(image.Rect(0, 0, w, h))
	if w == cfg.Width && h == cfg.Height {
		draw.Draw(dst, dst.Bounds(), src, src.Bounds().Min, draw.Src)
	} else {
		reduce(dst, src)
	}
	if err := os.MkdirAll(ThumbsDir(), 0o700); err != nil {
		return "", err
	}
	tmp, err := os.CreateTemp(ThumbsDir(), ".tmp-*")
	if err != nil {
		return "", err
	}
	enc := png.Encoder{CompressionLevel: png.BestSpeed}
	if err := enc.Encode(tmp, dst); err != nil {
		tmp.Close()
		os.Remove(tmp.Name())
		return "", err
	}
	tmp.Close()
	if err := os.Rename(tmp.Name(), out); err != nil {
		os.Remove(tmp.Name())
		return "", err
	}
	return out, nil
}

// thumbWorkers: quante miniature insieme (una per core, non più di 8: ogni
// decodifica tiene in memoria l'immagine intera)
func thumbWorkers() int {
	return max(1, min(runtime.NumCPU(), 8))
}

var thumbSem = make(chan struct{}, thumbWorkers())

// MakeThumbs fa le miniature in parallelo; done riceve ognuna appena è
// pronta (out vuoto se non si è potuta fare).
func MakeThumbs(ctx context.Context, paths []string, side int, done func(p, out string)) {
	work := make(chan string)
	var wg sync.WaitGroup
	for range thumbWorkers() {
		wg.Add(1)
		go func() {
			defer wg.Done()
			for p := range work {
				// più richieste insieme (pannelli, cartelle aperte di
				// seguito) non superano comunque un decodificatore per core
				thumbSem <- struct{}{}
				out, err := MakeThumb(p, side)
				<-thumbSem
				if err != nil {
					out = ""
				}
				done(p, out)
			}
		}()
	}
	for _, p := range paths {
		select {
		case work <- p:
		case <-ctx.Done():
		}
		if ctx.Err() != nil {
			break
		}
	}
	close(work)
	wg.Wait()
}

// le miniature fatte più di un mese fa si buttano (una volta per avvio; se
// servono ancora si rifanno)
var thumbsCleanup sync.Once

func cleanThumbs() {
	entries, err := os.ReadDir(ThumbsDir())
	if err != nil {
		return
	}
	limit := time.Now().Add(-30 * 24 * time.Hour)
	for _, v := range entries {
		if i, err := v.Info(); err == nil && i.ModTime().Before(limit) {
			_ = os.Remove(filepath.Join(ThumbsDir(), v.Name()))
		}
	}
}
