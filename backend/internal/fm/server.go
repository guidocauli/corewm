// server.go — Guido Cauli <guido.cauli@gmail.com>
//
// Il motore parla a righe JSON su stdin/stdout:
//
//	→ {"id":7,"op":"list","place":"","path":"~","hidden":false}
//	← {"id":7,"ok":true,"data":{…}}            o  {"id":7,"ok":false,"error":"…"}
//	← {"event":"job","job":{…}}                  avanzamento dei lavori lunghi
//	← {"event":"found","id":9,"job":3,"entry":{…}}  risultati della ricerca
//	← {"event":"changed","place":"","path":"/tmp"}  ricaricare quella cartella
//
// "place" è "" per questa macchina o il nome di un host di Core:WM (SFTP).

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
	"strconv"
	"strings"
	"sync"
	"syscall"
	"time"
	"unicode/utf8"

	"corewm/internal/comp"
	"corewm/internal/i18n"
	"corewm/internal/segreti"
	"corewm/internal/ssh"
)

// Richiesta di QML.
type Request struct {
	ID         int          `json:"id"`
	Op         string       `json:"op"`
	Place      string       `json:"place"`
	Path       string       `json:"path"`
	Paths      []string     `json:"paths"`
	ShowHidden bool         `json:"hidden"`
	A          string       `json:"a"`
	ToPlace    string       `json:"to_place"`
	Folder     string       `json:"folder"`
	Name       string       `json:"name"`
	Text       string       `json:"text"`
	Mode       string       `json:"mode"`
	Recursive  bool         `json:"recursive"`
	InTerminal bool         `json:"in_terminal"`
	Trash      bool         `json:"trash"`
	Conflict   string       `json:"conflict"`
	Algorithm  string       `json:"algorithm"`
	Job        int          `json:"job"`
	Entry      string       `json:"entry"`
	Page       int          `json:"page"`
	Side       int          `json:"side"`
	Mount      *NetMount    `json:"mount"`
	Archive    *ArchiveSpec `json:"archive"`
	Extract    *ExtractSpec `json:"extract"`
	Pgp        *PgpEncrypt  `json:"pgp"`
	Action     *Azione      `json:"action"`
	Format     *FormatSpec  `json:"format"`
}

// Lavoro è un'operazione lunga (copia, spostamento, eliminazione, ricerca…).
type Job struct {
	ID          int    `json:"id"`
	Kind        string `json:"type"`
	Description string `json:"description"`
	State       string `json:"state"` // running, done, error, cancelled
	Error       string `json:"error,omitempty"`
	// Message: l'esito di un lavoro finito bene (es. chi ha firmato)
	Message string `json:"message,omitempty"`
	// Result: dove è finito il lavoro (archivio creato, cartella estratta)
	Result string `json:"result,omitempty"`
	// Output: l'uscita di un comando (azioni personalizzate), le ultime righe
	Output   string   `json:"output,omitempty"`
	Progress Progress `json:"progress"`
	cancel   context.CancelFunc
}

// Ambiente: ciò che il motore chiede a corewmctl.
type Environment struct {
	// SSH: "ssh … DEST" per un host di Core:WM.
	SSH func(host string) ([]string, error)
	// Terminale: apre il terminale configurato con un comando, in una cartella.
	Terminal func(title, dir string, argv ...string) error
	// Esegui: avvia un comando staccato, in una cartella.
	Run func(dir string, argv ...string) error
	// Apri: apre un file locale con l'app predefinita.
	Open func(p string) error
	// ApriCon: apre un file locale con un'app scelta (ID del .desktop).
	OpenWith func(app, p string) error
	// Host: elenco degli host di Core:WM (nome, gruppo, indirizzo, protocollo, url).
	Host func() []map[string]string
	// MountsFile: il file dei montaggi salvati (mounts.toml).
	MountsFile string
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
	lente     *codaLenta // miniature dai telefoni
}

func NewServer(envVal Environment, out io.Writer) *Server {
	s := &Server{envVal: envVal, out: out, remotes: map[string]*Remote{}, jobs: map[int]*Job{}}
	s.lente = &codaLenta{manda: func(id int, p, out string) {
		s.send(map[string]any{"event": "thumb", "id": id, "path": p, "thumb": out})
	}}
	return s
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
		s.send(map[string]any{"id": id, "ok": false, "error": message(err)})
		return
	}
	s.send(map[string]any{"id": id, "ok": true, "payload": payload})
}

