// thumbs.go — Core:File, Guido Cauli <guido.cauli@gmail.com>
//
// Miniature delle immagini per la vista a icone: si fanno in parallelo su
// tutti i core (Qt decodifica le immagini su un solo thread) e restano in
// cache, così le cartelle già viste si aprono subito. Il nome nella cache è
// l'md5 di "percorso\nmodifica\nlato", che la shell calcola da sé (Qt.md5)
// per mostrare la miniatura senza chiederla.

package fm

import (
	"bytes"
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
	"io"
	"os"
	"path/filepath"
	"runtime"
	"strings"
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

// raddrizza secondo l'orientamento EXIF: le foto dei telefoni sono quasi
// sempre salvate di lato, con scritto come girarle.
func raddrizza(m *image.NRGBA, orient int) *image.NRGBA {
	if orient < 2 || orient > 8 {
		return m
	}
	w, h := m.Bounds().Dx(), m.Bounds().Dy()
	r := image.NewNRGBA(image.Rect(0, 0, w, h))
	if orient >= 5 {
		r = image.NewNRGBA(image.Rect(0, 0, h, w))
	}
	for y := range h {
		for x := range w {
			var a, b int
			switch orient {
			case 2:
				a, b = w-1-x, y
			case 3:
				a, b = w-1-x, h-1-y
			case 4:
				a, b = x, h-1-y
			case 5:
				a, b = y, x
			case 6:
				a, b = h-1-y, x
			case 7:
				a, b = h-1-y, w-1-x
			case 8:
				a, b = y, w-1-x
			}
			copy(r.Pix[r.PixOffset(a, b):][:4], m.Pix[m.PixOffset(x, y):][:4])
		}
	}
	return r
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
	testa, err := inizio(p)
	if err != nil {
		return "", err
	}
	esif, orient := miniaturaEXIF(testa)
	var f io.ReadSeeker
	if Lento(p) {
		// da un telefono via Bluetooth solo la miniatura dentro la foto
		if esif == nil {
			return "", fmt.Errorf("no embedded thumbnail")
		}
		f = bytes.NewReader(esif)
	} else {
		o, err := os.Open(p)
		if err != nil {
			return "", err
		}
		defer o.Close()
		f = o
	}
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
	dst = raddrizza(dst, orient)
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

// codaLenta: le miniature delle foto di un telefono via Bluetooth, due alla
// volta e dalle ultime chieste (quelle che si stanno guardando); uscendo
// dalla cartella le altre si lasciano perdere.
type codaLenta struct {
	mu     sync.Mutex
	pila   []fotoLenta
	attivi int
	manda  func(id int, p, out string)
}

type fotoLenta struct {
	id   int
	p    string
	side int
}

func (c *codaLenta) metti(id int, paths []string, side int) {
	c.mu.Lock()
	defer c.mu.Unlock()
	for i := len(paths) - 1; i >= 0; i-- {
		c.pila = append(c.pila, fotoLenta{id, paths[i], side})
	}
	for ; c.attivi < 2 && c.attivi < len(c.pila); c.attivi++ {
		go c.lavora()
	}
}

func (c *codaLenta) lavora() {
	for {
		c.mu.Lock()
		if len(c.pila) == 0 {
			c.attivi--
			c.mu.Unlock()
			return
		}
		f := c.pila[len(c.pila)-1]
		c.pila = c.pila[:len(c.pila)-1]
		c.mu.Unlock()
		out, err := MakeThumb(f.p, f.side)
		if err != nil {
			out = ""
		}
		c.manda(f.id, f.p, out)
	}
}

// ferma le miniature di una cartella (tutto: anche delle sue sottocartelle)
func (c *codaLenta) ferma(dir string, tutto bool) {
	c.mu.Lock()
	var resta, via []fotoLenta
	for _, f := range c.pila {
		if filepath.Dir(f.p) == dir || tutto && strings.HasPrefix(f.p, dir+"/") {
			via = append(via, f)
		} else {
			resta = append(resta, f)
		}
	}
	c.pila = resta
	c.mu.Unlock()
	for _, f := range via {
		c.manda(f.id, f.p, "")
	}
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
