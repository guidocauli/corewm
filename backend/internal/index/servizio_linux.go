// servizio_linux.go — Core:Index — Guido Cauli <guido.cauli@gmail.com>
//
// Il servizio (corewm-index serve): una scansione all'avvio, poi inotify
// sulle cartelle. I cambi si raccolgono per 2 s e si indicizzano a gruppi;
// gli spostamenti (IN_MOVED_FROM/TO con lo stesso cookie) aggiornano il
// percorso tenendo indice e tag. Priorità bassa (nice 15, I/O idle). Una
// scansione completa ogni 6 ore, o ogni 30 minuti se inotify non basta
// (troppe cartelle per max_user_watches); index.toml cambiato = cartelle
// nuove e scansione.

package index

import (
	"context"
	"errors"
	"io/fs"
	"log"
	"os"
	"path/filepath"
	"strings"
	"time"
	"unsafe"

	"golang.org/x/sys/unix"
)

const (
	attesaCambi   = 2 * time.Second
	scansioneOgni = 6 * time.Hour
	scansioneParz = 30 * time.Minute
	maskCartella  = unix.IN_CLOSE_WRITE | unix.IN_MOVED_FROM | unix.IN_MOVED_TO | unix.IN_CREATE | unix.IN_DELETE | unix.IN_DELETE_SELF | unix.IN_MOVE_SELF | unix.IN_ATTRIB
	maskConfig    = unix.IN_CLOSE_WRITE | unix.IN_MOVED_TO
	ioprioIdle    = 3 << 13
	ioprioWhoProc = 1
)

// PrioritaBassa: CPU (nice 15) e disco (classe idle) per questo processo.
func PrioritaBassa() {
	_ = unix.Setpriority(unix.PRIO_PROCESS, 0, 15)
	_, _, _ = unix.Syscall(unix.SYS_IOPRIO_SET, ioprioWhoProc, 0, ioprioIdle)
}

type osservatore struct {
	fd       int
	percorsi map[int]string // wd → cartella
	wd       map[string]int
	pieno    bool // inotify non ha più posto (max_user_watches)
}

func nuovoOsservatore() (*osservatore, error) {
	fd, err := unix.InotifyInit1(unix.IN_CLOEXEC)
	if err != nil {
		return nil, err
	}
	return &osservatore{fd: fd, percorsi: map[int]string{}, wd: map[string]int{}}, nil
}

func (o *osservatore) aggiungi(dir string, mask uint32) {
	if _, ok := o.wd[dir]; ok {
		return
	}
	wd, err := unix.InotifyAddWatch(o.fd, dir, mask)
	if err != nil {
		if errors.Is(err, unix.ENOSPC) && !o.pieno {
			o.pieno = true
			log.Printf("inotify: max_user_watches reached at %s: the rest is updated every %v", dir, scansioneParz)
		}
		return
	}
	o.percorsi[wd] = dir
	o.wd[dir] = wd
}

// albero: osserva una cartella e le sue sottocartelle non escluse
func (o *osservatore) albero(radice string, imp Impostazioni, file func(string)) {
	_ = filepath.WalkDir(radice, func(p string, de fs.DirEntry, err error) error {
		if err != nil {
			if de != nil && de.IsDir() {
				return fs.SkipDir
			}
			return nil
		}
		if p != radice && imp.escluso(de.Name()) {
			if de.IsDir() {
				return fs.SkipDir
			}
			return nil
		}
		if de.IsDir() {
			o.aggiungi(p, maskCartella)
		} else if file != nil && de.Type().IsRegular() {
			file(p)
		}
		return nil
	})
}

func (o *osservatore) togliSotto(dir string) {
	for p, wd := range o.wd {
		if p == dir || strings.HasPrefix(p, dir+"/") {
			unix.InotifyRmWatch(o.fd, uint32(wd))
			delete(o.wd, p)
			delete(o.percorsi, wd)
		}
	}
}

// una cartella spostata: lo stesso wd, percorsi nuovi
func (o *osservatore) rinomina(da, a string) {
	for p, wd := range o.wd {
		if p == da || strings.HasPrefix(p, da+"/") {
			n := a + strings.TrimPrefix(p, da)
			delete(o.wd, p)
			o.wd[n] = wd
			o.percorsi[wd] = n
		}
	}
}

func (o *osservatore) chiudi() { unix.Close(o.fd) }

type evento struct {
	wd     int
	nome   string
	path   string // dal ciclo principale (wd → cartella)
	mask   uint32
	cookie uint32
}

// leggi gli eventi grezzi (in una goroutine) e mandali sul canale; i
// percorsi li completa il ciclo principale, l'unico che tocca le mappe
func (o *osservatore) leggi(ctx context.Context, out chan<- []evento) {
	buf := make([]byte, 64<<10)
	for {
		n, err := unix.Read(o.fd, buf)
		if ctx.Err() != nil {
			return
		}
		if err != nil {
			if errors.Is(err, unix.EINTR) {
				continue
			}
			return
		}
		var l []evento
		for i := 0; i+unix.SizeofInotifyEvent <= n; {
			e := (*unix.InotifyEvent)(unsafe.Pointer(&buf[i]))
			nome := ""
			if e.Len > 0 {
				b := buf[i+unix.SizeofInotifyEvent : i+unix.SizeofInotifyEvent+int(e.Len)]
				nome = strings.TrimRight(string(b), "\x00")
			}
			l = append(l, evento{wd: int(e.Wd), nome: nome, mask: e.Mask, cookie: e.Cookie})
			i += unix.SizeofInotifyEvent + int(e.Len)
		}
		select {
		case out <- l:
		case <-ctx.Done():
			return
		}
	}
}

