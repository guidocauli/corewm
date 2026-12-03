// server.go — Guido Cauli <guido.cauli@gmail.com>
//
// Il motore parla a righe JSON su stdin/stdout:
//
//	→ {"id":7,"op":"list","luogo":"","percorso":"~","nascosti":false}
//	← {"id":7,"ok":true,"dati":{…}}            o  {"id":7,"ok":false,"errore":"…"}
//	← {"evento":"lavoro","lavoro":{…}}           avanzamento dei lavori lunghi
//	← {"evento":"trovato","id":9,"voce":{…}}     risultati della ricerca
//	← {"evento":"cambiato","luogo":"","percorso":"/tmp"}  ricaricare quella cartella
//
// "luogo" è "" per questa macchina o il nome di un host di Core:WM (SFTP).

package fm

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"io/fs"
	"net/url"
	"os"
	"os/exec"
	"path"
	"path/filepath"
	"strings"
	"sync"
	"syscall"
	"time"
	"unicode/utf8"
)

// Richiesta di QML.
type Request struct {
	ID         int      `json:"id"`
	Op         string   `json:"op"`
	Place      string   `json:"luogo"`
	Path       string   `json:"percorso"`
	Paths      []string `json:"percorsi"`
	ShowHidden bool     `json:"nascosti"`
	A          string   `json:"a"`
	ToPlace    string   `json:"a_luogo"`
	Folder     string   `json:"cartella"`
	Name       string   `json:"nome"`
	Text       string   `json:"testo"`
	Mode       string   `json:"modo"`
	Recursive  bool     `json:"ricorsivo"`
	Trash      bool     `json:"cestino"`
	Conflict   string   `json:"conflitto"`
	Algorithm  string   `json:"algoritmo"`
	Job        int      `json:"lavoro"`
	Entry      string   `json:"voce"`
	Page       int      `json:"pagina"`
}

// Lavoro è un'operazione lunga (copia, spostamento, eliminazione, ricerca…).
type Job struct {
	ID          int      `json:"id"`
	Kind        string   `json:"tipo"`
	Description string   `json:"descrizione"`
	State       string   `json:"stato"` // corso, fatto, errore, annullato
	Error       string   `json:"errore,omitempty"`
	Progress    Progress `json:"avanzamento"`
	cancel      context.CancelFunc
}

// Ambiente: ciò che il motore chiede a corewmctl.
type Environment struct {
	// SSH: "ssh … DEST" per un host di Core:WM.
	SSH func(host string) ([]string, error)
	// Terminale: apre il terminale configurato con un comando, in una cartella.
	Terminal func(title, dir string, argv ...string) error
	// Apri: apre un file locale con l'app predefinita.
	Open func(p string) error
	// ApriCon: apre un file locale con un'app scelta (ID del .desktop).
	OpenWith func(app, p string) error
	// Host: elenco degli host di Core:WM (nome, gruppo, indirizzo).
	Host func() []map[string]string
}

// Server è il motore.
type Server struct {
	envVal    Environment
	out       io.Writer
	write     sync.Mutex
	mu        sync.Mutex
	remotes   map[string]*Remote
	jobs      map[int]*Job
	following int
}

func NewServer(envVal Environment, out io.Writer) *Server {
	return &Server{envVal: envVal, out: out, remotes: map[string]*Remote{}, jobs: map[int]*Job{}}
}

func (s *Server) send(v any) {
	b, err := json.Marshal(v)
	if err != nil {
		return
	}
	s.write.Lock()
	s.out.Write(append(b, '\n'))
	s.write.Unlock()
}

func (s *Server) reply(id int, payload any, err error) {
	if err != nil {
		s.send(map[string]any{"id": id, "ok": false, "errore": message(err)})
		return
	}
	s.send(map[string]any{"id": id, "ok": true, "dati": payload})
}

// messaggio toglie il rumore degli errori di Go ("open /x: permission denied").
func message(err error) string {
	var pe *fs.PathError
	if errors.As(err, &pe) {
		switch {
		case errors.Is(pe.Err, fs.ErrPermission):
			return pe.Path + ": permesso negato"
		case errors.Is(pe.Err, fs.ErrNotExist):
			return pe.Path + ": non esiste"
		case errors.Is(pe.Err, fs.ErrExist):
			return pe.Path + ": esiste già"
		}
		return pe.Path + ": " + pe.Err.Error()
	}
	var le *os.LinkError
	if errors.As(err, &le) {
		return le.New + ": " + le.Err.Error()
	}
	return err.Error()
}

