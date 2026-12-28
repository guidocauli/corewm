// Package portal — Core:WM — Guido Cauli <guido.cauli@gmail.com>
//
// Il selettore di file comune di Core:WM fuori dalle app: corewmctl choose
// (script e programmi) e il portale dei file (corewmctl portal, il backend
// org.freedesktop.impl.portal.FileChooser di xdg-desktop-portal), così ogni
// app della sessione sceglie file e cartelle con lo stesso selettore delle
// app di Core:WM. Il selettore è la configurazione Quickshell scegli/,
// avviata con qs e le richieste nell'ambiente.
package portal

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"syscall"
	"time"

	"corewm/internal/i18n"
)

// Modo del selettore.
const (
	ModeOpen   = "file"
	ModeFolder = "cartella"
	ModeSave   = "salva"
)

// Filter è un tipo di file: un nome e i suoi modelli (*.png).
type Filter struct {
	Name     string   `json:"nome"`
	Patterns []string `json:"modelli"`
}

// Request è una scelta da fare.
type Request struct {
	Mode     string
	Title    string
	Folder   string // la cartella iniziale
	Name     string // il nome proposto (salva)
	Multiple bool
	Filters  []Filter
	Filter   int    // il tipo scelto all'inizio
	Parent   string // la finestra che chiede (parent_window del portale)
}

// manicoWayland: l'identificativo xdg-foreign da parent_window
// ("wayland:…"); vuoto per X11 o se l'app non lo dà.
func manicoWayland(p string) string {
	h, ok := strings.CutPrefix(p, "wayland:")
	if !ok || strings.ContainsRune(h, 0) {
		return ""
	}
	return h
}

// ErrCancelled: la scelta è stata annullata.
var ErrCancelled = i18n.Errorf("choice cancelled")

// QMLDir trova la configurazione del selettore: COREWM_SCEGLI_QML, poi
// share/corewm/scegli accanto al programma (~/.local/bin → ~/.local/share).
func QMLDir() (string, error) {
	if d := os.Getenv("COREWM_SCEGLI_QML"); d != "" {
		return d, nil
	}
	var candidati []string
	if exe, err := os.Executable(); err == nil {
		if r, err := filepath.EvalSymlinks(exe); err == nil {
			exe = r
		}
		candidati = append(candidati, filepath.Join(filepath.Dir(filepath.Dir(exe)), "share", "corewm", "scegli"))
	}
	if h, err := os.UserHomeDir(); err == nil {
		candidati = append(candidati, filepath.Join(h, ".local", "share", "corewm", "scegli"))
	}
	candidati = append(candidati, "/usr/local/share/corewm/scegli", "/usr/share/corewm/scegli")
	for _, d := range candidati {
		if _, err := os.Stat(filepath.Join(d, "shell.qml")); err == nil {
			return d, nil
		}
	}
	return "", i18n.Errorf("file chooser not installed (share/corewm/scegli)")
}

// Ready: il selettore di Core:WM si può aprire (configurazione e qs).
func Ready() bool {
	if _, err := QMLDir(); err != nil {
		return false
	}
	_, err := exec.LookPath("qs")
	return err == nil
}

