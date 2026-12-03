// istanze.go — Guido Cauli <guido.cauli@gmail.com>
//
// Programmi aperti in un'altra sessione dello stesso utente (un'altra
// console, un altro desktop). Molti programmi accettano una sola istanza per
// profilo: Firefox e Thunderbird bloccano il profilo e dicono di essere già
// in esecuzione; Chromium, Chrome, Brave, VS Code e le altre app Electron
// passano la richiesta all'istanza che c'è e la finestra si apre sull'altra
// console. Prima di lanciare un'app Core:WM guarda se è già aperta altrove e
// lascia scegliere: chiuderla là e aprirla qui, oppure aprirla qui con un
// profilo separato per questa console (dove il programma lo permette).

package instances

import (
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"
	"time"

	"corewm/internal/compat"
	"corewm/internal/i18n"
)

// Processo è l'istanza principale di un programma in un'altra sessione.
type Process struct {
	PID     int    `json:"pid"`
	Name    string `json:"name"`
	Session string `json:"session"` // descrizione: "tty2", "sessione 4"…
}

// Conflitto: il programma è aperto altrove.
type Conflict struct {
	Program   string    `json:"program"`
	Processes []Process `json:"processes"`
	// Separabile: il programma si può aprire con un profilo separato.
	Separable bool `json:"separable"`
	// Qui: la console di questa sessione ("tty3"), per i messaggi.
	Here string `json:"here"`
}

// Qui è la console di questa sessione: "tty3", o la sessione logind.
func Here() string {
	if os.Getenv("XDG_VTNR") == "" && os.Getenv("XDG_SESSION_ID") == "" {
		return "questa sessione"
	}
	return describe(map[string]string{"XDG_VTNR": os.Getenv("XDG_VTNR"), "XDG_SESSION_ID": os.Getenv("XDG_SESSION_ID")})
}

// cartella di /proc (sostituibile nei test)
var proc = "/proc"

// Programma: il nome del programma che un comando avvia (senza percorso),
// saltando env, le variabili e gli avvii tramite flatpak.
func Program(argv []string) (name string, flatpak bool) {
	name, flatpak, _ = program(argv)
	return
}

// Inserisci mette gli argomenti subito dopo il programma (dopo env e le
// variabili, se ci sono).
func Insert(argv, extra []string) []string {
	_, _, i := program(argv)
	if i < 0 || i >= len(argv) {
		return append(append([]string{}, argv...), extra...)
	}
	out := append([]string{}, argv[:i+1]...)
	out = append(out, extra...)
	return append(out, argv[i+1:]...)
}

func program(argv []string) (name string, flatpak bool, index int) {
	for i := 0; i < len(argv); i++ {
		a := argv[i]
		base := filepath.Base(a)
		// env -u NOME / env -C CARTELLA: l'opzione ha un argomento
		if i > 0 && filepath.Base(argv[0]) == "env" && (a == "-u" || a == "-C" || a == "--unset" || a == "--chdir") {
			i++
			continue
		}
		switch {
		case base == "env" || strings.Contains(a, "=") && !strings.HasPrefix(a, "-"):
			continue
		case strings.HasPrefix(a, "-") && i > 0:
			continue
		case base == "flatpak":
			// flatpak run [opzioni] org.mozilla.firefox …
			for _, b := range argv[i+1:] {
				if b == "run" || strings.HasPrefix(b, "-") {
					continue
				}
				p := strings.Split(b, ".")
				return strings.ToLower(p[len(p)-1]), true, -1
			}
			return "", true, -1
		}
		// /usr/bin/firefox può essere uno script o un collegamento a /usr/lib/firefox/firefox
		return base, false, i
	}
	return "", false, -1
}

// regole dei profili separati: argomenti che aprono un'istanza a sé
var rules = map[string]func(dir string) []string{}

func init() {
	mozilla := func(dir string) []string { return []string{"--profile", dir, "--no-remote"} }
	for _, n := range []string{"firefox", "firefox-esr", "firefox-developer-edition", "librewolf", "waterfox", "floorp", "zen", "zen-browser", "thunderbird", "betterbird", "seamonkey"} {
		rules[n] = mozilla
	}
	chromium := func(dir string) []string { return []string{"--user-data-dir=" + dir} }
	for _, n := range []string{"chromium", "chromium-browser", "chrome", "google-chrome", "google-chrome-stable", "google-chrome-beta",
		"brave", "brave-browser", "brave-browser-stable", "microsoft-edge", "microsoft-edge-stable", "vivaldi", "vivaldi-stable",
		"opera", "thorium-browser", "code", "code-oss", "codium", "vscodium", "cursor", "obsidian", "discord", "slack", "signal-desktop",
		"element-desktop", "teams-for-linux"} {
		rules[n] = chromium
	}
}

