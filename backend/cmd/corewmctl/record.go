// record.go — corewmctl — Guido Cauli <guido.cauli@gmail.com>
//
// record: registrazione dello schermo (wf-recorder) e QR (zbarimg, qrencode).

package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"syscall"
	"time"

	"corewm/internal/comp"
	"corewm/internal/config"
	"corewm/internal/i18n"
	"corewm/internal/notes"
)

// recordingState è quello che si sa della registrazione in corso.
type recordingState struct {
	Activate bool   `json:"active"`
	File     string `json:"file,omitempty"`
	Start    string `json:"start,omitempty"`
	Pid      int    `json:"pid,omitempty"`
	// Format: mp4, mkv o gif (la GIF si fa alla fine dal video in Temp)
	Format string `json:"format,omitempty"`
	Temp   string `json:"temp,omitempty"`
	Audio  string `json:"audio,omitempty"` // "", system, mic o il dispositivo
	// Ended: wf-recorder è uscito da solo (monitor staccato, disco pieno) e
	// la registrazione è da chiudere con «record stop»
	Ended bool `json:"ended,omitempty"`
	// Thumb: un fotogramma del video finito, per l'anteprima della shell
	Thumb string `json:"thumb,omitempty"`
}

func recordingStateFile() string {
	d := os.Getenv("XDG_RUNTIME_DIR")
	if d == "" {
		d = os.TempDir()
	}
	return filepath.Join(d, "corewm", "recording.json")
}

// leggiStatoGrezzo: il file di stato com'è, anche se wf-recorder è già uscito
func leggiStatoGrezzo() recordingState {
	var s recordingState
	b, err := os.ReadFile(recordingStateFile())
	if err != nil || json.Unmarshal(b, &s) != nil {
		return recordingState{}
	}
	return s
}

// registratoreVivo: il processo c'è ed è wf-recorder (un pid si riusa: a un
// altro programma non si mandano segnali)
func registratoreVivo(pid int) bool {
	if pid <= 0 {
		return false
	}
	b, err := os.ReadFile("/proc/" + strconv.Itoa(pid) + "/comm")
	return err == nil && strings.TrimSpace(string(b)) == "wf-recorder"
}

func readRecording() recordingState {
	s := leggiStatoGrezzo()
	if s.Pid <= 0 || s.File == "" {
		return recordingState{}
	}
	if !registratoreVivo(s.Pid) {
		return recordingState{Ended: true, File: s.File, Format: s.Format}
	}
	s.Activate = true
	return s
}

// videoFolder: [services] recordings, o la cartella dei video (XDG), o ~/Video.
func videoFolder(g config.General) string {
	if d := g.Services["recordings"]; d != "" {
		if strings.HasPrefix(d, "~/") {
			h, _ := os.UserHomeDir()
			d = filepath.Join(h, d[2:])
		}
		return d
	}
	if out, err := exec.Command("xdg-user-dir", "VIDEOS").Output(); err == nil {
		if d := strings.TrimSpace(string(out)); d != "" {
			h, _ := os.UserHomeDir()
			if d != h {
				return notes.LocalDir(d, "Recordings", "Registrazioni")
			}
		}
	}
	h, _ := os.UserHomeDir()
	return notes.LocalDir(filepath.Join(h, "Video"), "Recordings", "Registrazioni")
}

