// corewmctl — Guido Cauli <guido.cauli@gmail.com>
//
// Terminali sganciabili (ptscry). Il terminale di Core:WM fa girare la shell
// in una sessione ptscry ("cw-…"): la finestra la mostra soltanto. Sganciare
// chiude la finestra e lascia la sessione al suo host, che gira fuori dalla
// sessione grafica (un servizio systemd dell'utente): continua anche dopo il
// logout, se l'utente ha il linger di logind. Riagganciare apre un terminale
// collegato di nuovo alla sessione. Chiudere la finestra (o uscire senza
// averla sganciata) chiude la sessione, come un terminale normale.
//
//   terminal [NOME]         apre il terminale predefinito (sganciabile se si può)
//   pty run NOME            dentro il terminale: collega la finestra alla sessione
//   pty list                le sessioni dei terminali (con --json: per la shell)
//   pty detach NOME|--pid P|--window ID|--app A --title T
//                           sgancia (chiude la finestra, la sessione resta)
//   pty attach NOME         riaggancia in un terminale nuovo
//   pty kill NOME           termina la sessione
//   pty env                 dentro una sessione: l'ambiente della finestra che la
//                           mostra (eval "$(corewmctl pty env)" dopo un riaggancio)
//   pty linger [on|off]     i task sganciati sopravvivono al logout (logind)
//
// [services] detachable_terminals: "on" (sessioni personali di ptscry, di
// partenza), "server" (il server ptscry di sistema, con il suo audit) o "off".
//
// Le sessioni personali usano una configurazione di ptscry dell'utente
// (~/.config/ptscry/local.conf, la stessa dell'interfaccia di ptscry), non
// /etc/ptscry/ptscry.conf: quella del server ha l'audit in /var/log e il
// gruppo di accesso, e l'host di un utente normale non partirebbe. Se la
// sessione non parte comunque, il terminale apre la shell normale con
// l'errore sopra, e per qualche minuto i terminali non riprovano ptscry.

package main

import (
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"io"
	"net"
	"os"
	"os/exec"
	"os/signal"
	"os/user"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"sync/atomic"
	"syscall"
	"time"

	"corewm/internal/comp"
	"corewm/internal/config"
	"corewm/internal/i18n"
)

// prefisso dei nomi delle sessioni dei terminali di Core:WM
const ptyPrefix = "cw-"

var ptyName = regexp.MustCompile(`^cw-[A-Za-z0-9._-]{1,60}$`)

// ptyMode: "on", "server" o "off" ([services] detachable_terminals; senza
// ptscry è "off").
func ptyMode(g config.General) string {
	m := g.Services["detachable_terminals"]
	if m == "off" {
		return "off"
	}
	if _, err := exec.LookPath("ptscry"); err != nil {
		return "off"
	}
	if m == "server" {
		return "server"
	}
	return "on"
}

// ptscryState: la cartella di stato di ptscry dell'utente (come la sua
// interfaccia grafica)
func ptscryState() string {
	if d := os.Getenv("XDG_STATE_HOME"); filepath.IsAbs(d) {
		return filepath.Join(d, "ptscry")
	}
	h, _ := os.UserHomeDir()
	return filepath.Join(h, ".local", "state", "ptscry")
}

// ptyConf: la configurazione delle sessioni personali. PTSCRY_CONFIG, se
// c'è, vince; se no ~/.config/ptscry/local.conf, creata come la crea
// l'interfaccia di ptscry (così le sessioni si vedono anche lì).
func ptyConf() string {
	if p := os.Getenv("PTSCRY_CONFIG"); p != "" {
		return p
	}
	cd, err := os.UserConfigDir()
	if err != nil {
		return ""
	}
	conf := filepath.Join(cd, "ptscry", "local.conf")
	if _, err := os.Stat(conf); err == nil {
		return conf
	}
	st := ptscryState()
	if strings.ContainsAny(st, "\n\r") || os.MkdirAll(st, 0o700) != nil || os.MkdirAll(filepath.Dir(conf), 0o700) != nil {
		return ""
	}
	body := "[global]\nsocket_dir = " + filepath.Join(st, "run") + "\naudit_log = " + filepath.Join(st, "audit.log") +
		"\nrecord_dir = " + filepath.Join(st, "rec") + "\nsession_lifecycle = persistent_per_user\n"
	if os.WriteFile(conf, []byte(body), 0o600) != nil {
		return ""
	}
	return conf
}