// Chiudi chiude le connessioni.
func (s *Server) Close() {
	s.mu.Lock()
	defer s.mu.Unlock()
	for _, l := range s.jobs {
		if l.cancel != nil {
			l.cancel()
		}
	}
	for _, r := range s.remotes {
		r.Close()
	}
}

// fs dà il file system di un luogo, collegandosi se serve.
func (s *Server) fs(place string) (FS, error) {
	if place == "" {
		return Local{}, nil
	}
	s.mu.Lock()
	r := s.remotes[place]
	s.mu.Unlock()
	if r != nil {
		return r, nil
	}
	if s.envVal.SSH == nil {
		return nil, errors.New("SSH non disponibile")
	}
	argv, err := s.envVal.SSH(place)
	if err != nil {
		return nil, err
	}
	r, err = OpenRemote(place, argv)
	if err != nil {
		return nil, err
	}
	s.mu.Lock()
	if oldOne := s.remotes[place]; oldOne != nil {
		s.mu.Unlock()
		r.Close()
		return oldOne, nil
	}
	s.remotes[place] = r
	s.mu.Unlock()
	return r, nil
}

// caduto: la connessione a un host non risponde più; la prossima richiesta
// si ricollega.
func (s *Server) fallen(place string, err error) {
	if place == "" || err == nil {
		return
	}
	if errors.Is(err, io.EOF) || strings.Contains(err.Error(), "connection lost") || strings.Contains(err.Error(), "broken pipe") {
		s.mu.Lock()
		if r := s.remotes[place]; r != nil {
			r.Close()
			delete(s.remotes, place)
		}
		s.mu.Unlock()
	}
}

func (s *Server) changed(place, dir string) {
	s.send(map[string]any{"evento": "cambiato", "luogo": place, "percorso": dir})
}

// lavoro avvia un'operazione lunga in sottofondo.
func (s *Server) job(kind, description string, f func(ctx context.Context, l *Job, advance func(Progress)) error) int {
	ctx, cancel := context.WithCancel(context.Background())
	s.mu.Lock()
	s.following++
	l := &Job{ID: s.following, Kind: kind, Description: description, State: "corso", cancel: cancel}
	s.jobs[l.ID] = l
	s.mu.Unlock()
	dispatch := func() {
		s.mu.Lock()
		copyOf := *l
		s.mu.Unlock()
		s.send(map[string]any{"evento": "lavoro", "lavoro": copyOf})
	}
	dispatch()
	go func() {
		err := f(ctx, l, func(a Progress) {
			s.mu.Lock()
			l.Progress = a
			s.mu.Unlock()
			dispatch()
		})
		s.mu.Lock()
		switch {
		case errors.Is(err, context.Canceled):
			l.State = "annullato"
		case err != nil:
			l.State, l.Error = "errore", message(err)
		default:
			l.State = "fatto"
		}
		delete(s.jobs, l.ID)
		s.mu.Unlock()
		cancel()
		dispatch()
	}()
	return l.ID
}

// Servi legge le richieste finché stdin non si chiude.
func (s *Server) Serve(in io.Reader) {
	sc := bufio.NewScanner(in)
	sc.Buffer(make([]byte, 64*1024), 16*1024*1024)
	var expectedList sync.WaitGroup
	for sc.Scan() {
		var r Request
		if err := json.Unmarshal(sc.Bytes(), &r); err != nil {
			s.send(map[string]any{"ok": false, "errore": "richiesta non valida"})
			continue
		}
		// senza bloccare le altre richieste (un host lento)
		expectedList.Add(1)
		go func() {
			defer expectedList.Done()
			s.handle(r)
		}()
	}
	expectedList.Wait()
	s.Close()
}

func (s *Server) handle(r Request) {
	defer func() {
		if e := recover(); e != nil {
			s.reply(r.ID, nil, fmt.Errorf("errore interno: %v", e))
		}
	}()
	payload, err := s.op(r)
	if err != nil {
		s.fallen(r.Place, err)
	}
	s.reply(r.ID, payload, err)
}