// chiudiRegistrazione ferma wf-recorder e chiude il lavoro (GIF, anteprima).
// Senza una registrazione da chiudere File è vuoto.
func chiudiRegistrazione() (recordingState, error) {
	niente := recordingState{}
	// anche se wf-recorder è uscito da solo (lo stato resta): si chiude
	// il lavoro, con la conversione in GIF se serve
	s := leggiStatoGrezzo()
	if s.Pid <= 0 || s.File == "" {
		return niente, nil
	}
	if registratoreVivo(s.Pid) {
		// SIGINT: wf-recorder chiude il file per bene (un disco lento o un
		// video lungo possono chiedere qualche secondo)
		syscall.Kill(s.Pid, syscall.SIGINT)
		for i := 0; i < 300 && registratoreVivo(s.Pid); i++ {
			time.Sleep(100 * time.Millisecond)
		}
		if registratoreVivo(s.Pid) {
			return niente, i18n.Errorf("wf-recorder is still closing the file: try again")
		}
	}
	// chi toglie il file di stato chiude il lavoro: uno solo, se lo stop
	// arriva insieme da due parti
	if os.Remove(recordingStateFile()) != nil {
		return niente, nil
	}
	if s.Format == "gif" && s.Temp != "" {
		// GIF: dal video registrato, con una tavolozza propria (15 fps, al più 960 px)
		if err := gif(s.Temp, s.File); err != nil {
			// la registrazione non si perde: resta il video
			os.Remove(s.File)
			video := strings.TrimSuffix(s.File, ".gif") + ".mkv"
			if os.Rename(s.Temp, video) == nil {
				return niente, i18n.Errorf("%v (the video is in %s)", err, video)
			}
			return niente, err
		}
		os.Remove(s.Temp)
	}
	if _, err := os.Stat(s.File); err != nil {
		return niente, i18n.Errorf("the recording was not saved: %s", filepath.Base(s.File))
	}
	fine := recordingState{File: s.File, Format: s.Format}
	if s.Format == "gif" {
		fine.Thumb = s.File
	} else if _, err := exec.LookPath("ffmpeg"); err == nil {
		// un nome nuovo ogni volta (la shell non rilegge lo stesso percorso);
		// le anteprime vecchie si tolgono
		vecchie, _ := filepath.Glob(filepath.Join(filepath.Dir(recordingStateFile()), "recording-thumb-*.jpg"))
		for _, v := range vecchie {
			os.Remove(v)
		}
		t := filepath.Join(filepath.Dir(recordingStateFile()), "recording-thumb-"+strings.TrimSuffix(filepath.Base(s.File), filepath.Ext(s.File))+".jpg")
		if exec.Command("ffmpeg", "-y", "-loglevel", "error", "-i", s.File, "-frames:v", "1", "-vf", "scale=320:-2", t).Run() == nil {
			fine.Thumb = t
		}
	}
	return fine, nil
}

