// Core:Zettel — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Osserva il vault con inotify (tutte le cartelle non nascoste): quando un
// file cambia (da un altro editor, da zettelnote, da una sincronia) si
// aggiorna l'indice e si avvisa. Senza inotify: un controllo ogni 3 s
// (solo date e misure dei file, poco lavoro).

package zk

import (
	"io/fs"
	"path/filepath"
	"time"

	"golang.org/x/sys/unix"
)

// Osserva: chiama cambiato con gli ID cambiati finché stop non si chiude
func (v *Vault) Osserva(stop <-chan struct{}, cambiato func([]string)) {
	fd, err := unix.InotifyInit1(unix.IN_CLOEXEC | unix.IN_NONBLOCK)
	if err != nil {
		v.osservaAGiri(stop, cambiato)
		return
	}
	defer unix.Close(fd)
	const maschera = unix.IN_CLOSE_WRITE | unix.IN_CREATE | unix.IN_DELETE | unix.IN_MOVED_FROM |
		unix.IN_MOVED_TO | unix.IN_DELETE_SELF | unix.IN_MOVE_SELF | unix.IN_ATTRIB
	guarda := func() {
		filepath.WalkDir(v.Dir, func(p string, d fs.DirEntry, err error) error {
			if err != nil {
				return nil
			}
			if d.IsDir() {
				if p != v.Dir && nascosto(d.Name()) {
					return filepath.SkipDir
				}
				unix.InotifyAddWatch(fd, p, maschera) // la stessa cartella: stesso wd
			}
			return nil
		})
	}
	guarda()
	buf := make([]byte, 64*1024)
	pfd := []unix.PollFd{{Fd: int32(fd), Events: unix.POLLIN}}
	scadenza := time.Time{}
	for {
		select {
		case <-stop:
			return
		default:
		}
		attesa := 2000
		if !scadenza.IsZero() {
			attesa = int(time.Until(scadenza) / time.Millisecond)
			if attesa < 0 {
				attesa = 0
			}
		}
		n, err := unix.Poll(pfd, attesa)
		if err != nil && err != unix.EINTR {
			v.osservaAGiri(stop, cambiato)
			return
		}
		if n > 0 {
			for {
				if k, err := unix.Read(fd, buf); k <= 0 || err != nil {
					break
				}
			}
			// gli eventi arrivano a raffiche (un salvataggio = più eventi):
			// si aspetta che si calmino
			scadenza = time.Now().Add(250 * time.Millisecond)
			continue
		}
		if !scadenza.IsZero() && time.Now().After(scadenza) {
			scadenza = time.Time{}
			guarda() // cartelle nuove
			if c, err := v.Aggiorna(); err == nil && len(c) > 0 {
				cambiato(c)
			}
		}
	}
}

func (v *Vault) osservaAGiri(stop <-chan struct{}, cambiato func([]string)) {
	t := time.NewTicker(3 * time.Second)
	defer t.Stop()
	for {
		select {
		case <-stop:
			return
		case <-t.C:
			if c, err := v.Aggiorna(); err == nil && len(c) > 0 {
				cambiato(c)
			}
		}
	}
}