// Servizio tiene l'indice aggiornato finché ctx non finisce.
func (d *DB) Servizio(ctx context.Context, avanza func(Avanzamento)) error {
	blocco, ok, err := Blocca(d.path)
	if err != nil {
		return err
	}
	if !ok {
		return ErrOccupato
	}
	defer blocco.Libera()
	PrioritaBassa()
	imp := Carica()
	scansione := func() {
		e, err := d.Scansiona(ctx, imp, avanza)
		if err != nil && ctx.Err() == nil {
			log.Printf("scan: %v", err)
			return
		}
		if e.Nuovi+e.Tolti+e.Spostati > 0 {
			log.Printf("scan: %d files, %d indexed, %d removed, %d moved, %.1fs", e.Visti, e.Nuovi, e.Tolti, e.Spostati, e.DurataSec)
		}
	}
	o, err := nuovoOsservatore()
	if err != nil {
		return err
	}
	defer o.chiudi()
	osserva := func() {
		for p := range o.wd {
			o.togliSotto(p)
		}
		o.pieno = false
		for _, c := range imp.Cartelle {
			o.albero(c, imp, nil)
		}
		// index.toml: la cartella di configurazione
		os.MkdirAll(filepath.Dir(FileImpostazioni()), 0o755)
		o.aggiungi(filepath.Dir(FileImpostazioni()), maskConfig)
	}
	osserva()
	scansione()
	eventi := make(chan []evento, 64)
	go o.leggi(ctx, eventi)

	inAttesa := map[string]bool{} // file da indicizzare (o togliere)
	type partito struct {
		path string
		dir  bool
	}
	partiti := map[uint32]partito{} // IN_MOVED_FROM in attesa del TO
	var timer <-chan time.Time
	prossimaScansione := time.Now().Add(scansioneOgni)
	if o.pieno {
		prossimaScansione = time.Now().Add(scansioneParz)
	}
	orologio := time.NewTicker(time.Minute)
	defer orologio.Stop()
	for {
		select {
		case <-ctx.Done():
			return nil
		case <-orologio.C:
			if time.Now().After(prossimaScansione) {
				scansione()
				prossimaScansione = time.Now().Add(map[bool]time.Duration{true: scansioneParz, false: scansioneOgni}[o.pieno])
			}
		case l := <-eventi:
			config := false
			for _, e := range l {
				dir0, ok := o.percorsi[e.wd]
				if !ok && e.mask&unix.IN_Q_OVERFLOW == 0 {
					continue // cartella non più osservata
				}
				e.path = dir0
				if e.nome != "" {
					e.path = filepath.Join(dir0, e.nome)
				}
				if e.mask&unix.IN_Q_OVERFLOW != 0 {
					prossimaScansione = time.Now() // persi eventi: scansione al prossimo giro
					continue
				}
				if e.path == FileImpostazioni() {
					config = true
					continue
				}
				if filepath.Dir(e.path) == filepath.Dir(FileImpostazioni()) && !imp.Contiene(e.path) {
					continue // altri file di configurazione
				}
				dir := e.mask&unix.IN_ISDIR != 0
				switch {
				case e.mask&unix.IN_MOVED_FROM != 0:
					partiti[e.cookie] = partito{e.path, dir}
				case e.mask&unix.IN_MOVED_TO != 0:
					if pa, ok := partiti[e.cookie]; ok {
						da := pa.path
						delete(partiti, e.cookie)
						if imp.Contiene(e.path) {
							if err := d.Sposta(da, e.path); err != nil {
								log.Printf("move %s: %v", da, err)
							}
							if dir {
								o.rinomina(da, e.path)
							}
							continue
						}
						// spostato fuori dalle cartelle (o in una esclusa)
						inAttesa[da] = true
						if dir {
							o.togliSotto(da)
						}
						continue
					}
					// arrivato da fuori
					if dir {
						o.albero(e.path, imp, func(p string) { inAttesa[p] = true })
					} else {
						inAttesa[e.path] = true
					}
				case e.mask&unix.IN_CREATE != 0 && dir:
					if imp.Contiene(e.path) {
						o.albero(e.path, imp, func(p string) { inAttesa[p] = true })
					}
				case e.mask&(unix.IN_DELETE_SELF|unix.IN_IGNORED|unix.IN_MOVE_SELF) != 0:
					// la cartella osservata è sparita: ci pensa l'evento della madre
				case e.mask&unix.IN_DELETE != 0 && dir:
					inAttesa[e.path] = true
					o.togliSotto(e.path)
				case !dir:
					inAttesa[e.path] = true
				}
			}
			if config {
				imp = Carica()
				osserva()
				scansione()
				continue
			}
			if (len(inAttesa) > 0 || len(partiti) > 0) && timer == nil {
				timer = time.After(attesaCambi)
			}
		case <-timer:
			timer = nil
			// MOVED_FROM senza TO: il file è uscito dalle cartelle
			for c, p := range partiti {
				inAttesa[p.path] = true
				if p.dir {
					o.togliSotto(p.path)
				}
				delete(partiti, c)
			}
			n := 0
			for p := range inAttesa {
				delete(inAttesa, p)
				if err := d.IndicizzaFile(ctx, p, imp); err != nil {
					log.Printf("%s: %v", p, err)
				}
				n++
			}
			if n > 0 {
				_ = d.forseRitagga(ctx, avanza)
			}
		}
	}
}
