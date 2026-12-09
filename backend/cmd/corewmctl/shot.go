// corewmctl — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Cattura dello schermo (grim):
//
//	corewmctl shot screen [MONITOR]        il monitor con il fuoco, o quello dato
//	corewmctl shot window [ID]             la finestra attiva (con barra e contorno)
//	corewmctl shot area X,Y LxA            un rettangolo in coordinate globali
//	corewmctl shot freeze MONITOR          fotografa il monitor per la selezione
//	                                       della shell (file in $XDG_RUNTIME_DIR)
//	corewmctl shot crop FILE X,Y LxA LW LH ritaglia dal fermo immagine; X…A in
//	                                       pixel logici di un monitor largo LW×LH
//	opzioni: --delay S, --cursor, --no-clip, --file PERCORSO
//
// Il file va in [services] screenshots, o nella cartella delle immagini (XDG)
// sotto «Screenshots», e una copia negli appunti (wl-copy).
package main

import (
	"errors"
	"fmt"
	"image"
	"image/draw"
	"image/png"
	"math"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"time"

	"corewm/internal/comp"
	"corewm/internal/config"
	"corewm/internal/i18n"
	"corewm/internal/notes"
)

type shotResult struct {
	File      string `json:"file"`
	Clipboard bool   `json:"clipboard"`
	Width     int    `json:"width,omitempty"`
	Height    int    `json:"height,omitempty"`
}

func screenshotFolder(g config.General) string {
	if d := g.Services["screenshots"]; d != "" {
		if strings.HasPrefix(d, "~/") {
			h, _ := os.UserHomeDir()
			d = filepath.Join(h, d[2:])
		}
		return d
	}
	h, _ := os.UserHomeDir()
	if out, err := exec.Command("xdg-user-dir", "PICTURES").Output(); err == nil {
		if d := strings.TrimSpace(string(out)); d != "" && d != h {
			return notes.LocalDir(d, "Screenshots", "Schermate")
		}
	}
	return notes.LocalDir(filepath.Join(h, "Pictures"), "Screenshots", "Schermate")
}

// rettangolo "X,Y LxA"
func parseGeometry(pos, size string) (image.Rectangle, error) {
	xs, ys, ok1 := strings.Cut(pos, ",")
	ws, hs, ok2 := strings.Cut(size, "x")
	x, e1 := strconv.Atoi(strings.TrimSpace(xs))
	y, e2 := strconv.Atoi(strings.TrimSpace(ys))
	w, e3 := strconv.Atoi(strings.TrimSpace(ws))
	h, e4 := strconv.Atoi(strings.TrimSpace(hs))
	if !ok1 || !ok2 || e1 != nil || e2 != nil || e3 != nil || e4 != nil || w <= 0 || h <= 0 {
		return image.Rectangle{}, i18n.Errorf("invalid area: %s %s (e.g. 100,200 640x480)", pos, size)
	}
	return image.Rect(x, y, x+w, y+h), nil
}

func runtimeFile(name string) string {
	d := os.Getenv("XDG_RUNTIME_DIR")
	if d == "" {
		d = os.TempDir()
	}
	d = filepath.Join(d, "corewm")
	_ = os.MkdirAll(d, 0o700)
	return filepath.Join(d, name)
}

func grim(argv ...string) error {
	g, err := exec.LookPath("grim")
	if err != nil {
		return i18n.Errorf("grim is required to read the screen")
	}
	if out, err := exec.Command(g, argv...).CombinedOutput(); err != nil {
		return fmt.Errorf("grim: %s", strings.TrimSpace(string(out)))
	}
	return nil
}

// il monitor con il fuoco: quello dello spazio attivo
func focusedOutput() string {
	if l, err := comp.Workspaces(); err == nil {
		for _, s := range l {
			if s.Active && s.Output != "" {
				return s.Output
			}
		}
	}
	return ""
}

// ritagliaPNG: il rettangolo r (pixel logici di un monitor lw×lh) dal file
func cropPNG(src string, r image.Rectangle, lw, lh int, dst string) (int, int, error) {
	f, err := os.Open(src)
	if err != nil {
		return 0, 0, err
	}
	img, err := png.Decode(f)
	f.Close()
	if err != nil {
		return 0, 0, err
	}
	b := img.Bounds()
	sx, sy := 1.0, 1.0
	if lw > 0 && lh > 0 {
		sx, sy = float64(b.Dx())/float64(lw), float64(b.Dy())/float64(lh)
	}
	px := image.Rect(int(math.Floor(float64(r.Min.X)*sx)), int(math.Floor(float64(r.Min.Y)*sy)),
		int(math.Ceil(float64(r.Max.X)*sx)), int(math.Ceil(float64(r.Max.Y)*sy))).Add(b.Min).Intersect(b)
	if px.Empty() {
		return 0, 0, i18n.Errorf("the area is outside the screen")
	}
	out := image.NewRGBA(image.Rect(0, 0, px.Dx(), px.Dy()))
	draw.Draw(out, out.Bounds(), img, px.Min, draw.Src)
	g, err := os.OpenFile(dst, os.O_CREATE|os.O_WRONLY|os.O_TRUNC, 0o644)
	if err != nil {
		return 0, 0, err
	}
	if err := (&png.Encoder{CompressionLevel: png.BestSpeed}).Encode(g, out); err != nil {
		g.Close()
		return 0, 0, err
	}
	return px.Dx(), px.Dy(), g.Close()
}