// record [status] | start [screen|window|MONITOR] [opzioni] | stop | toggle
func cmdRecord(args []string) error {
	action := "status"
	if len(args) > 0 {
		action = args[0]
	}
	s := readRecording()
	if action == "toggle" {
		action = "start"
		if s.Activate {
			action = "stop"
		}
	}
	switch action {
	case "status":
		return printJSON(s)
	case "stop":
		fine, err := chiudiRegistrazione()
		if err != nil || fine.File == "" {
			return err
		}
		if jsonOut {
			return printJSON(fine)
		}
		fmt.Println(fine.File)
		return nil
	case "start":
	default:
		return errors.New("record [status|start [screen|window|MONITOR] [--window ID] [--geometry \"X,Y WxH\"] [--audio[=system|mic|DEVICE]] [--format mp4|mkv|gif] [--fps N]|stop|toggle]")
	}
	if s.Activate {
		return i18n.Errorf("a recording is already running: %s", s.File)
	}
	if s.Ended {
		// una registrazione finita da sola e mai chiusa: prima quella
		if _, err := chiudiRegistrazione(); err != nil {
			fmt.Fprintln(os.Stderr, err)
		}
	}
	rec, err := exec.LookPath("wf-recorder")
	if err != nil {
		return i18n.Errorf("wf-recorder is required (package wf-recorder)")
	}
	g, err := config.Load()
	if err != nil {
		return err
	}
	dir := videoFolder(g)
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return err
	}
	what, finestra, geometria, audio, formato, fps := "screen", "", "", "", "mp4", 0
	for i := 1; i < len(args); i++ {
		a := args[i]
		valore := func() string {
			if i+1 < len(args) {
				i++
				return args[i]
			}
			return ""
		}
		switch {
		case a == "--audio":
			audio = "mic"
		case strings.HasPrefix(a, "--audio="):
			audio = strings.TrimPrefix(a, "--audio=")
		case a == "--window":
			finestra = valore()
		case a == "--geometry":
			geometria = valore()
		case a == "--format":
			formato = valore()
		case a == "--fps":
			n, err := strconv.Atoi(valore())
			if err != nil || n < 1 || n > 240 {
				return i18n.Errorf("--fps: from 1 to 240")
			}
			fps = n
		case strings.HasPrefix(a, "-"):
			return i18n.Errorf("unknown option: %s", a)
		default:
			what = a
		}
	}
	if formato != "mp4" && formato != "mkv" && formato != "gif" {
		return i18n.Errorf("--format: mp4, mkv or gif")
	}
	base := i18n.Msg("recording") + "-" + time.Now().Format("20060102-150405")
	file := filepath.Join(dir, base+"."+formato)
	registrato, temp := file, ""
	if formato == "gif" {
		if _, err := exec.LookPath("ffmpeg"); err != nil {
			return i18n.Errorf("ffmpeg is required for GIF recordings")
		}
		// accanto alla GIF, non in XDG_RUNTIME_DIR: è in memoria e piccolo, un
		// video lungo lo riempirebbe
		temp = filepath.Join(dir, "."+base+".mkv")
		registrato = temp
		audio = "" // la GIF non ha audio
	}
	argv := []string{"-f", registrato, "-y"}
	if fps > 0 {
		argv = append(argv, "-r", strconv.Itoa(fps))
	}
	switch audio {
	case "":
	case "mic":
		argv = append(argv, "-a")
	case "system":
		// il suono del sistema: il monitor dell'uscita predefinita
		d, err := sorgenteAudio(true)
		if err != nil {
			return err
		}
		argv = append(argv, "--audio="+d)
	default:
		if strings.ContainsAny(audio, " \n") || strings.HasPrefix(audio, "-") {
			return i18n.Errorf("invalid audio device: %s", audio)
		}
		argv = append(argv, "--audio="+audio)
	}
	if geometria != "" {
		if !geometriaValida.MatchString(geometria) {
			return i18n.Errorf("--geometry: \"X,Y WxH\"")
		}
		var x, y, w, h int
		fmt.Sscanf(geometria, "%d,%d %dx%d", &x, &y, &w, &h)
		// H.264 vuole lati pari
		w, h = w&^1, h&^1
		if w < 2 || h < 2 {
			return i18n.Errorf("--geometry: \"X,Y WxH\"")
		}
		what = "area"
		argv = append(argv, "-g", fmt.Sprintf("%d,%d %dx%d", x, y, w, h))
	}
	if finestra != "" {
		if geometria != "" {
			return i18n.Errorf("--window and --geometry: only one")
		}
		what = "window-id"
	}
	switch what {
	case "area":
	case "window-id":
		l, err := comp.Windows()
		if err != nil {
			return err
		}
		trovata := false
		for _, f := range l {
			if strconv.FormatUint(f.ID, 10) == finestra && len(f.Body) == 4 {
				// H.264 vuole lati pari
				argv = append(argv, "-g", fmt.Sprintf("%d,%d %dx%d", f.Body[0], f.Body[1], f.Body[2]&^1, f.Body[3]&^1))
				trovata = true
			}
		}
		if !trovata {
			return i18n.Errorf("no window %s to record", finestra)
		}
	case "screen":
		// il monitor con il fuoco (quello della finestra attiva)
		if l, err := comp.Windows(); err == nil {
			for _, f := range l {
				if f.Activate && f.Monitor != "" {
					argv = append(argv, "-o", f.Monitor)
				}
			}
		}
	case "window":
		l, err := comp.Windows()
		if err != nil {
			return err
		}
		foundOne := false
		for _, f := range l {
			if f.Activate && len(f.Body) == 4 {
				argv = append(argv, "-g", fmt.Sprintf("%d,%d %dx%d", f.Body[0], f.Body[1], f.Body[2]&^1, f.Body[3]&^1))
				foundOne = true
			}
		}
		if !foundOne {
			return i18n.Errorf("no active window to record")
		}
	default:
		argv = append(argv, "-o", what)
	}
	c := exec.Command(rec, argv...)
	c.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	os.MkdirAll(filepath.Dir(recordingStateFile()), 0o700)
	log, err := os.Create(filepath.Join(filepath.Dir(recordingStateFile()), "recording.log"))
	if err != nil {
		return err
	}
	defer log.Close()
	c.Stdout, c.Stderr = log, log
	if err := c.Start(); err != nil {
		return err
	}
	finished := make(chan error, 1)
	go func() { finished <- c.Wait() }()
	select {
	case <-finished:
		if temp != "" {
			os.Remove(temp)
		}
		b, _ := os.ReadFile(filepath.Join(filepath.Dir(recordingStateFile()), "recording.log"))
		rows := strings.Split(strings.TrimSpace(string(b)), "\n")
		return i18n.Errorf("wf-recorder stopped: %s", rows[len(rows)-1])
	case <-time.After(800 * time.Millisecond):
	}
	ns := recordingState{Activate: true, File: file, Start: time.Now().Format(time.RFC3339), Pid: c.Process.Pid, Format: formato, Temp: temp, Audio: audio}
	os.MkdirAll(filepath.Dir(recordingStateFile()), 0o700)
	b, _ := json.Marshal(ns)
	if err := os.WriteFile(recordingStateFile(), b, 0o600); err != nil {
		return err
	}
	if jsonOut {
		return printJSON(ns)
	}
	fmt.Println(file)
	return nil
}

