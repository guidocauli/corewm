// archives.go — Core:File, Guido Cauli <guido.cauli@gmail.com>
//
// Archivi compressi, come 7-Zip: creazione da file e cartelle (zip e tar,
// gz in Go; bzip2, xz e zstd con i programmi di sistema; 7z, e zip con
// password o a volumi, con 7-Zip), elenco del contenuto ed estrazione.
// Tutto su questa macchina; i lavori lunghi hanno avanzamento e annullamento.

package fm

import (
	"archive/tar"
	"archive/zip"
	"bufio"
	"compress/bzip2"
	"compress/flate"
	"compress/gzip"
	"context"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"time"

	"corewm/internal/i18n"
)

// ArchiveFormat è un formato di archivio con quello che si può fare.
type ArchiveFormat struct {
	ID        string `json:"id"`
	Ext       string `json:"ext"`
	Available bool   `json:"available"`
	Password  bool   `json:"password"`
	Volumes   bool   `json:"volumes"`
	// Tool: il programma che manca quando non è disponibile
	Tool string `json:"tool,omitempty"`
}

// ArchiveSpec: come creare un archivio.
type ArchiveSpec struct {
	Format       string `json:"format"`
	Name         string `json:"name"`
	Level        int    `json:"level"` // 0 = senza compressione, 9 = massima
	Password     string `json:"password"`
	EncryptNames bool   `json:"encrypt_names"`
	Volume       string `json:"volume"` // 7-Zip: 100m, 4092m, 1g…
	Separate     bool   `json:"separate"`
}

// ExtractSpec: come estrarre.
type ExtractSpec struct {
	Folder    string `json:"folder"`
	OwnFolder bool   `json:"own_folder"` // una cartella col nome dell'archivio
	Overwrite string `json:"overwrite"`  // rename, skip, replace
	Password  string `json:"password"`
	// Confirmed: la sostituzione di ciò che c'è già è stata confermata
	Confirmed bool `json:"confirmed"`
}

// ErrPassword: l'archivio è cifrato e la password manca o è sbagliata.
var ErrPassword = errors.New("password_required")

func sevenZip() string {
	for _, n := range []string{"7zz", "7z", "7za"} {
		if p, err := exec.LookPath(n); err == nil {
			return p
		}
	}
	return ""
}

func has(n string) bool { _, err := exec.LookPath(n); return err == nil }

// ArchiveFormats dice i formati di creazione e cosa si può fare con i
// programmi installati.
func ArchiveFormats() []ArchiveFormat {
	sz := sevenZip() != ""
	tool := func(ok bool, n string) string {
		if ok {
			return ""
		}
		return n
	}
	return []ArchiveFormat{
		{ID: "zip", Ext: ".zip", Available: true, Password: sz, Volumes: sz},
		{ID: "7z", Ext: ".7z", Available: sz, Password: true, Volumes: true, Tool: tool(sz, "7zip")},
		{ID: "tar", Ext: ".tar", Available: true},
		{ID: "tar.gz", Ext: ".tar.gz", Available: true},
		{ID: "tar.bz2", Ext: ".tar.bz2", Available: has("bzip2"), Tool: tool(has("bzip2"), "bzip2")},
		{ID: "tar.xz", Ext: ".tar.xz", Available: has("xz"), Tool: tool(has("xz"), "xz")},
		{ID: "tar.zst", Ext: ".tar.zst", Available: has("zstd"), Tool: tool(has("zstd"), "zstd")},
	}
}

func formatOf(id string) (ArchiveFormat, bool) {
	for _, f := range ArchiveFormats() {
		if f.ID == id {
			return f, true
		}
	}
	return ArchiveFormat{}, false
}

// ArchiveKind riconosce un archivio dal nome: il formato (per tar quale
// compressione) o "" se non è un archivio.
func ArchiveKind(name string) string {
	n := strings.ToLower(name)
	for _, x := range []struct{ suf, kind string }{
		{".tar.gz", "tar.gz"}, {".tgz", "tar.gz"}, {".tar.bz2", "tar.bz2"}, {".tbz2", "tar.bz2"}, {".tbz", "tar.bz2"},
		{".tar.xz", "tar.xz"}, {".txz", "tar.xz"}, {".tar.zst", "tar.zst"}, {".tzst", "tar.zst"},
		{".tar.lz", "tar.lz"}, {".tar.lzma", "tar.lzma"}, {".tar", "tar"},
		{".zip", "zip"}, {".jar", "zip"}, {".7z", "7z"}, {".rar", "7z"}, {".iso", "7z"}, {".cab", "7z"},
		{".7z.001", "7z"}, {".zip.001", "7z"},
		// un file solo, compresso (non un tar): si estrae il file
		{".gz", "gz"}, {".bz2", "bz2"}, {".xz", "xz"}, {".zst", "zst"}, {".lz", "lz"}, {".lzma", "lzma"},
	} {
		if strings.HasSuffix(n, x.suf) {
			return x.kind
		}
	}
	return ""
}

