// Package comp: client dell'IPC di corewm-ion, il compositore di Core:WM.
//
// Il compositore pubblica il percorso del socket nella variabile COREWM_SOCK;
// il protocollo è una richiesta JSON per riga e una risposta JSON per riga.
//
// Core:WM — Guido Cauli <guido.cauli@gmail.com>
// Licenza GPL-3.0
package comp

import (
	"bufio"
	"encoding/json"
	"errors"
	"fmt"
	"net"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"
	"time"

	"corewm/internal/i18n"
)

// Spazio di lavoro come lo vede la shell.
type Space struct {
	Number  int    `json:"number"`
	Name    string `json:"name"`
	Active  bool   `json:"active"`
	Visible bool   `json:"visible"`
	// Uscita: il monitor che lo mostra; Principale: è il monitor principale.
	Output string `json:"output,omitempty"`
	Main   bool   `json:"primary,omitempty"`
	// Uscite: tutti i monitor che lo mostrano (con una riga per monitor).
	Outputs []string `json:"outputs,omitempty"`
	Urgent  bool     `json:"urgent"`
	Windows int      `json:"windows,omitempty"`
}

// Finestra del compositore.
type Window struct {
	ID uint64 `json:"id"`
	// PID: il processo del client Wayland (0 se non si sa)
	PID      int    `json:"pid,omitempty"`
	Title    string `json:"title"`
	App      string `json:"app"`
	Space    int    `json:"workspace"`
	Floating bool   `json:"floating"`
	// Monitor della riga della finestra; Massimizzata e Minimizzata come in ION.
	Monitor   string `json:"monitor,omitempty"`
	Maximized bool   `json:"maximized,omitempty"`
	Minimized bool   `json:"minimized,omitempty"`
	// Corpo: dove si vede il contenuto [x, y, w, h] (coordinate globali)
	Body []int `json:"body,omitempty"`
	// Tassello: la finestra con barra e contorno di ION
	Tile     *Rect `json:"tile,omitempty"`
	Activate bool  `json:"active"`
	Urgent   bool  `json:"urgent"`
	// Captured: tastiera catturata (console remote, VM); Hung: il client non
	// risponde al ping da più di 5 s
	Captured bool `json:"captured,omitempty"`
	Hung     bool `json:"hung,omitempty"`
	// Used: ordine d'uso, più alto più recente
	Used uint64 `json:"used,omitempty"`
}

// Rect: rettangolo in coordinate globali.
type Rect struct {
	X int `json:"x"`
	Y int `json:"y"`
	W int `json:"width"`
	H int `json:"height"`
}

// Stato è l'evento mandato a chi segue il compositore.
type State struct {
	Workspaces []Space   `json:"workspaces"`
	Windows    []Window  `json:"windows"`
	Keyboard   *Keyboard `json:"keyboard,omitempty"`
	Pointer    string    `json:"pointer,omitempty"` // il monitor sotto il puntatore
}

// Keyboard: i layout di tastiera di ION e quello attivo.
type Keyboard struct {
	Layouts []Layout `json:"layouts"`
	Active  int      `json:"active"`
}

// Layout: codice di keyboard_layout (it, us…), variante e nome xkb.
type Layout struct {
	Code    string `json:"code"`
	Variant string `json:"variant"`
	Name    string `json:"name"`
}

// Socket restituisce il percorso dell'IPC, o "" fuori da corewm-ion.
func Socket() string { return os.Getenv("COREWM_SOCK") }

// Attivo dice se si sta girando dentro corewm-ion (socket raggiungibile).
func Active() bool {
	s := Socket()
	if s == "" {
		return false
	}
	c, err := net.DialTimeout("unix", s, 300*time.Millisecond)
	if err != nil {
		return false
	}
	c.Close()
	return true
}

// Chiedi manda una richiesta e decodifica la risposta in out (se non è nil).
func Ask(request map[string]any, out any) error {
	s := Socket()
	if s == "" {
		return i18n.Errorf("corewm-ion is not running (COREWM_SOCK missing)")
	}
	c, err := net.DialTimeout("unix", s, time.Second)
	if err != nil {
		return err
	}
	defer c.Close()
	_ = c.SetDeadline(time.Now().Add(5 * time.Second))
	b, _ := json.Marshal(request)
	if _, err := c.Write(append(b, '\n')); err != nil {
		return err
	}
	row, err := bufio.NewReader(c).ReadBytes('\n')
	if err != nil {
		return err
	}
	var outcome struct {
		Ok    bool   `json:"ok"`
		Error string `json:"error"`
	}
	if err := json.Unmarshal(row, &outcome); err != nil {
		return i18n.Errorf("invalid reply from corewm-ion: %w", err)
	}
	if !outcome.Ok {
		return errors.New(trION(outcome.Error))
	}
	if out != nil {
		return json.Unmarshal(row, out)
	}
	return nil
}

