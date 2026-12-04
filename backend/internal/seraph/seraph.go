// Package seraph raccoglie quello che serve al greeter di Core:WM
// (corewm-seraph): utenti che possono accedere, sessioni installate
// (wayland-sessions e, con startx, xsessions), ultima scelta e
// configurazione di sistema. Non tocca password né PAM: l'autenticazione
// la fa greetd.
//
// Core:WM — Guido Cauli <guido.cauli@gmail.com>
// Licenza GPL-3.0
package seraph

import (
	"bufio"
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"

	"github.com/BurntSushi/toml"

	"corewm/internal/desktop"
	"corewm/internal/i18n"
)

// User è un utente che può accedere.
type User struct {
	Name string `json:"name"`
	Full string `json:"full,omitempty"`
	UID  int    `json:"uid"`
}

// Session è una sessione installata, già pronta per greetd.
type Session struct {
	ID       string   `json:"id"`
	Name     string   `json:"name"`
	Comment  string   `json:"comment,omitempty"`
	Type     string   `json:"type"` // wayland, x11
	Argv     []string `json:"argv"`
	Env      []string `json:"env"`
	Desktops []string `json:"desktop_names,omitempty"`
}

// Config è /etc/corewm/seraph.toml.
type Config struct {
	// Niente elenco degli utenti: il nome si scrive.
	HideUsers bool `toml:"hide_users" json:"hide_users"`
	// Sessione proposta la prima volta (id del file .desktop senza estensione).
	DefaultSession string `toml:"default_session" json:"default_session"`
	// Pulsanti di spegnimento, riavvio e sospensione.
	PowerButtons *bool `toml:"power_buttons" json:"power_buttons"`
	// Secondi di attesa dopo un accesso non riuscito.
	FailDelay int `toml:"fail_delay" json:"fail_delay"`
}

// Last è l'ultima scelta, ricordata fra un accesso e l'altro.
type Last struct {
	User    string `json:"user"`
	Session string `json:"session"`
}

// Info è tutto quello che il greeter mostra.
type Info struct {
	Hostname string    `json:"hostname"`
	Users    []User    `json:"users"`
	Sessions []Session `json:"sessions"`
	Last     Last      `json:"last"`
	Config   Config    `json:"config"`
}

func env(k, def string) string {
	if v := os.Getenv(k); v != "" {
		return v
	}
	return def
}

// file usati (cambiabili dall'ambiente per le prove)
func passwdFile() string    { return env("COREWM_SERAPH_PASSWD", "/etc/passwd") }
func loginDefsFile() string { return env("COREWM_SERAPH_LOGIN_DEFS", "/etc/login.defs") }
func shellsFile() string    { return env("COREWM_SERAPH_SHELLS", "/etc/shells") }
func configFile() string    { return env("COREWM_SERAPH_CONFIG", "/etc/corewm/seraph.toml") }

// StateFile è dove si ricorda l'ultima scelta: una cartella dell'utente del
// greeter (make install-seraph la crea).
func StateFile() string {
	return env("COREWM_SERAPH_STATE", "/var/cache/corewm-seraph/state.json")
}

// intervallo degli UID degli utenti normali (login.defs, altrimenti 1000-60000)
func uidRange() (int, int) {
	lo, hi := 1000, 60000
	f, err := os.Open(loginDefsFile())
	if err != nil {
		return lo, hi
	}
	defer f.Close()
	sc := bufio.NewScanner(f)
	for sc.Scan() {
		c := strings.Fields(sc.Text())
		if len(c) < 2 || strings.HasPrefix(c[0], "#") {
			continue
		}
		n, err := strconv.Atoi(c[1])
		if err != nil {
			continue
		}
		switch c[0] {
		case "UID_MIN":
			lo = n
		case "UID_MAX":
			hi = n
		}
	}
	return lo, hi
}

// shell valide: quelle di /etc/shells (se il file c'è), mai nologin o false
func shellOK(sh string, valide map[string]bool) bool {
	base := filepath.Base(sh)
	if sh == "" || base == "nologin" || base == "false" || base == "sync" {
		return false
	}
	if valide == nil {
		return true
	}
	return valide[sh]
}

func loadShells() map[string]bool {
	b, err := os.ReadFile(shellsFile())
	if err != nil {
		return nil
	}
	m := map[string]bool{}
	for _, r := range strings.Split(string(b), "\n") {
		r = strings.TrimSpace(r)
		if r != "" && !strings.HasPrefix(r, "#") {
			m[r] = true
		}
	}
	return m
}

// Users elenca gli utenti normali con una shell di accesso.
func Users() ([]User, error) {
	f, err := os.Open(passwdFile())
	if err != nil {
		return nil, err
	}
	defer f.Close()
	lo, hi := uidRange()
	valide := loadShells()
	var out []User
	sc := bufio.NewScanner(f)
	for sc.Scan() {
		c := strings.Split(sc.Text(), ":")
		if len(c) < 7 || strings.HasPrefix(c[0], "#") || !ValidName(c[0]) {
			continue
		}
		uid, err := strconv.Atoi(c[2])
		if err != nil || uid < lo || uid > hi || !shellOK(c[6], valide) {
			continue
		}
		full, _, _ := strings.Cut(c[4], ",")
		out = append(out, User{Name: c[0], Full: strings.TrimSpace(full), UID: uid})
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Name < out[j].Name })
	return out, sc.Err()
}