// baseName: il nome dell'archivio senza estensione ("dati.tar.gz" → "dati").
func baseName(name string) string {
	n := strings.ToLower(name)
	for _, suf := range []string{".tar.gz", ".tar.bz2", ".tar.xz", ".tar.zst", ".tar.lzma", ".tar.lz", ".7z.001", ".zip.001",
		".tgz", ".tbz2", ".tbz", ".txz", ".tzst", ".tar", ".zip", ".jar", ".7z", ".rar", ".iso", ".cab",
		".gz", ".bz2", ".xz", ".zst", ".lzma", ".lz"} {
		if strings.HasSuffix(n, suf) {
			return name[:len(name)-len(suf)]
		}
	}
	return name
}

var volumeSize = regexp.MustCompile(`^[1-9][0-9]*[kmg]?$`)

// --------------------------------------------------------------- creazione

// throttled: l'avanzamento al massimo ogni 150 ms (ogni lettura da 32 KB
// sarebbe un messaggio per l'interfaccia)
func throttled(f func()) func() {
	var last time.Time
	return func() {
		if time.Since(last) >= 150*time.Millisecond {
			last = time.Now()
			f()
		}
	}
}

// counter conta i byte letti dai file (avanzamento).
type counter struct {
	r    io.Reader
	done *int64
	tick func()
}

func (c *counter) Read(p []byte) (int, error) {
	n, err := c.r.Read(p)
	*c.done += int64(n)
	if n > 0 {
		c.tick()
	}
	return n, err
}

// CreateArchives crea l'archivio (o uno per elemento) in folder e restituisce
// i percorsi creati.
func CreateArchives(ctx context.Context, spec ArchiveSpec, paths []string, folder string, advance func(Progress)) ([]string, error) {
	f, ok := formatOf(spec.Format)
	if !ok {
		return nil, i18n.Errorf("unknown archive format: %s", spec.Format)
	}
	if !f.Available {
		return nil, i18n.Errorf("%s is not installed", f.Tool)
	}
	if spec.Level < 0 || spec.Level > 9 {
		return nil, i18n.Errorf("compression level from 0 to 9")
	}
	spec.Volume = strings.ToLower(strings.TrimSpace(spec.Volume))
	if spec.Volume != "" && (!f.Volumes || !volumeSize.MatchString(spec.Volume)) {
		return nil, i18n.Errorf("volumes: a size like 100m or 4g (7z and zip with 7-Zip)")
	}
	if spec.Password != "" && !f.Password {
		return nil, i18n.Errorf("a password needs 7-Zip (7z or zip)")
	}
	if len(paths) == 0 {
		return nil, i18n.Errorf("nothing to compress")
	}
	if st, err := os.Stat(folder); err != nil || !st.IsDir() {
		return nil, i18n.Errorf("%s is not a folder", folder)
	}
	_, _, total, err := Count(ctx, Local{}, paths)
	if err != nil {
		return nil, err
	}
	var done int64
	tick := throttled(func() { advance(Progress{BytesDone: done, BytesTotal: total}) })
	// gruppi: tutto in un archivio, o uno per elemento
	groups := [][]string{paths}
	if spec.Separate && len(paths) > 1 {
		groups = nil
		for _, p := range paths {
			groups = append(groups, []string{p})
		}
	}
	created := []string{}
	for _, g := range groups {
		name := strings.TrimSpace(spec.Name)
		if spec.Separate || name == "" {
			name = filepath.Base(g[0])
			if len(g) > 1 {
				name = filepath.Base(filepath.Dir(g[0]))
			}
		}
		if strings.ContainsAny(name, "/\x00") || name == "." || name == ".." {
			return created, i18n.Errorf("invalid name")
		}
		if !strings.HasSuffix(strings.ToLower(name), f.Ext) {
			name += f.Ext
		}
		dest := filepath.Join(folder, FreeName(Local{}, folder, name))
		if spec.Volume != "" {
			// a volumi nascono nome.001, nome.002…: anche quelli devono essere liberi
			for i := 2; ; i++ {
				if _, err := os.Lstat(dest + ".001"); err != nil {
					break
				}
				dest = filepath.Join(folder, FreeName(Local{}, folder, strings.TrimSuffix(name, f.Ext)+fmt.Sprintf(" (%d)", i)+f.Ext))
			}
		}
		advance(Progress{BytesDone: done, BytesTotal: total, Current: filepath.Base(dest)})
		var err error
		switch {
		case spec.Format == "7z" || spec.Password != "" || spec.Volume != "":
			err = create7z(ctx, spec, g, dest, total, &done, tick)
		case spec.Format == "zip":
			err = createZip(ctx, spec.Level, g, dest, &done, tick)
		default:
			err = createTar(ctx, spec.Format, spec.Level, g, dest, &done, tick)
		}
		if err != nil {
			// niente archivi a metà (anche i volumi .001, .002…)
			_ = os.Remove(dest)
			if spec.Volume != "" {
				if l, _ := filepath.Glob(dest + ".[0-9][0-9][0-9]"); l != nil {
					for _, x := range l {
						_ = os.Remove(x)
					}
				}
			}
			return created, err
		}
		created = append(created, dest)
	}
	advance(Progress{BytesDone: total, BytesTotal: total})
	return created, nil
}

