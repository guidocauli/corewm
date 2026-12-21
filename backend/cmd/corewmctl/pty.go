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
//   pty linger [on|off]     i task sganciati sopravvivono al logout (logind)
//
// [services] detachable_terminals: "on" (sessioni personali di ptscry, di
// partenza), "server" (il server ptscry di sistema, con il suo audit) o "off".

package main

import (
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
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

// ptscryCmd: ptscry con l'ambiente della modalità (sessioni personali:
// PTSCRY_STANDALONE=1, host dell'utente).
func ptscryCmd(mode string, args ...string) *exec.Cmd {
	c := exec.Command("ptscry", args...)
	env := []string{}
	for _, e := range os.Environ() {
		if !strings.HasPrefix(e, "PTSCRY_STANDALONE=") {
			env = append(env, e)
		}
	}
	if mode != "server" {
		env = append(env, "PTSCRY_STANDALONE=1")
	}
	c.Env = env
	return c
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

// ensurePtyHost: l'host delle sessioni personali gira come servizio systemd
// dell'utente, fuori dalla sessione grafica (logind non lo chiude all'uscita;
// con il linger resta anche dopo l'ultimo logout). Senza systemd lo avvia
// ptscry stesso (sopravvive al logout solo con KillUserProcesses=no).
func ensurePtyHost(mode string) {
	if mode == "server" || hostUp() {
		return
	}
	// già avviato (con un socket_dir di ptscry che qui non si vede, per
	// esempio): non si riprova a ogni terminale
	if exec.Command("systemctl", "--user", "is-active", "--quiet", "corewm-ptscry-host.service").Run() == nil {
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
	exec.Command("systemctl", "--user", "reset-failed", "corewm-ptscry-host.service").Run()
	args := []string{"--user", "--quiet", "--collect", "--unit=corewm-ptscry-host",
		"--description=ptscry host (Core:WM detachable terminals)", "--setenv=PTSCRY_STANDALONE=1"}
	for _, k := range []string{"PTSCRY_CONFIG", "PATH", "LANG", "SSH_AUTH_SOCK"} {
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
		p := PtySession{Name: s.Name, Attached: s.Attached, Created: s.Created, Last: s.Last, Cmd: s.Cmd, Cwd: s.Cwd}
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
	if ptyMode(g) == "off" {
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
		return i18n.Errorf("pty run|list|detach|attach|kill|linger")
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
		l, err := ptyList(mode)
		if err != nil {
			return err
		}
		if jsonOut {
			return printJSON(map[string]any{"enabled": true, "mode": mode, "linger": lingerOn(), "sessions": l})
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
	return i18n.Errorf("pty run|list|detach|attach|kill|linger")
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
	c.Stdin, c.Stdout, c.Stderr = os.Stdin, os.Stdout, os.Stderr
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
	if err := writePtyState(name, ptyState{Terminal: os.Getppid(), Wrapper: os.Getpid()}); err != nil {
		return err
	}
	runErr := c.Start()
	if runErr == nil {
		close(started)
		runErr = c.Wait()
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
	if runErr != nil && !exists && !windowClosed {
		// la sessione non è partita: che l'errore si veda prima di chiudere
		var ee *exec.ExitError
		if !errors.As(runErr, &ee) {
			os.Stderr.WriteString(runErr.Error() + "\n")
			time.Sleep(3 * time.Second)
		}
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