// Comando manda una richiesta senza risultato.
func Command(cmd string, fields map[string]any) error {
	r := map[string]any{"cmd": cmd}
	for k, v := range fields {
		r[k] = v
	}
	return Ask(r, nil)
}

// Spazi restituisce gli spazi visibili o con finestre.
func Workspaces() ([]Space, error) {
	var r struct {
		Workspaces []Space `json:"workspaces"`
	}
	err := Ask(map[string]any{"cmd": "workspaces"}, &r)
	return r.Workspaces, err
}

// Finestre restituisce le finestre del compositore.
func Windows() ([]Window, error) {
	var r struct {
		Windows []Window `json:"windows"`
	}
	err := Ask(map[string]any{"cmd": "windows"}, &r)
	return r.Windows, err
}

// Segui chiama fn a ogni cambio di stato; ritorna quando il compositore chiude.
func Follow(fn func(State)) error {
	c, err := net.Dial("unix", Socket())
	if err != nil {
		return err
	}
	defer c.Close()
	if _, err := c.Write([]byte(`{"cmd":"subscribe"}` + "\n")); err != nil {
		return err
	}
	s := bufio.NewScanner(c)
	s.Buffer(make([]byte, 0, 1<<16), 1<<24)
	for s.Scan() {
		var st State
		if json.Unmarshal(s.Bytes(), &st) == nil {
			fn(st)
		}
	}
	return s.Err()
}

// PidShell: la shell (qs -c corewm) di questa sessione, cioè un processo qs
// o quickshell dell'utente con il nostro WAYLAND_DISPLAY; 0 se non c'è.
// Con più sessioni Core:WM (più console) "qs ipc" senza --pid parla con la
// shell più vecchia, cioè con quella di un'altra console.
func ShellPid() int {
	display := os.Getenv("WAYLAND_DISPLAY")
	if display == "" {
		return 0
	}
	entries, _ := os.ReadDir("/proc")
	uid := os.Getuid()
	best := 0
	for _, v := range entries {
		pid, err := strconv.Atoi(v.Name())
		if err != nil {
			continue
		}
		dir := filepath.Join("/proc", v.Name())
		if st, err := os.Stat(dir); err != nil || int(st.Sys().(*syscall.Stat_t).Uid) != uid {
			continue
		}
		comm, _ := os.ReadFile(filepath.Join(dir, "comm"))
		switch strings.TrimSpace(string(comm)) {
		case "qs", "quickshell", ".quickshell-wra":
		default:
			continue
		}
		cmd, _ := os.ReadFile(filepath.Join(dir, "cmdline"))
		argv := strings.Split(string(cmd), "\x00")
		shell, ipc := false, false
		for _, a := range argv {
			shell = shell || a == "corewm"
			ipc = ipc || a == "ipc"
		}
		if !shell || ipc {
			continue
		}
		env, _ := os.ReadFile(filepath.Join(dir, "environ"))
		for _, r := range strings.Split(string(env), "\x00") {
			if r == "WAYLAND_DISPLAY="+display && pid > best {
				best = pid
			}
		}
	}
	return best
}

// ArgomentiShell: gli argomenti di qs per chiamare la shell di questa
// sessione (qs ARGOMENTI…).
func ShellArgs(callMsg ...string) []string {
	a := []string{"-c", "corewm", "ipc"}
	if pid := ShellPid(); pid > 0 {
		a = append(a, "--pid", strconv.Itoa(pid))
	}
	return append(append(a, "call"), callMsg...)
}

// trION traduce un errore di corewm-ion (in inglese): il testo intero o la
// forma "prefisso: valore" (es. "invalid mode: 8x8").
func trION(e string) string {
	if t := i18n.Msg(e); t != e {
		return t
	}
	if p, v, ok := strings.Cut(e, ": "); ok {
		if t := i18n.Msg(p + ": %s"); t != p+": %s" {
			return fmt.Sprintf(t, v)
		}
	}
	return e
}