// walk visita p e quello che contiene; rel è il nome nell'archivio
// (a partire dal nome di p).
func walk(ctx context.Context, p string, visit func(full, rel string, info fs.FileInfo) error) error {
	parent := filepath.Dir(p)
	return filepath.Walk(p, func(full string, info fs.FileInfo, err error) error {
		if err != nil {
			return err
		}
		if ctx.Err() != nil {
			return ctx.Err()
		}
		rel, _ := filepath.Rel(parent, full)
		return visit(full, filepath.ToSlash(rel), info)
	})
}

func createZip(ctx context.Context, level int, paths []string, dest string, done *int64, tick func()) error {
	out, err := os.OpenFile(dest, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0o644)
	if err != nil {
		return err
	}
	defer out.Close()
	if err := writeZip(ctx, level, paths, out, done, tick); err != nil {
		return err
	}
	return out.Sync()
}

// writeZip scrive uno zip dei percorsi su dst.
func writeZip(ctx context.Context, level int, paths []string, dst io.Writer, done *int64, tick func()) error {
	bw := bufio.NewWriterSize(dst, 1<<20)
	w := zip.NewWriter(bw)
	w.RegisterCompressor(zip.Deflate, func(o io.Writer) (io.WriteCloser, error) { return flate.NewWriter(o, level) })
	for _, p := range paths {
		err := walk(ctx, p, func(full, rel string, info fs.FileInfo) error {
			h, err := zip.FileInfoHeader(info)
			if err != nil {
				return err
			}
			h.Name = rel
			switch {
			case info.IsDir():
				h.Name += "/"
				_, err = w.CreateHeader(h)
				return err
			case info.Mode()&fs.ModeSymlink != 0:
				// collegamento: il bersaglio come contenuto (come zip -y)
				t, err := os.Readlink(full)
				if err != nil {
					return err
				}
				h.Method = zip.Store
				x, err := w.CreateHeader(h)
				if err != nil {
					return err
				}
				_, err = io.WriteString(x, t)
				return err
			case !info.Mode().IsRegular():
				return nil // fifo, socket, dispositivi: fuori
			}
			if level == 0 {
				h.Method = zip.Store
			} else {
				h.Method = zip.Deflate
			}
			x, err := w.CreateHeader(h)
			if err != nil {
				return err
			}
			in, err := os.Open(full)
			if err != nil {
				return err
			}
			defer in.Close()
			_, err = io.Copy(x, &counter{r: in, done: done, tick: tick})
			return err
		})
		if err != nil {
			return err
		}
	}
	if err := w.Close(); err != nil {
		return err
	}
	return bw.Flush()
}

// compressore esterno per tar: il programma e i suoi argomenti
func compressor(format string, level int) (string, []string) {
	switch format {
	case "tar.bz2":
		return "bzip2", []string{"-c", "-" + strconv.Itoa(max(1, level))}
	case "tar.xz":
		return "xz", []string{"-c", "-T0", "-" + strconv.Itoa(level)}
	case "tar.zst":
		// 0..9 → 1..19
		return "zstd", []string{"-c", "-q", "-T0", "-" + strconv.Itoa(max(1, level*2+1))}
	}
	return "", nil
}

func createTar(ctx context.Context, format string, level int, paths []string, dest string, done *int64, tick func()) error {
	out, err := os.OpenFile(dest, os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0o644)
	if err != nil {
		return err
	}
	defer out.Close()
	var sink io.Writer = out
	var closer func() error = func() error { return nil }
	switch format {
	case "tar":
	case "tar.gz":
		lv := level
		if lv == 0 {
			lv = gzip.NoCompression
		}
		g, err := gzip.NewWriterLevel(out, lv)
		if err != nil {
			return err
		}
		sink, closer = g, g.Close
	default:
		prog, args := compressor(format, level)
		if prog == "" {
			return i18n.Errorf("unknown archive format: %s", format)
		}
		c := exec.CommandContext(ctx, prog, args...)
		c.Stdout = out
		var stderr strings.Builder
		c.Stderr = &stderr
		in, err := c.StdinPipe()
		if err != nil {
			return err
		}
		if err := c.Start(); err != nil {
			return err
		}
		sink = in
		closer = func() error {
			in.Close()
			if err := c.Wait(); err != nil {
				return fmt.Errorf("%s: %s", prog, strings.TrimSpace(stderr.String()+" "+err.Error()))
			}
			return nil
		}
	}
	if err := writeTar(ctx, paths, sink, done, tick); err != nil {
		closer()
		return err
	}
	if err := closer(); err != nil {
		return err
	}
	return out.Sync()
}

