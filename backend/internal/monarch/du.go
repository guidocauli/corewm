// du.go — Monarch, Guido Cauli <guido.cauli@gmail.com>
//
// Analisi dello spazio occupato, come gdu e ncdu: una scansione parallela di
// una cartella (senza uscire dal suo file system), l'albero delle cartelle
// in memoria con lo spazio occupato su disco e la misura dei file, i file
// più grandi, la cancellazione con l'albero aggiornato. I collegamenti fisici
// si contano una volta sola. Licenza GPL-3.0

package monarch

import (
	"context"
	"errors"
	"os"
	"path/filepath"
	"runtime"
	"sort"
	"strings"
	"sync"
	"sync/atomic"
	"strconv"
	"syscall"
	"time"

	"corewm/internal/i18n"
)

// duNode è una cartella dell'albero.
type duNode struct {
	name     string
	parent   *duNode
	dirs     []*duNode
	files    []duFile
	usage    int64 // spazio su disco (blocchi), con le sottocartelle
	size     int64 // misura (byte) dei file, con le sottocartelle
	items    int64 // file e cartelle contenuti, con le sottocartelle
	own      int64 // spazio della cartella stessa
	mtime    int64
	err      bool // non leggibile (tutta o in parte)
	mountsIn int  // file system montati dentro, saltati
}

type duFile struct {
	name  string
	usage int64
	size  int64
	mtime int64
	link  bool
}

// DUEntry è una voce di una cartella analizzata.
type DUEntry struct {
	Name  string `json:"name"`
	Dir   bool   `json:"dir"`
	Usage int64  `json:"usage"`
	Size  int64  `json:"size"`
	Items int64  `json:"items"`
	Mtime int64  `json:"mtime"`
	Error bool   `json:"error,omitempty"`
	Link  bool   `json:"link,omitempty"`
	Path  string `json:"path,omitempty"` // nei file più grandi
}

// DUList è il contenuto di una cartella analizzata.
type DUList struct {
	Path    string    `json:"path"`
	Usage   int64     `json:"usage"`
	Size    int64     `json:"size"`
	Items   int64     `json:"items"`
	Error   bool      `json:"error,omitempty"`
	Mounts  int       `json:"mounts,omitempty"` // file system saltati qui sotto
	Entries []DUEntry `json:"entries"`
	More    int       `json:"more"` // voci oltre il limite
}

// DUProgress è lo stato di una scansione.
type DUProgress struct {
	Root    string  `json:"root"`
	Files   int64   `json:"files"`
	Dirs    int64   `json:"dirs"`
	Usage   int64   `json:"usage"`
	Errors  int64   `json:"errors"`
	Current string  `json:"current"`
	Done    bool    `json:"done"`
	Elapsed float64 `json:"elapsed"`
}

// DU tiene l'ultima analisi.
type DU struct {
	mu   sync.RWMutex
	root *duNode
	base string // percorso della radice dell'analisi
	dev  uint64

	files, dirs, usage, errs atomic.Int64
	current                  atomic.Value
	running                  atomic.Bool
	started                  time.Time
	elapsed                  time.Duration
}

var ErrNotScanned = i18n.Errorf("path not analysed")

