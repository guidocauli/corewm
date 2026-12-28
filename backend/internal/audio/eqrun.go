// corewmctl — Guido Cauli <guido.cauli@gmail.com>
//
// Il processo dell'equalizzatore: «corewmctl audio eq-run» tiene acceso
// pipewire -c con i filtri, uno solo per utente anche con più console.
// Una connessione ferma al server dice quando finisce (niente controlli
// periodici): se riparte entro un minuto l'equalizzatore torna, altrimenti
// il processo esce.

package audio

import (
	"context"
	"errors"
	"io"
	"net"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"runtime"
	"strconv"
	"strings"
	"syscall"
	"time"

	"corewm/internal/i18n"
)

func eqDir() string {
	d := os.Getenv("XDG_RUNTIME_DIR")
	if d == "" {
		d = filepath.Join(os.TempDir(), "corewm-"+strconv.Itoa(os.Getuid()))
	}
	return filepath.Join(d, "corewm")
}

func eqFile(n string) string { return filepath.Join(eqDir(), n) }

// socket di PipeWire
func pwSocket() string {
	n := os.Getenv("PIPEWIRE_REMOTE")
	if n == "" {
		n = "pipewire-0"
	}
	if strings.HasPrefix(n, "/") {
		return n
	}
	d := os.Getenv("PIPEWIRE_RUNTIME_DIR")
	if d == "" {
		d = os.Getenv("XDG_RUNTIME_DIR")
	}
	return filepath.Join(d, n)
}

// eqLock prende il blocco del processo; nil se lo tiene già un altro.
func eqLock() *os.File {
	if os.MkdirAll(eqDir(), 0o700) != nil {
		return nil
	}
	f, err := os.OpenFile(eqFile("eq.lock"), os.O_CREATE|os.O_RDWR|syscall.O_CLOEXEC, 0o600)
	if err != nil {
		return nil
	}
	if syscall.Flock(int(f.Fd()), syscall.LOCK_EX|syscall.LOCK_NB) != nil {
		f.Close()
		return nil
	}
	return f
}

// eqPid: il processo acceso, 0 se non c'è.
func eqPid() int {
	if f := eqLock(); f != nil {
		f.Close()
		return 0
	}
	b, err := os.ReadFile(eqFile("eq.lock"))
	if err != nil {
		return 0
	}
	n, _ := strconv.Atoi(strings.TrimSpace(string(b)))
	// il numero può essere vecchio: deve essere proprio lui
	if c, err := os.ReadFile("/proc/" + strconv.Itoa(n) + "/cmdline"); err != nil || !strings.Contains(string(c), "eq-run") {
		return 0
	}
	return n
}

func rawDriver(d Driver) *equalized {
	if e, ok := d.(*equalized); ok {
		return e
	}
	return &equalized{Driver: d}
}

// StartEQ accende l'equalizzatore (o, se è acceso, applica la curva) e gli
// fa prendere il posto dell'uscita predefinita.
func StartEQ(d Driver) error {
	e := rawDriver(d)
	st, err := e.State()
	if err != nil {
		return err
	}
	if err := EQSupported(st.Server); err != nil {
		return err
	}
	s, err := Load()
	if err != nil {
		return err
	}
	if e.id == "" {
		// suona nel dispositivo predefinito di adesso
		if o, _, ok := Find(st, Output, Default); ok && o.Name != s.EQ.Output {
			s.EQ.Output = o.Name
			if err := Update(func(x *Settings) error { x.EQ.Output = o.Name; return nil }); err != nil {
				return err
			}
		}
		if eqPid() == 0 {
			io, err := os.Executable()
			if err != nil {
				return err
			}
			c := exec.Command(io, "audio", "eq-run")
			c.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
			if err := c.Start(); err != nil {
				return err
			}
			_ = c.Process.Release()
		}
		for i := 0; i < 50 && (e.id == "" || e.flusso == ""); i++ {
			time.Sleep(100 * time.Millisecond)
			if _, err := e.State(); err != nil {
				return err
			}
		}
		if e.id == "" {
			m := i18n.Msg("the equalizer did not start")
			if b, err := os.ReadFile(eqFile("eq.log")); err == nil && len(strings.TrimSpace(string(b))) > 0 {
				r := strings.Split(strings.TrimSpace(string(b)), "\n")
				m += ": " + r[len(r)-1]
			}
			return errors.New(m)
		}
	} else if err := EQApplyLive(s.EQ); err != nil {
		return err
	}
	// il volume dell'uscita virtuale non conta: resta al massimo
	if e.volume != 100 {
		_ = e.Driver.SetVolume(Output, e.id, 100)
	}
	if e.muto {
		_ = e.Driver.SetMute(Output, e.id, false)
	}
	return e.predefinito()
}

