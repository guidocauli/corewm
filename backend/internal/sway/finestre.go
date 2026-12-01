// Elenco delle finestre visibili, per le decorazioni disegnate dalla shell.
//
// Core:WM — Guido Cauli <guido.cauli@gmail.com>
// Licenza GPL-3.0
package sway

import (
	"bufio"
	"encoding/json"
	"os/exec"
	"time"
)

// Rett è un rettangolo in pixel.
type Rett struct {
	X int `json:"x"`
	Y int `json:"y"`
	W int `json:"width"`
	H int `json:"height"`
}

func (r Rett) interseca(o Rett) bool {
	return r.X < o.X+o.W && o.X < r.X+r.W && r.Y < o.Y+o.H && o.Y < r.Y+r.H
}

// nodoAlbero è un nodo completo dell'albero di sway.
type nodoAlbero struct {
	ID         int64  `json:"id"`
	Nome       string `json:"name"`
	Tipo       string `json:"type"`
	AppID      string `json:"app_id"`
	Layout     string `json:"layout"`
	Focused    bool   `json:"focused"`
	Urgent     bool   `json:"urgent"`
	Sticky     bool   `json:"sticky"`
	Fullscreen int    `json:"fullscreen_mode"`
	Pid        int    `json:"pid"`
	Rect       Rett   `json:"rect"`
	Deco       Rett   `json:"deco_rect"`
	Corrente   string `json:"current_workspace"`
	Proprieta  *struct {
		Classe string `json:"class"`
	} `json:"window_properties"`
	Nodes    []nodoAlbero `json:"nodes"`
	Floating []nodoAlbero `json:"floating_nodes"`
}

// Finestra è una finestra visibile con la sua barra del titolo.
type Finestra struct {
	ID         int64  `json:"id"`
	Titolo     string `json:"titolo"`
	App        string `json:"app"`
	Fluttuante bool   `json:"fluttuante"`
	Attiva     bool   `json:"attiva"`
	Urgente    bool   `json:"urgente"`
	Fissa      bool   `json:"fissa"`
	Uscita     string `json:"uscita"`
	// Barra: la barra del titolo, relativa all'uscita (schermo)
	Barra Rett `json:"barra"`
	// Corpo: la finestra intera (barra compresa), in coordinate globali
	Corpo Rett `json:"corpo"`
	// Origine dell'uscita in coordinate globali, per convertire
	Origine Rett `json:"origine"`
	// Coperta: la barra è sotto un'altra finestra; la shell non la disegna
	Coperta bool `json:"coperta"`
	// Host: il nome dell'host riconosciuto nel titolo (vuoto se nessuno);
	// Stato, Colore e Tipo li riempie chi conosce l'inventario
	Host   string `json:"host"`
	Stato  string `json:"stato"`
	Colore string `json:"colore"`
	Tipo   string `json:"tipo"`
}

// Finestre legge l'albero e restituisce le finestre degli spazi visibili,
// esclusi schermo intero e schede (tabbed/stacked), che restano a sway.
func Finestre() ([]Finestra, error) {
	out, err := exec.Command("swaymsg", "-r", "-t", "get_tree").Output()
	if err != nil {
		return nil, err
	}
	var radice nodoAlbero
	if err := json.Unmarshal(out, &radice); err != nil {
		return nil, err
	}
	return finestreDa(radice), nil
}