// writeTar scrive un tar dei percorsi su dst.
func writeTar(ctx context.Context, paths []string, dst io.Writer, done *int64, tick func()) error {
	buf := bufio.NewWriterSize(dst, 1<<20)
	w := tar.NewWriter(buf)
	for _, p := range paths {
		err := walk(ctx, p, func(full, rel string, info fs.FileInfo) error {
			link := ""
			if info.Mode()&fs.ModeSymlink != 0 {
				link, _ = os.Readlink(full)
			} else if !info.IsDir() && !info.Mode().IsRegular() {
				return nil
			}
			h, err := tar.FileInfoHeader(info, link)
			if err != nil {
				return err
			}
			h.Name = rel
			if info.IsDir() {
				h.Name += "/"
			}
			h.Format = tar.FormatPAX
			if err := w.WriteHeader(h); err != nil {
				return err
			}
			if !info.Mode().IsRegular() {
				return nil
			}
			in, err := os.Open(full)
			if err != nil {
				return err
			}
			defer in.Close()
			// il file può cambiare durante la lettura: mai più della misura dichiarata
			_, err = io.Copy(w, &counter{r: io.LimitReader(in, info.Size()), done: done, tick: tick})
			return err
		})
		if err != nil {
			return err
		}
	}
	if err := w.Close(); err != nil {
		return err
	}
	return buf.Flush()
}

var percent = regexp.MustCompile(`(\d{1,3})%`)

// run7z esegue 7-Zip leggendo le percentuali (-bsp1) per l'avanzamento.
func run7z(ctx context.Context, dir string, args []string, total int64, done *int64, tick func()) error {
	c := exec.CommandContext(ctx, sevenZip(), args...)
	c.Dir = dir
	// mai domande sul terminale: la password arriva negli argomenti
	c.Stdin = strings.NewReader("")
	var stderr strings.Builder
	c.Stderr = &stderr
	out, err := c.StdoutPipe()
	if err != nil {
		return err
	}
	if err := c.Start(); err != nil {
		return err
	}
	var all strings.Builder
	rd := bufio.NewReader(out)
	buf := make([]byte, 4096)
	for {
		n, err := rd.Read(buf)
		if n > 0 {
			s := string(buf[:n])
			all.WriteString(s)
			if m := percent.FindAllStringSubmatch(s, -1); m != nil {
				p, _ := strconv.Atoi(m[len(m)-1][1])
				*done = total * int64(p) / 100
				tick()
			}
		}
		if err != nil {
			break
		}
	}
	if err := c.Wait(); err != nil {
		if ctx.Err() != nil {
			return ctx.Err()
		}
		msg := strings.TrimSpace(stderr.String())
		low := strings.ToLower(msg + all.String())
		if strings.Contains(low, "wrong password") || strings.Contains(low, "can not open encrypted archive") || strings.Contains(low, "enter password") {
			return ErrPassword
		}
		if msg == "" {
			msg = err.Error()
		}
		return errors.New(msg)
	}
	*done = total
	tick()
	return nil
}

func create7z(ctx context.Context, spec ArchiveSpec, paths []string, dest string, total int64, done *int64, tick func()) error {
	if sevenZip() == "" {
		return i18n.Errorf("%s is not installed", "7zip")
	}
	t := "-t7z"
	if spec.Format == "zip" {
		t = "-tzip"
	}
	// -snl: i collegamenti simbolici restano collegamenti
	args := []string{"a", t, "-mx=" + strconv.Itoa(spec.Level), "-snl", "-bsp1", "-bso0", "-bse2", "-y"}
	if spec.Password != "" {
		args = append(args, "-p"+spec.Password)
		if spec.Format == "zip" {
			args = append(args, "-mem=AES256")
		} else if spec.EncryptNames {
			args = append(args, "-mhe=on")
		}
	}
	if spec.Volume != "" {
		args = append(args, "-v"+spec.Volume)
	}
	// i nomi relativi alla cartella comune: nell'archivio solo i nomi
	dir := filepath.Dir(paths[0])
	args = append(args, "--", dest)
	for _, p := range paths {
		if filepath.Dir(p) != dir {
			return i18n.Errorf("the items must be in the same folder")
		}
		args = append(args, filepath.Base(p))
	}
	return run7z(ctx, dir, args, total, done, tick)
}

