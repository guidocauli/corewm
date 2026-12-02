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
)

// statoRegistrazione è quello che si sa della registrazione in corso.
type statoRegistrazione struct {
	Attiva bool   `json:"attiva"`
	File   string `json:"file,omitempty"`
	Inizio string `json:"inizio,omitempty"`
	Pid    int    `json:"pid,omitempty"`
}

func fileStatoRegistrazione() string {
	d := os.Getenv("XDG_RUNTIME_DIR")
	if d == "" {
		d = os.TempDir()
	}
	return filepath.Join(d, "corewm", "registrazione.json")
}

func leggiRegistrazione() statoRegistrazione {
	var s statoRegistrazione
	b, err := os.ReadFile(fileStatoRegistrazione())
	if err != nil || json.Unmarshal(b, &s) != nil {
		return statoRegistrazione{}
	}
	if s.Pid <= 0 || syscall.Kill(s.Pid, 0) != nil {
		return statoRegistrazione{}
	}
	s.Attiva = true
	return s
}

// cartellaVideo: [servizi] registrazioni, o la cartella dei video (XDG), o ~/Video.
func cartellaVideo(g config.Generale) string {
	if d := g.Servizi["registrazioni"]; d != "" {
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
				return filepath.Join(d, "Registrazioni")
			}
		}
	}
	h, _ := os.UserHomeDir()
	return filepath.Join(h, "Video", "Registrazioni")
}

// record [status] | start [screen|window|MONITOR] [--audio] | stop | toggle
func comandoRegistra(args []string) error {
	azione := "status"
	if len(args) > 0 {
		azione = args[0]
	}
	s := leggiRegistrazione()
	if azione == "toggle" {
		azione = "start"
		if s.Attiva {
			azione = "stop"
		}
	}
	switch azione {
	case "status":
		return stampaJSON(s)
	case "stop":
		if !s.Attiva {
			return nil
		}
		// SIGINT: wf-recorder chiude il file per bene
		syscall.Kill(s.Pid, syscall.SIGINT)
		for i := 0; i < 50 && syscall.Kill(s.Pid, 0) == nil; i++ {
			time.Sleep(100 * time.Millisecond)
		}
		os.Remove(fileStatoRegistrazione())
		if jsonOut {
			return stampaJSON(statoRegistrazione{File: s.File})
		}
		fmt.Println(s.File)
		return nil
	case "start":
	default:
		return errors.New("record [status|start [screen|window|MONITOR] [--audio]|stop|toggle]")
	}
	if s.Attiva {
		return fmt.Errorf("c'è già una registrazione in corso: %s", s.File)
	}
	rec, err := exec.LookPath("wf-recorder")
	if err != nil {
		return errors.New("serve wf-recorder (pacchetto wf-recorder)")
	}
	g, err := config.Carica()
	if err != nil {
		return err
	}
	dir := cartellaVideo(g)
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return err
	}
	file := filepath.Join(dir, "registrazione-"+time.Now().Format("20060102-150405")+".mp4")
	argv := []string{"-f", file, "-y"}
	cosa := "screen"
	for _, a := range args[1:] {
		switch {
		case a == "--audio":
			argv = append(argv, "-a")
		default:
			cosa = a
		}
	}
	switch cosa {
	case "screen":
		// il monitor con il fuoco (quello della finestra attiva)
		if l, err := comp.Finestre(); err == nil {
			for _, f := range l {
				if f.Attiva && f.Monitor != "" {
					argv = append(argv, "-o", f.Monitor)
				}
			}
		}
	case "window":
		l, err := comp.Finestre()
		if err != nil {
			return err
		}
		trovata := false
		for _, f := range l {
			if f.Attiva && len(f.Corpo) == 4 {
				argv = append(argv, "-g", fmt.Sprintf("%d,%d %dx%d", f.Corpo[0], f.Corpo[1], f.Corpo[2], f.Corpo[3]))
				trovata = true
			}
		}
		if !trovata {
			return errors.New("nessuna finestra attiva da registrare")
		}
	default:
		argv = append(argv, "-o", cosa)
	}
	c := exec.Command(rec, argv...)
	c.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	log, _ := os.Create(filepath.Join(filepath.Dir(fileStatoRegistrazione()), "registrazione.log"))
	c.Stdout, c.Stderr = log, log
	if err := c.Start(); err != nil {
		return err
	}
	finito := make(chan error, 1)
	go func() { finito <- c.Wait() }()
	select {
	case <-finito:
		b, _ := os.ReadFile(filepath.Join(filepath.Dir(fileStatoRegistrazione()), "registrazione.log"))
		righe := strings.Split(strings.TrimSpace(string(b)), "\n")
		return fmt.Errorf("wf-recorder si è fermato: %s", righe[len(righe)-1])
	case <-time.After(800 * time.Millisecond):
	}
	ns := statoRegistrazione{Attiva: true, File: file, Inizio: time.Now().Format(time.RFC3339), Pid: c.Process.Pid}
	os.MkdirAll(filepath.Dir(fileStatoRegistrazione()), 0o700)
	b, _ := json.Marshal(ns)
	if err := os.WriteFile(fileStatoRegistrazione(), b, 0o600); err != nil {
		return err
	}
	if jsonOut {
		return stampaJSON(ns)
	}
	fmt.Println(file)
	return nil
}

