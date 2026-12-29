package clip

// wl-copy, dove il compositore non offre data-control (GNOME), e cliphist.

import (
	"bytes"
	"io"
	"os"
	"os/exec"
	"strings"
	"syscall"
	"time"

	"corewm/internal/i18n"
)

func ceProgramma(p string) bool { _, err := exec.LookPath(p); return err == nil }

// esegui lancia uno strumento che resta in background a servire gli appunti.
// Le uscite non sono pipe (l'attesa durerebbe quanto la copia): gli errori
// passano da un file. Con durata > 0 resta in primo piano e si ferma allora.
func esegui(b []byte, durata time.Duration, pronto func(), nome string, arg ...string) error {
	c := exec.Command(nome, arg...)
	c.Stdin = bytes.NewReader(b)
	c.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	f, err := os.CreateTemp("", "clipin-*")
	if err == nil {
		_ = os.Remove(f.Name())
		defer f.Close()
		c.Stderr = f
	}
	errore := func(err error) error {
		if err == nil {
			return nil
		}
		if f != nil {
			if t, e := io.ReadAll(io.NewSectionReader(f, 0, 2000)); e == nil && len(bytes.TrimSpace(t)) > 0 {
				return i18n.Errorf("%s: %s", nome, strings.TrimSpace(string(t)))
			}
		}
		return i18n.Errorf("%s: %v", nome, err)
	}
	if durata <= 0 {
		return errore(c.Run())
	}
	if err := c.Start(); err != nil {
		return errore(err)
	}
	fine := make(chan error, 1)
	go func() { fine <- c.Wait() }()
	select {
	case err := <-fine:
		return errore(err)
	case <-time.After(300 * time.Millisecond):
	}
	pronto()
	select {
	case <-fine: // un altro programma ha preso gli appunti
	case <-time.After(durata):
		_ = c.Process.Kill()
	}
	return nil
}

func argomentiWlCopy(tipo string, o opzioni) []string {
	a := []string{"--type", tipo}
	if o.primaria {
		a = append(a, "--primary")
	}
	if o.segreto > 0 {
		a = append(a, "--foreground")
	}
	return a
}

// --- cronologia ------------------------------------------------------------------

// TogliDallaCronologia cancella da cliphist le voci recenti uguali al segreto.
func TogliDallaCronologia(segreto string) {
	if !ceProgramma("cliphist") {
		return
	}
	out, err := exec.Command("cliphist", "list").Output()
	if err != nil {
		return
	}
	righe := strings.Split(string(out), "\n")
	if len(righe) > 20 {
		righe = righe[:20]
	}
	for _, r := range righe {
		id, _, ok := strings.Cut(r, "\t")
		if !ok || id == "" {
			continue
		}
		v, err := exec.Command("cliphist", "decode", id).Output()
		if err != nil {
			continue
		}
		if string(v) == segreto || strings.TrimRight(string(v), "\n") == strings.TrimRight(segreto, "\n") {
			d := exec.Command("cliphist", "delete")
			d.Stdin = strings.NewReader(r + "\n")
			_ = d.Run()
		}
	}
}
