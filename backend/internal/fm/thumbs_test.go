// thumbs_test.go — Core:File, Guido Cauli <guido.cauli@gmail.com>

package fm

import (
	"context"
	"image"
	"image/color"
	"image/jpeg"
	"image/png"
	"os"
	"path/filepath"
	"sync"
	"testing"
)

func TestMakeThumbs(t *testing.T) {
	d := t.TempDir()
	t.Setenv("XDG_CACHE_HOME", filepath.Join(d, "cache"))
	img := image.NewRGBA(image.Rect(0, 0, 800, 400))
	for x := 0; x < 800; x++ {
		img.Set(x, 10, color.RGBA{255, 0, 0, 255})
	}
	var paths []string
	for i, enc := range []string{"a.png", "b.jpg", "c.png"} {
		p := filepath.Join(d, enc)
		f, _ := os.Create(p)
		if filepath.Ext(enc) == ".jpg" {
			_ = jpeg.Encode(f, img, nil)
		} else if i == 2 {
			_ = png.Encode(f, image.NewRGBA(image.Rect(0, 0, 50, 20))) // piccola: non si ingrandisce
		} else {
			_ = png.Encode(f, img)
		}
		f.Close()
		paths = append(paths, p)
	}
	paths = append(paths, filepath.Join(d, "manca.png"))
	var mu sync.Mutex
	got := map[string]string{}
	MakeThumbs(context.Background(), paths, 64, func(p, out string) {
		mu.Lock()
		got[p] = out
		mu.Unlock()
	})
	if len(got) != 4 || got[paths[3]] != "" {
		t.Fatalf("risultati: %v", got)
	}
	for _, p := range paths[:3] {
		st, _ := os.Stat(p)
		if got[p] != ThumbName(p, st.ModTime().Unix(), 64) {
			t.Fatalf("%s: nome %q", p, got[p])
		}
		f, err := os.Open(got[p])
		if err != nil {
			t.Fatal(err)
		}
		c, _, err := image.DecodeConfig(f)
		f.Close()
		if err != nil {
			t.Fatal(err)
		}
		want := image.Pt(128, 64)
		if filepath.Base(p) == "c.png" {
			want = image.Pt(50, 20)
		}
		if c.Width != want.X || c.Height != want.Y {
			t.Fatalf("%s: %dx%d", p, c.Width, c.Height)
		}
	}
}