// Scan analizza base; progress riceve lo stato ogni tanto. Si ferma con ctx.
func (d *DU) Scan(ctx context.Context, base string, progress func(DUProgress)) error {
	base = filepath.Clean(base)
	st, err := os.Lstat(base)
	if err != nil {
		return err
	}
	if !st.IsDir() {
		return i18n.Errorf("%s is not a folder", base)
	}
	sys, _ := st.Sys().(*syscall.Stat_t)
	root := &duNode{name: base, mtime: st.ModTime().Unix()}
	var dev uint64
	if sys != nil {
		dev = uint64(sys.Dev)
		root.own = sys.Blocks * 512
	}
	d.files.Store(0)
	d.dirs.Store(1)
	d.usage.Store(root.own)
	d.errs.Store(0)
	d.current.Store(base)
	d.running.Store(true)
	d.started = time.Now()
	defer d.running.Store(false)

	// collegamenti fisici: un inode una volta sola
	var visti sync.Map
	lavoratori := runtime.GOMAXPROCS(0) * 2
	if lavoratori < 4 {
		lavoratori = 4
	}
	// al massimo «lavoratori» goroutine: senza un posto libero la
	// sottocartella si legge subito, nella stessa
	sem := make(chan struct{}, lavoratori)
	var wg sync.WaitGroup
	var leggi func(n *duNode, p string)
	leggi = func(n *duNode, p string) {
		if ctx.Err() != nil {
			return
		}
		voci, err := os.ReadDir(p)
		if err != nil {
			n.err = true
			d.errs.Add(1)
			if len(voci) == 0 {
				return
			}
		}
		d.current.Store(p)
		for _, v := range voci {
			info, err := v.Info()
			if err != nil {
				d.errs.Add(1)
				n.err = true
				continue
			}
			s, _ := info.Sys().(*syscall.Stat_t)
			var uso int64
			if s != nil {
				uso = s.Blocks * 512
			}
			if info.IsDir() {
				if s != nil && uint64(s.Dev) != dev {
					n.mountsIn++
					continue
				}
				f := &duNode{name: v.Name(), parent: n, own: uso, mtime: info.ModTime().Unix()}
				n.dirs = append(n.dirs, f)
				d.dirs.Add(1)
				d.usage.Add(uso)
				sotto := filepath.Join(p, v.Name())
				select {
				case sem <- struct{}{}:
					wg.Add(1)
					go func() { defer wg.Done(); leggi(f, sotto); <-sem }()
				default:
					leggi(f, sotto)
				}
				continue
			}
			if s != nil && s.Nlink > 1 && !info.IsDir() {
				if _, gia := visti.LoadOrStore([2]uint64{uint64(s.Dev), uint64(s.Ino)}, true); gia {
					uso = 0
				}
			}
			n.files = append(n.files, duFile{name: v.Name(), usage: uso, size: info.Size(), mtime: info.ModTime().Unix(),
				link: info.Mode()&os.ModeSymlink != 0})
			d.files.Add(1)
			d.usage.Add(uso)
		}
	}
	fine := make(chan struct{})
	go func() {
		t := time.NewTicker(400 * time.Millisecond)
		defer t.Stop()
		for {
			select {
			case <-fine:
				return
			case <-t.C:
				if progress != nil {
					progress(d.Progress(base))
				}
			}
		}
	}()
	leggi(root, base)
	wg.Wait()
	close(fine)
	if ctx.Err() != nil {
		return ctx.Err()
	}
	somma(root)
	d.mu.Lock()
	d.root, d.base, d.dev = root, base, dev
	d.elapsed = time.Since(d.started)
	d.mu.Unlock()
	return nil
}

// somma calcola i totali dal basso (senza ricorsione profonda sullo stack di Go:
// qui la profondità delle cartelle è limitata, la ricorsione va bene).
func somma(n *duNode) {
	n.usage, n.size, n.items = n.own, 0, 0
	for _, f := range n.files {
		n.usage += f.usage
		n.size += f.size
	}
	n.items = int64(len(n.files))
	for _, c := range n.dirs {
		somma(c)
		n.usage += c.usage
		n.size += c.size
		n.items += c.items + 1
		if c.err {
			n.err = true
		}
	}
}

// Progress è lo stato della scansione in corso (o dell'ultima).
func (d *DU) Progress(base string) DUProgress {
	p := DUProgress{Root: base, Files: d.files.Load(), Dirs: d.dirs.Load(), Usage: d.usage.Load(), Errors: d.errs.Load(),
		Done: !d.running.Load()}
	if c, ok := d.current.Load().(string); ok {
		p.Current = c
	}
	if p.Done {
		p.Elapsed = d.elapsed.Seconds()
	} else {
		p.Elapsed = time.Since(d.started).Seconds()
	}
	return p
}

// trova il nodo di p nell'ultima analisi (sotto lettura)
func (d *DU) trova(p string) (*duNode, error) {
	if d.root == nil {
		return nil, ErrNotScanned
	}
	p = filepath.Clean(p)
	if p == d.base {
		return d.root, nil
	}
	rel, err := filepath.Rel(d.base, p)
	if err != nil || rel == ".." || strings.HasPrefix(rel, "../") {
		return nil, ErrNotScanned
	}
	n := d.root
	for _, parte := range strings.Split(rel, "/") {
		var c *duNode
		for _, x := range n.dirs {
			if x.name == parte {
				c = x
				break
			}
		}
		if c == nil {
			return nil, ErrNotScanned
		}
		n = c
	}
	return n, nil
}