func copyImage(file string) bool {
	w, err := exec.LookPath("wl-copy")
	if err != nil {
		return false
	}
	f, err := os.Open(file)
	if err != nil {
		return false
	}
	defer f.Close()
	c := exec.Command(w, "--type", "image/png")
	c.Stdin = f
	return c.Run() == nil
}

func cmdShot(args []string) error {
	var pos []string
	delay, cursor, clip, file := 0.0, false, true, ""
	for i := 0; i < len(args); i++ {
		switch a := args[i]; a {
		case "--delay":
			if i+1 >= len(args) {
				return errors.New("--delay S")
			}
			i++
			d, err := strconv.ParseFloat(args[i], 64)
			if err != nil || d < 0 || d > 60 {
				return i18n.Errorf("invalid delay: %s (0 to 60 seconds)", args[i])
			}
			delay = d
		case "--cursor":
			cursor = true
		case "--no-clip":
			clip = false
		case "--file":
			if i+1 >= len(args) {
				return errors.New("--file PATH")
			}
			i++
			file = args[i]
		default:
			pos = append(pos, a)
		}
	}
	what := "screen"
	if len(pos) > 0 {
		what = pos[0]
		pos = pos[1:]
	}
	g, _ := config.Load()
	if file == "" && what != "freeze" {
		dir := screenshotFolder(g)
		if err := os.MkdirAll(dir, 0o755); err != nil {
			return err
		}
		file = filepath.Join(dir, "screenshot-"+time.Now().Format("2006-01-02-150405")+".png")
		// due nello stesso secondo: si numerano
		for n := 2; ; n++ {
			if _, err := os.Stat(file); err != nil {
				break
			}
			file = filepath.Join(dir, fmt.Sprintf("screenshot-%s-%d.png", time.Now().Format("2006-01-02-150405"), n))
		}
	}
	if delay > 0 {
		time.Sleep(time.Duration(delay * float64(time.Second)))
	}
	base := []string{}
	if cursor {
		base = append(base, "-c")
	}
	res := shotResult{File: file}
	switch what {
	case "screen":
		out := ""
		if len(pos) > 0 {
			out = pos[0]
		} else if comp.Active() {
			out = focusedOutput()
		}
		argv := base
		if out != "" {
			argv = append(argv, "-o", out)
		}
		if err := grim(append(argv, file)...); err != nil {
			return err
		}
	case "window":
		if err := requireION(); err != nil {
			return err
		}
		l, err := comp.Windows()
		if err != nil {
			return err
		}
		var w *comp.Window
		for i := range l {
			if (len(pos) > 0 && strconv.FormatUint(l[i].ID, 10) == pos[0]) || (len(pos) == 0 && l[i].Activate) {
				w = &l[i]
			}
		}
		if w == nil {
			return i18n.Errorf("no window to capture")
		}
		var r image.Rectangle
		if w.Tile != nil && w.Tile.W > 0 {
			r = image.Rect(w.Tile.X, w.Tile.Y, w.Tile.X+w.Tile.W, w.Tile.Y+w.Tile.H)
		} else if len(w.Body) == 4 {
			r = image.Rect(w.Body[0], w.Body[1], w.Body[0]+w.Body[2], w.Body[1]+w.Body[3])
		} else {
			return i18n.Errorf("no window to capture")
		}
		if err := grim(append(base, "-g", fmt.Sprintf("%d,%d %dx%d", r.Min.X, r.Min.Y, r.Dx(), r.Dy()), file)...); err != nil {
			return err
		}
	case "area":
		if len(pos) < 2 {
			return errors.New("shot area X,Y WxH")
		}
		r, err := parseGeometry(pos[0], pos[1])
		if err != nil {
			return err
		}
		if err := grim(append(base, "-g", fmt.Sprintf("%d,%d %dx%d", r.Min.X, r.Min.Y, r.Dx(), r.Dy()), file)...); err != nil {
			return err
		}
	case "freeze":
		if len(pos) < 1 {
			return errors.New("shot freeze OUTPUT")
		}
		name := strings.Map(func(r rune) rune {
			if r == '/' || r == ' ' {
				return '_'
			}
			return r
		}, pos[0])
		f := runtimeFile("freeze-" + name + ".png")
		if err := grim(append(base, "-o", pos[0], f)...); err != nil {
			return err
		}
		return printJSON(shotResult{File: f})
	case "crop":
		if len(pos) < 5 {
			return errors.New("shot crop FILE X,Y WxH LW LH")
		}
		r, err := parseGeometry(pos[1], pos[2])
		if err != nil {
			return err
		}
		lw, e1 := strconv.Atoi(pos[3])
		lh, e2 := strconv.Atoi(pos[4])
		if e1 != nil || e2 != nil {
			return errors.New("shot crop FILE X,Y WxH LW LH")
		}
		w, h, err := cropPNG(pos[0], r, lw, lh, file)
		if err != nil {
			return err
		}
		res.Width, res.Height = w, h
	default:
		return errors.New("shot screen|window|area|freeze|crop")
	}
	if clip {
		res.Clipboard = copyImage(file)
	}
	if jsonOut {
		return printJSON(res)
	}
	fmt.Println(file)
	return nil
}