// messaggio toglie il rumore degli errori di Go ("open /x: permission denied").
func message(err error) string {
	if errors.Is(err, ErrPassword) {
		return i18n.Msg("password required or wrong")
	}
	var pe *fs.PathError
	if errors.As(err, &pe) {
		switch {
		case errors.Is(pe.Err, fs.ErrPermission):
			return i18n.Sprintf("%s: permission denied", pe.Path)
		case errors.Is(pe.Err, fs.ErrNotExist):
			return i18n.Sprintf("%s: does not exist", pe.Path)
		case errors.Is(pe.Err, fs.ErrExist):
			return i18n.Sprintf("%s: already exists", pe.Path)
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
		return nil, i18n.Errorf("SSH not available")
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
	s.send(map[string]any{"event": "changed", "place": place, "path": dir})
}

// lavoro avvia un'operazione lunga in sottofondo.
func (s *Server) job(kind, description string, f func(ctx context.Context, l *Job, advance func(Progress)) error) int {
	ctx, cancel := context.WithCancel(context.Background())
	s.mu.Lock()
	s.following++
	l := &Job{ID: s.following, Kind: kind, Description: description, State: "running", cancel: cancel}
	s.jobs[l.ID] = l
	s.mu.Unlock()
	dispatch := func() {
		s.mu.Lock()
		copyOf := *l
		s.mu.Unlock()
		s.send(map[string]any{"event": "job", "job": copyOf})
	}
	dispatch()
	go func() {
		// un errore di programma in un lavoro non deve far cadere tutto il
		// motore (con lui le liste delle cartelle aperte): il lavoro finisce in errore
		var err error
		defer func() {
			if e := recover(); e != nil {
				s.mu.Lock()
				l.State, l.Error = "error", i18n.Sprintf("internal error: %v", e)
				delete(s.jobs, l.ID)
				s.mu.Unlock()
				cancel()
				dispatch()
			}
		}()
		err = f(ctx, l, func(a Progress) {
			s.mu.Lock()
			l.Progress = a
			s.mu.Unlock()
			dispatch()
		})
		s.mu.Lock()
		switch {
		case errors.Is(err, context.Canceled):
			l.State = "cancelled"
		case err != nil:
			l.State, l.Error = "error", message(err)
		default:
			l.State = "done"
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
			s.send(map[string]any{"ok": false, "error": i18n.Msg("invalid request")})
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
			s.reply(r.ID, nil, i18n.Errorf("internal error: %v", e))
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
		go thumbsCleanup.Do(cleanThumbs)
		return map[string]any{"program": "corewm-fm", "home": Local{}.Home(), "thumbs": ThumbsDir(), "cpus": thumbWorkers()}, nil
	case "thumbs":
		// miniature di immagini locali, in parallelo: un evento "thumb" per
		// ognuna appena è pronta, poi la risposta
		if r.Place != "" {
			return nil, i18n.Errorf("thumbnails only for local files")
		}
		if len(r.Paths) > 0 && Lento(r.Paths[0]) {
			s.lente.metti(r.ID, r.Paths, r.Side)
			return map[string]int{"count": len(r.Paths)}, nil
		}
		ctx, stop := context.WithTimeout(context.Background(), 10*time.Minute)
		defer stop()
		MakeThumbs(ctx, r.Paths, r.Side, func(p, out string) {
			s.send(map[string]any{"event": "thumb", "id": r.ID, "path": p, "thumb": out})
		})
		return map[string]int{"count": len(r.Paths)}, nil
	case "thumbs_stop":
		// si è usciti dalla cartella di un telefono
		s.lente.ferma(r.Path, false)
		return true, nil
	case "dnd_mods":
		// i tasti premuti al rilascio di un trascinamento: su Wayland Qt non
		// li dà alla destinazione, ION li annota (fuori da ION: nessuno)
		out := map[string]any{}
		if !comp.Active() || comp.Ask(map[string]any{"cmd": "dnd-mods"}, &out) != nil {
			return map[string]any{"none": true}, nil
		}
		return out, nil
	case "places":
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
		return map[string]any{"place": r.Place, "path": p, "entries": entries, "writable": writable}, nil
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
	case "size":
		f, err := s.fs(r.Place)
		if err != nil {
			return nil, err
		}
		ctx, stop := context.WithTimeout(context.Background(), 5*time.Minute)
		defer stop()
		file, folders, byte, err := Count(ctx, f, r.Paths)
		return map[string]any{"file": file, "folders": folders, "byte": byte}, err
	case "mkdir", "touch":
		f, err := s.fs(r.Place)
		if err != nil {
			return nil, err
		}
		dir := Clean(f, r.Folder)
		name := strings.TrimSpace(r.Name)
		if name == "" || strings.Contains(name, "/") || name == "." || name == ".." {
			return nil, i18n.Errorf("invalid name")
		}
		p := path.Join(dir, name)
		if _, err := f.Lstat(p); err == nil {
			return nil, i18n.Errorf("%s already exists", name)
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
		return map[string]string{"path": p}, err
	case "rename":
		f, err := s.fs(r.Place)
		if err != nil {
			return nil, err
		}
		from := Clean(f, r.Path)
		name := strings.TrimSpace(r.Name)
		if name == "" || strings.Contains(name, "/") || name == "." || name == ".." {
			return nil, i18n.Errorf("invalid name")
		}
		a := path.Join(path.Dir(from), name)
		if a == from {
			return map[string]string{"path": a}, nil
		}
		if _, err := f.Lstat(a); err == nil {
			return nil, i18n.Errorf("%s already exists", name)
		}
		if err := f.Rename(from, a); err != nil {
			return nil, err
		}
		s.changed(r.Place, path.Dir(from))
		return map[string]string{"path": a}, nil
	case "connect":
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
				name = i18n.Msg("link to") + " " + name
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
	case "conflicts":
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
	case "copy", "move":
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
		move := r.Op == "move"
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
		return map[string]int{"job": id}, nil
	case "delete":
		f, err := s.fs(r.Place)
		if err != nil {
			return nil, err
		}
		paths := make([]string, len(r.Paths))
		for i, p := range r.Paths {
			paths[i] = Clean(f, p)
		}
		trash := r.Trash && f.Local()
		descr := i18n.Sprintf(map[bool]string{true: "%d to the trash", false: "%d deleted"}[trash], len(paths))
		if len(paths) == 1 {
			descr = path.Base(paths[0])
		}
		id := s.job(map[bool]string{true: "trash", false: "delete"}[trash], descr, func(ctx context.Context, l *Job, advance func(Progress)) error {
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
		return map[string]int{"job": id}, nil
	case "restore":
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
	case "empty_trash":
		id := s.job("trash", i18n.Msg("empty the trash"), func(ctx context.Context, l *Job, advance func(Progress)) error {
			err := EmptyTrash(ctx)
			s.changed("", filepath.Join(TrashFolder(), "files"))
			return err
		})
		return map[string]int{"job": id}, nil
	case "cancel":
		s.mu.Lock()
		l := s.jobs[r.Job]
		s.mu.Unlock()
		if l != nil && l.cancel != nil {
			l.cancel()
		}
		return true, nil
	case "search":
		f, err := s.fs(r.Place)
		if err != nil {
			return nil, err
		}
		dir := Clean(f, r.Path)
		id := s.job("search", r.Text+" in "+prefix(r.Place)+dir, func(ctx context.Context, l *Job, advance func(Progress)) error {
			n := 0
			return Find(ctx, f, dir, r.Text, r.ShowHidden, func(v Entry) {
				n++
				if n <= 2000 {
					s.send(map[string]any{"event": "found", "id": r.ID, "job": l.ID, "entry": v})
				}
			})
		})
		return map[string]int{"job": id}, nil
	case "index_search":
		// ricerca per contenuto e tag nell'indice dei documenti, sotto la
		// cartella (solo in locale); voci come quelle della ricerca per nome
		if r.Place != "" {
			return []Entry{}, nil
		}
		return IndexSearch(r.Text, Clean(Local{}, r.Path))
	case "checksum":
		f, err := s.fs(r.Place)
		if err != nil {
			return nil, err
		}
		ctx, stop := context.WithTimeout(context.Background(), 30*time.Minute)
		defer stop()
		h, err := Checksum(ctx, f, Clean(f, r.Path), r.Algorithm)
		return map[string]string{"algorithm": r.Algorithm, "value": h}, err
	case "preview":
		return s.preview(r)
	case "open":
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
				return nil, i18n.Errorf("opening not available")
			}
			return map[string]string{"local": locale}, s.envVal.OpenWith(r.Name, locale)
		}
		if s.envVal.Open == nil {
			return nil, i18n.Errorf("opening not available")
		}
		return map[string]string{"local": locale}, s.envVal.Open(locale)
	case "run":
		// esegue un file locale: eseguibile (con il suo #!) o script .sh;
		// "terminal": nel terminale, che resta aperto con l'esito
		if r.Place != "" {
			return nil, i18n.Errorf("only local files can be run")
		}
		p := Clean(Local{}, r.Path)
		argv, err := RunArgs(p)
		if err != nil {
			return nil, err
		}
		dir := path.Dir(p)
		if r.InTerminal {
			if s.envVal.Terminal == nil {
				return nil, i18n.Errorf("terminal not available")
			}
			// a fine esecuzione: codice di uscita e attesa di Invio
			script := `"$@"; s=$?; printf '\n[%s: %d] ' "$0" "$s"; read -r _`
			cmd := append([]string{"sh", "-c", script, i18n.T("ui.fm_esegui_uscita")}, argv...)
			return true, s.envVal.Terminal(path.Base(p), dir, cmd...)
		}
		if s.envVal.Run == nil {
			return nil, i18n.Errorf("running not available")
		}
		return true, s.envVal.Run(dir, argv...)
	case "terminal":
		if s.envVal.Terminal == nil {
			return nil, i18n.Errorf("terminal not available")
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
		return map[string]string{"text": out}, err
	case "setacl":
		entry := strings.TrimSpace(r.Entry)
		if entry == "" || strings.ContainsAny(entry, " \n;|&$`") {
			return nil, i18n.Errorf("invalid ACL entry (e.g. u:mario:rwx)")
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
	case "bookmark":
		// aggiunge o toglie una cartella locale dai segnalibri GTK
		return true, bookmark(Clean(Local{}, r.Path), r.Text != "remove")
	case "free":
		f, err := s.fs(r.Place)
		if err != nil {
			return nil, err
		}
		return freeSpace(f, Clean(f, r.Path))
	case "mount":
		return s.mount(r.Place, r.Path)
	case "unmount":
		return true, unmount(r.Place)
	case "pgp_keys":
		return PgpKeys()
	case "pgp_import":
		n, err := PgpImport(Clean(Local{}, r.Path))
		return map[string]int{"imported": n}, err
	case "pgp_export":
		dir := Clean(Local{}, r.Folder)
		p, err := PgpExport(r.Name, dir)
		s.changed("", dir)
		return map[string]string{"path": p}, err
	case "pgp_generate":
		f, err := PgpGenerate(r.Name, r.Text)
		return map[string]string{"fingerprint": f}, err
	case "pgp_encrypt":
		if r.Place != "" {
			return nil, i18n.Errorf("archives only on this machine")
		}
		if r.Pgp == nil {
			return nil, i18n.Errorf("invalid request")
		}
		spec := *r.Pgp
		dir := Clean(Local{}, r.Folder)
		paths := make([]string, len(r.Paths))
		for i, p := range r.Paths {
			paths[i] = Clean(Local{}, p)
		}
		id := s.job("pgp", i18n.Msg("encrypt")+": "+path.Base(paths[0]), func(ctx context.Context, l *Job, advance func(Progress)) error {
			dest, err := PgpEncryptFiles(ctx, spec, paths, dir, advance)
			s.changed("", dir)
			if err == nil {
				s.mu.Lock()
				l.Message = path.Base(dest)
				s.mu.Unlock()
			}
			return err
		})
		return map[string]int{"job": id}, nil
	case "pgp_decrypt":
		if r.Place != "" {
			return nil, i18n.Errorf("archives only on this machine")
		}
		paths := make([]string, len(r.Paths))
		for i, p := range r.Paths {
			paths[i] = Clean(Local{}, p)
		}
		folder := ""
		if r.Folder != "" {
			folder = Clean(Local{}, r.Folder)
		}
		id := s.job("pgp", i18n.Msg("decrypt")+": "+path.Base(paths[0]), func(ctx context.Context, l *Job, advance func(Progress)) error {
			msgs := []string{}
			for _, p := range paths {
				res, err := PgpDecryptFile(ctx, p, folder, advance)
				s.changed("", filepath.Dir(p))
				if folder != "" {
					s.changed("", folder)
				}
				if err != nil {
					return err
				}
				switch {
				case res.GoodSig && res.Validated:
					msgs = append(msgs, fmt.Sprintf(i18n.Msg("signed by %s (verified key)"), res.Signer))
				case res.GoodSig:
					msgs = append(msgs, fmt.Sprintf(i18n.Msg("signed by %s (key not verified)"), res.Signer))
				case res.NoPubkey:
					msgs = append(msgs, i18n.Msg("signed with a key you do not have"))
				default:
					msgs = append(msgs, i18n.Msg("not signed"))
				}
			}
			s.mu.Lock()
			l.Message = strings.Join(msgs, "; ")
			s.mu.Unlock()
			return nil
		})
		return map[string]int{"job": id}, nil
	case "actions":
		return Azioni(i18n.Activate(), r.Recursive)
	case "action_save":
		if r.Action == nil {
			return nil, i18n.Errorf("invalid request")
		}
		return nil, SalvaAzione(*r.Action)
	case "action_remove":
		return nil, TogliAzione(r.Name)
	case "action_run":
		return s.eseguiAzione(r)
	case "archive_formats":
		return ArchiveFormats(), nil
	case "archive_list":
		if r.Place != "" {
			return nil, i18n.Errorf("archives only on this machine")
		}
		ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
		defer cancel()
		return ListArchive(ctx, Clean(Local{}, r.Path))
	case "archive_create":
		if r.Place != "" {
			return nil, i18n.Errorf("archives only on this machine")
		}
		if r.Archive == nil {
			return nil, i18n.Errorf("invalid request")
		}
		dir := Clean(Local{}, r.Folder)
		paths := make([]string, len(r.Paths))
		for i, p := range r.Paths {
			paths[i] = Clean(Local{}, p)
		}
		spec := *r.Archive
		descr := i18n.Msg("compress") + ": " + path.Base(paths[0])
		if len(paths) > 1 {
			descr = fmt.Sprintf("%s: %d → %s", i18n.Msg("compress"), len(paths), dir)
		}
		id := s.job("archive", descr, func(ctx context.Context, l *Job, advance func(Progress)) error {
			creati, err := CreateArchives(ctx, spec, paths, dir, advance)
			if len(creati) > 0 {
				s.mu.Lock()
				l.Result = creati[0]
				s.mu.Unlock()
			}
			s.changed("", dir)
			return err
		})
		return map[string]int{"job": id}, nil
	case "archive_extract":
		if r.Place != "" {
			return nil, i18n.Errorf("archives only on this machine")
		}
		spec := ExtractSpec{}
		if r.Extract != nil {
			spec = *r.Extract
		}
		if spec.Folder != "" {
			spec.Folder = Clean(Local{}, spec.Folder)
		}
		paths := make([]string, len(r.Paths))
		for i, p := range r.Paths {
			paths[i] = Clean(Local{}, p)
		}
		// la password si chiede prima di partire, se l'elenco dice che serve
		if spec.Password == "" {
			for _, p := range paths {
				// solo zip e 7z possono essere cifrati (un tar.xz si leggerebbe tutto)
				if k := ArchiveKind(path.Base(p)); k != "zip" && k != "7z" {
					continue
				}
				ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
				l, err := ListArchive(ctx, p)
				cancel()
				if err == nil && l.Encrypted {
					// Core:File chiede la password e riprova
					return map[string]bool{"password": true}, nil
				}
			}
		}
		// sostituire ciò che c'è già: prima un avviso, con i nomi
		if spec.Overwrite == "replace" && !spec.Confirmed {
			nomi := []string{}
			for _, p := range paths {
				sp := spec
				if sp.Folder == "" {
					sp.Folder = filepath.Dir(p)
				}
				ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
				l, err := Sostituite(ctx, p, sp)
				cancel()
				if err != nil {
					return nil, err
				}
				nomi = append(nomi, l...)
			}
			if len(nomi) > 0 {
				return map[string]any{"confirm_replace": true, "names": nomi}, nil
			}
		}
		descr := i18n.Msg("extract") + ": " + path.Base(paths[0])
		if len(paths) > 1 {
			descr = fmt.Sprintf("%s: %d", i18n.Msg("extract"), len(paths))
		}
		id := s.job("extract", descr, func(ctx context.Context, l *Job, advance func(Progress)) error {
			for _, p := range paths {
				sp := spec
				if sp.Folder == "" {
					sp.Folder = filepath.Dir(p)
				}
				dest, err := ExtractArchive(ctx, p, sp, advance)
				if err == nil {
					s.mu.Lock()
					l.Result = dest
					s.mu.Unlock()
				}
				s.changed("", filepath.Dir(dest))
				s.changed("", dest)
				if err != nil {
					return err
				}
			}
			return nil
		})
		return map[string]int{"job": id}, nil
	case "ssh_keys":
		// le chiavi di ~/.ssh per i montaggi SFTP (protette, nell'agente)
		return ssh.Keys()
	case "mount_save":
		return s.saveMount(r.Name, r.Mount, r.Text)
	case "iscsi_targets", "iscsi_volumes":
		// da root: la password (CHAP) passa su stdin
		if r.Mount == nil {
			return nil, i18n.Errorf("mount data missing")
		}
		var out json.RawMessage
		err := ComeRoot(map[string]string{"iscsi_targets": "iscsi-targets", "iscsi_volumes": "iscsi-volumes"}[r.Op], RichiestaRoot{Mount: *r.Mount, Password: r.Text}, &out)
		return out, err
	case "mount_remove":
		return s.removeMount(r.Name, r.Text == "keep")
	case "mount_open":
		m, err := s.findMount(r.Name)
		if err != nil {
			return nil, err
		}
		pw := r.Text
		if pw == "" && m.SavePassword && !m.Sistema() {
			if pw, err = segreti.Leggi(m.Name, true); err != nil {
				return nil, err
			}
		}
		p, err := m.DoMount(pw)
		if err != nil {
			return nil, err
		}
		if st, err := os.Stat(p); err != nil || !st.IsDir() {
			return nil, i18n.Errorf("%s is not reachable", p)
		}
		return map[string]string{"path": p}, nil
	case "mount_close":
		m, err := s.findMount(r.Name)
		if err != nil {
			return nil, err
		}
		// la cartella locale prima di smontare: i pannelli lì dentro se ne vanno
		point := MountPoint(m.Name)
		if m.Sistema() {
			point = m.Punto()
		} else if m.gvfs() {
			point, _ = localPath(m.URI())
		}
		s.lente.ferma(point, true)
		if err := m.DoUnmount(); err != nil {
			return nil, ConChiLoUsa(point, err)
		}
		if m.Temporary {
			_, _ = s.removeMount(m.Name, false)
		}
		return map[string]string{"path": point}, nil
	case "disks":
		return Disks()
	case "mount_device":
		defer forgetRemovables()
		point, err := MountDevice(r.Path)
		return map[string]string{"path": point}, err
	case "unmount_device":
		defer forgetRemovables()
		return true, UnmountDevice(r.Path)
	case "eject":
		defer forgetRemovables()
		p, err := Disks()
		if err != nil {
			return nil, err
		}
		return true, EjectDisk(p, r.Path)
	case "format_types":
		return map[string]any{"types": FormatTypes(), "family": distroFamily()}, nil
	case "format_device":
		defer forgetRemovables()
		if r.Format == nil {
			return nil, i18n.Errorf("invalid request")
		}
		p, err := Disks()
		if err != nil {
			return nil, err
		}
		return true, FormatDevice(p, r.Path, *r.Format)
	case "lvm_activate":
		return true, ActivateVG(r.Name, true)
	case "lvm_deactivate":
		if r.Name == "" {
			return nil, i18n.Errorf("invalid volume group: %s", r.Name)
		}
		p, err := Disks()
		if err != nil {
			return nil, err
		}
		for _, g := range p.Groups {
			if g.Name == r.Name {
				if err := closeGroup(g); err != nil {
					return nil, err
				}
			}
		}
		return true, nil
	}
	return nil, i18n.Errorf("unknown operation: %s", r.Op)
}

// humanSize: 1.5 MB, 320 KB…
func humanSize(n int64) string {
	u := []string{"B", "KB", "MB", "GB", "TB"}
	x, i := float64(n), 0
	for x >= 1024 && i < len(u)-1 {
		x /= 1024
		i++
	}
	if i == 0 {
		return fmt.Sprintf("%d B", n)
	}
	return fmt.Sprintf("%.1f %s", x, u[i])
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
			msg = i18n.Sprintf("%s is not installed (package acl)", name)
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
		return "", i18n.Errorf("is a folder")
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
		return map[string]any{"type": "folder"}, nil
	}
	t, _ := Kind(path.Base(p), false, false, i.Mode())
	if f.Local() && Lento(p) && (strings.HasPrefix(t, "image/") || t == "application/pdf" || ArchiveKind(path.Base(p)) != "") {
		// delle foto si legge la miniatura che hanno dentro; il resto andrebbe
		// letto intero, e via Bluetooth ci vuole troppo
		if t == "image/jpeg" {
			if m, err := MakeThumb(p, 256); err == nil {
				return map[string]any{"type": "image", "local": m}, nil
			}
		}
		return map[string]any{"type": "text", "text": i18n.Msg("No preview over Bluetooth: open the file or copy it to the computer."), "mime": t}, nil
	}
	if strings.HasPrefix(t, "image/") && i.Size() < 40<<20 {
		locale := p
		if !f.Local() {
			if locale, err = s.download(f, r.Place, p); err != nil {
				return nil, err
			}
		}
		return map[string]any{"type": "image", "local": locale}, nil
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
	// archivi su questa macchina: il contenuto
	if f.Local() && ArchiveKind(path.Base(p)) != "" {
		ctx, cancel := context.WithTimeout(context.Background(), 10*time.Second)
		l, err := ListArchive(ctx, p)
		cancel()
		if err == nil {
			var sb strings.Builder
			fmt.Fprintf(&sb, i18n.Msg("%d entries, %s")+"\n", l.Count, humanSize(l.Size))
			if l.Encrypted {
				sb.WriteString(i18n.Msg("encrypted archive") + "\n")
			}
			sb.WriteString("\n")
			for _, e := range l.Entries {
				if e.Dir {
					sb.WriteString(e.Name + "/\n")
				} else {
					fmt.Fprintf(&sb, "%-60s %10s\n", e.Name, humanSize(e.Size))
				}
			}
			return map[string]any{"type": "text", "text": sb.String(), "truncated": l.Count > len(l.Entries)}, nil
		}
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
		return map[string]any{"type": "binary", "text": sb.String(), "mime": t}, nil
	}
	return map[string]any{"type": "text", "text": string(b), "truncated": i.Size() > int64(len(b)), "mime": t}, nil
}

// --------------------------------------------------------------- luoghi

func (s *Server) places() map[string]any {
	h := Local{}.Home()
	places := []map[string]string{{"name": "home", "path": h, "icon": "user-home"}}
	for _, d := range []struct{ key, icon string }{{"DESKTOP", "user-desktop"}, {"DOCUMENTS", "folder-documents"}, {"DOWNLOAD", "folder-download"},
		{"PICTURES", "folder-pictures"}, {"MUSIC", "folder-music"}, {"VIDEOS", "folder-videos"}} {
		if o, err := exec.Command("xdg-user-dir", d.key).Output(); err == nil {
			p := strings.TrimSpace(string(o))
			if p != "" && p != h {
				if st, err := os.Stat(p); err == nil && st.IsDir() {
					places = append(places, map[string]string{"name": filepath.Base(p), "path": p, "icon": d.icon})
				}
			}
		}
	}
	places = append(places, map[string]string{"name": "/", "path": "/", "icon": "drive-harddisk"})
	places = append(places, map[string]string{"name": "trash", "path": filepath.Join(TrashFolder(), "files"), "icon": "user-trash"})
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
				bookmarkList = append(bookmarkList, map[string]string{"name": name, "path": p, "icon": "folder"})
			}
		}
	}
	// volumi montati: /run/media/UTENTE, /media, /mnt e sshfs di Core:WM
	// file system dei dischi rimovibili, montati o no (vanno tra i
	// dispositivi: fuori dai volumi)
	removables := Removables()
	fromRemovable := map[string]bool{}
	for _, x := range removables {
		if x.Mount != "" {
			fromRemovable[x.Mount] = true
		}
	}
	all, _ := s.allMounts()
	systemPoints := map[string]bool{}
	for _, m := range all {
		if m.m.Sistema() {
			systemPoints[m.m.Punto()] = true
		}
	}
	volumes := []map[string]string{}
	if b, err := os.ReadFile("/proc/self/mounts"); err == nil {
		for _, r := range strings.Split(string(b), "\n") {
			c := strings.Fields(r)
			if len(c) < 3 {
				continue
			}
			point := decode(strings.ReplaceAll(c[1], `\040`, " "))
			// i montaggi salvati stanno nel gruppo degli host
			if c[2] == "autofs" || strings.Contains(point, "/corewm/mounts/") || fromRemovable[point] || systemPoints[point] {
				continue
			}
			network := networkFS(c[2])
			if network || strings.HasPrefix(point, "/run/media/") || strings.HasPrefix(point, "/media/") || strings.HasPrefix(point, "/mnt/") || strings.Contains(point, "/corewm/sshfs/") {
				icon := "drive-removable-media"
				if network {
					icon = "folder-remote"
				}
				volumes = append(volumes, map[string]string{"name": filepath.Base(point), "path": point, "icon": icon, "type": c[2]})
			}
		}
	}
	// host di Core:WM via SFTP; gli host FTP vanno con i montaggi (GVfs)
	host := []map[string]string{}
	if s.envVal.Host != nil {
		for _, h := range s.envVal.Host() {
			if h["protocol"] == "sftp" {
				host = append(host, h)
			}
		}
	}
	mounts := []map[string]any{}
	var connessi map[string]bool
	var roots []string
	for _, m := range all {
		if m.m.gvfs() {
			roots = gvfsMounts()
			break
		}
	}
	for _, m := range all {
		on, punto := m.m.Mounted(roots)
		v := m.m.Mappa()
		if m.m.Type == "phone" {
			if connessi == nil {
				connessi = telefoniConnessi()
			}
			v["connected"] = connessi[m.m.Address]
			if on {
				v["at"] = punto
			}
		}
		v["uri"], v["mounted"], v["saved"] = m.m.URI(), on, m.saved
		if m.m.gvfs() {
			if p := puntiGVfs.leggi(m.m.URI(), on); p != "" {
				v["at"] = p // per mostrare il nome del volume al posto del percorso di GVfs
			}
		}
		mounts = append(mounts, v)
	}
	s.mu.Lock()
	linked := []string{}
	for n := range s.remotes {
		linked = append(linked, n)
	}
	s.mu.Unlock()
	return map[string]any{"places": places, "bookmarks": bookmarkList, "volumes": volumes, "removables": removables, "host": host, "mounts": mounts, "connected": linked,
		"trash": filepath.Join(TrashFolder(), "files")}
}

// networkFS: file system di rete o FUSE (non quelli di servizio).
func networkFS(t string) bool {
	switch t {
	case "nfs", "nfs4", "cifs", "smb3", "smbfs", "ceph", "glusterfs", "9p", "davfs":
		return true
	case "fuse.gvfsd-fuse", "fuse.portal", "fuse.xdg-document-portal", "fuse.lxcfs", "fuse.gocryptfs", "fuse.appimagefuse", "fuse.snapfuse":
		return false
	}
	return strings.HasPrefix(t, "fuse.")
}

// ------------------------------------------------------- montaggi salvati

type knownMount struct {
	m     NetMount
	saved bool // false: un host FTP di Core:WM o un telefono abbinato
}

// allMounts: i montaggi salvati e gli host FTP di Core:WM (stesso nome: vince il salvato).
func (s *Server) allMounts() ([]knownMount, error) {
	saved, err := LoadMounts(s.envVal.MountsFile)
	l := []knownMount{}
	names := map[string]bool{}
	for _, m := range saved {
		l = append(l, knownMount{m: m, saved: true})
		names[m.Name] = true
	}
	if s.envVal.Host != nil {
		for _, h := range s.envVal.Host() {
			if h["protocol"] != "ftp" || names[h["name"]] {
				continue
			}
			u, e := url.Parse(h["url"])
			if e != nil || u.Hostname() == "" {
				continue
			}
			m := NetMount{Name: h["name"], Type: "ftp", Address: u.Hostname(), Path: u.Path}
			if p, e := strconv.Atoi(u.Port()); e == nil {
				m.Port = p
			}
			if u.User != nil {
				m.User = u.User.Username()
			}
			l = append(l, knownMount{m: m})
		}
	}
	for _, m := range telefoniNuovi(saved) {
		l = append(l, knownMount{m: m})
	}
	return l, err
}

func (s *Server) findMount(name string) (NetMount, error) {
	l, err := s.allMounts()
	if err != nil {
		return NetMount{}, err
	}
	for _, m := range l {
		if m.m.Name == name {
			return m.m, nil
		}
	}
	return NetMount{}, i18n.Errorf("unknown mount: %s", name)
}

// saveMount aggiunge o sostituisce (old: il nome di prima, "" per uno nuovo).
func (s *Server) saveMount(old string, m *NetMount, password string) (any, error) {
	if m == nil {
		return nil, i18n.Errorf("mount data missing")
	}
	if err := m.Validate(); err != nil {
		return nil, err
	}
	l, err := LoadMounts(s.envVal.MountsFile)
	if err != nil {
		return nil, err
	}
	out := []NetMount{}
	var prima *NetMount
	for _, x := range l {
		if x.Name == old {
			prima = &x
			// cambiando nome o tipo, il vecchio montaggio si stacca
			if (x.Name != m.Name || x.Type != m.Type || x.Sistema() != m.Sistema()) && !x.Sistema() {
				if on, _ := x.Mounted(gvfsMounts()); on {
					_ = x.DoUnmount()
				}
			}
			continue
		}
		if x.Name == m.Name {
			return nil, i18n.Errorf("a mount named %s already exists", m.Name)
		}
		out = append(out, x)
	}
	out = append(out, *m)
	if err := cambiaSistema(prima, m, password); err != nil {
		return nil, err
	}
	// la password nel portachiavi, mai nel file
	if m.SavePassword && !m.Sistema() {
		if password != "" {
			if err := segreti.Metti(m.Name, password); err != nil {
				return nil, err
			}
		} else if prima != nil && prima.SavePassword && prima.Name != m.Name {
			if pw, err := segreti.Leggi(prima.Name, true); err == nil && pw != "" {
				_ = segreti.Metti(m.Name, pw)
			}
		}
	}
	if prima != nil && prima.SavePassword && (!m.SavePassword || m.Sistema() || prima.Name != m.Name) {
		_ = segreti.Togli(prima.Name)
	}
	if err := SaveMounts(s.envVal.MountsFile, out); err != nil {
		return nil, err
	}
	if m.Type == "phone" && m.Auto == "login" {
		AvviaSorveglianza()
	}
	return m, nil
}

// removeMount toglie un montaggio salvato; resta: senza smontarlo.
func (s *Server) removeMount(name string, resta bool) (any, error) {
	l, err := LoadMounts(s.envVal.MountsFile)
	if err != nil {
		return nil, err
	}
	out := []NetMount{}
	found := false
	for _, x := range l {
		if x.Name == name {
			found = true
			if x.SavePassword {
				_ = segreti.Togli(x.Name)
			}
			if x.Sistema() {
				if err := cambiaSistema(&x, nil, ""); err != nil {
					return nil, err
				}
				continue
			}
			if on, _ := x.Mounted(gvfsMounts()); on && !resta {
				if err := x.DoUnmount(); err != nil {
					return nil, err
				}
			}
			continue
		}
		out = append(out, x)
	}
	if !found {
		return nil, i18n.Errorf("unknown mount: %s", name)
	}
	return true, SaveMounts(s.envVal.MountsFile, out)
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
		return nil, i18n.Errorf("sshfs requires a host")
	}
	if _, err := exec.LookPath("sshfs"); err != nil {
		return nil, i18n.Errorf("sshfs is not installed (package sshfs)")
	}
	argv, err := s.envVal.SSH(host)
	if err != nil {
		return nil, err
	}
	point := sshfsPoint(host)
	if mounted(point) {
		return map[string]string{"path": point}, nil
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
	return map[string]string{"path": point}, nil
}

func mounted(p string) bool {
	b, err := os.ReadFile("/proc/self/mounts")
	if err != nil {
		return false
	}
	for _, r := range strings.Split(string(b), "\n") {
		if c := strings.Fields(r); len(c) > 2 && c[2] != "autofs" && decode(strings.ReplaceAll(c[1], `\040`, " ")) == p {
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
	return i18n.Errorf("fusermount not found")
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
		return map[string]uint64{"free": st.Bavail * uint64(st.Bsize), "total": st.Blocks * uint64(st.Bsize)}, nil
	case *Remote:
		v, err := x.client.StatVFS(p)
		if err != nil {
			return nil, err
		}
		return map[string]uint64{"free": v.FreeSpace(), "total": v.TotalSpace()}, nil
	}
	return nil, i18n.Errorf("free space not available")
}

// eseguiAzione: un'azione personalizzata sui file scelti (solo su questa
// macchina). Con root la password di sudo arriva in r.Text: se manca o è
// sbagliata si risponde {"password": true} e Core:File la chiede.
func (s *Server) eseguiAzione(r Request) (any, error) {
	if r.Place != "" {
		return nil, i18n.Errorf("actions only on this machine")
	}
	l, err := Azioni(i18n.Activate(), false)
	if err != nil {
		return nil, err
	}
	var a *Azione
	for i := range l {
		if l[i].ID == r.Name {
			a = &l[i]
		}
	}
	if a == nil {
		return nil, i18n.Errorf("action not found: %s", r.Name)
	}
	paths := make([]string, len(r.Paths))
	nomi := make([]string, len(r.Paths))
	cartelle := make([]bool, len(r.Paths))
	mime := make([]string, len(r.Paths))
	for i, p := range r.Paths {
		paths[i] = Clean(Local{}, p)
		nomi[i] = filepath.Base(paths[i])
		if st, err := os.Stat(paths[i]); err == nil {
			cartelle[i] = st.IsDir()
		}
		mime[i] = mimeDi(paths[i])
	}
	if !a.Vale(nomi, mime, cartelle) {
		return nil, i18n.Errorf("the action does not apply to these files")
	}
	dir := Clean(Local{}, r.Folder)
	if r.Folder == "" && len(paths) > 0 {
		dir = filepath.Dir(paths[0])
	}
	password := r.Text
	// già root: niente sudo né password
	if a.Root && os.Geteuid() != 0 {
		ctx, cancel := context.WithTimeout(context.Background(), 30*time.Second)
		serve, err := ControllaSudo(ctx, password)
		cancel()
		if errors.Is(err, ErrSudo) {
			return map[string]bool{"password": true, "wrong": true}, nil
		}
		if err != nil {
			return nil, err
		}
		if serve && password == "" {
			return map[string]bool{"password": true}, nil
		}
	}
	descr := a.Nome + ": " + nomi[0]
	if len(nomi) > 1 {
		descr = fmt.Sprintf("%s: %d", a.Nome, len(nomi))
	}
	azione := *a
	id := s.job("action", descr, func(ctx context.Context, l *Job, advance func(Progress)) error {
		var ultimo time.Time
		scrivi := func(t string) {
			s.mu.Lock()
			o := l.Output + t
			if len(o) > 64*1024 {
				o = o[len(o)-64*1024:]
				if i := strings.IndexByte(o, '\n'); i >= 0 {
					o = o[i+1:]
				}
			}
			l.Output = o
			pr := l.Progress
			s.mu.Unlock()
			// al più cinque aggiornamenti al secondo
			if time.Since(ultimo) > 200*time.Millisecond {
				ultimo = time.Now()
				advance(pr)
			}
		}
		err := EseguiAzione(ctx, azione, paths, dir, password, scrivi)
		s.changed("", dir)
		return err
	})
	return map[string]int{"job": id}, nil
}

func mimeDi(p string) string {
	st, err := os.Stat(p)
	if err != nil {
		return ""
	}
	m, _ := Kind(filepath.Base(p), st.IsDir(), st.Mode().Perm()&0o111 != 0, st.Mode())
	return m
}
