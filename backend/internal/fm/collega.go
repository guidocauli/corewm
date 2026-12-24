// collega.go — Guido Cauli <guido.cauli@gmail.com>
//
// Montaggi salvati: le operazioni da root (pkexec), il ricollegamento
// all'accesso, chi tiene occupato un volume.

package fm

import (
	"bytes"
	"encoding/json"
	"errors"
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"syscall"
	"time"

	"corewm/internal/i18n"
	"corewm/internal/segreti"
)

// RichiestaRoot: ciò che corewmctl mounts legge da stdin quando è root.
type RichiestaRoot struct {
	Mount    NetMount  `json:"mount"`
	Before   *NetMount `json:"before,omitempty"`
	Password string    `json:"password,omitempty"`
}

// ComeRoot rilancia corewmctl con pkexec: mount e password su stdin.
var ComeRoot = func(cosa string, r RichiestaRoot, out any) error {
	self, err := os.Executable()
	if err != nil {
		return err
	}
	argv := []string{self, "--json", "mounts", cosa}
	if os.Geteuid() != 0 {
		if _, err := exec.LookPath("pkexec"); err != nil {
			return i18n.Errorf("pkexec not found: polkit is needed")
		}
		argv = append([]string{"pkexec"}, argv...)
	}
	b, err := json.Marshal(r)
	if err != nil {
		return err
	}
	c := exec.Command(argv[0], argv[1:]...)
	c.Stdin = bytes.NewReader(b)
	var o, e bytes.Buffer
	c.Stdout, c.Stderr = &o, &e
	if err := c.Run(); err != nil {
		var x *exec.ExitError
		if errors.As(err, &x) && argv[0] == "pkexec" && (x.ExitCode() == 126 || x.ExitCode() == 127) {
			return i18n.Errorf("authorization denied")
		}
		if s := strings.TrimSpace(e.String()); s != "" {
			return errors.New(strings.TrimPrefix(s, "corewmctl: "))
		}
		return err
	}
	if out == nil {
		return nil
	}
	return json.Unmarshal(o.Bytes(), out)
}

// cambiaSistema: le unità di systemd dopo una modifica. Chiede
// l'autorizzazione solo se c'è qualcosa da cambiare.
func cambiaSistema(prima, m *NetMount, password string) error {
	eraS, ora := prima != nil && prima.Sistema(), m != nil && m.Sistema()
	switch {
	case ora:
		if eraS && *prima == *m && password == "" {
			return nil
		}
		r := RichiestaRoot{Mount: *m, Password: password}
		if eraS {
			r.Before = prima
		}
		return ComeRoot("system-apply", r, nil)
	case eraS:
		return ComeRoot("system-remove", RichiestaRoot{Mount: *prima}, nil)
	}
	return nil
}

// Mappa: i campi del montaggio per l'interfaccia, con il suo stato
func (m NetMount) Mappa() map[string]any {
	v := map[string]any{}
	b, _ := json.Marshal(m)
	_ = json.Unmarshal(b, &v)
	v["system"] = m.Sistema()
	if m.Sistema() {
		s := m.statoSistema()
		v["point"], v["ready"], v["failed"] = m.Punto(), s.Pronto, s.Fallito
	}
	return v
}

// prima attesa tra due tentativi: raddoppia ogni volta
var passoRicollega = 5 * time.Second

// raggiungibile: il server risponde sulla porta del servizio. SFTP passa da
// ~/.ssh/config (alias, salti): lì decide ssh.
func (m NetMount) raggiungibile() bool {
	porta := m.Port
	if porta == 0 {
		porta = map[string]int{"smb": 445, "nfs": 2049, "ftp": 21, "webdav": 80, "webdavs": 443}[m.Type]
	}
	if m.Address == "" || porta == 0 {
		return true
	}
	c, err := net.DialTimeout("tcp", net.JoinHostPort(m.Address, strconv.Itoa(porta)), 3*time.Second)
	if err != nil {
		return false
	}
	c.Close()
	return true
}

// Ricollega monta, senza fretta, i montaggi "all'accesso" (auto = login). Chi
// non risponde si riprova sempre più di rado, fino a ogni cinque minuti; un
// errore di accesso non si riprova. ancora: la sessione c'è ancora.
func Ricollega(file string, ancora func() bool, avviso func(m NetMount, err error), dormi func(time.Duration)) error {
	l, err := LoadMounts(file)
	if err != nil {
		return err
	}
	// quelli "solo per ora" di una sessione passata
	resta := l[:0:0]
	for _, m := range l {
		if m.Temporary && !m.Sistema() {
			if su, _ := m.Mounted(gvfsMounts()); !su {
				continue
			}
		}
		resta = append(resta, m)
	}
	if len(resta) != len(l) {
		_ = SaveMounts(file, resta)
	}
	type prova struct {
		m      NetMount
		quando time.Time
		volte  int
	}
	var coda []*prova
	for _, m := range resta {
		// i telefoni si ricollegano quando si connettono (SorvegliaTelefoni)
		if m.Auto == "login" && !m.Sistema() && m.Type != "phone" {
			coda = append(coda, &prova{m: m})
		}
	}
	for len(coda) > 0 && ancora() {
		sort.SliceStable(coda, func(i, j int) bool { return coda[i].quando.Before(coda[j].quando) })
		if d := time.Until(coda[0].quando); d > 0 {
			dormi(min(d, 30*time.Second))
			continue
		}
		p := coda[0]
		// nel frattempo può essere cambiato, montato a mano o tolto
		if n, err := LoadMounts(file); err == nil {
			c := false
			for _, x := range n {
				if x.Name == p.m.Name && x.Auto == "login" {
					p.m, c = x, true
				}
			}
			if !c {
				coda = coda[1:]
				continue
			}
		}
		if !p.m.raggiungibile() {
			p.volte++
			p.quando = time.Now().Add(min(5*time.Minute, passoRicollega<<min(p.volte, 6)))
			continue
		}
		pw := ""
		if p.m.SavePassword {
			if pw, err = segreti.Leggi(p.m.Name, false); err != nil {
				avviso(p.m, err)
				coda = coda[1:]
				continue
			}
		}
		if _, err := p.m.DoMount(pw); err != nil {
			// SFTP irraggiungibile: ssh lo dice così
			t := strings.ToLower(err.Error())
			if strings.Contains(t, "timed out") || strings.Contains(t, "no route") || strings.Contains(t, "refused") || strings.Contains(t, "resolve") || strings.Contains(t, "unreachable") || p.volte < 1 && p.m.Type != "sftp" {
				p.volte++
				p.quando = time.Now().Add(min(5*time.Minute, passoRicollega<<min(p.volte, 6)))
				continue
			}
			avviso(p.m, err)
		}
		coda = coda[1:]
	}
	return nil
}

