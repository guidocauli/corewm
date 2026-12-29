package clip

// La console pura: su un TTY senza grafica gli appunti di sistema non
// esistono. Clipin tiene i suoi in memoria (la cartella di sessione è un
// tmpfs), leggibili solo dall'utente e uguali per tutte le sue console:
//
//	comando | clipin        su tty1
//	clipin --paste          su tty2
//
// Ci finisce anche ciò che passa dal terminale via SSH, perché --paste sullo
// stesso server lo ritrovi.

import (
	"bufio"
	"bytes"
	"io"
	"os"
	"path/filepath"
	"strconv"
	"syscall"

	"corewm/internal/i18n"
)

// consolePura: il terminale non ha appunti suoi (console di Linux, terminali
// seriali) o non c'è proprio (cron, servizi).
func consolePura() bool {
	switch os.Getenv("TERM") {
	case "", "linux", "dumb", "vt100", "vt102", "vt220":
		return os.Getenv("TMUX") == ""
	}
	t, err := apriTerminale()
	if err != nil {
		return true
	}
	t.Close()
	return false
}

// cartellaConsole: privata dell'utente, in memoria se si può.
func cartellaConsole() (string, error) {
	u := strconv.Itoa(os.Getuid())
	var base []string
	if d := os.Getenv("XDG_RUNTIME_DIR"); filepath.IsAbs(d) {
		base = append(base, filepath.Join(d, "clipin"))
	}
	base = append(base, "/run/user/"+u+"/clipin", "/dev/shm/clipin-"+u, filepath.Join(os.TempDir(), "clipin-"+u))
	var primo error
	for _, d := range base {
		err := os.Mkdir(d, 0o700)
		if err != nil && !os.IsExist(err) {
			if primo == nil {
				primo = err
			}
			continue
		}
		// /dev/shm e /tmp sono di tutti: la cartella dev'essere nostra, non
		// un collegamento preparato da altri
		i, err := os.Lstat(d)
		if err != nil {
			continue
		}
		s, ok := i.Sys().(*syscall.Stat_t)
		if !i.IsDir() || !ok || int(s.Uid) != os.Getuid() {
			primo = i18n.Errorf("%s belongs to another user", d)
			continue
		}
		if i.Mode().Perm() != 0o700 {
			if err := os.Chmod(d, 0o700); err != nil {
				continue
			}
		}
		return d, nil
	}
	return "", primo
}

func fileConsole(primaria bool) (string, error) {
	d, err := cartellaConsole()
	if err != nil {
		return "", err
	}
	if primaria {
		return filepath.Join(d, "primary"), nil
	}
	return filepath.Join(d, "clipboard"), nil
}

// copiaConsole: una riga con il tipo, poi il contenuto così com'è.
func copiaConsole(b []byte, tipo string, primaria bool) error {
	p, err := fileConsole(primaria)
	if err != nil {
		return err
	}
	f, err := os.CreateTemp(filepath.Dir(p), ".nuovo-*") // 0600
	if err != nil {
		return err
	}
	w := bufio.NewWriter(f)
	_, _ = w.WriteString(tipo + "\n")
	_, _ = w.Write(b)
	err = w.Flush()
	if e := f.Close(); err == nil {
		err = e
	}
	if err == nil {
		err = os.Rename(f.Name(), p)
	}
	if err != nil {
		_ = os.Remove(f.Name())
	}
	return err
}

func leggiConsole(primaria bool) (tipo string, b []byte, err error) {
	p, err := fileConsole(primaria)
	if err != nil {
		return "", nil, err
	}
	t, err := os.ReadFile(p)
	if os.IsNotExist(err) {
		return "", nil, errVuoti
	}
	if err != nil {
		return "", nil, err
	}
	i := bytes.IndexByte(t, '\n')
	if i <= 0 {
		return "", nil, errVuoti
	}
	return string(t[:i]), t[i+1:], nil
}

func svuotaConsole(primaria bool) error {
	p, err := fileConsole(primaria)
	if err != nil {
		return err
	}
	if err := os.Remove(p); err != nil && !os.IsNotExist(err) {
		return err
	}
	return nil
}

// scadiConsole toglie il segreto, se è ancora quello.
func scadiConsole(b []byte, primaria bool) {
	if _, c, err := leggiConsole(primaria); err == nil && bytes.Equal(b, c) {
		_ = svuotaConsole(primaria)
	}
}

func incollaConsole(o opzioni) error {
	tipo, b, err := leggiConsole(o.primaria)
	if err != nil {
		return err
	}
	t, err := mostra(offerti(tipo, false), o)
	if err != nil || t == "" {
		return err
	}
	return scrivi(o, func(d io.Writer) error { _, err := d.Write(b); return err })
}