// qr read [FILE] | make TESTO: legge i QR di un'immagine (o di tutto lo
// schermo, con grim) o ne fa uno (PNG in $XDG_RUNTIME_DIR) dal testo.
func comandoQR(args []string) error {
	if len(args) == 0 {
		return errors.New("qr read [FILE] | qr make TESTO")
	}
	switch args[0] {
	case "read":
		img := ""
		if len(args) > 1 {
			img = args[1]
		} else {
			if _, err := exec.LookPath("grim"); err != nil {
				return errors.New("serve grim per leggere lo schermo")
			}
			f, err := os.CreateTemp("", "corewm-qr-*.png")
			if err != nil {
				return err
			}
			f.Close()
			defer os.Remove(f.Name())
			argv := []string{}
			if l, err := comp.Finestre(); err == nil {
				for _, x := range l {
					if x.Attiva && x.Monitor != "" {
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
			return errors.New("serve zbarimg (pacchetto zbar o zbar-tools)")
		}
		out, _ := exec.Command("zbarimg", "--quiet", "--raw", img).Output()
		testi := []string{}
		for _, r := range strings.Split(strings.TrimSpace(string(out)), "\n") {
			if r = strings.TrimSpace(r); r != "" {
				testi = append(testi, r)
			}
		}
		if jsonOut {
			return stampaJSON(testi)
		}
		if len(testi) == 0 {
			return errors.New("nessun codice QR trovato")
		}
		fmt.Println(strings.Join(testi, "\n"))
		return nil
	case "make":
		testo := strings.Join(args[1:], " ")
		if testo == "" {
			return errors.New("qr make TESTO")
		}
		if _, err := exec.LookPath("qrencode"); err != nil {
			return errors.New("serve qrencode (pacchetto qrencode)")
		}
		dir := filepath.Dir(fileStatoRegistrazione())
		os.MkdirAll(dir, 0o700)
		file := filepath.Join(dir, "qr-"+strconv.FormatInt(time.Now().UnixNano(), 36)+".png")
		if out, err := exec.Command("qrencode", "-s", "10", "-m", "2", "-o", file, testo).CombinedOutput(); err != nil {
			return fmt.Errorf("qrencode: %s", strings.TrimSpace(string(out)))
		}
		if jsonOut {
			return stampaJSON(map[string]string{"file": file, "testo": testo})
		}
		fmt.Println(file)
		return nil
	}
	return errors.New("qr read [FILE] | qr make TESTO")
}