// programmi che tengono una sola istanza per utente o profilo ma non hanno
// un modo per aprirne un'altra a parte (si può solo chiuderli là)
var singleOnly = map[string]bool{"spotify": true, "steam": true, "zoom": true, "skypeforlinux": true}

func init() {
	libre := func(dir string) []string { return []string{"-env:UserInstallation=file://" + dir} }
	for _, n := range []string{"libreoffice", "soffice", "localc", "lowriter", "loimpress"} {
		rules[n] = libre
	}
	rules["telegram-desktop"] = func(dir string) []string { return []string{"-workdir", dir} }
}

// UnaSola: il programma tiene una sola istanza (gli altri, come i
// terminali, se ne aprono quante si vuole e non si controllano).
func SingleInstance(name string) bool { _, ok := rules[name]; return ok || singleOnly[name] }

// Separabile dice se il programma accetta un profilo separato.
func Separable(name string) bool { _, ok := rules[name]; return ok }

// ArgomentiProfilo: gli argomenti da aggiungere al comando per il profilo
// separato di questa console (la cartella nasce se manca).
func ProfileArgs(name string) ([]string, error) {
	r, ok := rules[name]
	if !ok {
		return nil, i18n.Errorf("%s does not support a separate profile", name)
	}
	d := os.Getenv("XDG_DATA_HOME")
	if d == "" {
		h, _ := os.UserHomeDir()
		d = filepath.Join(h, ".local", "share")
	}
	compat.Rename(filepath.Join(d, "corewm"), map[string]string{"profili": "profiles"})
	dir := filepath.Join(d, "corewm", "profiles", name+"-"+label())
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return nil, err
	}
	return r(dir), nil
}

// etichetta della console: tty3, altrimenti la sessione logind
func label() string {
	if vt := os.Getenv("XDG_VTNR"); vt != "" {
		return "tty" + vt
	}
	if s := os.Getenv("XDG_SESSION_ID"); s != "" {
		if vt := consoleOf(s); vt != "" {
			return "tty" + vt
		}
		return "session" + s
	}
	return "corewm"
}

// ambiente di un processo (solo le chiavi che servono)
func environment(pid int) map[string]string {
	b, err := os.ReadFile(filepath.Join(proc, strconv.Itoa(pid), "environ"))
	if err != nil {
		return nil
	}
	m := map[string]string{}
	for _, r := range strings.Split(string(b), "\x00") {
		if k, v, ok := strings.Cut(r, "="); ok {
			switch k {
			case "XDG_SESSION_ID", "XDG_VTNR", "WAYLAND_DISPLAY", "DISPLAY", "COREWM_SOCK":
				m[k] = v
			}
		}
	}
	return m
}

// stessaSessione: due ambienti sono della stessa sessione grafica. Conta
// prima il display Wayland (i nomi sono unici nella XDG_RUNTIME_DIR
// dell'utente, condivisa da tutte le sue sessioni), poi la sessione logind,
// poi il display X11. Un processo senza nessuno dei tre (un servizio senza
// finestre) non è "altrove": nel dubbio non si segnala nulla.
func sameSession(a, b map[string]string) bool {
	for _, k := range []string{"WAYLAND_DISPLAY", "XDG_SESSION_ID", "DISPLAY"} {
		if a[k] != "" && b[k] != "" {
			return a[k] == b[k]
		}
	}
	return true
}

// console di una sessione logind (per chi non ha XDG_VTNR nell'ambiente)
var consoleOf = func(session string) string {
	out, err := exec.Command("loginctl", "show-session", session, "-p", "VTNr", "--value").Output()
	if err != nil {
		return ""
	}
	if v := strings.TrimSpace(string(out)); v != "" && v != "0" {
		return v
	}
	return ""
}

func describe(m map[string]string) string {
	if vt := m["XDG_VTNR"]; vt != "" {
		return "tty" + vt
	}
	if s := m["XDG_SESSION_ID"]; s != "" {
		if vt := consoleOf(s); vt != "" {
			return "tty" + vt
		}
	}
	if s := m["XDG_SESSION_ID"]; s != "" {
		return "sessione " + s
	}
	return "un'altra sessione"
}

// la nostra sessione, come la vedono i processi
func ourOwn() map[string]string {
	return map[string]string{
		"XDG_SESSION_ID": os.Getenv("XDG_SESSION_ID"), "XDG_VTNR": os.Getenv("XDG_VTNR"),
		"WAYLAND_DISPLAY": os.Getenv("WAYLAND_DISPLAY"), "DISPLAY": os.Getenv("DISPLAY"),
	}
}

type procEntry struct {
	pid, ppid int
	name      string
}