// ----------------------------------------------------------------- elenco

// ArchiveEntry è una voce del contenuto di un archivio.
type ArchiveEntry struct {
	Name string `json:"name"`
	Size int64  `json:"size"`
	Dir  bool   `json:"dir"`
}

// ArchiveListing: le prime voci, quante sono in tutto, la misura e se è cifrato.
type ArchiveListing struct {
	Entries   []ArchiveEntry `json:"entries"`
	Count     int            `json:"count"`
	Size      int64          `json:"size"`
	Encrypted bool           `json:"encrypted"`
	Kind      string         `json:"kind"`
}

const maxListed = 500

// tarReader apre un tar con la sua compressione (gz e bz2 in Go, gli altri
// con i programmi di sistema).
func tarReader(ctx context.Context, p, kind string) (io.Reader, func(), error) {
	f, err := os.Open(p)
	if err != nil {
		return nil, nil, err
	}
	switch kind {
	case "tar":
		return f, func() { f.Close() }, nil
	case "tar.gz":
		g, err := gzip.NewReader(bufio.NewReader(f))
		if err != nil {
			f.Close()
			return nil, nil, err
		}
		return g, func() { g.Close(); f.Close() }, nil
	case "tar.bz2":
		return bzip2.NewReader(bufio.NewReader(f)), func() { f.Close() }, nil
	}
	prog := map[string]string{"tar.xz": "xz", "tar.zst": "zstd", "tar.lz": "lzip", "tar.lzma": "xz"}[kind]
	if prog == "" || !has(prog) {
		f.Close()
		return nil, nil, i18n.Errorf("%s is not installed", prog)
	}
	c := exec.CommandContext(ctx, prog, "-dc")
	c.Stdin = f
	out, err := c.StdoutPipe()
	if err != nil {
		f.Close()
		return nil, nil, err
	}
	if err := c.Start(); err != nil {
		f.Close()
		return nil, nil, err
	}
	return out, func() { _ = c.Process.Kill(); _ = c.Wait(); f.Close() }, nil
}

// ListArchive elenca il contenuto di un archivio.
func ListArchive(ctx context.Context, p string) (ArchiveListing, error) {
	kind := ArchiveKind(filepath.Base(p))
	l := ArchiveListing{Entries: []ArchiveEntry{}, Kind: kind}
	add := func(e ArchiveEntry) {
		l.Count++
		l.Size += e.Size
		if len(l.Entries) < maxListed {
			l.Entries = append(l.Entries, e)
		}
	}
	switch {
	case kind == "":
		return l, i18n.Errorf("not an archive: %s", filepath.Base(p))
	case singolo(kind):
		// un file compresso: dentro c'è il file col nome senza estensione
		st, err := os.Stat(p)
		if err != nil {
			return l, err
		}
		add(ArchiveEntry{Name: baseName(filepath.Base(p)), Size: st.Size()})
	case strings.HasPrefix(kind, "tar"):
		r, closeIt, err := tarReader(ctx, p, kind)
		if err != nil {
			return l, err
		}
		defer closeIt()
		t := tar.NewReader(r)
		for {
			h, err := t.Next()
			if err == io.EOF {
				break
			}
			if err != nil {
				return l, err
			}
			add(ArchiveEntry{Name: strings.TrimSuffix(h.Name, "/"), Size: h.Size, Dir: h.Typeflag == tar.TypeDir})
			if ctx.Err() != nil {
				return l, ctx.Err()
			}
		}
	case kind == "zip" && sevenZip() == "":
		z, err := zip.OpenReader(p)
		if err != nil {
			return l, err
		}
		defer z.Close()
		for _, f := range z.File {
			if f.Flags&1 != 0 {
				l.Encrypted = true
			}
			add(ArchiveEntry{Name: strings.TrimSuffix(f.Name, "/"), Size: int64(f.UncompressedSize64), Dir: f.FileInfo().IsDir()})
		}
	default:
		if sevenZip() == "" {
			return l, i18n.Errorf("%s is not installed", "7zip")
		}
		c := exec.CommandContext(ctx, sevenZip(), "l", "-slt", "-ba", "-p", "--", p)
		c.Stdin = strings.NewReader("")
		out, err := c.CombinedOutput()
		low := strings.ToLower(string(out))
		if strings.Contains(low, "can not open encrypted archive") || strings.Contains(low, "wrong password") {
			l.Encrypted = true
			return l, nil
		}
		if err != nil {
			return l, errors.New(strings.TrimSpace(string(out)))
		}
		var e ArchiveEntry
		flush := func() {
			if e.Name != "" {
				add(e)
			}
			e = ArchiveEntry{}
		}
		for _, r := range strings.Split(string(out), "\n") {
			k, v, ok := strings.Cut(strings.TrimRight(r, "\r"), " = ")
			if !ok {
				if strings.TrimSpace(r) == "" {
					flush()
				}
				continue
			}
			switch k {
			case "Path":
				flush()
				e.Name = v
			case "Size":
				e.Size, _ = strconv.ParseInt(v, 10, 64)
			case "Attributes":
				e.Dir = strings.HasPrefix(v, "D")
			case "Encrypted":
				if v == "+" {
					l.Encrypted = true
				}
			}
		}
		flush()
	}
	sort.SliceStable(l.Entries, func(i, j int) bool { return l.Entries[i].Name < l.Entries[j].Name })
	return l, nil
}

