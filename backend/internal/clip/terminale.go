package clip

// Gli appunti attraverso il terminale (OSC 52): via SSH il testo arriva negli
// appunti del computer da cui ci si collega, senza niente da installare sul
// server oltre a clipin. Decide il terminale: foot, kitty, Alacritty, WezTerm
// lo fanno; alcuni vanno abilitati, altri lo ignorano senza dire niente.

import (
	"bytes"
	"encoding/base64"
	"os"
	"os/exec"
	"strings"

	"corewm/internal/i18n"
)

// oltre questa misura diversi terminali tagliano o scartano la sequenza
const limiteTerminale = 74994

func viaSSH() bool { return os.Getenv("SSH_CONNECTION") != "" || os.Getenv("SSH_TTY") != "" }

func apriTerminale() (*os.File, error) { return os.OpenFile("/dev/tty", os.O_WRONLY, 0) }

// sequenza OSC 52; in screen va avvolta perché arrivi al terminale vero.
func sequenza(b []byte, primaria bool, term string) []byte {
	dove := "c"
	if primaria {
		dove = "p"
	}
	s := []byte("\x1b]52;" + dove + ";" + base64.StdEncoding.EncodeToString(b) + "\a")
	if !strings.HasPrefix(term, "screen") {
		return s
	}
	// screen accetta al massimo 768 byte per volta
	var r bytes.Buffer
	for len(s) > 0 {
		n := min(len(s), 700)
		r.WriteString("\x1bP")
		r.Write(s[:n])
		r.WriteString("\x1b\\")
		s = s[n:]
	}
	return r.Bytes()
}

func copiaTerminale(b []byte, primaria bool) error {
	// tmux tiene per sé le sequenze dei programmi: con -w le passa lui al
	// terminale (dalla 3.2)
	if os.Getenv("TMUX") != "" && !primaria && len(b) > 0 {
		if _, err := exec.LookPath("tmux"); err == nil {
			c := exec.Command("tmux", "load-buffer", "-w", "-")
			c.Stdin = bytes.NewReader(b)
			if c.Run() == nil {
				return nil
			}
		}
	}
	t, err := apriTerminale()
	if err != nil {
		return i18n.Errorf("no terminal to send the clipboard to")
	}
	defer t.Close()
	term := os.Getenv("TERM")
	if os.Getenv("STY") == "" {
		term = "" // TERM=screen anche dentro tmux
	}
	s := sequenza(b, primaria, term)
	if os.Getenv("TMUX") != "" {
		// tmux più vecchio, con allow-passthrough
		s = append(append([]byte("\x1bPtmux;"), bytes.ReplaceAll(s, []byte("\x1b"), []byte("\x1b\x1b"))...), "\x1b\\"...)
	}
	_, err = t.Write(s)
	return err
}