// List dà il contenuto di p, dal più grande; limit 0: tutto.
func (d *DU) List(p string, limit int) (DUList, error) {
	d.mu.RLock()
	defer d.mu.RUnlock()
	n, err := d.trova(p)
	if err != nil {
		return DUList{}, err
	}
	l := DUList{Path: filepath.Clean(p), Usage: n.usage, Size: n.size, Items: n.items, Error: n.err, Mounts: n.mountsIn}
	l.Entries = make([]DUEntry, 0, len(n.dirs)+len(n.files))
	for _, c := range n.dirs {
		l.Entries = append(l.Entries, DUEntry{Name: c.name, Dir: true, Usage: c.usage, Size: c.size, Items: c.items, Mtime: c.mtime, Error: c.err})
	}
	for _, f := range n.files {
		l.Entries = append(l.Entries, DUEntry{Name: f.name, Usage: f.usage, Size: f.size, Mtime: f.mtime, Link: f.link})
	}
	sort.SliceStable(l.Entries, func(i, j int) bool {
		a, b := l.Entries[i], l.Entries[j]
		if a.Usage != b.Usage {
			return a.Usage > b.Usage
		}
		return a.Name < b.Name
	})
	if limit > 0 && len(l.Entries) > limit {
		l.More = len(l.Entries) - limit
		l.Entries = l.Entries[:limit]
	}
	return l, nil
}

// Largest dà gli n file più grandi sotto p (per spazio occupato).
func (d *DU) Largest(p string, n int) ([]DUEntry, error) {
	d.mu.RLock()
	defer d.mu.RUnlock()
	radice, err := d.trova(p)
	if err != nil {
		return nil, err
	}
	if n <= 0 {
		n = 100
	}
	// un mucchio minimo semplice: si tiene ordinato un elenco di n voci
	top := make([]DUEntry, 0, n+1)
	soglia := int64(-1)
	var giro func(x *duNode, dir string)
	giro = func(x *duNode, dir string) {
		for _, f := range x.files {
			if len(top) >= n && f.usage <= soglia {
				continue
			}
			e := DUEntry{Name: f.name, Usage: f.usage, Size: f.size, Mtime: f.mtime, Path: filepath.Join(dir, f.name)}
			i := sort.Search(len(top), func(i int) bool { return top[i].Usage < e.Usage })
			top = append(top, DUEntry{})
			copy(top[i+1:], top[i:])
			top[i] = e
			if len(top) > n {
				top = top[:n]
			}
			if len(top) == n {
				soglia = top[n-1].Usage
			}
		}
		for _, c := range x.dirs {
			giro(c, filepath.Join(dir, c.name))
		}
	}
	giro(radice, filepath.Clean(p))
	return top, nil
}

// Delete cancella p (file o cartella con il contenuto) e aggiorna l'albero.
// La radice dell'analisi non si cancella.
func (d *DU) Delete(p string) error {
	p = filepath.Clean(p)
	d.mu.Lock()
	defer d.mu.Unlock()
	if d.root == nil {
		return ErrNotScanned
	}
	if p == d.base || p == "/" {
		return i18n.Errorf("the root of the analysis cannot be deleted")
	}
	padre, err := d.trova(filepath.Dir(p))
	if err != nil {
		return err
	}
	nome := filepath.Base(p)
	if err := os.RemoveAll(p); err != nil {
		// cancellato in parte: si toglie dall'albero solo ciò che non c'è più
		if _, e := os.Lstat(p); e == nil {
			return err
		}
	}
	var tolto, toltoSize, toltoItems int64
	for i, c := range padre.dirs {
		if c.name == nome {
			tolto, toltoSize, toltoItems = c.usage, c.size, c.items+1
			padre.dirs = append(padre.dirs[:i], padre.dirs[i+1:]...)
			break
		}
	}
	if toltoItems == 0 {
		for i, f := range padre.files {
			if f.name == nome {
				tolto, toltoSize, toltoItems = f.usage, f.size, 1
				padre.files = append(padre.files[:i], padre.files[i+1:]...)
				break
			}
		}
	}
	for x := padre; x != nil; x = x.parent {
		x.usage -= tolto
		x.size -= toltoSize
		x.items -= toltoItems
	}
	return nil
}

// Base è la radice dell'ultima analisi.
func (d *DU) Base() string {
	d.mu.RLock()
	defer d.mu.RUnlock()
	return d.base
}

// LowPriority abbassa la priorità di CPU (nice 10) e di I/O (classe idle)
// di tutti i thread del processo; i thread creati dopo la ereditano.
func LowPriority() {
	tasks, err := os.ReadDir("/proc/self/task")
	if err != nil {
		return
	}
	for _, t := range tasks {
		tid, err := strconv.Atoi(t.Name())
		if err != nil {
			continue
		}
		_ = syscall.Setpriority(syscall.PRIO_PROCESS, tid, 10)
		// ioprio_set(IOPRIO_WHO_PROCESS, tid, IOPRIO_CLASS_IDLE << 13)
		if sysIoprioSet != ^uintptr(0) {
			_, _, _ = syscall.Syscall(sysIoprioSet, 1, uintptr(tid), 3<<13)
		}
	}
}

// IsCancelled: la scansione è stata fermata.
func IsCancelled(err error) bool { return errors.Is(err, context.Canceled) }