func finestreDa(radice nodoAlbero) []Finestra {
	elenco := []Finestra{}
	for _, uscita := range radice.Nodes {
		if uscita.Tipo != "output" || uscita.Nome == "__i3" {
			continue
		}
		for _, ws := range uscita.Nodes {
			if ws.Tipo != "workspace" || ws.Nome != uscita.Corrente {
				continue
			}
			var tessere, fluttuanti []Finestra
			if ws.Layout == "tabbed" || ws.Layout == "stacked" {
				// spazio intero a schede: le barre le disegna sway
			} else {
				for _, c := range ws.Nodes {
					raccogli(c, false, uscita, &tessere)
				}
			}
			for _, f := range ws.Floating {
				raccogli(f, true, uscita, &fluttuanti)
			}
			// le fluttuanti stanno sopra le tessere; tra fluttuanti vale
			// l'ordine dell'albero (l'ultima è in cima)
			for i := range tessere {
				for _, s := range fluttuanti {
					if tessere[i].Barra2().interseca(s.Corpo) {
						tessere[i].Coperta = true
					}
				}
			}
			for i := range fluttuanti {
				for _, s := range fluttuanti[i+1:] {
					if fluttuanti[i].Barra2().interseca(s.Corpo) {
						fluttuanti[i].Coperta = true
					}
				}
			}
			elenco = append(elenco, tessere...)
			elenco = append(elenco, fluttuanti...)
		}
	}
	return elenco
}

// Barra2 restituisce la barra in coordinate globali.
func (f Finestra) Barra2() Rett {
	return Rett{X: f.Barra.X + f.Origine.X, Y: f.Barra.Y + f.Origine.Y, W: f.Barra.W, H: f.Barra.H}
}

func raccogli(n nodoAlbero, fluttuante bool, uscita nodoAlbero, out *[]Finestra) {
	if n.Pid > 0 && len(n.Nodes) == 0 {
		if n.Fullscreen != 0 || n.Deco.H <= 0 {
			return
		}
		app := n.AppID
		if app == "" && n.Proprieta != nil {
			app = n.Proprieta.Classe
		}
		corpo := Rett{X: n.Rect.X, Y: n.Rect.Y - n.Deco.H, W: n.Rect.W, H: n.Rect.H + n.Deco.H}
		*out = append(*out, Finestra{
			ID: n.ID, Titolo: n.Nome, App: app, Fluttuante: fluttuante,
			Attiva: n.Focused, Urgente: n.Urgent, Fissa: n.Sticky,
			Uscita: uscita.Nome, Origine: uscita.Rect, Corpo: corpo,
			Barra: Rett{X: n.Rect.X - uscita.Rect.X, Y: n.Rect.Y - n.Deco.H - uscita.Rect.Y, W: n.Rect.W, H: n.Deco.H},
			Host:  HostDaTitolo(n.Nome),
		})
		return
	}
	// le schede impilate hanno barre affiancate: le disegna sway
	if n.Layout == "tabbed" || n.Layout == "stacked" {
		return
	}
	for _, c := range n.Nodes {
		raccogli(c, fluttuante, uscita, out)
	}
	for _, c := range n.Floating {
		raccogli(c, true, uscita, out)
	}
}

// SeguiFinestre chiama fn con l'elenco aggiornato all'avvio e a ogni
// cambiamento di finestre, spazi o schermi (raggruppando gli eventi vicini).
func SeguiFinestre(fn func([]Finestra)) error {
	cmd := exec.Command("swaymsg", "-r", "-m", "-t", "subscribe", `["window","workspace","output"]`)
	uscita, err := cmd.StdoutPipe()
	if err != nil {
		return err
	}
	if err := cmd.Start(); err != nil {
		return err
	}
	eventi := make(chan struct{}, 64)
	go func() {
		s := bufio.NewScanner(uscita)
		s.Buffer(make([]byte, 0, 1<<20), 1<<24)
		for s.Scan() {
			eventi <- struct{}{}
		}
		close(eventi)
	}()
	invia := func() {
		if l, err := Finestre(); err == nil {
			fn(l)
		}
	}
	invia()
	for range eventi {
		// raccoglie gli eventi arrivati nei prossimi 25 ms
		attesa := time.After(25 * time.Millisecond)
	raccolta:
		for {
			select {
			case _, ok := <-eventi:
				if !ok {
					break raccolta
				}
			case <-attesa:
				break raccolta
			}
		}
		invia()
	}
	return cmd.Wait()
}