// confValue: il valore di una chiave di [global] in un file di ptscry ("" se manca)
func confValue(path, key string) string {
	b, err := os.ReadFile(path)
	if err != nil {
		return ""
	}
	sez := "global"
	for _, l := range strings.Split(string(b), "\n") {
		l = strings.TrimSpace(l)
		if i := strings.Index(l, "#"); i >= 0 {
			l = strings.TrimSpace(l[:i])
		}
		if strings.HasPrefix(l, "[") && strings.HasSuffix(l, "]") {
			sez = strings.TrimSpace(l[1 : len(l)-1])
			continue
		}
		if k, v, ok := strings.Cut(l, "="); ok && sez == "global" && strings.TrimSpace(k) == key {
			return strings.Trim(strings.TrimSpace(v), `"'`)
		}
	}
	return ""
}

// ptscryCmd: ptscry con l'ambiente della modalità (sessioni personali:
// PTSCRY_STANDALONE=1, host dell'utente, configurazione dell'utente).
func ptscryCmd(mode string, args ...string) *exec.Cmd {
	c := exec.Command("ptscry", args...)
	env := []string{}
	for _, e := range os.Environ() {
		if !strings.HasPrefix(e, "PTSCRY_STANDALONE=") && !strings.HasPrefix(e, "PTSCRY_CONFIG=") {
			env = append(env, e)
		}
	}
	if mode != "server" {
		env = append(env, "PTSCRY_STANDALONE=1")
		if conf := ptyConf(); conf != "" {
			env = append(env, "PTSCRY_CONFIG="+conf)
		}
	} else if p := os.Getenv("PTSCRY_CONFIG"); p != "" {
		env = append(env, "PTSCRY_CONFIG="+p)
	}
	c.Env = env
	return c
}

// --- ptscry che non parte: per un po' i terminali vanno senza ---------------
const ptyPausa = 10 * time.Minute

func ptyFailFile() string { return filepath.Join(ptyStateDir(), "unavailable") }

// ptyUnavailable: l'ultimo avvio di una sessione è fallito da poco
func ptyUnavailable() bool {
	fi, err := os.Stat(ptyFailFile())
	return err == nil && time.Since(fi.ModTime()) < ptyPausa
}

func markPtyFailed(msg string) {
	if os.MkdirAll(ptyStateDir(), 0o700) == nil {
		os.WriteFile(ptyFailFile(), []byte(msg+"\n"), 0o600)
	}
}

// ultimaRiga: tiene l'ultima riga non vuota scritta (al massimo 1 KiB)
type ultimaRiga struct{ b []byte }

func (u *ultimaRiga) Write(p []byte) (int, error) {
	u.b = append(u.b, p...)
	if len(u.b) > 4096 {
		u.b = u.b[len(u.b)-4096:]
	}
	return len(p), nil
}

func (u *ultimaRiga) String() string {
	r := strings.Split(strings.TrimSpace(strings.ReplaceAll(string(u.b), "\r", "")), "\n")
	l := strings.TrimSpace(r[len(r)-1])
	if len(l) > 1024 {
		l = l[:1024]
	}
	return l
}

// plainShell: al posto di questo processo, la shell dell'utente
func plainShell() {
	sh := os.Getenv("SHELL")
	if sh == "" {
		sh = "/bin/sh"
	}
	syscall.Exec(sh, []string{sh}, os.Environ())
	// Exec è fallito: almeno sh
	syscall.Exec("/bin/sh", []string{"sh"}, os.Environ())
}

// stato dei terminali: chi mostra la sessione (pid del terminale e del
// collegamento) e se è stata sganciata
type ptyState struct {
	Terminal int  `json:"terminal_pid"`
	Wrapper  int  `json:"wrapper_pid"`
	Detached bool `json:"detached"`
}

