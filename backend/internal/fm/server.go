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
type Richiesta struct {
	ID        int      `json:"id"`
	Op        string   `json:"op"`
	Luogo     string   `json:"luogo"`
	Percorso  string   `json:"percorso"`
	Percorsi  []string `json:"percorsi"`
	Nascosti  bool     `json:"nascosti"`
	A         string   `json:"a"`
	ALuogo    string   `json:"a_luogo"`
	Cartella  string   `json:"cartella"`
	Nome      string   `json:"nome"`
	Testo     string   `json:"testo"`
	Modo      string   `json:"modo"`
	Ricorsivo bool     `json:"ricorsivo"`
	Cestino   bool     `json:"cestino"`
	Conflitto string   `json:"conflitto"`
	Algoritmo string   `json:"algoritmo"`
	Lavoro    int      `json:"lavoro"`
	Voce      string   `json:"voce"`
	Pagina    int      `json:"pagina"`
}

// Lavoro è un'operazione lunga (copia, spostamento, eliminazione, ricerca…).
type Lavoro struct {
	ID          int         `json:"id"`
	Tipo        string      `json:"tipo"`
	Descrizione string      `json:"descrizione"`
	Stato       string      `json:"stato"` // corso, fatto, errore, annullato
	Errore      string      `json:"errore,omitempty"`
	Avanzamento Avanzamento `json:"avanzamento"`
	annulla     context.CancelFunc
}

// Ambiente: ciò che il motore chiede a corewmctl.
type Ambiente struct {
	// SSH: "ssh … DEST" per un host di Core:WM.
	SSH func(host string) ([]string, error)
	// Terminale: apre il terminale configurato con un comando, in una cartella.
	Terminale func(titolo, dir string, argv ...string) error
	// Apri: apre un file locale con l'app predefinita.
	Apri func(p string) error
	// ApriCon: apre un file locale con un'app scelta (ID del .desktop).
	ApriCon func(app, p string) error
	// Host: elenco degli host di Core:WM (nome, gruppo, indirizzo).
	Host func() []map[string]string
}

// Server è il motore.
type Server struct {
	amb      Ambiente
	out      io.Writer
	scrivi   sync.Mutex
	mu       sync.Mutex
	remoti   map[string]*Remoto
	lavori   map[int]*Lavoro
	prossimo int
}

func NuovoServer(amb Ambiente, out io.Writer) *Server {
	return &Server{amb: amb, out: out, remoti: map[string]*Remoto{}, lavori: map[int]*Lavoro{}}
}

func (s *Server) invia(v any) {
	b, err := json.Marshal(v)
	if err != nil {
		return
	}
	s.scrivi.Lock()
	s.out.Write(append(b, '\n'))
	s.scrivi.Unlock()
}

func (s *Server) rispondi(id int, dati any, err error) {
	if err != nil {
		s.invia(map[string]any{"id": id, "ok": false, "errore": messaggio(err)})
		return
	}
	s.invia(map[string]any{"id": id, "ok": true, "dati": dati})
}