// Occupante: un programma che tiene occupato un volume
type Occupante struct {
	PID  int    `json:"pid"`
	Nome string `json:"name"`
}

// ChiLoUsa: i processi dell'utente con la cartella di lavoro o un file aperto
// dentro un volume (gli altri non si possono guardare)
func ChiLoUsa(punto string) []Occupante {
	var l []Occupante
	for _, o := range occupanti(punto) {
		if o.PID != os.Getpid() {
			l = append(l, o.Occupante)
		}
	}
	return l
}

type occupante struct {
	Occupante
	// di servizio: corewmctl che elenca cartelle o legge miniature, non una
	// copia né un file aperto in scrittura
	servizio bool
}

// soloCoreFile: il volume è occupato, ma solo da letture di servizio nostre
func soloCoreFile(punto string) bool {
	l := occupanti(punto)
	for _, o := range l {
		if !o.servizio {
			return false
		}
	}
	return len(l) > 0
}

// lavoraSu: il descrittore è un file in scrittura o letto oltre l'inizio (una
// copia); le cartelle e l'inizio delle foto sono letture di servizio
func lavoraSu(fdinfo string) bool {
	b, err := os.ReadFile(fdinfo)
	if err != nil {
		return false // chiuso nel frattempo
	}
	pos, flags := int64(0), int64(0)
	for _, r := range strings.Split(string(b), "\n") {
		k, v, _ := strings.Cut(r, ":")
		switch k {
		case "pos":
			pos, _ = strconv.ParseInt(strings.TrimSpace(v), 10, 64)
		case "flags":
			flags, _ = strconv.ParseInt(strings.TrimSpace(v), 8, 64)
		}
	}
	if flags&syscall.O_DIRECTORY != 0 {
		return false
	}
	return flags&syscall.O_ACCMODE != syscall.O_RDONLY || pos > 128<<10
}

func occupanti(punto string) []occupante {
	if punto == "" {
		return nil
	}
	dentro := func(p string) bool { return p == punto || strings.HasPrefix(p, strings.TrimRight(punto, "/")+"/") }
	var l []occupante
	ents, _ := os.ReadDir("/proc")
	for _, e := range ents {
		pid, err := strconv.Atoi(e.Name())
		if err != nil {
			continue
		}
		b := "/proc/" + e.Name()
		usa, lavora := false, false
		for _, x := range []string{"cwd", "root"} {
			if p, err := os.Readlink(b + "/" + x); err == nil && dentro(p) {
				usa = true
			}
		}
		fd, _ := os.ReadDir(b + "/fd")
		for _, f := range fd {
			if p, err := os.Readlink(b + "/fd/" + f.Name()); err == nil && dentro(p) {
				usa = true
				lavora = lavora || lavoraSu(b+"/fdinfo/"+f.Name())
			}
		}
		if usa {
			n, _ := os.ReadFile(b + "/comm")
			nome := strings.TrimSpace(string(n))
			l = append(l, occupante{Occupante{pid, nome}, !lavora && (nome == "corewmctl" || pid == os.Getpid())})
		}
	}
	return l
}

// ConChiLoUsa aggiunge all'errore di uno smontaggio i programmi che lo impediscono
func ConChiLoUsa(punto string, err error) error {
	var l []Occupante
	for _, o := range occupanti(punto) {
		// le nostre letture non lo impediscono: conta chi c'è oltre a loro
		if !o.servizio {
			l = append(l, o.Occupante)
		}
	}
	if len(l) == 0 {
		return err
	}
	var n []string
	for i, o := range l {
		if i == 4 {
			n = append(n, "…")
			break
		}
		n = append(n, o.Nome+" ("+strconv.Itoa(o.PID)+")")
	}
	return i18n.Errorf("in use by %s", strings.Join(n, ", "))
}

// BloccoUnico: un solo ricollegamento per sessione (nil: ce n'è già uno)
func BloccoUnico(nome string) *os.File {
	d := os.Getenv("XDG_RUNTIME_DIR")
	if d == "" {
		d = os.TempDir()
	}
	f, err := os.OpenFile(filepath.Join(d, nome), os.O_CREATE|os.O_RDWR, 0o600)
	if err != nil {
		return nil
	}
	if syscall.Flock(int(f.Fd()), syscall.LOCK_EX|syscall.LOCK_NB) != nil {
		f.Close()
		return nil
	}
	return f
}