func ptyStateDir() string {
	d := os.Getenv("XDG_STATE_HOME")
	if d == "" {
		h, _ := os.UserHomeDir()
		d = filepath.Join(h, ".local", "state")
	}
	return filepath.Join(d, "corewm", "pty")
}

func readPtyState(name string) (ptyState, bool) {
	var s ptyState
	b, err := os.ReadFile(filepath.Join(ptyStateDir(), name+".json"))
	if err != nil || json.Unmarshal(b, &s) != nil {
		return ptyState{}, false
	}
	return s, true
}

func writePtyState(name string, s ptyState) error {
	if err := os.MkdirAll(ptyStateDir(), 0o700); err != nil {
		return err
	}
	b, _ := json.Marshal(s)
	tmp := filepath.Join(ptyStateDir(), "."+name+".tmp")
	if err := os.WriteFile(tmp, b, 0o600); err != nil {
		return err
	}
	return os.Rename(tmp, filepath.Join(ptyStateDir(), name+".json"))
}

func removePtyState(name string) { os.Remove(filepath.Join(ptyStateDir(), name+".json")) }

// alive: il processo esiste ancora
func alive(pid int) bool {
	if pid <= 0 {
		return false
	}
	err := syscall.Kill(pid, 0)
	return err == nil || errors.Is(err, syscall.EPERM)
}

// newPtyName: cw-<data>-<caso>
func newPtyName() string {
	b := make([]byte, 3)
	rand.Read(b)
	return ptyPrefix + time.Now().Format("0102-150405") + "-" + hex.EncodeToString(b)
}

// hostSocket: dove ascolta l'host delle sessioni personali (come ptscry:
// $XDG_RUNTIME_DIR/ptscry/host.sock)
func hostSocket() string {
	if d := confValue(ptyConf(), "socket_dir"); d != "" {
		return filepath.Join(strings.ReplaceAll(d, "%u", strconv.Itoa(os.Getuid())), "host.sock")
	}
	if os.Getuid() == 0 {
		return "/run/ptscry/0/host.sock"
	}
	if x := os.Getenv("XDG_RUNTIME_DIR"); x != "" {
		return filepath.Join(x, "ptscry", "host.sock")
	}
	return filepath.Join("/tmp", "ptscry-"+strconv.Itoa(os.Getuid()), "host.sock")
}

func hostUp() bool {
	c, err := net.DialTimeout("unix", hostSocket(), time.Second)
	if err != nil {
		return false
	}
	c.Close()
	return true
}

// ptyUnit: l'unità systemd dell'host (nome nuovo: la vecchia
// corewm-ptscry-host poteva girare con la configurazione di sistema)
const ptyUnit = "corewm-ptscry-user"

// ensurePtyHost: l'host delle sessioni personali gira come servizio systemd
// dell'utente, fuori dalla sessione grafica (logind non lo chiude all'uscita;
// con il linger resta anche dopo l'ultimo logout). Senza systemd lo avvia
// ptscry stesso (sopravvive al logout solo con KillUserProcesses=no).
func ensurePtyHost(mode string) {
	if mode == "server" || hostUp() {
		return
	}
	// già avviato e non ancora in ascolto: non si riprova a ogni terminale
	if exec.Command("systemctl", "--user", "is-active", "--quiet", ptyUnit+".service").Run() == nil {
		for i := 0; i < 40 && !hostUp(); i++ {
			time.Sleep(50 * time.Millisecond)
		}
		return
	}
	exe, err := exec.LookPath("ptscry")
	if err != nil {
		return
	}
	if exe, err = filepath.Abs(exe); err != nil {
		return
	}
	sr, err := exec.LookPath("systemd-run")
	if err != nil {
		return
	}
	// un'unità rimasta da un host terminato si toglie prima
	exec.Command("systemctl", "--user", "reset-failed", ptyUnit+".service").Run()
	args := []string{"--user", "--quiet", "--collect", "--unit=" + ptyUnit,
		"--description=ptscry host (Core:WM detachable terminals)", "--setenv=PTSCRY_STANDALONE=1"}
	if conf := ptyConf(); conf != "" {
		args = append(args, "--setenv=PTSCRY_CONFIG="+conf)
	}
	for _, k := range []string{"PATH", "LANG", "SSH_AUTH_SOCK"} {
		if v := os.Getenv(k); v != "" {
			args = append(args, "--setenv="+k+"="+v)
		}
	}
	args = append(args, exe, "host")
	if exec.Command(sr, args...).Run() != nil {
		return
	}
	for i := 0; i < 40 && !hostUp(); i++ {
		time.Sleep(50 * time.Millisecond)
	}
}

