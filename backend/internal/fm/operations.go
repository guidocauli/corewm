// operazioni.go — Guido Cauli <guido.cauli@gmail.com>
//
// Copia, spostamento, eliminazione, cestino XDG, dimensione, ricerca e
// checksum, con avanzamento e annullamento.

package fm

import (
	"context"
	"crypto/md5"
	"crypto/sha1"
	"crypto/sha256"
	"crypto/sha512"
	"encoding/hex"
	"errors"
	"fmt"
	"hash"
	"io"
	"io/fs"
	"net/url"
	"os"
	"os/exec"
	"path"
	"path/filepath"
	"runtime"
	"strconv"
	"strings"
	"sync"
	"time"

	"corewm/internal/i18n"
)

// Avanzamento di un lavoro.
type Progress struct {
	Done       int    `json:"done"`
	Total      int    `json:"total"`
	BytesDone  int64  `json:"bytes_done"`
	BytesTotal int64  `json:"bytes_total"`
	Current    string `json:"current"`
}

// Conteggio conta file e byte sotto i percorsi (per la barra di avanzamento
// e per Proprietà).
func Count(ctx context.Context, f FS, paths []string) (file, folders int, byte int64, err error) {
	var mu sync.Mutex
	fail := func(e error) {
		mu.Lock()
		if err == nil {
			err = e
		}
		mu.Unlock()
	}
	failed := func() bool { mu.Lock(); defer mu.Unlock(); return err != nil }
	var level []string
	for _, p := range paths {
		i, e := f.Lstat(p)
		if e != nil {
			return file, folders, byte, e
		}
		if i.IsDir() {
			folders++
			level = append(level, p)
		} else {
			file++
			if i.Mode().IsRegular() {
				byte += i.Size()
			}
		}
	}
	// un livello di cartelle alla volta, lette in parallelo: su disco usa più
	// core, via SFTP tiene più richieste in volo (conta la latenza)
	workers := max(2, min(runtime.NumCPU(), 8))
	for len(level) > 0 && !failed() {
		var next []string
		dirs := make(chan string)
		var wg sync.WaitGroup
		for range workers {
			wg.Add(1)
			go func() {
				defer wg.Done()
				for d := range dirs {
					if ctx.Err() != nil {
						fail(ctx.Err())
						continue
					}
					if failed() {
						continue
					}
					children, e := f.ReadDir(d)
					if e != nil {
						fail(e)
						continue
					}
					var nf, nd int
					var nb int64
					var sub []string
					for _, c := range children {
						if c.IsDir() {
							nd++
							sub = append(sub, path.Join(d, c.Name()))
							continue
						}
						nf++
						if c.Mode().IsRegular() {
							nb += c.Size()
						}
					}
					mu.Lock()
					file, folders, byte = file+nf, folders+nd, byte+nb
					next = append(next, sub...)
					mu.Unlock()
				}
			}()
		}
		for _, d := range level {
			dirs <- d
		}
		close(dirs)
		wg.Wait()
		level = next
	}
	return
}

// Conflitto: come trattare un nome già presente nella destinazione.
const (
	Replace = "replace"
	Skip    = "skip"
	Rename  = "rename"
)

// NomeLibero trova "nome (2).ext" se nome esiste già in dir.
func FreeName(f FS, dir, name string) string {
	if _, err := f.Lstat(path.Join(dir, name)); err != nil {
		return name
	}
	ext := path.Ext(name)
	base := strings.TrimSuffix(name, ext)
	if strings.HasSuffix(strings.ToLower(base), ".tar") {
		ext = base[len(base)-4:] + ext
		base = base[:len(base)-4]
	}
	for i := 2; ; i++ {
		n := fmt.Sprintf("%s (%d)%s", base, i, ext)
		if _, err := f.Lstat(path.Join(dir, n)); err != nil {
			return n
		}
	}
}

// Trasferimento copia o sposta percorsi da un FS a una cartella di un FS.
type Transfer struct {
	From, A  FS
	Paths    []string
	Folder   string
	Move     bool
	Conflict string
	Advance  func(Progress)
	state    Progress
	lastOne  time.Time
}

func (t *Transfer) advance(force bool) {
	if t.Advance != nil && (force || time.Since(t.lastOne) > 150*time.Millisecond) {
		t.lastOne = time.Now()
		t.Advance(t.state)
	}
}