func (s *Server) op(r Request) (any, error) {
	switch r.Op {
	case "ciao":
		return map[string]any{"programma": "corewm-fm", "home": Local{}.Home()}, nil
	case "luoghi":
		return s.places(), nil
	case "list":
		f, err := s.fs(r.Place)
		if err != nil {
			return nil, err
		}
		p := Clean(f, r.Path)
		entries, err := List(f, p, r.ShowHidden)
		if err != nil {
			return nil, err
		}
		writable := true
		if f.Local() {
			writable = accessible(p)
		}
		return map[string]any{"luogo": r.Place, "percorso": p, "voci": entries, "scrivibile": writable}, nil
	case "stat":
		f, err := s.fs(r.Place)
		if err != nil {
			return nil, err
		}
		out := []Entry{}
		for _, p := range r.Paths {
			p = Clean(f, p)
			i, err := f.Lstat(p)
			if err != nil {
				return nil, err
			}
			out = append(out, Describe(f, path.Dir(p), i))
		}
		return out, nil
	case "dimensione":
		f, err := s.fs(r.Place)
		if err != nil {
			return nil, err
		}
		ctx, stop := context.WithTimeout(context.Background(), 5*time.Minute)
		defer stop()
		file, folders, byte, err := Count(ctx, f, r.Paths)
		return map[string]any{"file": file, "cartelle": folders, "byte": byte}, err
	case "mkdir", "touch":
		f, err := s.fs(r.Place)
		if err != nil {
			return nil, err
		}
		dir := Clean(f, r.Folder)
		name := strings.TrimSpace(r.Name)
		if name == "" || strings.Contains(name, "/") || name == "." || name == ".." {
			return nil, errors.New("nome non valido")
		}
		p := path.Join(dir, name)
		if _, err := f.Lstat(p); err == nil {
			return nil, fmt.Errorf("%s esiste già", name)
		}
		if r.Op == "mkdir" {
			err = f.Mkdir(p, 0o755)
		} else {
			var w io.WriteCloser
			w, err = f.Create(p, 0o644)
			if err == nil {
				err = w.Close()
			}
		}
		if err == nil {
			s.changed(r.Place, dir)
		}
		return map[string]string{"percorso": p}, err
	case "rinomina":
		f, err := s.fs(r.Place)
		if err != nil {
			return nil, err
		}
		from := Clean(f, r.Path)
		name := strings.TrimSpace(r.Name)
		if name == "" || strings.Contains(name, "/") || name == "." || name == ".." {
			return nil, errors.New("nome non valido")
		}
		a := path.Join(path.Dir(from), name)
		if a == from {
			return map[string]string{"percorso": a}, nil
		}
		if _, err := f.Lstat(a); err == nil {
			return nil, fmt.Errorf("%s esiste già", name)
		}
		if err := f.Rename(from, a); err != nil {
			return nil, err
		}
		s.changed(r.Place, path.Dir(from))
		return map[string]string{"percorso": a}, nil
	case "collega":
		// collegamento simbolico a ogni percorso nella cartella (stesso luogo)
		f, err := s.fs(r.Place)
		if err != nil {
			return nil, err
		}
		dir := Clean(f, r.Folder)
		created := []string{}
		for _, p := range r.Paths {
			p = Clean(f, p)
			name := path.Base(p)
			if path.Dir(p) == dir {
				name = "collegamento a " + name
			}
			dest := path.Join(dir, FreeName(f, dir, name))
			if err := f.Symlink(p, dest); err != nil {
				return created, err
			}
			created = append(created, dest)
		}
		s.changed(r.Place, dir)
		return created, nil
	case "chmod":
		f, err := s.fs(r.Place)
		if err != nil {
			return nil, err
		}
		m, err := Mode(r.Mode)
		if err != nil {
			return nil, err
		}
		for _, p := range r.Paths {
			p = Clean(f, p)
			if err := chmod(f, p, m, r.Recursive); err != nil {
				return nil, err
			}
			s.changed(r.Place, path.Dir(p))
		}
		return true, nil
	case "conflitti":
		// nomi già presenti nella destinazione (prima di copiare o spostare)
		a, err := s.fs(r.ToPlace)
		if err != nil {
			return nil, err
		}
		dir := Clean(a, r.Folder)
		l := []string{}
		for _, p := range r.Paths {
			name := path.Base(path.Clean(p))
			if r.ToPlace == r.Place && path.Dir(path.Clean(p)) == dir {
				continue // stessa cartella: copia con un nome nuovo
			}
			if _, err := a.Lstat(path.Join(dir, name)); err == nil {
				l = append(l, name)
			}
		}
		return l, nil
	case "copia", "sposta":
		from, err := s.fs(r.Place)
		if err != nil {
			return nil, err
		}
		a, err := s.fs(r.ToPlace)
		if err != nil {
			return nil, err
		}
		dir := Clean(a, r.Folder)
		paths := make([]string, len(r.Paths))
		for i, p := range r.Paths {
			paths[i] = Clean(from, p)
		}
		move := r.Op == "sposta"
		descr := fmt.Sprintf("%d → %s%s", len(paths), prefix(r.ToPlace), dir)
		if len(paths) == 1 {
			descr = path.Base(paths[0]) + " → " + prefix(r.ToPlace) + dir
		}
		id := s.job(r.Op, descr, func(ctx context.Context, l *Job, advance func(Progress)) error {
			t := &Transfer{From: from, A: a, Paths: paths, Folder: dir, Move: move, Conflict: r.Conflict, Advance: advance}
			_, err := t.Run(ctx)
			s.changed(r.ToPlace, dir)
			if move {
				for _, p := range paths {
					s.changed(r.Place, path.Dir(p))
				}
			}
			return err
		})
		return map[string]int{"lavoro": id}, nil
	case "elimina":
		f, err := s.fs(r.Place)
		if err != nil {
			return nil, err
		}
		paths := make([]string, len(r.Paths))
		for i, p := range r.Paths {
			paths[i] = Clean(f, p)
		}
		trash := r.Trash && f.Local()
		descr := fmt.Sprintf("%d %s", len(paths), map[bool]string{true: "nel cestino", false: "eliminati"}[trash])
		if len(paths) == 1 {
			descr = path.Base(paths[0])
		}
		id := s.job(map[bool]string{true: "cestino", false: "elimina"}[trash], descr, func(ctx context.Context, l *Job, advance func(Progress)) error {
			a := Progress{Total: len(paths)}
			defer func() {
				for _, p := range paths {
					s.changed(r.Place, path.Dir(p))
				}
			}()
			for _, p := range paths {
				if ctx.Err() != nil {
					return ctx.Err()
				}
				a.Current = path.Base(p)
				advance(a)
				var err error
				if trash {
					err = InTrash(p)
				} else {
					err = Delete(ctx, f, p, nil)
				}
				if err != nil {
					return err
				}
				a.Done++
				advance(a)
			}
			return nil
		})
		return map[string]int{"lavoro": id}, nil
	case "ripristina":
		out := []string{}
		for _, p := range r.Paths {
			o, err := Restore(p)
			if err != nil {
				return out, err
			}
			out = append(out, o)
			s.changed("", filepath.Dir(o))
		}
		s.changed("", filepath.Join(TrashFolder(), "files"))
		return out, nil
	case "svuota_cestino":
		id := s.job("cestino", "svuota il cestino", func(ctx context.Context, l *Job, advance func(Progress)) error {
			err := EmptyTrash(ctx)
			s.changed("", filepath.Join(TrashFolder(), "files"))
			return err
		})
		return map[string]int{"lavoro": id}, nil
	case "annulla":
		s.mu.Lock()
		l := s.jobs[r.Job]
		s.mu.Unlock()
		if l != nil && l.cancel != nil {
			l.cancel()
		}
		return true, nil
	case "cerca":
		f, err := s.fs(r.Place)
		if err != nil {
			return nil, err
		}
		dir := Clean(f, r.Path)
		id := s.job("cerca", r.Text+" in "+prefix(r.Place)+dir, func(ctx context.Context, l *Job, advance func(Progress)) error {
			n := 0
			return Find(ctx, f, dir, r.Text, r.ShowHidden, func(v Entry) {
				n++
				if n <= 2000 {
					s.send(map[string]any{"evento": "trovato", "id": r.ID, "lavoro": l.ID, "voce": v})
				}
			})
		})
		return map[string]int{"lavoro": id}, nil
	case "checksum":
		f, err := s.fs(r.Place)
		if err != nil {
			return nil, err
		}
		ctx, stop := context.WithTimeout(context.Background(), 30*time.Minute)
		defer stop()
		h, err := Checksum(ctx, f, Clean(f, r.Path), r.Algorithm)
		return map[string]string{"algoritmo": r.Algorithm, "valore": h}, err
	case "anteprima":
		return s.preview(r)
	case "apri":
		f, err := s.fs(r.Place)
		if err != nil {
			return nil, err
		}
		p := Clean(f, r.Path)
		locale := p
		if !f.Local() {
			// una copia locale (le modifiche non tornano sull'host: per quello sshfs)
			locale, err = s.download(f, r.Place, p)
			if err != nil {
				return nil, err
			}
		}
		if r.Name != "" {
			if s.envVal.OpenWith == nil {
				return nil, errors.New("apertura non disponibile")
			}
			return map[string]string{"locale": locale}, s.envVal.OpenWith(r.Name, locale)
		}
		if s.envVal.Open == nil {
			return nil, errors.New("apertura non disponibile")
		}
		return map[string]string{"locale": locale}, s.envVal.Open(locale)
	case "terminale":
		if s.envVal.Terminal == nil {
			return nil, errors.New("terminale non disponibile")
		}
		if r.Place == "" {
			p := Clean(Local{}, r.Path)
			return true, s.envVal.Terminal(path.Base(p), p, os.Getenv("SHELL"))
		}
		argv, err := s.envVal.SSH(r.Place)
		if err != nil {
			return nil, err
		}
		dest := argv[len(argv)-1]
		cmd := append([]string{}, argv[:len(argv)-1]...)
		cmd = append(cmd, "-t", dest, "cd "+quota(r.Path)+" && exec \"$SHELL\" -l")
		return true, s.envVal.Terminal(dest, "", cmd...)
	case "acl":
		out, err := s.run(r.Place, "getfacl", "-p", "--", r.Path)
		return map[string]string{"testo": out}, err
	case "setacl":
		entry := strings.TrimSpace(r.Entry)
		if entry == "" || strings.ContainsAny(entry, " \n;|&$`") {
			return nil, errors.New("voce ACL non valida (es. u:mario:rwx)")
		}
		args := []string{"-m", entry, "--", r.Path}
		if strings.HasPrefix(entry, "-x:") {
			args = []string{"-x", strings.TrimPrefix(entry, "-x:"), "--", r.Path}
		}
		if r.Recursive {
			args = append([]string{"-R"}, args...)
		}
		_, err := s.run(r.Place, "setfacl", args...)
		return true, err
	case "segnalibro":
		// aggiunge o toglie una cartella locale dai segnalibri GTK
		return true, bookmark(Clean(Local{}, r.Path), r.Text != "togli")
	case "libero":
		f, err := s.fs(r.Place)
		if err != nil {
			return nil, err
		}
		return freeSpace(f, Clean(f, r.Path))
	case "monta":
		return s.mount(r.Place, r.Path)
	case "smonta":
		return true, unmount(r.Place)
	case "dischi":
		return Disks()
	case "monta_disp":
		point, err := MountDevice(r.Path)
		return map[string]string{"percorso": point}, err
	case "smonta_disp":
		return true, UnmountDevice(r.Path)
	case "espelli":
		// le parti montate del disco si smontano prima di spegnerlo
		p, err := Disks()
		if err != nil {
			return nil, err
		}
		parts := []string{}
		for _, d := range p.Disks {
			if d.Path != r.Path {
				continue
			}
			for _, x := range d.Parts {
				if len(x.Mounts) > 0 {
					parts = append(parts, x.Path)
				}
			}
		}
		return true, Eject(r.Path, parts)
	}
	return nil, fmt.Errorf("operazione sconosciuta: %s", r.Op)
}