// PtySession: una sessione di un terminale di Core:WM.
type PtySession struct {
	Name     string    `json:"name"`
	Attached int       `json:"attached"`
	Detached bool      `json:"detached"`
	Terminal int       `json:"terminal_pid,omitempty"` // la finestra che la mostra
	Created  time.Time `json:"created"`
	Last     time.Time `json:"last_activity"`
	Cmd      string    `json:"cmd"`
	Cwd      string    `json:"cwd,omitempty"`
}

// ptyList: le sessioni cw-* di ptscry, con lo stato di Core:WM; toglie lo
// stato delle sessioni che non ci sono più.
func ptyList(mode string) ([]PtySession, error) {
	out, err := ptscryCmd(mode, "list", "-j").Output()
	if err != nil {
		return nil, i18n.Errorf("ptscry list: %v", err)
	}
	return ptyMerge(out)
}

func ptyMerge(out []byte) ([]PtySession, error) {
	var r struct {
		Sessions []struct {
			Name     string    `json:"name"`
			Attached int       `json:"attached"`
			Created  time.Time `json:"created"`
			Last     time.Time `json:"last_activity"`
			Cmd      string    `json:"cmd"`
			Cwd      string    `json:"cwd"`
		} `json:"sessions"`
	}
	if err := json.Unmarshal(out, &r); err != nil {
		return nil, i18n.Errorf("ptscry list: %v", err)
	}
	seen := map[string]bool{}
	l := []PtySession{}
	for _, s := range r.Sessions {
		if !ptyName.MatchString(s.Name) {
			continue
		}
		seen[s.Name] = true
		p := PtySession{Name: s.Name, Attached: s.Attached, Created: s.Created, Last: s.Last, Cmd: ptyCmdline(s.Cmd), Cwd: s.Cwd}
		st, ok := readPtyState(s.Name)
		if ok && alive(st.Wrapper) {
			p.Terminal = st.Terminal
		}
		// sganciata: nessun client collegato e nessuna finestra
		p.Detached = s.Attached == 0 && p.Terminal == 0
		l = append(l, p)
	}
	if ents, err := os.ReadDir(ptyStateDir()); err == nil {
		for _, e := range ents {
			n := strings.TrimSuffix(e.Name(), ".json")
			if strings.HasSuffix(e.Name(), ".json") && !seen[n] {
				if st, ok := readPtyState(n); !ok || !alive(st.Wrapper) {
					removePtyState(n)
				}
			}
		}
	}
	sort.Slice(l, func(i, j int) bool { return l[i].Created.Before(l[j].Created) })
	return l, nil
}

// lingerOn: logind tiene il gestore systemd dell'utente dopo il logout.
func lingerOn() bool {
	u, err := user.Current()
	if err != nil {
		return false
	}
	if _, err := os.Stat(filepath.Join("/var/lib/systemd/linger", u.Username)); err == nil {
		return true
	}
	out, err := exec.Command("loginctl", "show-user", u.Username, "-p", "Linger", "--value").Output()
	return err == nil && strings.TrimSpace(string(out)) == "yes"
}

// openPtyTerminal apre il terminale predefinito collegato alla sessione.
func openPtyTerminal(g config.General, name string) error {
	ctl, err := os.Executable()
	if err != nil {
		ctl = "corewmctl"
	}
	term := strings.TrimSpace(g.Terminal)
	if term == "" {
		term = "foot"
	}
	f := strings.Fields(term)
	cmd := config.TerminalWith(f[0], name, ctl, "pty", "run", name)
	// le opzioni scritte dopo il terminale nelle impostazioni restano
	if len(f) > 1 {
		cmd = append([]string{cmd[0]}, append(f[1:], cmd[1:]...)...)
	}
	return detached(cmd[0], cmd[1:]...)
}