// --------------------------------------------------------------- estrazione

// safeJoin: il percorso di una voce dentro dest (niente "..", niente assoluti).
func safeJoin(dest, name string) (string, error) {
	p := filepath.Join(dest, filepath.FromSlash(name))
	if p != dest && !strings.HasPrefix(p, dest+string(filepath.Separator)) {
		return "", i18n.Errorf("unsafe path in the archive: %s", name)
	}
	return p, nil
}

// singolo: un file compresso da solo (gz, bz2, xz, zst, lz, lzma)
func singolo(kind string) bool {
	switch kind {
	case "gz", "bz2", "xz", "zst", "lz", "lzma":
		return true
	}
	return false
}

// ExtractArchive estrae un archivio e restituisce dove è finito (la
// cartella creata, o la cartella di arrivo).
//
// Tutto si estrae prima in una cartella provvisoria nascosta dentro la
// destinazione (stesso file system: poi si sposta e basta), così i
// conflitti si risolvono allo stesso modo per ogni formato:
//   - rename: una voce che c'è già arriva col nome libero ("dati (2)");
//   - skip: restano i file che ci sono (nelle cartelle si aggiunge il resto);
//   - replace: i file dell'archivio prendono il posto di quelli che ci sono.
//
// Con OwnFolder l'archivio va in una cartella col suo nome; se dentro c'è
// già una sola cartella, resta quella (niente "dati/dati/…").
func ExtractArchive(ctx context.Context, p string, spec ExtractSpec, advance func(Progress)) (string, error) {
	kind := ArchiveKind(filepath.Base(p))
	if kind == "" {
		return "", i18n.Errorf("not an archive: %s", filepath.Base(p))
	}
	dest := filepath.Clean(spec.Folder)
	if spec.Folder == "" || dest == "." {
		dest = filepath.Dir(p)
	}
	if st, err := os.Stat(dest); err != nil || !st.IsDir() {
		return "", i18n.Errorf("%s is not a folder", dest)
	}
	if singolo(kind) {
		spec.OwnFolder = false // un file solo: niente cartella intorno
	}
	st, err := os.Stat(p)
	if err != nil {
		return "", err
	}
	tmp, err := os.MkdirTemp(dest, ".corewm-estrazione-")
	if err != nil {
		return "", err
	}
	defer os.RemoveAll(tmp)
	total := st.Size()
	if kind == "zip" && sevenZip() == "" {
		// estrazione in Go: l'avanzamento conta i byte estratti
		if z, err := zip.OpenReader(p); err == nil {
			total = 0
			for _, f := range z.File {
				total += int64(f.UncompressedSize64)
			}
			z.Close()
		}
	}
	var done int64
	tick := throttled(func() { advance(Progress{BytesDone: done, BytesTotal: total, Current: filepath.Base(p)}) })
	switch {
	case singolo(kind):
		err = extractSingle(ctx, p, kind, tmp, &done, tick)
	case strings.HasPrefix(kind, "tar") && has("tar"):
		err = extractTar(ctx, p, kind, tmp, total, &done, tick)
	case sevenZip() != "":
		err = run7z(ctx, tmp, []string{"x", "-bsp1", "-bso0", "-bse2", "-y", "-aoa", "-p" + spec.Password, "-o" + tmp, "--", p}, total, &done, tick)
	case kind == "zip":
		err = extractZip(ctx, p, tmp, &done, tick)
	default:
		err = i18n.Errorf("%s is not installed", "7zip")
	}
	if err != nil {
		return dest, err
	}
	// le cartelle dell'archivio devono potersi attraversare e svuotare
	// (archivi con cartelle senza permesso di scrittura)
	_ = filepath.WalkDir(tmp, func(q string, d fs.DirEntry, e error) error {
		if e == nil && d.IsDir() {
			if i, err := d.Info(); err == nil && i.Mode().Perm()&0o700 != 0o700 {
				_ = os.Chmod(q, i.Mode().Perm()|0o700)
			}
		}
		return nil
	})
	voci, err := os.ReadDir(tmp)
	if err != nil {
		return dest, err
	}
	if spec.OwnFolder {
		// una sola cartella in cima: è lei la cartella dell'archivio;
		// altrimenti se ne fa una col nome dell'archivio
		src, nome := tmp, baseName(filepath.Base(p))
		if len(voci) == 1 && voci[0].IsDir() {
			src, nome = filepath.Join(tmp, voci[0].Name()), voci[0].Name()
		} else {
			src = filepath.Join(tmp, ".corewm-cartella")
			if err := os.Mkdir(src, 0o755); err != nil {
				return dest, err
			}
			for _, v := range voci {
				if err := os.Rename(filepath.Join(tmp, v.Name()), filepath.Join(src, v.Name())); err != nil {
					return dest, err
				}
			}
		}
		// rename: un nome libero; replace: la cartella che c'è lascia il
		// posto a quella dell'archivio; skip: si aggiunge solo ciò che manca
		if spec.Overwrite != "replace" && spec.Overwrite != "skip" {
			nome = FreeName(Local{}, dest, nome)
		}
		return filepath.Join(dest, nome), sposta(src, dest, nome, spec.Overwrite)
	}
	for _, v := range voci {
		if ctx.Err() != nil {
			return dest, ctx.Err()
		}
		if err := sposta(filepath.Join(tmp, v.Name()), dest, v.Name(), spec.Overwrite); err != nil {
			return dest, err
		}
	}
	return dest, nil
}