func prefix(place string) string {
	if place == "" {
		return ""
	}
	return place + ":"
}

func quota(s string) string { return "'" + strings.ReplaceAll(s, "'", `'\''`) + "'" }

func accessible(p string) bool {
	f, err := os.CreateTemp(p, ".corewm-prova-*")
	if err != nil {
		return false
	}
	f.Close()
	os.Remove(f.Name())
	return true
}

func chmod(f FS, p string, m fs.FileMode, recursive bool) error {
	i, err := f.Lstat(p)
	if err != nil {
		return err
	}
	if i.Mode()&fs.ModeSymlink != 0 {
		return nil
	}
	mm := m
	// le cartelle restano attraversabili se si dà la lettura (come chmod -R X)
	if i.IsDir() && recursive {
		for _, b := range []fs.FileMode{0o400, 0o040, 0o004} {
			if mm&b != 0 {
				mm |= b >> 2
			}
		}
	}
	if err := f.Chmod(p, mm); err != nil {
		return err
	}
	if i.IsDir() && recursive {
		children, err := f.ReadDir(p)
		if err != nil {
			return err
		}
		for _, c := range children {
			if err := chmod(f, path.Join(p, c.Name()), m, true); err != nil {
				return err
			}
		}
	}
	return nil
}

// esegui lancia un comando qui o sull'host (ssh … DEST -- cmd).
func (s *Server) run(place, name string, args ...string) (string, error) {
	var c *exec.Cmd
	if place == "" {
		c = exec.Command(name, args...)
	} else {
		argv, err := s.envVal.SSH(place)
		if err != nil {
			return "", err
		}
		q := make([]string, len(args))
		for i, a := range args {
			q[i] = quota(a)
		}
		full := append(append([]string{}, argv[1:len(argv)-1]...), "-o", "BatchMode=yes", argv[len(argv)-1], "--", name+" "+strings.Join(q, " "))
		c = exec.Command(argv[0], full...)
	}
	out, err := c.CombinedOutput()
	if err != nil {
		msg := strings.TrimSpace(string(out))
		if msg == "" {
			msg = err.Error()
		}
		if strings.Contains(msg, "not found") || errors.Is(err, exec.ErrNotFound) {
			msg = name + " non è installato (pacchetto acl)"
		}
		return "", errors.New(msg)
	}
	return string(out), nil
}

