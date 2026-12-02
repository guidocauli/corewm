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

package istanze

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
)

// Processo è l'istanza principale di un programma in un'altra sessione.
type Processo struct {
	PID      int    `json:"pid"`
	Nome     string `json:"nome"`
	Sessione string `json:"sessione"` // descrizione: "tty2", "sessione 4"…
}

// Conflitto: il programma è aperto altrove.
type Conflitto struct {
	Programma string     `json:"programma"`
	Processi  []Processo `json:"processi"`
	// Separabile: il programma si può aprire con un profilo separato.
	Separabile bool `json:"separabile"`
	// Qui: la console di questa sessione ("tty3"), per i messaggi.
	Qui string `json:"qui"`
}

// Qui è la console di questa sessione: "tty3", o la sessione logind.
func Qui() string {
	if os.Getenv("XDG_VTNR") == "" && os.Getenv("XDG_SESSION_ID") == "" {
		return "questa sessione"
	}
	return descrivi(map[string]string{"XDG_VTNR": os.Getenv("XDG_VTNR"), "XDG_SESSION_ID": os.Getenv("XDG_SESSION_ID")})
}

// cartella di /proc (sostituibile nei test)
var proc = "/proc"

// Programma: il nome del programma che un comando avvia (senza percorso),
// saltando env, le variabili e gli avvii tramite flatpak.
func Programma(argv []string) (nome string, flatpak bool) {
	nome, flatpak, _ = programma(argv)
	return
}

// Inserisci mette gli argomenti subito dopo il programma (dopo env e le
// variabili, se ci sono).
func Inserisci(argv, extra []string) []string {
	_, _, i := programma(argv)
	if i < 0 || i >= len(argv) {
		return append(append([]string{}, argv...), extra...)
	}
	out := append([]string{}, argv[:i+1]...)
	out = append(out, extra...)
	return append(out, argv[i+1:]...)
}

