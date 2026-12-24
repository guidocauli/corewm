// corewmctl — Guido Cauli <guido.cauli@gmail.com>
//
// Montaggi salvati di Core:File e volumi, per la barra e il terminale:
//
//	mounts list                    i montaggi salvati, con lo stato
//	mounts connect|disconnect NOME [--password-stdin]
//	mounts auto                    ricollega quelli "all'accesso" (la sessione)
//	mounts phones                  ricollega i telefoni quando si connettono
//	mounts system-apply|system-remove|iscsi-targets|iscsi-volumes
//	                               da root, con la richiesta JSON su stdin
//	volumes [--follow]             dischi, volumi rimovibili e di rete
//	volumes mount|unmount|eject DISPOSITIVO

package main

import (
	"bytes"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"os/user"
	"path/filepath"
	"strconv"
	"time"

	"golang.org/x/sys/unix"

	"corewm/internal/config"
	"corewm/internal/fm"
	"corewm/internal/i18n"
	"corewm/internal/segreti"
)

func fileMontaggi() string { return filepath.Join(config.Dir(), "mounts.toml") }

func cmdMounts(args []string) error {
	if err := atLeast(args, 1, "mounts list|connect NAME|disconnect NAME|auto|phones"); err != nil {
		return err
	}
	switch args[0] {
	case "list":
		l, err := fm.Montaggi(fileMontaggi())
		if err != nil {
			return err
		}
		return printJSON(l)
	case "connect", "disconnect":
		if err := atLeast(args[1:], 1, "mounts "+args[0]+" NAME"); err != nil {
			return err
		}
		m, err := fm.TrovaMontaggio(fileMontaggi(), args[1])
		if err != nil {
			return err
		}
		if args[0] == "disconnect" {
			return m.Scollega(fileMontaggi())
		}
		pw := ""
		if hasFlag(args, "--password-stdin") {
			if pw, err = leggiPassword(); err != nil {
				return err
			}
		} else if m.SavePassword {
			if pw, err = segreti.Leggi(m.Name, true); err != nil {
				return err
			}
		}
		p, err := m.DoMount(pw)
		if err != nil {
			return err
		}
		if jsonOut {
			return printJSON(map[string]string{"path": p})
		}
		fmt.Println(p)
		return nil
	case "auto":
		b := fm.BloccoUnico("corewm-mounts-auto.lock")
		if b == nil {
			return nil
		}
		defer b.Close()
		ancora := sessioneViva()
		if fm.TelefoniDaRicollegare(fileMontaggi()) {
			fm.AvviaSorveglianza()
		}
		return fm.Ricollega(fileMontaggi(), ancora, func(m fm.NetMount, err error) {
			fmt.Fprintf(os.Stderr, "%s: %s\n", m.Name, i18n.Msg(err.Error()))
			_ = detached("notify-send", "-a", "Core:WM", "-i", "folder-remote", i18n.Sprintf("%s was not reconnected", m.Name), i18n.Msg(err.Error()))
		}, time.Sleep)
	case "phones":
		// i telefoni salvati si ricollegano quando si connettono via
		// Bluetooth; resta in ascolto finché ce n'è uno (lo avviano "auto" e
		// Core:File)
		b := fm.BloccoUnico("corewm-mounts-phones.lock")
		if b == nil {
			return nil
		}
		defer b.Close()
		viva := sessioneViva()
		return fm.SorvegliaTelefoni(fileMontaggi(), func() bool { return viva() && fm.TelefoniDaRicollegare(fileMontaggi()) }, func(m fm.NetMount, err error) {
			fmt.Fprintf(os.Stderr, "%s: %s\n", m.Name, i18n.Msg(err.Error()))
		})
	case "system-apply", "system-remove", "iscsi-targets", "iscsi-volumes":
		if os.Geteuid() != 0 {
			return i18n.Errorf("mounts %s: administrator only (Core:File asks for authorization)", args[0])
		}
		var r fm.RichiestaRoot
		if err := json.NewDecoder(io.LimitReader(os.Stdin, 1<<16)).Decode(&r); err != nil {
			return err
		}
		switch args[0] {
		case "system-apply":
			uid, gid := utenteChiede()
			return fm.ApplicaSistema(r.Mount, r.Before, r.Password, uid, gid)
		case "system-remove":
			return fm.TogliSistema(r.Mount, true, true)
		case "iscsi-targets":
			l, io, err := fm.CercaTarget(r.Mount)
			if err != nil {
				return err
			}
			return printJSON(map[string]any{"targets": l, "initiator": io})
		}
		l, err := fm.VolumiTarget(r.Mount, r.Password)
		if err != nil {
			return err
		}
		return printJSON(l)
	}
	return i18n.Errorf("usage: corewmctl %s", "mounts list|connect NAME|disconnect NAME|auto|phones")
}