// StopEQ lo spegne: l'uscita predefinita torna quella vera, poi il processo
// finisce (le app passano da sole al dispositivo).
func StopEQ(d Driver) error {
	e := rawDriver(d)
	st, err := e.State()
	if err != nil {
		return err
	}
	if e.attivo {
		if o, _, ok := Find(st, Output, e.destinazione); ok {
			id := o.ID
			if e.Name() == "pactl" {
				id = o.Name
			}
			if err := e.Driver.SetDefault(Output, id); err != nil {
				return err
			}
		}
	}
	pid := eqPid()
	if pid <= 1 {
		return nil
	}
	if err := syscall.Kill(pid, syscall.SIGTERM); err != nil && !errors.Is(err, syscall.ESRCH) {
		return err
	}
	for i := 0; i < 30 && eqPid() != 0; i++ {
		time.Sleep(50 * time.Millisecond)
	}
	e.visto = false
	return nil
}

// RestoreEQ: all'inizio della sessione, se era acceso.
func RestoreEQ() error {
	s, err := Load()
	if err != nil || !s.EQ.Enabled {
		return err
	}
	// il server audio può partire insieme alla sessione
	for i := 0; ; i++ {
		d, err := Detect()
		if err == nil {
			// il dispositivo ricordato può comparire poco dopo
			if st, err := d.State(); err == nil && s.EQ.Output != "" && !st.Equalizer && i < 5 {
				if _, _, ok := Find(st, Output, s.EQ.Output); !ok {
					time.Sleep(time.Second)
					continue
				}
			}
			return StartEQ(d)
		}
		if i >= 15 {
			return err
		}
		time.Sleep(time.Second)
	}
}

// RunEQ è il processo (corewmctl audio eq-run).
func RunEQ() error {
	// PR_SET_PDEATHSIG segue il thread che ha avviato il processo
	runtime.LockOSThread()
	blocco := eqLock()
	if blocco == nil {
		return nil // c'è già
	}
	defer blocco.Close()
	_ = blocco.Truncate(0)
	_, _ = blocco.WriteAt([]byte(strconv.Itoa(os.Getpid())), 0)
	ctx, basta := signal.NotifyContext(context.Background(), syscall.SIGTERM, syscall.SIGINT)
	defer basta()
	pw, err := exec.LookPath("pipewire")
	if err != nil {
		return err
	}
	caduto := 0
	for giro := 0; ctx.Err() == nil; giro++ {
		// il server: si aspetta che ci sia, al più un minuto
		var c net.Conn
		for i := 0; i < 30; i++ {
			if c, err = net.Dial("unix", pwSocket()); err == nil {
				break
			}
			select {
			case <-ctx.Done():
				return nil
			case <-time.After(2 * time.Second):
			}
		}
		if c == nil {
			return err
		}
		s, err := Load()
		if err != nil {
			c.Close()
			return err
		}
		if err := os.WriteFile(eqFile("eq.conf"), []byte(EQConfig(s.EQ)), 0o600); err != nil {
			c.Close()
			return err
		}
		log, err := os.OpenFile(eqFile("eq.log"), os.O_CREATE|os.O_TRUNC|os.O_WRONLY, 0o600)
		if err != nil {
			c.Close()
			return err
		}
		p := exec.Command(pw, "-c", eqFile("eq.conf"))
		p.Stdout, p.Stderr = log, log
		// se questo processo muore, l'equalizzatore non resta orfano
		p.SysProcAttr = &syscall.SysProcAttr{Pdeathsig: syscall.SIGTERM}
		inizio := time.Now()
		err = p.Start()
		log.Close()
		if err != nil {
			c.Close()
			return err
		}
		chiuso := make(chan struct{})
		go func() { _, _ = io.Copy(io.Discard, c); close(chiuso) }()
		uscito := make(chan struct{})
		go func() { _ = p.Wait(); close(uscito) }()
		if giro > 0 {
			// il server è ripartito: l'uscita predefinita può essere cambiata
			go func() {
				time.Sleep(2 * time.Second)
				if d, err := Detect(); err == nil {
					_ = StartEQ(d)
				}
			}()
		}
		riparte := false
		select {
		case <-ctx.Done():
		case <-chiuso:
			riparte = true
		case <-uscito:
			// i filtri si sono fermati da soli: si riprova qualche volta
			if time.Since(inizio) > time.Minute {
				caduto = 0
			}
			if caduto++; caduto > 3 {
				c.Close()
				return i18n.Errorf("the equalizer keeps stopping, see %s", eqFile("eq.log"))
			}
			time.Sleep(time.Second)
		}
		c.Close()
		_ = p.Process.Signal(syscall.SIGTERM)
		select {
		case <-uscito:
		case <-time.After(2 * time.Second):
			_ = p.Process.Kill()
			<-uscito
		}
		if riparte {
			time.Sleep(time.Second)
		}
	}
	return nil
}