// sposta porta src in dir/nome secondo la scelta per i conflitti: rename
// dà alla voce un nome libero; skip unisce le cartelle tenendo ciò che c'è;
// replace sostituisce file e cartelle (una cartella che c'è già lascia il
// posto, intera, a quella che arriva).
func sposta(src, dir, nome, conflitto string) error {
	dst := filepath.Join(dir, nome)
	di, err := os.Lstat(dst)
	if err != nil {
		return os.Rename(src, dst)
	}
	si, err := os.Lstat(src)
	if err != nil {
		return err
	}
	switch conflitto {
	case "skip", "replace":
		if conflitto == "skip" && si.IsDir() && di.IsDir() {
			voci, err := os.ReadDir(src)
			if err != nil {
				return err
			}
			for _, v := range voci {
				if err := sposta(filepath.Join(src, v.Name()), dst, v.Name(), conflitto); err != nil {
					return err
				}
			}
			return nil
		}
		if conflitto == "skip" {
			return nil
		}
		// replace: via quello che c'è (mai attraverso un collegamento)
		if err := os.RemoveAll(dst); err != nil {
			return err
		}
		return os.Rename(src, dst)
	default:
		return os.Rename(src, filepath.Join(dir, FreeName(Local{}, dir, nome)))
	}
}

// Sostituite: i nomi che un'estrazione con replace sostituirebbe in dest
// (per chiedere conferma prima). Con OwnFolder la cartella dell'archivio,
// se c'è già e non è vuota; senza, le voci in cima all'archivio che ci sono
// già. L'elenco degli archivi grandi è parziale: vale come avviso.
func Sostituite(ctx context.Context, p string, spec ExtractSpec) ([]string, error) {
	dest := filepath.Clean(spec.Folder)
	if spec.Folder == "" || dest == "." {
		dest = filepath.Dir(p)
	}
	l, err := ListArchive(ctx, p)
	if err != nil {
		return nil, err
	}
	cima := []string{}
	visti := map[string]bool{}
	for _, e := range l.Entries {
		n := strings.Trim(filepath.ToSlash(e.Name), "/")
		n, _, _ = strings.Cut(n, "/")
		if n != "" && n != "." && n != ".." && !visti[n] {
			visti[n] = true
			cima = append(cima, n)
		}
	}
	if spec.OwnFolder && !singolo(l.Kind) {
		nome := baseName(filepath.Base(p))
		if len(cima) == 1 {
			for _, e := range l.Entries {
				if strings.Contains(strings.Trim(e.Name, "/"), "/") || e.Dir {
					nome = cima[0]
					break
				}
			}
		}
		voci, err := os.ReadDir(filepath.Join(dest, nome))
		if err == nil && len(voci) > 0 {
			return []string{nome}, nil
		}
		if st, err := os.Lstat(filepath.Join(dest, nome)); err == nil && !st.IsDir() {
			return []string{nome}, nil
		}
		return nil, nil
	}
	out := []string{}
	for _, n := range cima {
		if _, err := os.Lstat(filepath.Join(dest, n)); err == nil {
			out = append(out, n)
		}
	}
	return out, nil
}