// cmdTerm: il terminale predefinito (Mod+Invio, linguetta, anello).
func cmdTerm(args []string) error {
	g, err := config.Load()
	if err != nil {
		return err
	}
	if ptyMode(g) == "off" || ptyUnavailable() {
		t := strings.TrimSpace(g.Terminal)
		if t == "" {
			t = "foot"
		}
		return detached("sh", "-c", t)
	}
	name := newPtyName()
	if len(args) > 0 {
		name = args[0]
		if !ptyName.MatchString(name) {
			return i18n.Errorf("invalid terminal session name: %s (cw-…)", name)
		}
	}
	return openPtyTerminal(g, name)
}

func cmdPty(args []string) error {
	if len(args) == 0 {
		return i18n.Errorf("pty run|list|detach|attach|kill|env|linger")
	}
	g, err := config.Load()
	if err != nil {
		return err
	}
	mode := ptyMode(g)
	needName := func() (string, error) {
		if len(args) < 2 || !ptyName.MatchString(args[1]) {
			return "", i18n.Errorf("pty %s NAME (cw-…)", args[0])
		}
		return args[1], nil
	}
	switch args[0] {
	case "run":
		name, err := needName()
		if err != nil {
			return err
		}
		if mode == "off" {
			return i18n.Errorf("detachable terminals are off (ptscry missing or [services] detachable_terminals = off)")
		}
		return ptyRun(mode, name)
	case "list":
		if mode == "off" {
			if jsonOut {
				return printJSON(map[string]any{"enabled": false, "sessions": []PtySession{}})
			}
			return nil
		}
		// l'ultimo avvio fallito, se recente: perché i terminali vanno senza
		guasto := ""
		if ptyUnavailable() {
			b, _ := os.ReadFile(ptyFailFile())
			guasto = strings.TrimSpace(string(b))
			if !jsonOut {
				os.Stderr.WriteString(i18n.Sprintf("terminals without ptscry until %s: %s", func() string {
					fi, _ := os.Stat(ptyFailFile())
					return fi.ModTime().Add(ptyPausa).Format("15:04")
				}(), guasto) + "\n")
			}
		}
		l, err := ptyList(mode)
		if err != nil {
			return err
		}
		if jsonOut {
			return printJSON(map[string]any{"enabled": true, "mode": mode, "linger": lingerOn(), "sessions": l, "unavailable": guasto})
		}
		for _, s := range l {
			stato := "attached"
			if s.Detached {
				stato = "detached"
			}
			cwd := s.Cwd
			if cwd == "" {
				cwd = "-"
			}
			os.Stdout.WriteString(s.Name + "\t" + stato + "\t" + cwd + "\t" + s.Cmd + "\n")
		}
		return nil
	case "detach":
		return ptyDetach(mode, args[1:])
	case "attach":
		name, err := needName()
		if err != nil {
			return err
		}
		if mode == "off" {
			return i18n.Errorf("detachable terminals are off (ptscry missing or [services] detachable_terminals = off)")
		}
		if err := ptscryCmd(mode, "status", name).Run(); err != nil {
			return i18n.Errorf("no terminal session %s", name)
		}
		return openPtyTerminal(g, name)
	case "kill":
		name, err := needName()
		if err != nil {
			return err
		}
		if mode == "off" {
			return nil
		}
		removePtyState(name)
		if out, err := ptscryCmd(mode, "kill", name).CombinedOutput(); err != nil {
			return i18n.Errorf("ptscry kill: %s", strings.TrimSpace(string(out)))
		}
		return nil
	case "env":
		name := os.Getenv("PTSCRY_SESSION")
		if len(args) > 1 {
			name = args[1]
		}
		if !ptyName.MatchString(name) {
			return i18n.Errorf("not in a detachable terminal of Core:WM")
		}
		st, ok := readPtyState(name)
		if !ok || !alive(st.Wrapper) {
			return i18n.Errorf("no terminal window shows the session %s", name)
		}
		b, err := os.ReadFile(filepath.Join("/proc", strconv.Itoa(st.Wrapper), "environ"))
		if err != nil {
			return err
		}
		os.Stdout.WriteString(ptyEnvScript(b))
		return nil
	case "linger":
		if len(args) < 2 {
			if lingerOn() {
				os.Stdout.WriteString("on\n")
			} else {
				os.Stdout.WriteString("off\n")
			}
			return nil
		}
		verb := map[string]string{"on": "enable-linger", "off": "disable-linger"}[args[1]]
		if verb == "" {
			return i18n.Errorf("pty linger on|off")
		}
		// per sé stessi lo concede polkit (org.freedesktop.login1.set-self-linger)
		if out, err := exec.Command("loginctl", verb).CombinedOutput(); err != nil {
			return i18n.Errorf("loginctl %s: %s", verb, strings.TrimSpace(string(out)))
		}
		return nil
	}
	return i18n.Errorf("pty run|list|detach|attach|kill|env|linger")
}