// cartellaCache: le copie locali dei file remoti aperti o visti in anteprima.
func cacheFolder(place string) string {
	d := os.Getenv("XDG_CACHE_HOME")
	if d == "" {
		h, _ := os.UserHomeDir()
		d = filepath.Join(h, ".cache")
	}
	return filepath.Join(d, "corewm", "file", place)
}

func (s *Server) download(f FS, place, p string) (string, error) {
	locale := filepath.Join(cacheFolder(place), filepath.FromSlash(p))
	if err := os.MkdirAll(filepath.Dir(locale), 0o700); err != nil {
		return "", err
	}
	i, err := f.Stat(p)
	if err != nil {
		return "", err
	}
	if i.IsDir() {
		return "", errors.New("è una cartella")
	}
	if st, err := os.Stat(locale); err == nil && st.Size() == i.Size() && st.ModTime().Equal(i.ModTime()) {
		return locale, nil
	}
	t := &Transfer{From: f, A: Local{}, Paths: []string{p}, Folder: filepath.Dir(locale), Conflict: Replace}
	if _, err := t.Run(context.Background()); err != nil {
		return "", err
	}
	return locale, nil
}

// anteprima: testo (i primi 64 KB) o immagine (percorso locale).
func (s *Server) preview(r Request) (any, error) {
	f, err := s.fs(r.Place)
	if err != nil {
		return nil, err
	}
	p := Clean(f, r.Path)
	i, err := f.Stat(p)
	if err != nil {
		return nil, err
	}
	if i.IsDir() {
		return map[string]any{"tipo": "cartella"}, nil
	}
	t, _ := Kind(path.Base(p), false, false, i.Mode())
	if strings.HasPrefix(t, "image/") && i.Size() < 40<<20 {
		locale := p
		if !f.Local() {
			if locale, err = s.download(f, r.Place, p); err != nil {
				return nil, err
			}
		}
		return map[string]any{"tipo": "immagine", "locale": locale}, nil
	}
	if t == "application/pdf" && i.Size() < 300<<20 {
		locale := p
		if !f.Local() {
			if locale, err = s.download(f, r.Place, p); err != nil {
				return nil, err
			}
		}
		return previewPDF(locale, r.Page)
	}
	in, err := f.Open(p)
	if err != nil {
		return nil, err
	}
	defer in.Close()
	b, _ := io.ReadAll(io.LimitReader(in, 64*1024))
	if !utf8.Valid(b) || strings.ContainsRune(string(b), 0) {
		// binario: le prime righe in esadecimale
		n := len(b)
		if n > 512 {
			n = 512
		}
		var sb strings.Builder
		for o := 0; o < n; o += 16 {
			end := o + 16
			if end > n {
				end = n
			}
			fmt.Fprintf(&sb, "%08x  % x\n", o, b[o:end])
		}
		return map[string]any{"tipo": "binario", "testo": sb.String(), "mime": t}, nil
	}
	return map[string]any{"tipo": "testo", "testo": string(b), "troncato": i.Size() > int64(len(b)), "mime": t}, nil
}

