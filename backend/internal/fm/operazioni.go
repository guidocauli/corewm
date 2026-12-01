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
	"strconv"
	"strings"
	"time"
)

// Avanzamento di un lavoro.
type Avanzamento struct {
	Fatti      int    `json:"fatti"`
	Totale     int    `json:"totale"`
	ByteFatti  int64  `json:"byte_fatti"`
	ByteTotali int64  `json:"byte_totali"`
	Corrente   string `json:"corrente"`
}

// Conteggio conta file e byte sotto i percorsi (per la barra di avanzamento
// e per Proprietà).
func Conteggio(ctx context.Context, f FS, percorsi []string) (file, cartelle int, byte int64, err error) {
	var conta func(p string) error
	conta = func(p string) error {
		if ctx.Err() != nil {
			return ctx.Err()
		}
		i, err := f.Lstat(p)
		if err != nil {
			return err
		}
		if !i.IsDir() {
			file++
			if i.Mode().IsRegular() {
				byte += i.Size()
			}
			return nil
		}
		cartelle++
		figli, err := f.ReadDir(p)
		if err != nil {
			return err
		}
		for _, c := range figli {
			if err := conta(path.Join(p, c.Name())); err != nil {
				return err
			}
		}
		return nil
	}
	for _, p := range percorsi {
		if err := conta(p); err != nil {
			return file, cartelle, byte, err
		}
	}
	return
}

// Conflitto: come trattare un nome già presente nella destinazione.
const (
	Sostituisci = "sostituisci"
	Salta       = "salta"
	Rinomina    = "rinomina"
)