// nomi del processo vero quando il comando è uno script di avvio
var alias = map[string][]string{
	"google-chrome": {"chrome"}, "google-chrome-stable": {"chrome"}, "google-chrome-beta": {"chrome"},
	"brave-browser": {"brave"}, "brave-browser-stable": {"brave"},
	"microsoft-edge": {"msedge"}, "microsoft-edge-stable": {"msedge"},
	"vivaldi": {"vivaldi-bin"}, "vivaldi-stable": {"vivaldi-bin"},
	"chromium-browser": {"chromium"}, "code-oss": {"code-oss", "electron"},
	"libreoffice": {"soffice.bin", "oosplash"}, "soffice": {"soffice.bin", "oosplash"},
	"localc": {"soffice.bin"}, "lowriter": {"soffice.bin"}, "loimpress": {"soffice.bin"},
	"telegram-desktop": {"telegram-deskto", "Telegram"},
	"thunderbird":      {"thunderbird", "thunderbird-bin"}, "firefox": {"firefox", "firefox-bin"},
}

// nomi da cercare: il comando, i suoi alias e dove porta il collegamento
func processNames(name string) []string {
	n := append([]string{name}, alias[name]...)
	if p, err := exec.LookPath(name); err == nil {
		if r, err := filepath.EvalSymlinks(p); err == nil && filepath.Base(r) != name {
			n = append(n, filepath.Base(r))
		}
	}
	return n
}

// processi dell'utente con uno di quei nomi (comm o eseguibile)
func processes(names ...string) []procEntry {
	entries, _ := os.ReadDir(proc)
	uid := os.Getuid()
	var l []procEntry
	for _, v := range entries {
		pid, err := strconv.Atoi(v.Name())
		if err != nil || pid == os.Getpid() {
			continue
		}
		dir := filepath.Join(proc, v.Name())
		var st syscall.Stat_t
		if syscall.Stat(dir, &st) != nil || int(st.Uid) != uid {
			continue
		}
		comm, _ := os.ReadFile(filepath.Join(dir, "comm"))
		c := strings.TrimSpace(string(comm))
		exe, _ := os.Readlink(filepath.Join(dir, "exe"))
		exe = strings.TrimSuffix(exe, " (deleted)")
		// comm è tagliato a 15 caratteri
		equal := false
		for _, name := range names {
			equal = equal || filepath.Base(exe) == name || c == name || (len(name) > 15 && c == name[:15])
		}
		if !equal {
			continue
		}
		statb, _ := os.ReadFile(filepath.Join(dir, "stat"))
		ppid := 0
		if i := strings.LastIndexByte(string(statb), ')'); i > 0 {
			f := strings.Fields(string(statb)[i+1:])
			if len(f) > 1 {
				ppid, _ = strconv.Atoi(f[1])
			}
		}
		l = append(l, procEntry{pid: pid, ppid: ppid, name: c})
	}
	return l
}

// Cerca il programma aperto in altre sessioni dello stesso utente; nil se
// non c'è (o è aperto solo in questa).
func Find(name string) *Conflict {
	if name == "" || !SingleInstance(name) {
		return nil
	}
	l := processes(processNames(name)...)
	pid := map[int]bool{}
	for _, p := range l {
		pid[p.pid] = true
	}
	here := ourOwn()
	var outside []Process
	for _, p := range l {
		if pid[p.ppid] {
			continue // un figlio (schede, renderer): conta il principale
		}
		m := environment(p.pid)
		if m == nil || sameSession(m, here) {
			continue
		}
		outside = append(outside, Process{PID: p.pid, Name: p.name, Session: describe(m)})
	}
	if len(outside) == 0 {
		return nil
	}
	return &Conflict{Program: name, Processes: outside, Separable: Separable(name), Here: Here()}
}

// vivo: il processo esiste ancora (e non è uno zombi)
var alive = func(pid int) bool {
	b, err := os.ReadFile(filepath.Join(proc, strconv.Itoa(pid), "stat"))
	if err != nil {
		return false
	}
	if i := strings.LastIndexByte(string(b), ')'); i > 0 {
		f := strings.Fields(string(b)[i+1:])
		return len(f) > 0 && f[0] != "Z"
	}
	return true
}

var report = func(pid int, s syscall.Signal) error { return syscall.Kill(pid, s) }

// Chiudi termina con garbo le istanze dell'altra sessione (SIGTERM: Firefox
// e Chromium salvano la sessione) e aspetta che escano.
func Close(c *Conflict, waiting time.Duration) error {
	for _, p := range c.Processes {
		if err := report(p.PID, syscall.SIGTERM); err != nil && !errors.Is(err, syscall.ESRCH) {
			return fmt.Errorf("%s (%d): %w", p.Name, p.PID, err)
		}
	}
	end := time.Now().Add(waiting)
	for time.Now().Before(end) {
		still := false
		for _, p := range c.Processes {
			still = still || alive(p.PID)
		}
		if !still {
			// il profilo si libera un attimo dopo l'uscita
			time.Sleep(300 * time.Millisecond)
			return nil
		}
		time.Sleep(150 * time.Millisecond)
	}
	return i18n.Errorf("%s did not close in the other session within %s", c.Program, waiting)
}