// --------------------------------------------------------------- luoghi

func (s *Server) places() map[string]any {
	h := Local{}.Home()
	places := []map[string]string{{"nome": "home", "percorso": h, "icona": "user-home"}}
	for _, d := range []struct{ key, icon string }{{"DESKTOP", "user-desktop"}, {"DOCUMENTS", "folder-documents"}, {"DOWNLOAD", "folder-download"},
		{"PICTURES", "folder-pictures"}, {"MUSIC", "folder-music"}, {"VIDEOS", "folder-videos"}} {
		if o, err := exec.Command("xdg-user-dir", d.key).Output(); err == nil {
			p := strings.TrimSpace(string(o))
			if p != "" && p != h {
				if st, err := os.Stat(p); err == nil && st.IsDir() {
					places = append(places, map[string]string{"nome": filepath.Base(p), "percorso": p, "icona": d.icon})
				}
			}
		}
	}
	places = append(places, map[string]string{"nome": "/", "percorso": "/", "icona": "drive-harddisk"})
	places = append(places, map[string]string{"nome": "cestino", "percorso": filepath.Join(TrashFolder(), "files"), "icona": "user-trash"})
	// segnalibri GTK (gli stessi di Thunar, Nautilus, Nemo)
	bookmarkList := []map[string]string{}
	if b, err := os.ReadFile(filepath.Join(h, ".config", "gtk-3.0", "bookmarks")); err == nil {
		for _, r := range strings.Split(string(b), "\n") {
			uri, name, _ := strings.Cut(strings.TrimSpace(r), " ")
			if p, ok := strings.CutPrefix(uri, "file://"); ok {
				p = decode(p)
				if name == "" {
					name = filepath.Base(p)
				}
				bookmarkList = append(bookmarkList, map[string]string{"nome": name, "percorso": p, "icona": "folder"})
			}
		}
	}
	// volumi montati: /run/media/UTENTE, /media, /mnt e sshfs di Core:WM
	volumes := []map[string]string{}
	if b, err := os.ReadFile("/proc/self/mounts"); err == nil {
		for _, r := range strings.Split(string(b), "\n") {
			c := strings.Fields(r)
			if len(c) < 3 {
				continue
			}
			point := decode(strings.ReplaceAll(c[1], `\040`, " "))
			if strings.HasPrefix(point, "/run/media/") || strings.HasPrefix(point, "/media/") || strings.HasPrefix(point, "/mnt/") || strings.Contains(point, "/corewm/sshfs/") {
				icon := "drive-removable-media"
				if c[2] == "fuse.sshfs" {
					icon = "folder-remote"
				}
				volumes = append(volumes, map[string]string{"nome": filepath.Base(point), "percorso": point, "icona": icon, "tipo": c[2]})
			}
		}
	}
	host := []map[string]string{}
	if s.envVal.Host != nil {
		host = s.envVal.Host()
	}
	s.mu.Lock()
	linked := []string{}
	for n := range s.remotes {
		linked = append(linked, n)
	}
	s.mu.Unlock()
	return map[string]any{"luoghi": places, "segnalibri": bookmarkList, "volumi": volumes, "host": host, "collegati": linked,
		"cestino": filepath.Join(TrashFolder(), "files")}
}