// Esegui fa il trasferimento; restituisce i percorsi creati.
func (t *Transfer) Run(ctx context.Context) ([]string, error) {
	t.Folder = path.Clean(t.Folder)
	// stesso file system e spostamento: si rinomina (veloce, anche per cartelle)
	same := t.From == t.A
	file, _, byte, err := Count(ctx, t.From, t.Paths)
	if err != nil && !same {
		return nil, err
	}
	t.state.Total, t.state.BytesTotal = file, byte
	t.advance(true)
	var created []string
	for _, p := range t.Paths {
		if ctx.Err() != nil {
			return created, ctx.Err()
		}
		p = path.Clean(p)
		name := path.Base(p)
		if same && (t.Folder == p || strings.HasPrefix(t.Folder+"/", p+"/")) {
			return created, i18n.Errorf("%s: a folder cannot be placed inside itself", name)
		}
		dest := path.Join(t.Folder, name)
		aside := ""
		// finish: la copia è riuscita (via l'originale sostituito) o no (via
		// ciò che si è scritto, e l'originale torna). Anche annullando.
		finish := func(ok bool) {
			if aside == "" {
				return
			}
			free := context.WithoutCancel(ctx)
			if ok {
				_ = Delete(free, t.A, aside, nil)
				return
			}
			_ = Delete(free, t.A, dest, nil)
			_ = t.A.Rename(aside, dest)
		}
		if same && dest == p {
			if t.Move {
				continue // già lì
			}
			// copia nella stessa cartella: un nome nuovo
			dest = path.Join(t.Folder, FreeName(t.A, t.Folder, name))
		} else if _, err := t.A.Lstat(dest); err == nil {
			switch t.Conflict {
			case Skip:
				c, _, b, _ := Count(ctx, t.From, []string{p})
				t.state.Done += c
				t.state.BytesDone += b
				continue
			case Replace:
				// lo stesso file, raggiunto da un'altra strada (una cartella
				// collegata): sostituirlo vorrebbe dire perderlo
				if sameFile(t.From, t.A, p, dest) {
					return created, i18n.Errorf("%s: the source and the destination are the same file", name)
				}
				// ciò che si sostituisce non può contenere ciò che si copia
				if same && strings.HasPrefix(p, dest+"/") {
					return created, i18n.Errorf("%s: cannot replace a folder with something it contains", name)
				}
				// l'originale si mette da parte: se la copia non riesce (disco
				// pieno, annullata, volume caduto) torna al suo posto
				aside = path.Join(t.Folder, FreeName(t.A, t.Folder, "."+name+".corewm-old"))
				if err := t.A.Rename(dest, aside); err != nil {
					return created, err
				}
			default:
				dest = path.Join(t.Folder, FreeName(t.A, t.Folder, name))
			}
		}
		if same && t.Move {
			if err := t.From.Rename(p, dest); err == nil {
				c, _, b, _ := Count(ctx, t.A, []string{dest})
				t.state.Done += c
				t.state.BytesDone += b
				t.advance(false)
				finish(true)
				created = append(created, dest)
				continue
			}
			// altro disco: copia e poi elimina
		}
		if err := t.copyOf(ctx, p, dest); err != nil {
			finish(false)
			return created, err
		}
		finish(true)
		created = append(created, dest)
		if t.Move {
			if err := Delete(ctx, t.From, p, nil); err != nil {
				return created, err
			}
		}
	}
	t.advance(true)
	return created, nil
}

// sameFile: i due percorsi sono lo stesso file del disco.
func sameFile(from, a FS, p, dest string) bool {
	if !from.Local() || !a.Local() {
		return false
	}
	x, err := from.Lstat(p)
	if err != nil {
		return false
	}
	y, err := a.Lstat(dest)
	return err == nil && os.SameFile(x, y)
}

