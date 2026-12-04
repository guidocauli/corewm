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
	"image/draw"
	_ "image/gif"
	_ "image/jpeg"
	"image/png"
	"os"
	"path/filepath"
	"runtime"
	"sync"
	"time"

	xdraw "golang.org/x/image/draw"

	_ "golang.org/x/image/bmp"
	_ "golang.org/x/image/webp"
)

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
		// CatmullRom su un'immagine grande è lento (il filtro si allarga con
		// la riduzione): prima un passaggio veloce a 4 volte la miniatura
		if cfg.Width > 4*w && cfg.Height > 4*h {
			mezzo := image.NewNRGBA(image.Rect(0, 0, 4*w, 4*h))
			xdraw.ApproxBiLinear.Scale(mezzo, mezzo.Bounds(), src, src.Bounds(), xdraw.Src, nil)
			src = mezzo
		}
		xdraw.CatmullRom.Scale(dst, dst.Bounds(), src, src.Bounds(), xdraw.Src, nil)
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