// sessioneViva: finché c'è la sessione grafica che ha avviato il programma
func sessioneViva() func() bool {
	s := os.Getenv("WAYLAND_DISPLAY")
	if s != "" && !filepath.IsAbs(s) {
		s = filepath.Join(os.Getenv("XDG_RUNTIME_DIR"), s)
	}
	return func() bool {
		if s == "" {
			return true
		}
		_, err := os.Stat(s)
		return err == nil
	}
}

// chi ha chiesto con pkexec: i file dei volumi SMB sono suoi
func utenteChiede() (int, int) {
	u, err := user.Lookup(chiHaChiesto())
	if err != nil {
		return 0, 0
	}
	uid, _ := strconv.Atoi(u.Uid)
	gid, _ := strconv.Atoi(u.Gid)
	return uid, gid
}

func cmdVolumes(args []string) error {
	if len(args) > 1 {
		switch args[0] {
		case "mount":
			p, err := fm.MountDevice(args[1])
			if err != nil {
				return err
			}
			fmt.Println(p)
			return nil
		case "unmount":
			return fm.SmontaVolume(args[1])
		case "eject":
			p, err := fm.Disks()
			if err != nil {
				return err
			}
			return fm.EjectDisk(p, args[1])
		}
	}
	scrivi := func(prima string) (string, error) {
		v, err := fm.Volumi(fileMontaggi())
		if err != nil {
			return prima, err
		}
		b, err := json.Marshal(v)
		if err != nil || string(b) == prima {
			return prima, err
		}
		_, err = os.Stdout.Write(append(b, '\n'))
		return string(b), err
	}
	prima, err := scrivi("")
	if err != nil || !hasFlag(args, "--follow") {
		return err
	}
	return seguiVolumi(func() error { prima, err = scrivi(prima); return err })
}

// seguiVolumi aspetta senza consumare CPU: /proc/self/mountinfo avvisa dei
// montaggi (POLLPRI), il kernel dei dispositivi (uevent), inotify di
// mounts.toml. Un gruppo di avvisi vicini vale per uno.
func seguiVolumi(cambiato func() error) error {
	// non con os.Open: Go lo metterebbe anche nel suo epoll, che a volte
	// consuma l'avviso prima della nostra poll
	f, err := unix.Open("/proc/self/mountinfo", unix.O_RDONLY|unix.O_CLOEXEC, 0)
	if err != nil {
		return err
	}
	defer unix.Close(f)
	fds := []unix.PollFd{{Fd: int32(f), Events: unix.POLLPRI | unix.POLLERR}, {Fd: 0, Events: unix.POLLIN}, {Fd: -1}, {Fd: -1}}
	if s, err := unix.Socket(unix.AF_NETLINK, unix.SOCK_DGRAM|unix.SOCK_CLOEXEC|unix.SOCK_NONBLOCK, unix.NETLINK_KOBJECT_UEVENT); err == nil {
		if unix.Bind(s, &unix.SockaddrNetlink{Family: unix.AF_NETLINK, Groups: 1}) == nil {
			fds[2] = unix.PollFd{Fd: int32(s), Events: unix.POLLIN}
			defer unix.Close(s)
		} else {
			unix.Close(s)
		}
	}
	if n, err := unix.InotifyInit1(unix.IN_CLOEXEC | unix.IN_NONBLOCK); err == nil {
		defer unix.Close(n)
		// la cartella: il file si riscrive sostituendolo
		if _, err := unix.InotifyAddWatch(n, config.Dir(), unix.IN_MOVED_TO|unix.IN_CLOSE_WRITE|unix.IN_DELETE); err == nil {
			fds[3] = unix.PollFd{Fd: int32(n), Events: unix.POLLIN}
		}
	}
	buf := make([]byte, 65536)
	for {
		for i := range fds {
			fds[i].Revents = 0
		}
		if _, err := unix.Poll(fds, -1); err != nil {
			if err == unix.EINTR {
				continue
			}
			return err
		}
		if fds[1].Revents != 0 {
			// una riga su stdin: aggiorna adesso (gli spazi liberi); chiuso: fine
			n, err := unix.Read(0, buf)
			if n <= 0 && err != unix.EINTR {
				return nil
			}
			if err := cambiato(); err != nil {
				return nil
			}
			continue
		}
		conta := fds[0].Revents != 0
		for _, i := range []int{2, 3} {
			if fds[i].Revents == 0 {
				continue
			}
			for {
				n, err := unix.Read(int(fds[i].Fd), buf)
				if n <= 0 || err != nil {
					break
				}
				// dei dispositivi interessano quelli a blocchi e le
				// connessioni Bluetooth (i telefoni)
				conta = conta || i == 3 || contiene(buf[:n], "SUBSYSTEM=block") || contiene(buf[:n], "SUBSYSTEM=bluetooth")
			}
		}
		if !conta {
			continue
		}
		// udev e udisks finiscono poco dopo
		time.Sleep(300 * time.Millisecond)
		if err := cambiato(); err != nil {
			return nil // la pipe si è chiusa
		}
	}
}

func contiene(b []byte, s string) bool { return bytes.Contains(b, []byte(s)) }