func programma(argv []string) (nome string, flatpak bool, indice int) {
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
var regole = map[string]func(dir string) []string{}

func init() {
	mozilla := func(dir string) []string { return []string{"--profile", dir, "--no-remote"} }
	for _, n := range []string{"firefox", "firefox-esr", "firefox-developer-edition", "librewolf", "waterfox", "floorp", "zen", "zen-browser", "thunderbird", "betterbird", "seamonkey"} {
		regole[n] = mozilla
	}
	chromium := func(dir string) []string { return []string{"--user-data-dir=" + dir} }
	for _, n := range []string{"chromium", "chromium-browser", "chrome", "google-chrome", "google-chrome-stable", "google-chrome-beta",
		"brave", "brave-browser", "brave-browser-stable", "microsoft-edge", "microsoft-edge-stable", "vivaldi", "vivaldi-stable",
		"opera", "thorium-browser", "code", "code-oss", "codium", "vscodium", "cursor", "obsidian", "discord", "slack", "signal-desktop",
		"element-desktop", "teams-for-linux"} {
		regole[n] = chromium
	}
}

// programmi che tengono una sola istanza per utente o profilo ma non hanno
// un modo per aprirne un'altra a parte (si può solo chiuderli là)
var soloUno = map[string]bool{"spotify": true, "steam": true, "zoom": true, "skypeforlinux": true}

func init() {
	libre := func(dir string) []string { return []string{"-env:UserInstallation=file://" + dir} }
	for _, n := range []string{"libreoffice", "soffice", "localc", "lowriter", "loimpress"} {
		regole[n] = libre
	}
	regole["telegram-desktop"] = func(dir string) []string { return []string{"-workdir", dir} }
}

// UnaSola: il programma tiene una sola istanza (gli altri, come i
// terminali, se ne aprono quante si vuole e non si controllano).
func UnaSola(nome string) bool { _, ok := regole[nome]; return ok || soloUno[nome] }

// Separabile dice se il programma accetta un profilo separato.
func Separabile(nome string) bool { _, ok := regole[nome]; return ok }

// ArgomentiProfilo: gli argomenti da aggiungere al comando per il profilo
// separato di questa console (la cartella nasce se manca).
func ArgomentiProfilo(nome string) ([]string, error) {
	r, ok := regole[nome]
	if !ok {
		return nil, fmt.Errorf("%s non permette un profilo separato", nome)
	}
	d := os.Getenv("XDG_DATA_HOME")
	if d == "" {
		h, _ := os.UserHomeDir()
		d = filepath.Join(h, ".local", "share")
	}
	dir := filepath.Join(d, "corewm", "profili", nome+"-"+etichetta())
	if err := os.MkdirAll(dir, 0o700); err != nil {
		return nil, err
	}
	return r(dir), nil
}

// etichetta della console: tty3, altrimenti la sessione logind
func etichetta() string {
	if vt := os.Getenv("XDG_VTNR"); vt != "" {
		return "tty" + vt
	}
	if s := os.Getenv("XDG_SESSION_ID"); s != "" {
		if vt := consoleDi(s); vt != "" {
			return "tty" + vt
		}
		return "sessione" + s
	}
	return "corewm"
}

// ambiente di un processo (solo le chiavi che servono)
func ambiente(pid int) map[string]string {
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
func stessaSessione(a, b map[string]string) bool {
	for _, k := range []string{"WAYLAND_DISPLAY", "XDG_SESSION_ID", "DISPLAY"} {
		if a[k] != "" && b[k] != "" {
			return a[k] == b[k]
		}
	}
	return true
}

// console di una sessione logind (per chi non ha XDG_VTNR nell'ambiente)
var consoleDi = func(sessione string) string {
	out, err := exec.Command("loginctl", "show-session", sessione, "-p", "VTNr", "--value").Output()
	if err != nil {
		return ""
	}
	if v := strings.TrimSpace(string(out)); v != "" && v != "0" {
		return v
	}
	return ""
}

func descrivi(m map[string]string) string {
	if vt := m["XDG_VTNR"]; vt != "" {
		return "tty" + vt
	}
	if s := m["XDG_SESSION_ID"]; s != "" {
		if vt := consoleDi(s); vt != "" {
			return "tty" + vt
		}
	}
	if s := m["XDG_SESSION_ID"]; s != "" {
		return "sessione " + s
	}
	return "un'altra sessione"
}

// la nostra sessione, come la vedono i processi
func nostra() map[string]string {
	return map[string]string{
		"XDG_SESSION_ID": os.Getenv("XDG_SESSION_ID"), "XDG_VTNR": os.Getenv("XDG_VTNR"),
		"WAYLAND_DISPLAY": os.Getenv("WAYLAND_DISPLAY"), "DISPLAY": os.Getenv("DISPLAY"),
	}
}

type voceProc struct {
	pid, ppid int
	nome      string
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
func nomiProcesso(nome string) []string {
	n := append([]string{nome}, alias[nome]...)
	if p, err := exec.LookPath(nome); err == nil {
		if r, err := filepath.EvalSymlinks(p); err == nil && filepath.Base(r) != nome {
			n = append(n, filepath.Base(r))
		}
	}
	return n
}

// processi dell'utente con uno di quei nomi (comm o eseguibile)
func processi(nomi ...string) []voceProc {
	voci, _ := os.ReadDir(proc)
	uid := os.Getuid()
	var l []voceProc
	for _, v := range voci {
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
		uguale := false
		for _, nome := range nomi {
			uguale = uguale || filepath.Base(exe) == nome || c == nome || (len(nome) > 15 && c == nome[:15])
		}
		if !uguale {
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
		l = append(l, voceProc{pid: pid, ppid: ppid, nome: c})
	}
	return l
}

// Cerca il programma aperto in altre sessioni dello stesso utente; nil se
// non c'è (o è aperto solo in questa).
func Cerca(nome string) *Conflitto {
	if nome == "" || !UnaSola(nome) {
		return nil
	}
	l := processi(nomiProcesso(nome)...)
	pid := map[int]bool{}
	for _, p := range l {
		pid[p.pid] = true
	}
	qui := nostra()
	var fuori []Processo
	for _, p := range l {
		if pid[p.ppid] {
			continue // un figlio (schede, renderer): conta il principale
		}
		m := ambiente(p.pid)
		if m == nil || stessaSessione(m, qui) {
			continue
		}
		fuori = append(fuori, Processo{PID: p.pid, Nome: p.nome, Sessione: descrivi(m)})
	}
	if len(fuori) == 0 {
		return nil
	}
	return &Conflitto{Programma: nome, Processi: fuori, Separabile: Separabile(nome), Qui: Qui()}
}

// vivo: il processo esiste ancora (e non è uno zombi)
var vivo = func(pid int) bool {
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

var segnala = func(pid int, s syscall.Signal) error { return syscall.Kill(pid, s) }

// Chiudi termina con garbo le istanze dell'altra sessione (SIGTERM: Firefox
// e Chromium salvano la sessione) e aspetta che escano.
func Chiudi(c *Conflitto, attesa time.Duration) error {
	for _, p := range c.Processi {
		if err := segnala(p.PID, syscall.SIGTERM); err != nil && !errors.Is(err, syscall.ESRCH) {
			return fmt.Errorf("%s (%d): %w", p.Nome, p.PID, err)
		}
	}
	fine := time.Now().Add(attesa)
	for time.Now().Before(fine) {
		ancora := false
		for _, p := range c.Processi {
			ancora = ancora || vivo(p.PID)
		}
		if !ancora {
			// il profilo si libera un attimo dopo l'uscita
			time.Sleep(300 * time.Millisecond)
			return nil
		}
		time.Sleep(150 * time.Millisecond)
	}
	return fmt.Errorf("%s non si è chiuso nell'altra sessione entro %s", c.Programma, attesa)
}