// ptyEnv: l'ambiente della sessione grafica che serve alla shell. ptscry dà
// alle sessioni quello del suo host (avviato magari in un login precedente) o,
// con il server di sistema, uno minimo: senza queste variabili le app grafiche
// aperte dal terminale non trovano il display.
var ptyEnv = []string{
	"WAYLAND_DISPLAY", "DISPLAY", "XAUTHORITY", "COREWM_SOCK",
	"XDG_RUNTIME_DIR", "DBUS_SESSION_BUS_ADDRESS",
	"XDG_CURRENT_DESKTOP", "XDG_SESSION_TYPE", "XDG_SESSION_DESKTOP",
	"XDG_DATA_DIRS", "XDG_CONFIG_DIRS", "PATH", "SSH_AUTH_SOCK",
	"COREWM_OWN_BUS", "COREWM_USER_BUS", "XDG_SESSION_ID", "XDG_VTNR",
	"QT_QPA_PLATFORM", "QT_QPA_PLATFORMTHEME", "QT_WAYLAND_DISABLE_WINDOWDECORATION",
	"GTK_THEME", "XCURSOR_THEME", "XCURSOR_SIZE", "MOZ_ENABLE_WAYLAND", "SDL_VIDEODRIVER",
	"CLUTTER_BACKEND", "ELECTRON_OZONE_PLATFORM_HINT", "_JAVA_AWT_WM_NONREPARENTING",
}

// ptyKeep: queste non si tolgono mai, la shell ne ha comunque bisogno
func ptyKeep(k string) bool {
	return k == "PATH" || k == "XDG_RUNTIME_DIR" || k == "DBUS_SESSION_BUS_ADDRESS"
}

// ptyEnvScript: gli export (e unset) da valutare in una shell già aperta.
func ptyEnvScript(environ []byte) string {
	env := map[string]string{}
	for _, kv := range strings.Split(string(environ), "\x00") {
		if k, v, ok := strings.Cut(kv, "="); ok {
			env[k] = v
		}
	}
	var b strings.Builder
	for _, k := range ptyEnv {
		if v := env[k]; v != "" {
			b.WriteString("export " + k + "='" + strings.ReplaceAll(v, "'", `'\''`) + "'\n")
		} else if !ptyKeep(k) {
			b.WriteString("unset " + k + "\n")
		}
	}
	return b.String()
}

// ptyShell: il comando di una sessione nuova, la shell dell'utente con
// l'ambiente di questo terminale. Quello che qui manca si toglie: nell'host
// può essere rimasto il valore di una sessione grafica finita.
func ptyShell(lookup func(string) (string, bool)) []string {
	sh, _ := lookup("SHELL")
	if !filepath.IsAbs(sh) {
		sh = "/bin/sh"
	}
	var via, dai []string
	for _, k := range ptyEnv {
		if v, ok := lookup(k); ok && v != "" {
			dai = append(dai, k+"="+v)
		} else if !ptyKeep(k) {
			via = append(via, "-u", k)
		}
	}
	return append(append(append([]string{"env"}, via...), dai...), sh)
}