// messaggio toglie il rumore degli errori di Go ("open /x: permission denied").
func messaggio(err error) string {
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
func (s *Server) Chiudi() {
	s.mu.Lock()
	defer s.mu.Unlock()
	for _, l := range s.lavori {
		if l.annulla != nil {
			l.annulla()
		}
	}
	for _, r := range s.remoti {
		r.Chiudi()
	}
}

// fs dà il file system di un luogo, collegandosi se serve.
func (s *Server) fs(luogo string) (FS, error) {
	if luogo == "" {
		return Locale{}, nil
	}
	s.mu.Lock()
	r := s.remoti[luogo]
	s.mu.Unlock()
	if r != nil {
		return r, nil
	}
	if s.amb.SSH == nil {
		return nil, errors.New("SSH non disponibile")
	}
	argv, err := s.amb.SSH(luogo)
	if err != nil {
		return nil, err
	}
	r, err = ApriRemoto(luogo, argv)
	if err != nil {
		return nil, err
	}
	s.mu.Lock()
	if vecchio := s.remoti[luogo]; vecchio != nil {
		s.mu.Unlock()
		r.Chiudi()
		return vecchio, nil
	}
	s.remoti[luogo] = r
	s.mu.Unlock()
	return r, nil
}

// caduto: la connessione a un host non risponde più; la prossima richiesta
// si ricollega.
func (s *Server) caduto(luogo string, err error) {
	if luogo == "" || err == nil {
		return
	}
	if errors.Is(err, io.EOF) || strings.Contains(err.Error(), "connection lost") || strings.Contains(err.Error(), "broken pipe") {
		s.mu.Lock()
		if r := s.remoti[luogo]; r != nil {
			r.Chiudi()
			delete(s.remoti, luogo)
		}
		s.mu.Unlock()
	}
}

func (s *Server) cambiato(luogo, dir string) {
	s.invia(map[string]any{"evento": "cambiato", "luogo": luogo, "percorso": dir})
}

// lavoro avvia un'operazione lunga in sottofondo.
func (s *Server) lavoro(tipo, descrizione string, f func(ctx context.Context, l *Lavoro, avanza func(Avanzamento)) error) int {
	ctx, annulla := context.WithCancel(context.Background())
	s.mu.Lock()
	s.prossimo++
	l := &Lavoro{ID: s.prossimo, Tipo: tipo, Descrizione: descrizione, Stato: "corso", annulla: annulla}
	s.lavori[l.ID] = l
	s.mu.Unlock()
	manda := func() {
		s.mu.Lock()
		copia := *l
		s.mu.Unlock()
		s.invia(map[string]any{"evento": "lavoro", "lavoro": copia})
	}
	manda()
	go func() {
		err := f(ctx, l, func(a Avanzamento) {
			s.mu.Lock()
			l.Avanzamento = a
			s.mu.Unlock()
			manda()
		})
		s.mu.Lock()
		switch {
		case errors.Is(err, context.Canceled):
			l.Stato = "annullato"
		case err != nil:
			l.Stato, l.Errore = "errore", messaggio(err)
		default:
			l.Stato = "fatto"
		}
		delete(s.lavori, l.ID)
		s.mu.Unlock()
		annulla()
		manda()
	}()
	return l.ID
}

// Servi legge le richieste finché stdin non si chiude.
func (s *Server) Servi(in io.Reader) {
	sc := bufio.NewScanner(in)
	sc.Buffer(make([]byte, 64*1024), 16*1024*1024)
	var attese sync.WaitGroup
	for sc.Scan() {
		var r Richiesta
		if err := json.Unmarshal(sc.Bytes(), &r); err != nil {
			s.invia(map[string]any{"ok": false, "errore": "richiesta non valida"})
			continue
		}
		// senza bloccare le altre richieste (un host lento)
		attese.Add(1)
		go func() {
			defer attese.Done()
			s.gestisci(r)
		}()
	}
	attese.Wait()
	s.Chiudi()
}

func (s *Server) gestisci(r Richiesta) {
	defer func() {
		if e := recover(); e != nil {
			s.rispondi(r.ID, nil, fmt.Errorf("errore interno: %v", e))
		}
	}()
	dati, err := s.op(r)
	if err != nil {
		s.caduto(r.Luogo, err)
	}
	s.rispondi(r.ID, dati, err)
}

func (s *Server) op(r Richiesta) (any, error) {
	switch r.Op {
	case "ciao":
		return map[string]any{"programma": "corewm-fm", "home": Locale{}.Home()}, nil
	case "luoghi":
		return s.luoghi(), nil
	case "list":
		f, err := s.fs(r.Luogo)
		if err != nil {
			return nil, err
		}
		p := Pulisci(f, r.Percorso)
		voci, err := Elenco(f, p, r.Nascosti)
		if err != nil {
			return nil, err
		}
		scrivibile := true
		if f.Locale() {
			scrivibile = accessibile(p)
		}
		return map[string]any{"luogo": r.Luogo, "percorso": p, "voci": voci, "scrivibile": scrivibile}, nil
	case "stat":
		f, err := s.fs(r.Luogo)
		if err != nil {
			return nil, err
		}
		out := []Voce{}
		for _, p := range r.Percorsi {
			p = Pulisci(f, p)
			i, err := f.Lstat(p)
			if err != nil {
				return nil, err
			}
			out = append(out, Descrivi(f, path.Dir(p), i))
		}
		return out, nil
	case "dimensione":
		f, err := s.fs(r.Luogo)
		if err != nil {
			return nil, err
		}
		ctx, ferma := context.WithTimeout(context.Background(), 5*time.Minute)
		defer ferma()
		file, cartelle, byte, err := Conteggio(ctx, f, r.Percorsi)
		return map[string]any{"file": file, "cartelle": cartelle, "byte": byte}, err
	case "mkdir", "touch":
		f, err := s.fs(r.Luogo)
		if err != nil {
			return nil, err
		}
		dir := Pulisci(f, r.Cartella)
		nome := strings.TrimSpace(r.Nome)
		if nome == "" || strings.Contains(nome, "/") || nome == "." || nome == ".." {
			return nil, errors.New("nome non valido")
		}
		p := path.Join(dir, nome)
		if _, err := f.Lstat(p); err == nil {
			return nil, fmt.Errorf("%s esiste già", nome)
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
			s.cambiato(r.Luogo, dir)
		}
		return map[string]string{"percorso": p}, err
	case "rinomina":
		f, err := s.fs(r.Luogo)
		if err != nil {
			return nil, err
		}
		da := Pulisci(f, r.Percorso)
		nome := strings.TrimSpace(r.Nome)
		if nome == "" || strings.Contains(nome, "/") || nome == "." || nome == ".." {
			return nil, errors.New("nome non valido")
		}
		a := path.Join(path.Dir(da), nome)
		if a == da {
			return map[string]string{"percorso": a}, nil
		}
		if _, err := f.Lstat(a); err == nil {
			return nil, fmt.Errorf("%s esiste già", nome)
		}
		if err := f.Rename(da, a); err != nil {
			return nil, err
		}
		s.cambiato(r.Luogo, path.Dir(da))
		return map[string]string{"percorso": a}, nil
	case "collega":
		// collegamento simbolico a ogni percorso nella cartella (stesso luogo)
		f, err := s.fs(r.Luogo)
		if err != nil {
			return nil, err
		}
		dir := Pulisci(f, r.Cartella)
		creati := []string{}
		for _, p := range r.Percorsi {
			p = Pulisci(f, p)
			nome := path.Base(p)
			if path.Dir(p) == dir {
				nome = "collegamento a " + nome
			}
			dest := path.Join(dir, NomeLibero(f, dir, nome))
			if err := f.Symlink(p, dest); err != nil {
				return creati, err
			}
			creati = append(creati, dest)
		}
		s.cambiato(r.Luogo, dir)
		return creati, nil
	case "chmod":
		f, err := s.fs(r.Luogo)
		if err != nil {
			return nil, err
		}
		m, err := Modo(r.Modo)
		if err != nil {
			return nil, err
		}
		for _, p := range r.Percorsi {
			p = Pulisci(f, p)
			if err := chmod(f, p, m, r.Ricorsivo); err != nil {
				return nil, err
			}
			s.cambiato(r.Luogo, path.Dir(p))
		}
		return true, nil
	case "conflitti":
		// nomi già presenti nella destinazione (prima di copiare o spostare)
		a, err := s.fs(r.ALuogo)
		if err != nil {
			return nil, err
		}
		dir := Pulisci(a, r.Cartella)
		l := []string{}
		for _, p := range r.Percorsi {
			nome := path.Base(path.Clean(p))
			if r.ALuogo == r.Luogo && path.Dir(path.Clean(p)) == dir {
				continue // stessa cartella: copia con un nome nuovo
			}
			if _, err := a.Lstat(path.Join(dir, nome)); err == nil {
				l = append(l, nome)
			}
		}
		return l, nil
	case "copia", "sposta":
		da, err := s.fs(r.Luogo)
		if err != nil {
			return nil, err
		}
		a, err := s.fs(r.ALuogo)
		if err != nil {
			return nil, err
		}
		dir := Pulisci(a, r.Cartella)
		percorsi := make([]string, len(r.Percorsi))
		for i, p := range r.Percorsi {
			percorsi[i] = Pulisci(da, p)
		}
		sposta := r.Op == "sposta"
		descr := fmt.Sprintf("%d → %s%s", len(percorsi), prefisso(r.ALuogo), dir)
		if len(percorsi) == 1 {
			descr = path.Base(percorsi[0]) + " → " + prefisso(r.ALuogo) + dir
		}
		id := s.lavoro(r.Op, descr, func(ctx context.Context, l *Lavoro, avanza func(Avanzamento)) error {
			t := &Trasferimento{Da: da, A: a, Percorsi: percorsi, Cartella: dir, Sposta: sposta, Conflitto: r.Conflitto, Avanza: avanza}
			_, err := t.Esegui(ctx)
			s.cambiato(r.ALuogo, dir)
			if sposta {
				for _, p := range percorsi {
					s.cambiato(r.Luogo, path.Dir(p))
				}
			}
			return err
		})
		return map[string]int{"lavoro": id}, nil
	case "elimina":
		f, err := s.fs(r.Luogo)
		if err != nil {
			return nil, err
		}
		percorsi := make([]string, len(r.Percorsi))
		for i, p := range r.Percorsi {
			percorsi[i] = Pulisci(f, p)
		}
		cestino := r.Cestino && f.Locale()
		descr := fmt.Sprintf("%d %s", len(percorsi), map[bool]string{true: "nel cestino", false: "eliminati"}[cestino])
		if len(percorsi) == 1 {
			descr = path.Base(percorsi[0])
		}
		id := s.lavoro(map[bool]string{true: "cestino", false: "elimina"}[cestino], descr, func(ctx context.Context, l *Lavoro, avanza func(Avanzamento)) error {
			a := Avanzamento{Totale: len(percorsi)}
			defer func() {
				for _, p := range percorsi {
					s.cambiato(r.Luogo, path.Dir(p))
				}
			}()
			for _, p := range percorsi {
				if ctx.Err() != nil {
					return ctx.Err()
				}
				a.Corrente = path.Base(p)
				avanza(a)
				var err error
				if cestino {
					err = NelCestino(p)
				} else {
					err = Elimina(ctx, f, p, nil)
				}
				if err != nil {
					return err
				}
				a.Fatti++
				avanza(a)
			}
			return nil
		})
		return map[string]int{"lavoro": id}, nil
	case "ripristina":
		out := []string{}
		for _, p := range r.Percorsi {
			o, err := Ripristina(p)
			if err != nil {
				return out, err
			}
			out = append(out, o)
			s.cambiato("", filepath.Dir(o))
		}
		s.cambiato("", filepath.Join(CartellaCestino(), "files"))
		return out, nil
	case "svuota_cestino":
		id := s.lavoro("cestino", "svuota il cestino", func(ctx context.Context, l *Lavoro, avanza func(Avanzamento)) error {
			err := SvuotaCestino(ctx)
			s.cambiato("", filepath.Join(CartellaCestino(), "files"))
			return err
		})
		return map[string]int{"lavoro": id}, nil
	case "annulla":
		s.mu.Lock()
		l := s.lavori[r.Lavoro]
		s.mu.Unlock()
		if l != nil && l.annulla != nil {
			l.annulla()
		}
		return true, nil
	case "cerca":
		f, err := s.fs(r.Luogo)
		if err != nil {
			return nil, err
		}
		dir := Pulisci(f, r.Percorso)
		id := s.lavoro("cerca", r.Testo+" in "+prefisso(r.Luogo)+dir, func(ctx context.Context, l *Lavoro, avanza func(Avanzamento)) error {
			n := 0
			return Cerca(ctx, f, dir, r.Testo, r.Nascosti, func(v Voce) {
				n++
				if n <= 2000 {
					s.invia(map[string]any{"evento": "trovato", "id": r.ID, "lavoro": l.ID, "voce": v})
				}
			})
		})
		return map[string]int{"lavoro": id}, nil
	case "checksum":
		f, err := s.fs(r.Luogo)
		if err != nil {
			return nil, err
		}
		ctx, ferma := context.WithTimeout(context.Background(), 30*time.Minute)
		defer ferma()
		h, err := Checksum(ctx, f, Pulisci(f, r.Percorso), r.Algoritmo)
		return map[string]string{"algoritmo": r.Algoritmo, "valore": h}, err
	case "anteprima":
		return s.anteprima(r)
	case "apri":
		f, err := s.fs(r.Luogo)
		if err != nil {
			return nil, err
		}
		p := Pulisci(f, r.Percorso)
		locale := p
		if !f.Locale() {
			// una copia locale (le modifiche non tornano sull'host: per quello sshfs)
			locale, err = s.scarica(f, r.Luogo, p)
			if err != nil {
				return nil, err
			}
		}
		if r.Nome != "" {
			if s.amb.ApriCon == nil {
				return nil, errors.New("apertura non disponibile")
			}
			return map[string]string{"locale": locale}, s.amb.ApriCon(r.Nome, locale)
		}
		if s.amb.Apri == nil {
			return nil, errors.New("apertura non disponibile")
		}
		return map[string]string{"locale": locale}, s.amb.Apri(locale)
	case "terminale":
		if s.amb.Terminale == nil {
			return nil, errors.New("terminale non disponibile")
		}
		if r.Luogo == "" {
			p := Pulisci(Locale{}, r.Percorso)
			return true, s.amb.Terminale(path.Base(p), p, os.Getenv("SHELL"))
		}
		argv, err := s.amb.SSH(r.Luogo)
		if err != nil {
			return nil, err
		}
		dest := argv[len(argv)-1]
		cmd := append([]string{}, argv[:len(argv)-1]...)
		cmd = append(cmd, "-t", dest, "cd "+quota(r.Percorso)+" && exec \"$SHELL\" -l")
		return true, s.amb.Terminale(dest, "", cmd...)
	case "acl":
		out, err := s.esegui(r.Luogo, "getfacl", "-p", "--", r.Percorso)
		return map[string]string{"testo": out}, err
	case "setacl":
		voce := strings.TrimSpace(r.Voce)
		if voce == "" || strings.ContainsAny(voce, " \n;|&$`") {
			return nil, errors.New("voce ACL non valida (es. u:mario:rwx)")
		}
		args := []string{"-m", voce, "--", r.Percorso}
		if strings.HasPrefix(voce, "-x:") {
			args = []string{"-x", strings.TrimPrefix(voce, "-x:"), "--", r.Percorso}
		}
		if r.Ricorsivo {
			args = append([]string{"-R"}, args...)
		}
		_, err := s.esegui(r.Luogo, "setfacl", args...)
		return true, err
	case "segnalibro":
		// aggiunge o toglie una cartella locale dai segnalibri GTK
		return true, segnalibro(Pulisci(Locale{}, r.Percorso), r.Testo != "togli")
	case "libero":
		f, err := s.fs(r.Luogo)
		if err != nil {
			return nil, err
		}
		return spazioLibero(f, Pulisci(f, r.Percorso))
	case "monta":
		return s.monta(r.Luogo, r.Percorso)
	case "smonta":
		return true, smonta(r.Luogo)
	case "dischi":
		return Dischi()
	case "monta_disp":
		punto, err := MontaDispositivo(r.Percorso)
		return map[string]string{"percorso": punto}, err
	case "smonta_disp":
		return true, SmontaDispositivo(r.Percorso)
	case "espelli":
		// le parti montate del disco si smontano prima di spegnerlo
		p, err := Dischi()
		if err != nil {
			return nil, err
		}
		parti := []string{}
		for _, d := range p.Dischi {
			if d.Percorso != r.Percorso {
				continue
			}
			for _, x := range d.Parti {
				if len(x.Montaggi) > 0 {
					parti = append(parti, x.Percorso)
				}
			}
		}
		return true, Espelli(r.Percorso, parti)
	}
	return nil, fmt.Errorf("operazione sconosciuta: %s", r.Op)
}

func prefisso(luogo string) string {
	if luogo == "" {
		return ""
	}
	return luogo + ":"
}

func quota(s string) string { return "'" + strings.ReplaceAll(s, "'", `'\''`) + "'" }

func accessibile(p string) bool {
	f, err := os.CreateTemp(p, ".corewm-prova-*")
	if err != nil {
		return false
	}
	f.Close()
	os.Remove(f.Name())
	return true
}

func chmod(f FS, p string, m fs.FileMode, ricorsivo bool) error {
	i, err := f.Lstat(p)
	if err != nil {
		return err
	}
	if i.Mode()&fs.ModeSymlink != 0 {
		return nil
	}
	mm := m
	// le cartelle restano attraversabili se si dà la lettura (come chmod -R X)
	if i.IsDir() && ricorsivo {
		for _, b := range []fs.FileMode{0o400, 0o040, 0o004} {
			if mm&b != 0 {
				mm |= b >> 2
			}
		}
	}
	if err := f.Chmod(p, mm); err != nil {
		return err
	}
	if i.IsDir() && ricorsivo {
		figli, err := f.ReadDir(p)
		if err != nil {
			return err
		}
		for _, c := range figli {
			if err := chmod(f, path.Join(p, c.Name()), m, true); err != nil {
				return err
			}
		}
	}
	return nil
}

// esegui lancia un comando qui o sull'host (ssh … DEST -- cmd).
func (s *Server) esegui(luogo, nome string, args ...string) (string, error) {
	var c *exec.Cmd
	if luogo == "" {
		c = exec.Command(nome, args...)
	} else {
		argv, err := s.amb.SSH(luogo)
		if err != nil {
			return "", err
		}
		q := make([]string, len(args))
		for i, a := range args {
			q[i] = quota(a)
		}
		full := append(append([]string{}, argv[1:len(argv)-1]...), "-o", "BatchMode=yes", argv[len(argv)-1], "--", nome+" "+strings.Join(q, " "))
		c = exec.Command(argv[0], full...)
	}
	out, err := c.CombinedOutput()
	if err != nil {
		msg := strings.TrimSpace(string(out))
		if msg == "" {
			msg = err.Error()
		}
		if strings.Contains(msg, "not found") || errors.Is(err, exec.ErrNotFound) {
			msg = nome + " non è installato (pacchetto acl)"
		}
		return "", errors.New(msg)
	}
	return string(out), nil
}

// cartellaCache: le copie locali dei file remoti aperti o visti in anteprima.
func cartellaCache(luogo string) string {
	d := os.Getenv("XDG_CACHE_HOME")
	if d == "" {
		h, _ := os.UserHomeDir()
		d = filepath.Join(h, ".cache")
	}
	return filepath.Join(d, "corewm", "file", luogo)
}

func (s *Server) scarica(f FS, luogo, p string) (string, error) {
	locale := filepath.Join(cartellaCache(luogo), filepath.FromSlash(p))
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
	t := &Trasferimento{Da: f, A: Locale{}, Percorsi: []string{p}, Cartella: filepath.Dir(locale), Conflitto: Sostituisci}
	if _, err := t.Esegui(context.Background()); err != nil {
		return "", err
	}
	return locale, nil
}

// anteprima: testo (i primi 64 KB) o immagine (percorso locale).
func (s *Server) anteprima(r Richiesta) (any, error) {
	f, err := s.fs(r.Luogo)
	if err != nil {
		return nil, err
	}
	p := Pulisci(f, r.Percorso)
	i, err := f.Stat(p)
	if err != nil {
		return nil, err
	}
	if i.IsDir() {
		return map[string]any{"tipo": "cartella"}, nil
	}
	t, _ := Tipo(path.Base(p), false, false, i.Mode())
	if strings.HasPrefix(t, "image/") && i.Size() < 40<<20 {
		locale := p
		if !f.Locale() {
			if locale, err = s.scarica(f, r.Luogo, p); err != nil {
				return nil, err
			}
		}
		return map[string]any{"tipo": "immagine", "locale": locale}, nil
	}
	if t == "application/pdf" && i.Size() < 300<<20 {
		locale := p
		if !f.Locale() {
			if locale, err = s.scarica(f, r.Luogo, p); err != nil {
				return nil, err
			}
		}
		return anteprimaPDF(locale, r.Pagina)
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
			fine := o + 16
			if fine > n {
				fine = n
			}
			fmt.Fprintf(&sb, "%08x  % x\n", o, b[o:fine])
		}
		return map[string]any{"tipo": "binario", "testo": sb.String(), "mime": t}, nil
	}
	return map[string]any{"tipo": "testo", "testo": string(b), "troncato": i.Size() > int64(len(b)), "mime": t}, nil
}