// extractSingle: un file compresso da solo, col nome senza estensione
func extractSingle(ctx context.Context, p, kind, dest string, done *int64, tick func()) error {
	f, err := os.Open(p)
	if err != nil {
		return err
	}
	defer f.Close()
	in := io.Reader(&counter{r: f, done: done, tick: tick})
	var chiudi func() error
	switch kind {
	case "gz":
		g, err := gzip.NewReader(bufio.NewReader(in))
		if err != nil {
			return err
		}
		defer g.Close()
		in = g
	case "bz2":
		in = bzip2.NewReader(bufio.NewReader(in))
	default:
		prog := map[string]string{"xz": "xz", "lzma": "xz", "zst": "zstd", "lz": "lzip"}[kind]
		if !has(prog) {
			return i18n.Errorf("%s is not installed", prog)
		}
		c := exec.CommandContext(ctx, prog, "-dc")
		c.Stdin = in
		var stderr strings.Builder
		c.Stderr = &stderr
		out, err := c.StdoutPipe()
		if err != nil {
			return err
		}
		if err := c.Start(); err != nil {
			return err
		}
		chiudi = func() error {
			if e := c.Wait(); e != nil {
				if m := strings.TrimSpace(stderr.String()); m != "" {
					return errors.New(m)
				}
				return e
			}
			return nil
		}
		in = out
	}
	nome := baseName(filepath.Base(p))
	if nome == filepath.Base(p) || nome == "" {
		nome += ".out"
	}
	o, err := os.OpenFile(filepath.Join(dest, nome), os.O_CREATE|os.O_EXCL|os.O_WRONLY, 0o644)
	if err != nil {
		return err
	}
	_, err = io.Copy(o, in)
	if chiudi != nil {
		if e := chiudi(); err == nil {
			err = e
		}
	}
	if cerr := o.Close(); err == nil {
		err = cerr
	}
	if err == nil && ctx.Err() != nil {
		err = ctx.Err()
	}
	if err == nil {
		_ = os.Chtimes(filepath.Join(dest, nome), time.Now(), statMtime(p))
	}
	return err
}

func statMtime(p string) time.Time {
	if st, err := os.Stat(p); err == nil {
		return st.ModTime()
	}
	return time.Now()
}

func extractTar(ctx context.Context, p, kind, dest string, total int64, done *int64, tick func()) error {
	flag := map[string]string{"tar": "", "tar.gz": "-z", "tar.bz2": "-j", "tar.xz": "-J", "tar.zst": "--zstd", "tar.lz": "--lzip", "tar.lzma": "--lzma"}[kind]
	args := []string{"-x", "-f", "-", "-C", dest, "--no-same-owner"}
	if flag != "" {
		args = append(args, flag)
	}
	f, err := os.Open(p)
	if err != nil {
		return err
	}
	defer f.Close()
	c := exec.CommandContext(ctx, "tar", args...)
	c.Stdin = &counter{r: f, done: done, tick: tick}
	out, err := c.CombinedOutput()
	if err != nil {
		if ctx.Err() != nil {
			return ctx.Err()
		}
		return errors.New(strings.TrimSpace(string(out)))
	}
	return nil
}

func extractZip(ctx context.Context, p, dest string, done *int64, tick func()) error {
	z, err := zip.OpenReader(p)
	if err != nil {
		return err
	}
	defer z.Close()
	for _, f := range z.File {
		if ctx.Err() != nil {
			return ctx.Err()
		}
		if f.Flags&1 != 0 {
			return ErrPassword
		}
		target, err := safeJoin(dest, f.Name)
		if err != nil {
			return err
		}
		if f.FileInfo().IsDir() {
			if err := os.MkdirAll(target, 0o755); err != nil {
				return err
			}
			continue
		}
		if err := os.MkdirAll(filepath.Dir(target), 0o755); err != nil {
			return err
		}
		// la cartella provvisoria è vuota: un doppione nell'archivio vince l'ultimo
		if _, err := os.Lstat(target); err == nil {
			if err := os.Remove(target); err != nil {
				return err
			}
		}
		in, err := f.Open()
		if err != nil {
			return err
		}
		mode := f.Mode().Perm()
		if mode == 0 {
			mode = 0o644
		}
		out, err := os.OpenFile(target, os.O_CREATE|os.O_EXCL|os.O_WRONLY, mode)
		if err != nil {
			in.Close()
			return err
		}
		_, err = io.Copy(out, &counter{r: in, done: done, tick: tick})
		in.Close()
		if cerr := out.Close(); err == nil {
			err = cerr
		}
		if err != nil {
			return err
		}
		_ = os.Chtimes(target, f.Modified, f.Modified)
	}
	return nil
}