// ptyCommands: ptscry accetta sessioni con un comando (allow_command; un
// server può vietarlo, e allora la shell resta con l'ambiente di ptscry).
func ptyCommands(mode string) bool {
	out, err := ptscryCmd(mode, "config").Output()
	if err != nil {
		return true
	}
	for _, l := range strings.Split(string(out), "\n") {
		if f := strings.Fields(l); len(f) == 2 && f[0] == "allow_command" {
			return f[1] != "false"
		}
	}
	return true
}

// ptyCmdline: il comando da mostrare, senza l'ambiente aggiunto da ptyShell.
func ptyCmdline(cmd string) string {
	if strings.HasPrefix(cmd, "env ") {
		return cmd[strings.LastIndex(cmd, " ")+1:]
	}
	return cmd
}

// ptyRun gira dentro la finestra del terminale: collega (o crea) la sessione
// e, quando il collegamento finisce, decide che cosa ne è della sessione.
func ptyRun(mode, name string) error {
	// i tasti di controllo vanno alla sessione, non a questo processo; la
	// chiusura della finestra (SIGHUP) o la fine della sessione grafica
	// (SIGTERM) si annotano
	sig := make(chan os.Signal, 4)
	signal.Notify(sig, syscall.SIGINT, syscall.SIGQUIT, syscall.SIGHUP, syscall.SIGTERM)
	closed := make(chan struct{}, 1)
	c := ptscryCmd(mode, "new", "-A", "-n", name)
	// l'errore di ptscry va nel terminale e, l'ultima riga, nel motivo
	coda := &ultimaRiga{}
	c.Stdin, c.Stdout, c.Stderr = os.Stdin, os.Stdout, io.MultiWriter(os.Stderr, coda)
	started := make(chan struct{})
	go func() {
		for s := range sig {
			if s == syscall.SIGHUP || s == syscall.SIGTERM {
				select {
				case closed <- struct{}{}:
				default:
				}
				// il client si stacca anche se il terminale resta (sgancio
				// senza ION): la sessione no, la decide chi segue
				select {
				case <-started:
					c.Process.Signal(syscall.SIGHUP)
				default:
				}
			}
		}
	}()
	ensurePtyHost(mode)
	// a una sessione che c'è già ci si collega soltanto
	if ptscryCmd(mode, "status", name).Run() != nil && ptyCommands(mode) {
		c.Args = append(c.Args, ptyShell(os.LookupEnv)...)
	}
	if err := writePtyState(name, ptyState{Terminal: os.Getppid(), Wrapper: os.Getpid()}); err != nil {
		return err
	}
	// la sessione compare? (se ptscry esce prima, non è partita)
	var appeared atomic.Bool
	inizio := time.Now()
	runErr := c.Start()
	if runErr == nil {
		close(started)
		fine := make(chan struct{})
		go func() {
			for i := 0; i < 40; i++ {
				select {
				case <-fine:
					return
				case <-time.After(200 * time.Millisecond):
				}
				if ptscryCmd(mode, "status", name).Run() == nil {
					appeared.Store(true)
					os.Remove(ptyFailFile())
					return
				}
			}
		}()
		runErr = c.Wait()
		close(fine)
	}
	// il segnale della chiusura può arrivare un attimo dopo l'uscita del client
	windowClosed := false
	select {
	case <-closed:
		windowClosed = true
	case <-time.After(150 * time.Millisecond):
	}
	st, _ := readPtyState(name)
	mine := st.Wrapper == os.Getpid()
	exists := ptscryCmd(mode, "status", name).Run() == nil
	// altre finestre collegate alla stessa sessione: si lascia a loro
	others := 0
	if exists {
		if l, err := ptyList(mode); err == nil {
			for _, x := range l {
				if x.Name == name {
					others = x.Attached
				}
			}
		}
	}
	switch {
	case !exists:
		// la shell è finita: niente da tenere
		if mine || st.Wrapper == 0 || !alive(st.Wrapper) {
			removePtyState(name)
		}
	case others > 0:
		// la sessione resta all'altra finestra; lo stato, se era il nostro,
		// non dice più chi la mostra
		if mine {
			removePtyState(name)
		}
	case st.Detached:
		// sganciata da Core:WM: la sessione resta, la finestra non c'è più
		writePtyState(name, ptyState{Detached: true})
	case windowClosed:
		// finestra chiusa senza sganciare: come un terminale normale
		removePtyState(name)
		ptscryCmd(mode, "kill", name).Run()
	default:
		// staccata da tastiera (prefisso + d): resta sganciata
		writePtyState(name, ptyState{Detached: true})
	}
	if runErr != nil && !exists && !windowClosed && !appeared.Load() && time.Since(inizio) < 20*time.Second {
		// la sessione non è partita: la shell normale nella stessa finestra,
		// con l'errore sopra (quello di ptscry è già stato scritto), e per
		// qualche minuto i terminali nuovi non riprovano
		var ee *exec.ExitError
		if !errors.As(runErr, &ee) {
			os.Stderr.WriteString(runErr.Error() + "\n")
		}
		motivo := coda.String()
		if motivo == "" {
			motivo = runErr.Error()
		}
		markPtyFailed(motivo)
		os.Stderr.WriteString(i18n.Sprintf("corewmctl: the detachable session did not start: plain shell (no detach); new terminals will not try for %d minutes (corewmctl pty list for details)", int(ptyPausa/time.Minute)) + "\n\n")
		removePtyState(name)
		signal.Reset()
		plainShell()
	}
	return nil
}