func (t *Transfer) copyOf(ctx context.Context, from, a string) error {
	if ctx.Err() != nil {
		return ctx.Err()
	}
	i, err := t.From.Lstat(from)
	if err != nil {
		return err
	}
	t.state.Current = path.Base(from)
	switch {
	case i.Mode()&fs.ModeSymlink != 0:
		dest, err := t.From.Readlink(from)
		if err != nil {
			return err
		}
		t.state.Done++
		return t.A.Symlink(dest, a)
	case i.IsDir():
		if err := t.A.Mkdir(a, i.Mode()); err != nil && !errors.Is(err, fs.ErrExist) {
			return err
		}
		children, err := t.From.ReadDir(from)
		if err != nil {
			return err
		}
		for _, c := range children {
			if err := t.copyOf(ctx, path.Join(from, c.Name()), path.Join(a, c.Name())); err != nil {
				return err
			}
		}
		_ = t.A.Chmod(a, i.Mode().Perm())
		_ = t.A.Chtimes(a, i.ModTime())
		return nil
	case !i.Mode().IsRegular():
		// fifo, socket, dispositivi: non si copiano
		t.state.Done++
		return nil
	}
	in, err := t.From.Open(from)
	if err != nil {
		return err
	}
	defer in.Close()
	out, err := t.A.Create(a, i.Mode())
	if err != nil {
		return err
	}
	// un file scritto a metà non resta: sembrerebbe buono
	whole := false
	defer func() {
		if !whole {
			out.Close()
			_ = t.A.Remove(a)
		}
	}()
	buf := make([]byte, 256*1024)
	for {
		if ctx.Err() != nil {
			return ctx.Err()
		}
		n, err := in.Read(buf)
		if n > 0 {
			if _, werr := out.Write(buf[:n]); werr != nil {
				return werr
			}
			t.state.BytesDone += int64(n)
			t.advance(false)
		}
		if err == io.EOF {
			break
		}
		if err != nil {
			return err
		}
	}
	if err := out.Close(); err != nil {
		return err
	}
	whole = true
	_ = t.A.Chmod(a, i.Mode().Perm())
	_ = t.A.Chtimes(a, i.ModTime())
	t.state.Done++
	t.advance(false)
	return nil
}

// Elimina toglie un percorso, cartelle comprese (definitivo).
func Delete(ctx context.Context, f FS, p string, doneOne func()) error {
	if ctx.Err() != nil {
		return ctx.Err()
	}
	i, err := f.Lstat(p)
	if err != nil {
		return err
	}
	if i.IsDir() {
		children, err := f.ReadDir(p)
		if err != nil {
			return err
		}
		for _, c := range children {
			if err := Delete(ctx, f, path.Join(p, c.Name()), doneOne); err != nil {
				return err
			}
		}
	}
	if err := f.Remove(p); err != nil {
		return err
	}
	if doneOne != nil && !i.IsDir() {
		doneOne()
	}
	return nil
}

// --------------------------------------------------------------- cestino

// CartellaCestino: il cestino XDG dell'utente.
func TrashFolder() string {
	d := os.Getenv("XDG_DATA_HOME")
	if d == "" {
		h, _ := os.UserHomeDir()
		d = filepath.Join(h, ".local", "share")
	}
	return filepath.Join(d, "Trash")
}

// NelCestino sposta un file locale nel cestino (gio trash se c'è, così
// funziona anche su altri dischi; altrimenti il cestino XDG dell'utente).
func InTrash(p string) error {
	if g, err := exec.LookPath("gio"); err == nil {
		if exec.Command(g, "trash", "--", p).Run() == nil {
			return nil
		}
	}
	c := TrashFolder()
	if err := os.MkdirAll(filepath.Join(c, "files"), 0o700); err != nil {
		return err
	}
	if err := os.MkdirAll(filepath.Join(c, "info"), 0o700); err != nil {
		return err
	}
	name := filepath.Base(p)
	for i := 2; ; i++ {
		if _, err := os.Lstat(filepath.Join(c, "files", name)); err != nil {
			break
		}
		name = fmt.Sprintf("%s.%d", filepath.Base(p), i)
	}
	info := fmt.Sprintf("[Trash Info]\nPath=%s\nDeletionDate=%s\n",
		(&url.URL{Path: p}).EscapedPath(), time.Now().Format("2006-01-02T15:04:05"))
	if err := os.WriteFile(filepath.Join(c, "info", name+".trashinfo"), []byte(info), 0o600); err != nil {
		return err
	}
	if err := os.Rename(p, filepath.Join(c, "files", name)); err != nil {
		os.Remove(filepath.Join(c, "info", name+".trashinfo"))
		return err
	}
	return nil
}

