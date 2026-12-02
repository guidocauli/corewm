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
	Urgente    bool   `json:"urgente"`
	Finestre   int    `json:"finestre,omitempty"`
}

// Finestra del compositore.
type Finestra struct {
	ID         uint64 `json:"id"`
	Titolo     string `json:"titolo"`
	App        string `json:"app"`
	Spazio     int    `json:"spazio"`
	Fluttuante bool   `json:"fluttuante"`
	Attiva     bool   `json:"attiva"`
	Urgente    bool   `json:"urgente"`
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