// --------------------------------------------------------------- luoghi

func (s *Server) luoghi() map[string]any {
	h := Locale{}.Home()
	luoghi := []map[string]string{{"nome": "home", "percorso": h, "icona": "user-home"}}
	for _, d := range []struct{ chiave, icona string }{{"DESKTOP", "user-desktop"}, {"DOCUMENTS", "folder-documents"}, {"DOWNLOAD", "folder-download"},
		{"PICTURES", "folder-pictures"}, {"MUSIC", "folder-music"}, {"VIDEOS", "folder-videos"}} {
		if o, err := exec.Command("xdg-user-dir", d.chiave).Output(); err == nil {
			p := strings.TrimSpace(string(o))
			if p != "" && p != h {
				if st, err := os.Stat(p); err == nil && st.IsDir() {
					luoghi = append(luoghi, map[string]string{"nome": filepath.Base(p), "percorso": p, "icona": d.icona})
				}
			}
		}
	}
	luoghi = append(luoghi, map[string]string{"nome": "/", "percorso": "/", "icona": "drive-harddisk"})
	luoghi = append(luoghi, map[string]string{"nome": "cestino", "percorso": filepath.Join(CartellaCestino(), "files"), "icona": "user-trash"})
	// segnalibri GTK (gli stessi di Thunar, Nautilus, Nemo)
	segnalibri := []map[string]string{}
	if b, err := os.ReadFile(filepath.Join(h, ".config", "gtk-3.0", "bookmarks")); err == nil {
		for _, r := range strings.Split(string(b), "\n") {
			uri, nome, _ := strings.Cut(strings.TrimSpace(r), " ")
			if p, ok := strings.CutPrefix(uri, "file://"); ok {
				p = decodifica(p)
				if nome == "" {
					nome = filepath.Base(p)
				}
				segnalibri = append(segnalibri, map[string]string{"nome": nome, "percorso": p, "icona": "folder"})
			}
		}
	}
	// volumi montati: /run/media/UTENTE, /media, /mnt e sshfs di Core:WM
	volumi := []map[string]string{}
	if b, err := os.ReadFile("/proc/self/mounts"); err == nil {
		for _, r := range strings.Split(string(b), "\n") {
			c := strings.Fields(r)
			if len(c) < 3 {
				continue
			}
			punto := decodifica(strings.ReplaceAll(c[1], `\040`, " "))
			if strings.HasPrefix(punto, "/run/media/") || strings.HasPrefix(punto, "/media/") || strings.HasPrefix(punto, "/mnt/") || strings.Contains(punto, "/corewm/sshfs/") {
				icona := "drive-removable-media"
				if c[2] == "fuse.sshfs" {
					icona = "folder-remote"
				}
				volumi = append(volumi, map[string]string{"nome": filepath.Base(punto), "percorso": punto, "icona": icona, "tipo": c[2]})
			}
		}
	}
	host := []map[string]string{}
	if s.amb.Host != nil {
		host = s.amb.Host()
	}
	s.mu.Lock()
	collegati := []string{}
	for n := range s.remoti {
		collegati = append(collegati, n)
	}
	s.mu.Unlock()
	return map[string]any{"luoghi": luoghi, "segnalibri": segnalibri, "volumi": volumi, "host": host, "collegati": collegati,
		"cestino": filepath.Join(CartellaCestino(), "files")}
}

