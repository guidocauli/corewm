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
)

// Spazio di lavoro come lo vede la shell.
type Spazio struct {
	Numero   int    `json:"numero"`
	Nome     string `json:"nome"`
	Attivo   bool   `json:"attivo"`
	Visibile bool   `json:"visibile"`
	// Uscita: il monitor che lo mostra; Principale: è il monitor principale.
	Uscita     string `json:"uscita,omitempty"`
	Principale bool   `json:"principale,omitempty"`
	// Uscite: tutti i monitor che lo mostrano (con una riga per monitor).
	Uscite   []string `json:"uscite,omitempty"`
	Urgente  bool     `json:"urgente"`
	Finestre int      `json:"finestre,omitempty"`
}

// Finestra del compositore.
type Finestra struct {
	ID         uint64 `json:"id"`
	Titolo     string `json:"titolo"`
	App        string `json:"app"`
	Spazio     int    `json:"spazio"`
	Fluttuante bool   `json:"fluttuante"`
	// Monitor della riga della finestra; Massimizzata e Minimizzata come in ION.
	Monitor      string `json:"monitor,omitempty"`
	Massimizzata bool   `json:"massimizzata,omitempty"`
	Minimizzata  bool   `json:"minimizzata,omitempty"`
	// Corpo: dove si vede il contenuto [x, y, w, h] (coordinate globali)
	Corpo   []int `json:"corpo,omitempty"`
	Attiva  bool  `json:"attiva"`
	Urgente bool  `json:"urgente"`
}

// Stato è l'evento mandato a chi segue il compositore.
type Stato struct {
	Spazi    []Spazio   `json:"spazi"`
	Finestre []Finestra `json:"finestre"`
}

// Socket restituisce il percorso dell'IPC, o "" fuori da corewm-ion.
func Socket() string { return os.Getenv("COREWM_SOCK") }

// Attivo dice se si sta girando dentro corewm-ion (socket raggiungibile).
func Attivo() bool {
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
func Chiedi(richiesta map[string]any, out any) error {
	s := Socket()
	if s == "" {
		return errors.New("corewm-ion non è in esecuzione (manca COREWM_SOCK)")
	}
	c, err := net.DialTimeout("unix", s, time.Second)
	if err != nil {
		return err
	}
	defer c.Close()
	_ = c.SetDeadline(time.Now().Add(5 * time.Second))
	b, _ := json.Marshal(richiesta)
	if _, err := c.Write(append(b, '\n')); err != nil {
		return err
	}
	riga, err := bufio.NewReader(c).ReadBytes('\n')
	if err != nil {
		return err
	}
	var esito struct {
		Ok     bool   `json:"ok"`
		Errore string `json:"errore"`
	}
	if err := json.Unmarshal(riga, &esito); err != nil {
		return fmt.Errorf("risposta non valida da corewm-ion: %w", err)
	}
	if !esito.Ok {
		return errors.New(esito.Errore)
	}
	if out != nil {
		return json.Unmarshal(riga, out)
	}
	return nil
}

// Comando manda una richiesta senza risultato.
func Comando(cmd string, campi map[string]any) error {
	r := map[string]any{"cmd": cmd}
	for k, v := range campi {
		r[k] = v
	}
	return Chiedi(r, nil)
}

// Spazi restituisce gli spazi visibili o con finestre.
func Spazi() ([]Spazio, error) {
	var r struct {
		Spazi []Spazio `json:"spazi"`
	}
	err := Chiedi(map[string]any{"cmd": "workspaces"}, &r)
	return r.Spazi, err
}

// Finestre restituisce le finestre del compositore.
func Finestre() ([]Finestra, error) {
	var r struct {
		Finestre []Finestra `json:"finestre"`
	}
	err := Chiedi(map[string]any{"cmd": "windows"}, &r)
	return r.Finestre, err
}

// Segui chiama fn a ogni cambio di stato; ritorna quando il compositore chiude.
func Segui(fn func(Stato)) error {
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
		var st Stato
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
func PidShell() int {
	display := os.Getenv("WAYLAND_DISPLAY")
	if display == "" {
		return 0
	}
	voci, _ := os.ReadDir("/proc")
	uid := os.Getuid()
	migliore := 0
	for _, v := range voci {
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
			if r == "WAYLAND_DISPLAY="+display && pid > migliore {
				migliore = pid
			}
		}
	}
	return migliore
}

// ArgomentiShell: gli argomenti di qs per chiamare la shell di questa
// sessione (qs ARGOMENTI…).
func ArgomentiShell(chiamata ...string) []string {
	a := []string{"-c", "corewm", "ipc"}
	if pid := PidShell(); pid > 0 {
		a = append(a, "--pid", strconv.Itoa(pid))
	}
	return append(append(a, "call"), chiamata...)
}