func decode(p string) string {
	var b strings.Builder
	for i := 0; i < len(p); i++ {
		if p[i] == '%' && i+2 < len(p) {
			var v byte
			if _, err := fmt.Sscanf(p[i+1:i+3], "%02x", &v); err == nil {
				b.WriteByte(v)
				i += 2
				continue
			}
		}
		b.WriteByte(p[i])
	}
	return b.String()
}

// ---------------------------------------------------------------- sshfs

func sshfsPoint(host string) string {
	d := os.Getenv("XDG_RUNTIME_DIR")
	if d == "" {
		d = os.TempDir()
	}
	return filepath.Join(d, "corewm", "sshfs", host)
}

func (s *Server) mount(host, dir string) (any, error) {
	if host == "" {
		return nil, errors.New("sshfs serve un host")
	}
	if _, err := exec.LookPath("sshfs"); err != nil {
		return nil, errors.New("sshfs non è installato (pacchetto sshfs)")
	}
	argv, err := s.envVal.SSH(host)
	if err != nil {
		return nil, err
	}
	point := sshfsPoint(host)
	if mounted(point) {
		return map[string]string{"percorso": point}, nil
	}
	if err := os.MkdirAll(point, 0o700); err != nil {
		return nil, err
	}
	if dir == "" {
		dir = "/"
	}
	dest := argv[len(argv)-1]
	// le opzioni di ssh passano come ssh_command
	sshCmd := strings.Join(argv[:len(argv)-1], " ")
	args := []string{dest + ":" + dir, point, "-o", "ssh_command=" + sshCmd + " -o BatchMode=yes", "-o", "reconnect,ServerAliveInterval=15,follow_symlinks"}
	if out, err := exec.Command("sshfs", args...).CombinedOutput(); err != nil {
		return nil, errors.New(strings.TrimSpace(string(out)))
	}
	return map[string]string{"percorso": point}, nil
}