var geometriaValida = regexp.MustCompile(`^-?\d+,-?\d+ \d+x\d+$`)

// sorgenteAudio: il monitor dell'uscita predefinita (sistema) o l'ingresso
// predefinito (microfono), con pactl (PulseAudio o PipeWire).
func sorgenteAudio(sistema bool) (string, error) {
	if _, err := exec.LookPath("pactl"); err != nil {
		return "", i18n.Errorf("pactl is required to record the system audio")
	}
	cosa := "get-default-source"
	if sistema {
		cosa = "get-default-sink"
	}
	out, err := exec.Command("pactl", cosa).Output()
	n := strings.TrimSpace(string(out))
	if err != nil || n == "" {
		return "", i18n.Errorf("no default audio device")
	}
	if sistema {
		n += ".monitor"
	}
	return n, nil
}

// gif converte il video in una GIF con la tavolozza del video stesso.
func gif(video, uscita string) error {
	filtro := "fps=15,scale='min(960,iw)':-1:flags=lanczos,split[a][b];[a]palettegen=stats_mode=diff[p];[b][p]paletteuse=dither=bayer:bayer_scale=5"
	out, err := exec.Command("ffmpeg", "-y", "-loglevel", "error", "-i", video, "-filter_complex", filtro, uscita).CombinedOutput()
	if err != nil {
		return i18n.Errorf("GIF conversion failed: %s", strings.TrimSpace(string(out)))
	}
	return nil
}

// qr read [FILE] | make TESTO: legge i QR di un'immagine (o di tutto lo
// schermo, con grim) o ne fa uno (PNG in $XDG_RUNTIME_DIR) dal testo.
func cmdQR(args []string) error {
	if len(args) == 0 {
		return i18n.Errorf("qr read [FILE] | qr make TEXT")
	}
	switch args[0] {
	case "read":
		img := ""
		if len(args) > 1 {
			img = args[1]
		} else {
			if _, err := exec.LookPath("grim"); err != nil {
				return i18n.Errorf("grim is required to read the screen")
			}
			f, err := os.CreateTemp("", "corewm-qr-*.png")
			if err != nil {
				return err
			}
			f.Close()
			defer os.Remove(f.Name())
			argv := []string{}
			if l, err := comp.Windows(); err == nil {
				for _, x := range l {
					if x.Activate && x.Monitor != "" {
						argv = append(argv, "-o", x.Monitor)
					}
				}
			}
			if out, err := exec.Command("grim", append(argv, f.Name())...).CombinedOutput(); err != nil {
				return fmt.Errorf("grim: %s", strings.TrimSpace(string(out)))
			}
			img = f.Name()
		}
		if _, err := exec.LookPath("zbarimg"); err != nil {
			return i18n.Errorf("zbarimg is required (package zbar or zbar-tools)")
		}
		out, _ := exec.Command("zbarimg", "--quiet", "--raw", img).Output()
		texts := []string{}
		for _, r := range strings.Split(strings.TrimSpace(string(out)), "\n") {
			if r = strings.TrimSpace(r); r != "" {
				texts = append(texts, r)
			}
		}
		if jsonOut {
			return printJSON(texts)
		}
		if len(texts) == 0 {
			return i18n.Errorf("no QR code found")
		}
		fmt.Println(strings.Join(texts, "\n"))
		return nil
	case "make":
		text := strings.Join(args[1:], " ")
		if text == "" {
			return i18n.Errorf("qr make TEXT")
		}
		if _, err := exec.LookPath("qrencode"); err != nil {
			return i18n.Errorf("qrencode is required (package qrencode)")
		}
		dir := filepath.Dir(recordingStateFile())
		os.MkdirAll(dir, 0o700)
		file := filepath.Join(dir, "qr-"+strconv.FormatInt(time.Now().UnixNano(), 36)+".png")
		if out, err := exec.Command("qrencode", "-s", "10", "-m", "2", "-o", file, text).CombinedOutput(); err != nil {
			return fmt.Errorf("qrencode: %s", strings.TrimSpace(string(out)))
		}
		if jsonOut {
			return printJSON(map[string]string{"file": file, "text": text})
		}
		fmt.Println(file)
		return nil
	}
	return i18n.Errorf("qr read [FILE] | qr make TEXT")
}