// ptyDetach: NOME o --pid PID (il terminale della finestra). Segna la
// sessione come sganciata e chiude la finestra (o il terminale).
func ptyDetach(mode string, args []string) error {
	if mode == "off" {
		return i18n.Errorf("detachable terminals are off (ptscry missing or [services] detachable_terminals = off)")
	}
	name, pid := "", 0
	// --window ID, --app APP --title TITOLO: la finestra (ION) dà il pid
	if len(args) >= 2 && (args[0] == "--window" || args[0] == "--app") {
		ws, err := comp.Windows()
		if err != nil {
			return err
		}
		id, _ := strconv.Atoi(args[1])
		title := ""
		if len(args) >= 4 && args[2] == "--title" {
			title = args[3]
		}
		for _, w := range ws {
			if (args[0] == "--window" && int(w.ID) == id) || (args[0] == "--app" && w.App == args[1] && w.Title == title) {
				pid = w.PID
				break
			}
		}
		if pid <= 0 {
			return i18n.Errorf("no detachable terminal in that window")
		}
		args = []string{"--pid", strconv.Itoa(pid)}
	}
	if len(args) >= 2 && args[0] == "--pid" {
		pid, _ = strconv.Atoi(args[1])
		l, err := ptyList(mode)
		if err != nil {
			return err
		}
		n := 0
		for _, s := range l {
			if s.Terminal == pid && pid > 0 {
				name = s.Name
				n++
			}
		}
		if n > 1 {
			// più finestre in un solo processo (foot --server, gnome-terminal):
			// non si sa quale; da tastiera si sgancia con il prefisso di ptscry
			return i18n.Errorf("several terminal windows share process %d: detach from the keyboard (ptscry prefix, then d)", pid)
		}
		if name == "" {
			return i18n.Errorf("no detachable terminal in process %d", pid)
		}
	} else if len(args) >= 1 && ptyName.MatchString(args[0]) {
		name = args[0]
	} else {
		return i18n.Errorf("pty detach NAME|--pid PID|--window ID|--app APP --title TITLE")
	}
	st, ok := readPtyState(name)
	if !ok || !alive(st.Wrapper) {
		return nil // già sganciata
	}
	st.Detached = true
	if err := writePtyState(name, st); err != nil {
		return err
	}
	// la finestra del terminale si chiude con ION; se non la si trova, il
	// collegamento finisce da solo (SIGHUP) e il terminale con lui
	if ws, err := comp.Windows(); err == nil {
		for _, w := range ws {
			if w.PID == st.Terminal && st.Terminal > 0 {
				return comp.Command("close", map[string]any{"id": w.ID})
			}
		}
	}
	return syscall.Kill(st.Wrapper, syscall.SIGHUP)
}
