// registra.go — corewmctl — Guido Cauli <guido.cauli@gmail.com>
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
	"strconv"
	"strings"
	"syscall"
	"time"

	"corewm/internal/comp"
	"corewm/internal/config"
	"corewm/internal/i18n"
	"corewm/internal/notes"
)

// statoRegistrazione è quello che si sa della registrazione in corso.
type recordingState struct {
	Activate bool   `json:"active"`
	File     string `json:"file,omitempty"`
	Start    string `json:"start,omitempty"`
	Pid      int    `json:"pid,omitempty"`
}

func recordingStateFile() string {
	d := os.Getenv("XDG_RUNTIME_DIR")
	if d == "" {
		d = os.TempDir()
	}
	return filepath.Join(d, "corewm", "recording.json")
}

func readRecording() recordingState {
	var s recordingState
	b, err := os.ReadFile(recordingStateFile())
	if err != nil || json.Unmarshal(b, &s) != nil {
		return recordingState{}
	}
	if s.Pid <= 0 || syscall.Kill(s.Pid, 0) != nil {
		return recordingState{}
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

// record [status] | start [screen|window|MONITOR] [--audio] | stop | toggle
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
		if !s.Activate {
			return nil
		}
		// SIGINT: wf-recorder chiude il file per bene
		syscall.Kill(s.Pid, syscall.SIGINT)
		for i := 0; i < 50 && syscall.Kill(s.Pid, 0) == nil; i++ {
			time.Sleep(100 * time.Millisecond)
		}
		os.Remove(recordingStateFile())
		if jsonOut {
			return printJSON(recordingState{File: s.File})
		}
		fmt.Println(s.File)
		return nil
	case "start":
	default:
		return errors.New("record [status|start [screen|window|MONITOR] [--audio]|stop|toggle]")
	}
	if s.Activate {
		return i18n.Errorf("a recording is already running: %s", s.File)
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
	file := filepath.Join(dir, i18n.Msg("recording")+"-"+time.Now().Format("20060102-150405")+".mp4")
	argv := []string{"-f", file, "-y"}
	what := "screen"
	for _, a := range args[1:] {
		switch {
		case a == "--audio":
			argv = append(argv, "-a")
		default:
			what = a
		}
	}
	switch what {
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
				argv = append(argv, "-g", fmt.Sprintf("%d,%d %dx%d", f.Body[0], f.Body[1], f.Body[2], f.Body[3]))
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
	log, _ := os.Create(filepath.Join(filepath.Dir(recordingStateFile()), "recording.log"))
	c.Stdout, c.Stderr = log, log
	if err := c.Start(); err != nil {
		return err
	}
	finished := make(chan error, 1)
	go func() { finished <- c.Wait() }()
	select {
	case <-finished:
		b, _ := os.ReadFile(filepath.Join(filepath.Dir(recordingStateFile()), "recording.log"))
		rows := strings.Split(strings.TrimSpace(string(b)), "\n")
		return i18n.Errorf("wf-recorder stopped: %s", rows[len(rows)-1])
	case <-time.After(800 * time.Millisecond):
	}
	ns := recordingState{Activate: true, File: file, Start: time.Now().Format(time.RFC3339), Pid: c.Process.Pid}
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