func mounted(p string) bool {
	b, err := os.ReadFile("/proc/self/mounts")
	if err != nil {
		return false
	}
	for _, r := range strings.Split(string(b), "\n") {
		if c := strings.Fields(r); len(c) > 1 && decode(strings.ReplaceAll(c[1], `\040`, " ")) == p {
			return true
		}
	}
	return false
}

func unmount(host string) error {
	p := sshfsPoint(host)
	for _, c := range [][]string{{"fusermount3", "-u", p}, {"fusermount", "-u", p}, {"umount", p}} {
		if _, err := exec.LookPath(c[0]); err == nil {
			if out, err := exec.Command(c[0], c[1:]...).CombinedOutput(); err != nil {
				return errors.New(strings.TrimSpace(string(out)))
			}
			return nil
		}
	}
	return errors.New("fusermount non trovato")
}

func bookmark(p string, add bool) error {
	h := Local{}.Home()
	file := filepath.Join(h, ".config", "gtk-3.0", "bookmarks")
	b, _ := os.ReadFile(file)
	uri := "file://" + (&url.URL{Path: p}).EscapedPath()
	var rows []string
	present := false
	for _, r := range strings.Split(strings.TrimRight(string(b), "\n"), "\n") {
		if r == "" {
			continue
		}
		u, _, _ := strings.Cut(r, " ")
		if u == uri {
			present = true
			if !add {
				continue
			}
		}
		rows = append(rows, r)
	}
	if add && !present {
		rows = append(rows, uri)
	}
	if err := os.MkdirAll(filepath.Dir(file), 0o755); err != nil {
		return err
	}
	return os.WriteFile(file, []byte(strings.Join(rows, "\n")+"\n"), 0o644)
}

func freeSpace(f FS, p string) (any, error) {
	switch x := f.(type) {
	case Local:
		var st syscall.Statfs_t
		if err := syscall.Statfs(p, &st); err != nil {
			return nil, err
		}
		return map[string]uint64{"libero": st.Bavail * uint64(st.Bsize), "totale": st.Blocks * uint64(st.Bsize)}, nil
	case *Remote:
		v, err := x.client.StatVFS(p)
		if err != nil {
			return nil, err
		}
		return map[string]uint64{"libero": v.FreeSpace(), "totale": v.TotalSpace()}, nil
	}
	return nil, errors.New("spazio libero non disponibile")
}
