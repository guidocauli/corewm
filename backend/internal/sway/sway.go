// Package sway: integrazione con Sway per la fase prototipo di Core:WM.
//
// Sway non permette un colore del bordo per singola finestra, ma accetta un
// title_format per finestra con markup Pango: lo usiamo per mettere
// un'etichetta colorata con l'ambiente dell'host nella barra del titolo.
//
// Core:WM — Guido Cauli <guido.cauli@gmail.com>
// Licenza GPL-3.0
package sway

import (
	"bufio"
	"encoding/json"
	"fmt"
	"html"
	"os/exec"
	"regexp"
	"strings"
)

// Nodo è la parte dell'albero di sway che ci serve.
type Nodo struct {
	ID       int64  `json:"id"`
	Nome     string `json:"name"`
	AppID    string `json:"app_id"`
	Tipo     string `json:"type"`
	Focused  bool   `json:"focused"`
	Nodes    []Nodo `json:"nodes"`
	Floating []Nodo `json:"floating_nodes"`
}

// Evento è un evento "window" di swaymsg -t subscribe.
type Evento struct {
	Change    string `json:"change"`
	Container Nodo   `json:"container"`
}

// reHost riconosce utente@host nel titolo di un terminale.
var reHost = regexp.MustCompile(`[A-Za-z0-9._-]+@([A-Za-z0-9][A-Za-z0-9.-]*[A-Za-z0-9])`)

// HostDaTitolo estrae il nome dell'host da un titolo come
// "root@pve-01: ~" o "ssh guido@ldap01.elixirservices.lan". Vuoto se assente.
func HostDaTitolo(titolo string) string {
	m := reHost.FindStringSubmatch(titolo)
	if m == nil {
		return ""
	}
	return m[1]
}

// Albero legge l'albero delle finestre.
func Albero() (Nodo, error) {
	out, err := exec.Command("swaymsg", "-r", "-t", "get_tree").Output()
	if err != nil {
		return Nodo{}, fmt.Errorf("swaymsg get_tree: %w", err)
	}
	var n Nodo
	err = json.Unmarshal(out, &n)
	return n, err
}

// Attiva restituisce la finestra con il focus.
func Attiva(n Nodo) (Nodo, bool) {
	if n.Focused && (n.Tipo == "con" || n.Tipo == "floating_con") {
		return n, true
	}
	for _, f := range append(append([]Nodo{}, n.Nodes...), n.Floating...) {
		if a, ok := Attiva(f); ok {
			return a, true
		}
	}
	return Nodo{}, false
}

// Comando manda un comando a sway.
func Comando(c string) error {
	out, err := exec.Command("swaymsg", c).CombinedOutput()
	if err != nil {
		return fmt.Errorf("swaymsg %q: %v: %s", c, err, strings.TrimSpace(string(out)))
	}
	return nil
}

// Etichetta compone il title_format con un'etichetta colorata davanti al titolo.
// colore è #rrggbb; testo è già nella lingua giusta.
func Etichetta(colore, fondo, testo string) string {
	// apici singoli: sway non interpreta \" dentro una stringa tra virgolette
	return fmt.Sprintf(`<span background='%s' foreground='%s' weight='bold'> %s </span> %%title`,
		html.EscapeString(colore), html.EscapeString(fondo), html.EscapeString(strings.ToUpper(testo)))
}

// Segui ascolta gli eventi delle finestre e chiama fn per ogni finestra nuova
// o con titolo cambiato. Si ferma solo se swaymsg termina.
func Segui(fn func(Nodo)) error {
	cmd := exec.Command("swaymsg", "-r", "-m", "-t", "subscribe", `["window"]`)
	out, err := cmd.StdoutPipe()
	if err != nil {
		return err
	}
	if err := cmd.Start(); err != nil {
		return err
	}
	s := bufio.NewScanner(out)
	s.Buffer(make([]byte, 0, 1<<20), 1<<24)
	for s.Scan() {
		var ev Evento
		if json.Unmarshal(s.Bytes(), &ev) != nil {
			continue
		}
		if ev.Change == "new" || ev.Change == "title" {
			fn(ev.Container)
		}
	}
	return cmd.Wait()
}

// Foglie restituisce tutte le finestre dell'albero.
func Foglie(n Nodo) []Nodo {
	var out []Nodo
	if (n.Tipo == "con" || n.Tipo == "floating_con") && len(n.Nodes) == 0 {
		out = append(out, n)
	}
	for _, f := range n.Nodes {
		out = append(out, Foglie(f)...)
	}
	for _, f := range n.Floating {
		out = append(out, Foglie(f)...)
	}
	return out
}

// spazioSway è un workspace come lo descrive swaymsg -t get_workspaces.
type spazioSway struct {
	Num     int    `json:"num"`
	Name    string `json:"name"`
	Focused bool   `json:"focused"`
	Visible bool   `json:"visible"`
	Urgent  bool   `json:"urgent"`
}

// Spazio ha gli stessi campi di comp.Spazio: la shell non vede differenze.
type Spazio struct {
	Numero   int    `json:"numero"`
	Nome     string `json:"nome"`
	Attivo   bool   `json:"attivo"`
	Visibile bool   `json:"visibile"`
	Urgente  bool   `json:"urgente"`
}

// Spazi restituisce i workspace di sway.
func Spazi() ([]Spazio, error) {
	out, err := exec.Command("swaymsg", "-r", "-t", "get_workspaces").Output()
	if err != nil {
		return nil, fmt.Errorf("swaymsg get_workspaces: %w", err)
	}
	var ws []spazioSway
	if err := json.Unmarshal(out, &ws); err != nil {
		return nil, err
	}
	l := make([]Spazio, 0, len(ws))
	for _, w := range ws {
		l = append(l, Spazio{Numero: w.Num, Nome: w.Name, Attivo: w.Focused, Visibile: w.Visible, Urgente: w.Urgent})
	}
	return l, nil
}

// SeguiSpazi chiama fn con l'elenco aggiornato a ogni evento di workspace o
// finestra (le finestre urgenti cambiano lo stato degli spazi).
func SeguiSpazi(fn func([]Spazio)) error {
	if l, err := Spazi(); err == nil {
		fn(l)
	}
	cmd := exec.Command("swaymsg", "-r", "-m", "-t", "subscribe", `["workspace","window"]`)
	out, err := cmd.StdoutPipe()
	if err != nil {
		return err
	}
	if err := cmd.Start(); err != nil {
		return err
	}
	s := bufio.NewScanner(out)
	s.Buffer(make([]byte, 0, 1<<20), 1<<24)
	for s.Scan() {
		if l, err := Spazi(); err == nil {
			fn(l)
		}
	}
	return cmd.Wait()
}