func decodifica(p string) string {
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

func puntoSshfs(host string) string {
	d := os.Getenv("XDG_RUNTIME_DIR")
	if d == "" {
		d = os.TempDir()
	}
	return filepath.Join(d, "corewm", "sshfs", host)
}

func (s *Server) monta(host, dir string) (any, error) {
	if host == "" {
		return nil, errors.New("sshfs serve un host")
	}
	if _, err := exec.LookPath("sshfs"); err != nil {
		return nil, errors.New("sshfs non è installato (pacchetto sshfs)")
	}
	argv, err := s.amb.SSH(host)
	if err != nil {
		return nil, err
	}
	punto := puntoSshfs(host)
	if montato(punto) {
		return map[string]string{"percorso": punto}, nil
	}
	if err := os.MkdirAll(punto, 0o700); err != nil {
		return nil, err
	}
	if dir == "" {
		dir = "/"
	}
	dest := argv[len(argv)-1]
	// le opzioni di ssh passano come ssh_command
	sshCmd := strings.Join(argv[:len(argv)-1], " ")
	args := []string{dest + ":" + dir, punto, "-o", "ssh_command=" + sshCmd + " -o BatchMode=yes", "-o", "reconnect,ServerAliveInterval=15,follow_symlinks"}
	if out, err := exec.Command("sshfs", args...).CombinedOutput(); err != nil {
		return nil, errors.New(strings.TrimSpace(string(out)))
	}
	return map[string]string{"percorso": punto}, nil
}

func montato(p string) bool {
	b, err := os.ReadFile("/proc/self/mounts")
	if err != nil {
		return false
	}
	for _, r := range strings.Split(string(b), "\n") {
		if c := strings.Fields(r); len(c) > 1 && decodifica(strings.ReplaceAll(c[1], `\040`, " ")) == p {
			return true
		}
	}
	return false
}

func smonta(host string) error {
	p := puntoSshfs(host)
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

func segnalibro(p string, aggiungi bool) error {
	h := Locale{}.Home()
	file := filepath.Join(h, ".config", "gtk-3.0", "bookmarks")
	b, _ := os.ReadFile(file)
	uri := "file://" + (&url.URL{Path: p}).EscapedPath()
	var righe []string
	presente := false
	for _, r := range strings.Split(strings.TrimRight(string(b), "\n"), "\n") {
		if r == "" {
			continue
		}
		u, _, _ := strings.Cut(r, " ")
		if u == uri {
			presente = true
			if !aggiungi {
				continue
			}
		}
		righe = append(righe, r)
	}
	if aggiungi && !presente {
		righe = append(righe, uri)
	}
	if err := os.MkdirAll(filepath.Dir(file), 0o755); err != nil {
		return err
	}
	return os.WriteFile(file, []byte(strings.Join(righe, "\n")+"\n"), 0o644)
}

func spazioLibero(f FS, p string) (any, error) {
	switch x := f.(type) {
	case Locale:
		var st syscall.Statfs_t
		if err := syscall.Statfs(p, &st); err != nil {
			return nil, err
		}
		return map[string]uint64{"libero": st.Bavail * uint64(st.Bsize), "totale": st.Blocks * uint64(st.Bsize)}, nil
	case *Remoto:
		v, err := x.client.StatVFS(p)
		if err != nil {
			return nil, err
		}
		return map[string]uint64{"libero": v.FreeSpace(), "totale": v.TotalSpace()}, nil
	}
	return nil, errors.New("spazio libero non disponibile")
}