// SvuotaCestino elimina tutto il contenuto del cestino dell'utente.
func EmptyTrash(ctx context.Context) error {
	c := TrashFolder()
	for _, under := range []string{"files", "info", "expunged"} {
		entries, _ := os.ReadDir(filepath.Join(c, under))
		for _, v := range entries {
			if err := Delete(ctx, Local{}, filepath.Join(c, under, v.Name()), nil); err != nil {
				return err
			}
		}
	}
	return nil
}

// Ripristina riporta un file del cestino dov'era.
func Restore(p string) (string, error) {
	c := TrashFolder()
	if filepath.Dir(p) != filepath.Join(c, "files") {
		return "", i18n.Errorf("not in the trash")
	}
	name := filepath.Base(p)
	b, err := os.ReadFile(filepath.Join(c, "info", name+".trashinfo"))
	if err != nil {
		return "", err
	}
	origValue := ""
	for _, r := range strings.Split(string(b), "\n") {
		if v, ok := strings.CutPrefix(r, "Path="); ok {
			origValue, _ = url.PathUnescape(v)
		}
	}
	if origValue == "" {
		return "", i18n.Errorf("unknown original path")
	}
	if _, err := os.Lstat(origValue); err == nil {
		origValue = filepath.Join(filepath.Dir(origValue), FreeName(Local{}, filepath.Dir(origValue), filepath.Base(origValue)))
	}
	if err := os.MkdirAll(filepath.Dir(origValue), 0o755); err != nil {
		return "", err
	}
	if err := os.Rename(p, origValue); err != nil {
		return "", err
	}
	os.Remove(filepath.Join(c, "info", name+".trashinfo"))
	return origValue, nil
}

// -------------------------------------------------------------- ricerca

// Cerca scorre le cartelle sotto dir e chiama trovato per ogni nome che
// contiene testo (senza distinguere maiuscole; con * e ? come glob).
func Find(ctx context.Context, f FS, dir, text string, hidden bool, foundIt func(Entry)) error {
	text = strings.ToLower(strings.TrimSpace(text))
	glob := strings.ContainsAny(text, "*?[")
	var round func(d string, depth int) error
	round = func(d string, depth int) error {
		if ctx.Err() != nil {
			return ctx.Err()
		}
		if depth > 40 {
			return nil
		}
		children, err := f.ReadDir(d)
		if err != nil {
			return nil // cartelle non leggibili: si va avanti
		}
		for _, c := range children {
			n := c.Name()
			if !hidden && strings.HasPrefix(n, ".") {
				continue
			}
			l := strings.ToLower(n)
			ok := strings.Contains(l, text)
			if glob {
				ok, _ = path.Match(text, l)
			}
			if ok {
				foundIt(Describe(f, d, c))
			}
			if c.IsDir() && c.Mode()&fs.ModeSymlink == 0 {
				if err := round(path.Join(d, n), depth+1); err != nil {
					return err
				}
			}
		}
		return nil
	}
	return round(dir, 0)
}

// ------------------------------------------------------------- checksum

// Checksum calcola md5, sha1, sha256 o sha512 di un file.
func Checksum(ctx context.Context, f FS, p, algorithm string) (string, error) {
	var h hash.Hash
	switch algorithm {
	case "md5":
		h = md5.New()
	case "sha1":
		h = sha1.New()
	case "sha512":
		h = sha512.New()
	default:
		h = sha256.New()
	}
	in, err := f.Open(p)
	if err != nil {
		return "", err
	}
	defer in.Close()
	buf := make([]byte, 1<<20)
	for {
		if ctx.Err() != nil {
			return "", ctx.Err()
		}
		n, err := in.Read(buf)
		h.Write(buf[:n])
		if err == io.EOF {
			break
		}
		if err != nil {
			return "", err
		}
	}
	return hex.EncodeToString(h.Sum(nil)), nil
}

// Modo legge "755" o "u+x" assoluti (solo ottale).
func Mode(s string) (fs.FileMode, error) {
	n, err := strconv.ParseUint(strings.TrimSpace(s), 8, 32)
	if err != nil || n > 0o7777 {
		return 0, i18n.Errorf("invalid permissions: %q (e.g. 644, 755)", s)
	}
	m := fs.FileMode(n & 0o777)
	if n&0o4000 != 0 {
		m |= fs.ModeSetuid
	}
	if n&0o2000 != 0 {
		m |= fs.ModeSetgid
	}
	if n&0o1000 != 0 {
		m |= fs.ModeSticky
	}
	return m, nil
}