// Choose apre il selettore e aspetta la scelta: i percorsi scelti, o
// ErrCancelled. ctx ferma il selettore (il portale lo chiude con Close).
func Choose(ctx context.Context, r Request) ([]string, error) {
	dir, err := QMLDir()
	if err != nil {
		return nil, err
	}
	if _, err := exec.LookPath("qs"); err != nil {
		return nil, i18n.Errorf("quickshell (qs) not found")
	}
	tmp, err := os.MkdirTemp(os.Getenv("XDG_RUNTIME_DIR"), "corewm-scegli-")
	if err != nil {
		return nil, err
	}
	defer os.RemoveAll(tmp)
	uscita := filepath.Join(tmp, "scelta.json")
	if r.Mode == "" {
		r.Mode = ModeOpen
	}
	filtri := r.Filters
	if filtri == nil {
		filtri = []Filter{}
	}
	// il tipo scelto all'inizio va per primo
	if r.Filter > 0 && r.Filter < len(filtri) {
		f := append([]Filter{filtri[r.Filter]}, filtri[:r.Filter]...)
		filtri = append(f, filtri[r.Filter+1:]...)
	}
	tipi, _ := json.Marshal(filtri)
	multipli := "0"
	if r.Multiple && r.Mode == ModeOpen {
		multipli = "1"
	}
	cmd := exec.CommandContext(ctx, "qs", "-p", filepath.Join(dir, "shell.qml"))
	cmd.Env = append(os.Environ(),
		"COREWM_SCEGLI_MODO="+r.Mode,
		"COREWM_SCEGLI_TITOLO="+r.Title,
		"COREWM_SCEGLI_CARTELLA="+r.Folder,
		"COREWM_SCEGLI_NOME="+r.Name,
		"COREWM_SCEGLI_MULTIPLI="+multipli,
		"COREWM_SCEGLI_TIPI="+string(tipi),
		"COREWM_SCEGLI_USCITA="+uscita,
		// ION aggancia il selettore alla finestra che ha chiesto il file
		"COREWM_SCEGLI_GENITORE="+manicoWayland(r.Parent),
	)
	if os.Getenv("COREWM_CTL") == "" {
		if exe, err := os.Executable(); err == nil {
			cmd.Env = append(cmd.Env, "COREWM_CTL="+exe)
		}
	}
	// chiudere il selettore chiude anche i processi che ha avviato
	cmd.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
	cmd.Cancel = func() error { return syscall.Kill(-cmd.Process.Pid, syscall.SIGTERM) }
	cmd.WaitDelay = 2 * time.Second
	// i messaggi di Quickshell servono solo se il selettore non parte
	var msg strings.Builder
	cmd.Stdout, cmd.Stderr = nil, &limitato{b: &msg, n: 4096}
	errRun := cmd.Run()
	if ctx.Err() != nil {
		return nil, ErrCancelled
	}
	b, err := os.ReadFile(uscita)
	if errors.Is(err, os.ErrNotExist) {
		if errRun != nil {
			return nil, i18n.Errorf("file chooser: %v: %s", errRun, lastLine(msg.String()))
		}
		return nil, ErrCancelled
	}
	if err != nil {
		return nil, err
	}
	var scelti []string
	if err := json.Unmarshal(b, &scelti); err != nil {
		return nil, err
	}
	var buoni []string
	for _, p := range scelti {
		if p = strings.TrimSpace(p); p != "" && filepath.IsAbs(p) {
			buoni = append(buoni, filepath.Clean(p))
		}
	}
	if len(buoni) == 0 {
		return nil, ErrCancelled
	}
	return buoni, nil
}

// globDiMime: i modelli dei nomi di file di un tipo MIME (image/png,
// image/*) dal database shared-mime-info (globs2).
func globDiMime(tipo string) []string {
	tipo = strings.ToLower(strings.TrimSpace(tipo))
	var dirs []string
	if d := os.Getenv("XDG_DATA_HOME"); d != "" {
		dirs = append(dirs, d)
	} else if h, err := os.UserHomeDir(); err == nil {
		dirs = append(dirs, filepath.Join(h, ".local", "share"))
	}
	ds := os.Getenv("XDG_DATA_DIRS")
	if ds == "" {
		ds = "/usr/local/share:/usr/share"
	}
	dirs = append(dirs, filepath.SplitList(ds)...)
	visti := map[string]bool{}
	var r []string
	for _, d := range dirs {
		f, err := os.Open(filepath.Join(d, "mime", "globs2"))
		if err != nil {
			continue
		}
		s := bufio.NewScanner(f)
		for s.Scan() {
			c := strings.SplitN(s.Text(), ":", 4)
			if len(c) < 3 || strings.HasPrefix(c[0], "#") {
				continue
			}
			m, g := c[1], c[2]
			if m != tipo && !(strings.HasSuffix(tipo, "/*") && strings.HasPrefix(m, strings.TrimSuffix(tipo, "*"))) {
				continue
			}
			if !visti[g] {
				visti[g] = true
				r = append(r, g)
			}
		}
		f.Close()
	}
	return r
}

// limitato tiene i primi n byte scritti.
type limitato struct {
	b *strings.Builder
	n int
}

func (l *limitato) Write(p []byte) (int, error) {
	if r := l.n - l.b.Len(); r > 0 {
		if len(p) < r {
			r = len(p)
		}
		l.b.Write(p[:r])
	}
	return len(p), nil
}

func lastLine(s string) string {
	s = strings.TrimSpace(s)
	if i := strings.LastIndexByte(s, '\n'); i >= 0 {
		s = s[i+1:]
	}
	return s
}