var nomeValido = regexp.MustCompile(`^[A-Za-z_][A-Za-z0-9_.@-]{0,63}\$?$`)

// ValidName: un nome utente plausibile (anche utenti di dominio, nome@dominio).
func ValidName(n string) bool { return nomeValido.MatchString(n) }

// cartelle delle sessioni, nell'ordine di XDG_DATA_DIRS
func sessionDirs(kind string) []string {
	dirs := strings.Split(env("XDG_DATA_DIRS", "/usr/local/share:/usr/share"), ":")
	var out []string
	seen := map[string]bool{}
	for _, d := range dirs {
		if d == "" {
			continue
		}
		p := filepath.Join(d, kind)
		if !seen[p] {
			seen[p] = true
			out = append(out, p)
		}
	}
	return out
}

// Sessions elenca le sessioni installate: prima Wayland, poi X11 se c'è startx.
func Sessions() []Session {
	var out []Session
	seen := map[string]bool{}
	add := func(kind, dir string) {
		m, _ := filepath.Glob(filepath.Join(dir, "*.desktop"))
		sort.Strings(m)
		for _, p := range m {
			id := strings.TrimSuffix(filepath.Base(p), ".desktop")
			if seen[id] {
				continue
			}
			v, err := desktop.Read(p, id)
			if err != nil || v.Hidden || v.NoDisplay || v.Exec == "" || !v.Installed() {
				continue
			}
			righe, err := desktop.Expand(v, v.Exec, nil)
			if err != nil || len(righe) == 0 || len(righe[0]) == 0 {
				continue
			}
			argv := righe[0]
			names := strings.FieldsFunc(v.Key("DesktopNames"), func(r rune) bool { return r == ';' })
			s := Session{ID: id, Name: v.Name, Comment: v.Key("Comment"), Type: kind, Desktops: names}
			if s.Name == "" {
				s.Name = id
			}
			s.Env = []string{"XDG_SESSION_DESKTOP=" + id}
			if len(names) > 0 {
				s.Env = append(s.Env, "XDG_CURRENT_DESKTOP="+strings.Join(names, ":"))
			}
			if kind == "x11" {
				// X11 da greetd: startx sul VT del greeter
				s.Argv = append([]string{"startx", "/usr/bin/env"}, argv...)
				s.Env = append(s.Env, "XDG_SESSION_TYPE=x11")
			} else {
				s.Argv = argv
				s.Env = append(s.Env, "XDG_SESSION_TYPE=wayland")
			}
			seen[id] = true
			out = append(out, s)
		}
	}
	for _, d := range sessionDirs("wayland-sessions") {
		add("wayland", d)
	}
	if _, err := exec.LookPath("startx"); err == nil {
		for _, d := range sessionDirs("xsessions") {
			add("x11", d)
		}
	}
	return out
}

// LoadConfig legge /etc/corewm/seraph.toml (assente: i default).
func LoadConfig() Config {
	c := Config{FailDelay: 2}
	b, err := os.ReadFile(configFile())
	if err == nil {
		_ = toml.Unmarshal(b, &c)
	}
	if c.PowerButtons == nil {
		t := true
		c.PowerButtons = &t
	}
	if c.FailDelay < 0 || c.FailDelay > 30 {
		c.FailDelay = 2
	}
	return c
}

// LoadLast legge l'ultima scelta (vuota se non c'è o non è valida).
func LoadLast() Last {
	var l Last
	b, err := os.ReadFile(StateFile())
	if err != nil || json.Unmarshal(b, &l) != nil || (l.User != "" && !ValidName(l.User)) {
		return Last{}
	}
	return l
}

// Load raccoglie tutto per il greeter.
func Load() (Info, error) {
	u, err := Users()
	if err != nil {
		return Info{}, err
	}
	h, _ := os.Hostname()
	info := Info{Hostname: h, Users: u, Sessions: Sessions(), Last: LoadLast(), Config: LoadConfig()}
	if info.Config.HideUsers {
		// il nome si scrive: niente elenco, e niente ultimo utente in chiaro
		info.Users = []User{}
		info.Last.User = ""
	}
	if info.Users == nil {
		info.Users = []User{}
	}
	if info.Sessions == nil {
		info.Sessions = []Session{}
	}
	return info, nil
}

// Remember salva l'ultima scelta; utente e sessione devono essere validi.
func Remember(user, session string) error {
	if !ValidName(user) {
		return i18n.Errorf("invalid user name: %s", user)
	}
	ok := false
	for _, s := range Sessions() {
		if s.ID == session {
			ok = true
		}
	}
	if !ok {
		return i18n.Errorf("unknown session: %s", session)
	}
	if LoadConfig().HideUsers {
		user = ""
	}
	b, _ := json.Marshal(Last{User: user, Session: session})
	p := StateFile()
	tmp := p + ".tmp"
	if err := os.WriteFile(tmp, b, 0o644); err != nil {
		return err
	}
	return os.Rename(tmp, p)
}