// NomeLibero trova "nome (2).ext" se nome esiste già in dir.
func NomeLibero(f FS, dir, nome string) string {
	if _, err := f.Lstat(path.Join(dir, nome)); err != nil {
		return nome
	}
	ext := path.Ext(nome)
	base := strings.TrimSuffix(nome, ext)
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
type Trasferimento struct {
	Da, A     FS
	Percorsi  []string
	Cartella  string
	Sposta    bool
	Conflitto string
	Avanza    func(Avanzamento)
	stato     Avanzamento
	ultimo    time.Time
}

func (t *Trasferimento) avanza(forza bool) {
	if t.Avanza != nil && (forza || time.Since(t.ultimo) > 150*time.Millisecond) {
		t.ultimo = time.Now()
		t.Avanza(t.stato)
	}
}

// Esegui fa il trasferimento; restituisce i percorsi creati.
func (t *Trasferimento) Esegui(ctx context.Context) ([]string, error) {
	t.Cartella = path.Clean(t.Cartella)
	// stesso file system e spostamento: si rinomina (veloce, anche per cartelle)
	stesso := t.Da == t.A
	file, _, byte, err := Conteggio(ctx, t.Da, t.Percorsi)
	if err != nil && !stesso {
		return nil, err
	}
	t.stato.Totale, t.stato.ByteTotali = file, byte
	t.avanza(true)
	var creati []string
	for _, p := range t.Percorsi {
		if ctx.Err() != nil {
			return creati, ctx.Err()
		}
		p = path.Clean(p)
		nome := path.Base(p)
		if stesso && (t.Cartella == p || strings.HasPrefix(t.Cartella+"/", p+"/")) {
			return creati, fmt.Errorf("%s: non si può mettere una cartella dentro sé stessa", nome)
		}
		dest := path.Join(t.Cartella, nome)
		if stesso && dest == p {
			if t.Sposta {
				continue // già lì
			}
			// copia nella stessa cartella: un nome nuovo
			dest = path.Join(t.Cartella, NomeLibero(t.A, t.Cartella, nome))
		} else if _, err := t.A.Lstat(dest); err == nil {
			switch t.Conflitto {
			case Salta:
				c, _, b, _ := Conteggio(ctx, t.Da, []string{p})
				t.stato.Fatti += c
				t.stato.ByteFatti += b
				continue
			case Sostituisci:
				if err := Elimina(ctx, t.A, dest, nil); err != nil {
					return creati, err
				}
			default:
				dest = path.Join(t.Cartella, NomeLibero(t.A, t.Cartella, nome))
			}
		}
		if stesso && t.Sposta {
			if err := t.Da.Rename(p, dest); err == nil {
				c, _, b, _ := Conteggio(ctx, t.A, []string{dest})
				t.stato.Fatti += c
				t.stato.ByteFatti += b
				t.avanza(false)
				creati = append(creati, dest)
				continue
			}
			// altro disco: copia e poi elimina
		}
		if err := t.copia(ctx, p, dest); err != nil {
			return creati, err
		}
		creati = append(creati, dest)
		if t.Sposta {
			if err := Elimina(ctx, t.Da, p, nil); err != nil {
				return creati, err
			}
		}
	}
	t.avanza(true)
	return creati, nil
}

func (t *Trasferimento) copia(ctx context.Context, da, a string) error {
	if ctx.Err() != nil {
		return ctx.Err()
	}
	i, err := t.Da.Lstat(da)
	if err != nil {
		return err
	}
	t.stato.Corrente = path.Base(da)
	switch {
	case i.Mode()&fs.ModeSymlink != 0:
		dest, err := t.Da.Readlink(da)
		if err != nil {
			return err
		}
		t.stato.Fatti++
		return t.A.Symlink(dest, a)
	case i.IsDir():
		if err := t.A.Mkdir(a, i.Mode()); err != nil && !errors.Is(err, fs.ErrExist) {
			return err
		}
		figli, err := t.Da.ReadDir(da)
		if err != nil {
			return err
		}
		for _, c := range figli {
			if err := t.copia(ctx, path.Join(da, c.Name()), path.Join(a, c.Name())); err != nil {
				return err
			}
		}
		_ = t.A.Chmod(a, i.Mode().Perm())
		_ = t.A.Chtimes(a, i.ModTime())
		return nil
	case !i.Mode().IsRegular():
		// fifo, socket, dispositivi: non si copiano
		t.stato.Fatti++
		return nil
	}
	in, err := t.Da.Open(da)
	if err != nil {
		return err
	}
	defer in.Close()
	out, err := t.A.Create(a, i.Mode())
	if err != nil {
		return err
	}
	buf := make([]byte, 256*1024)
	for {
		if ctx.Err() != nil {
			out.Close()
			t.A.Remove(a)
			return ctx.Err()
		}
		n, err := in.Read(buf)
		if n > 0 {
			if _, werr := out.Write(buf[:n]); werr != nil {
				out.Close()
				return werr
			}
			t.stato.ByteFatti += int64(n)
			t.avanza(false)
		}
		if err == io.EOF {
			break
		}
		if err != nil {
			out.Close()
			return err
		}
	}
	if err := out.Close(); err != nil {
		return err
	}
	_ = t.A.Chmod(a, i.Mode().Perm())
	_ = t.A.Chtimes(a, i.ModTime())
	t.stato.Fatti++
	t.avanza(false)
	return nil
}

// Elimina toglie un percorso, cartelle comprese (definitivo).
func Elimina(ctx context.Context, f FS, p string, fatto func()) error {
	if ctx.Err() != nil {
		return ctx.Err()
	}
	i, err := f.Lstat(p)
	if err != nil {
		return err
	}
	if i.IsDir() {
		figli, err := f.ReadDir(p)
		if err != nil {
			return err
		}
		for _, c := range figli {
			if err := Elimina(ctx, f, path.Join(p, c.Name()), fatto); err != nil {
				return err
			}
		}
	}
	if err := f.Remove(p); err != nil {
		return err
	}
	if fatto != nil && !i.IsDir() {
		fatto()
	}
	return nil
}

// --------------------------------------------------------------- cestino

// CartellaCestino: il cestino XDG dell'utente.
func CartellaCestino() string {
	d := os.Getenv("XDG_DATA_HOME")
	if d == "" {
		h, _ := os.UserHomeDir()
		d = filepath.Join(h, ".local", "share")
	}
	return filepath.Join(d, "Trash")
}

// NelCestino sposta un file locale nel cestino (gio trash se c'è, così
// funziona anche su altri dischi; altrimenti il cestino XDG dell'utente).
func NelCestino(p string) error {
	if g, err := exec.LookPath("gio"); err == nil {
		if exec.Command(g, "trash", "--", p).Run() == nil {
			return nil
		}
	}
	c := CartellaCestino()
	if err := os.MkdirAll(filepath.Join(c, "files"), 0o700); err != nil {
		return err
	}
	if err := os.MkdirAll(filepath.Join(c, "info"), 0o700); err != nil {
		return err
	}
	nome := filepath.Base(p)
	for i := 2; ; i++ {
		if _, err := os.Lstat(filepath.Join(c, "files", nome)); err != nil {
			break
		}
		nome = fmt.Sprintf("%s.%d", filepath.Base(p), i)
	}
	info := fmt.Sprintf("[Trash Info]\nPath=%s\nDeletionDate=%s\n",
		(&url.URL{Path: p}).EscapedPath(), time.Now().Format("2006-01-02T15:04:05"))
	if err := os.WriteFile(filepath.Join(c, "info", nome+".trashinfo"), []byte(info), 0o600); err != nil {
		return err
	}
	if err := os.Rename(p, filepath.Join(c, "files", nome)); err != nil {
		os.Remove(filepath.Join(c, "info", nome+".trashinfo"))
		return err
	}
	return nil
}

// SvuotaCestino elimina tutto il contenuto del cestino dell'utente.
func SvuotaCestino(ctx context.Context) error {
	c := CartellaCestino()
	for _, sotto := range []string{"files", "info", "expunged"} {
		voci, _ := os.ReadDir(filepath.Join(c, sotto))
		for _, v := range voci {
			if err := Elimina(ctx, Locale{}, filepath.Join(c, sotto, v.Name()), nil); err != nil {
				return err
			}
		}
	}
	return nil
}

// Ripristina riporta un file del cestino dov'era.
func Ripristina(p string) (string, error) {
	c := CartellaCestino()
	if filepath.Dir(p) != filepath.Join(c, "files") {
		return "", errors.New("non è nel cestino")
	}
	nome := filepath.Base(p)
	b, err := os.ReadFile(filepath.Join(c, "info", nome+".trashinfo"))
	if err != nil {
		return "", err
	}
	orig := ""
	for _, r := range strings.Split(string(b), "\n") {
		if v, ok := strings.CutPrefix(r, "Path="); ok {
			orig, _ = url.PathUnescape(v)
		}
	}
	if orig == "" {
		return "", errors.New("percorso originale sconosciuto")
	}
	if _, err := os.Lstat(orig); err == nil {
		orig = filepath.Join(filepath.Dir(orig), NomeLibero(Locale{}, filepath.Dir(orig), filepath.Base(orig)))
	}
	if err := os.MkdirAll(filepath.Dir(orig), 0o755); err != nil {
		return "", err
	}
	if err := os.Rename(p, orig); err != nil {
		return "", err
	}
	os.Remove(filepath.Join(c, "info", nome+".trashinfo"))
	return orig, nil
}

// -------------------------------------------------------------- ricerca

// Cerca scorre le cartelle sotto dir e chiama trovato per ogni nome che
// contiene testo (senza distinguere maiuscole; con * e ? come glob).
func Cerca(ctx context.Context, f FS, dir, testo string, nascosti bool, trovato func(Voce)) error {
	testo = strings.ToLower(strings.TrimSpace(testo))
	glob := strings.ContainsAny(testo, "*?[")
	var giro func(d string, profondita int) error
	giro = func(d string, profondita int) error {
		if ctx.Err() != nil {
			return ctx.Err()
		}
		if profondita > 40 {
			return nil
		}
		figli, err := f.ReadDir(d)
		if err != nil {
			return nil // cartelle non leggibili: si va avanti
		}
		for _, c := range figli {
			n := c.Name()
			if !nascosti && strings.HasPrefix(n, ".") {
				continue
			}
			l := strings.ToLower(n)
			ok := strings.Contains(l, testo)
			if glob {
				ok, _ = path.Match(testo, l)
			}
			if ok {
				trovato(Descrivi(f, d, c))
			}
			if c.IsDir() && c.Mode()&fs.ModeSymlink == 0 {
				if err := giro(path.Join(d, n), profondita+1); err != nil {
					return err
				}
			}
		}
		return nil
	}
	return giro(dir, 0)
}

// ------------------------------------------------------------- checksum

// Checksum calcola md5, sha1, sha256 o sha512 di un file.
func Checksum(ctx context.Context, f FS, p, algoritmo string) (string, error) {
	var h hash.Hash
	switch algoritmo {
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
func Modo(s string) (fs.FileMode, error) {
	n, err := strconv.ParseUint(strings.TrimSpace(s), 8, 32)
	if err != nil || n > 0o7777 {
		return 0, fmt.Errorf("permessi non validi: %q (es. 644, 755)", s)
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
