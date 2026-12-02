// corewmctl — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Monitor: elenco, configurazione (modo, posizione, scala, rotazione,
// duplicazione), monitor principale, dove vanno i nuovi, affiancamento.
//
//	corewmctl outputs
//	corewmctl output-set NOME [attivo=on|off] [modo=2560x1440@60] [pos=X,Y] [scala=1.25]
//	                          [rotazione=normal|90|180|270|flipped…] [specchio=NOME|nessuno]
//	corewmctl output-apply JSON          (elenco di oggetti, per le Impostazioni)
//	corewmctl output-primary [NOME]      (senza nome: automatico)
//	corewmctl output-new destra|sinistra|sopra|sotto|duplica
//	corewmctl output-arrange [orizzontale|verticale]
package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"math"
	"strconv"
	"strings"

	"corewm/internal/comp"
)

type monitorInfo struct {
	Nome        string   `json:"nome"`
	Descrizione string   `json:"descrizione"`
	Attivo      bool     `json:"attivo"`
	Specchio    *string  `json:"specchio"`
	Modo        *string  `json:"modo"`
	Modi        []string `json:"modi"`
	Posizione   [2]int   `json:"posizione"`
	Logica      [2]int   `json:"logica"`
	Scala       float64  `json:"scala"`
	// ScalaPropria: scelta per questo monitor (altrimenti vale quella generale)
	ScalaPropria bool   `json:"scala_propria"`
	Rotazione    string `json:"rotazione"`
	Spazio       *int   `json:"spazio"`
}

type statoMonitor struct {
	Primario       *string       `json:"primario"`
	PrimarioScelto *string       `json:"primario_scelto"`
	Nuovi          string        `json:"nuovi"`
	Annidato       bool          `json:"annidato"`
	Elenco         []monitorInfo `json:"elenco"`
}

// modoDa: "2560x1440", "2560x1440@60", "2560x1440@59.95" o "…@59951" (mHz).
func modoDa(s string) (string, error) {
	dim, f, ha := strings.Cut(s, "@")
	w, h, ok := strings.Cut(dim, "x")
	if !ok {
		return "", fmt.Errorf("modo non valido: %s (es. 2560x1440@60)", s)
	}
	if _, err := strconv.Atoi(w); err != nil {
		return "", fmt.Errorf("modo non valido: %s", s)
	}
	if _, err := strconv.Atoi(h); err != nil {
		return "", fmt.Errorf("modo non valido: %s", s)
	}
	mhz := 0
	if ha {
		v, err := strconv.ParseFloat(f, 64)
		if err != nil || v <= 0 {
			return "", fmt.Errorf("frequenza non valida: %s", f)
		}
		if v < 1000 { // in Hz
			v *= 1000
		}
		mhz = int(math.Round(v))
	}
	return fmt.Sprintf("%sx%s@%d", w, h, mhz), nil
}

func comandoMonitor(cmd string, args []string) error {
	if err := richiediION(); err != nil {
		return err
	}
	var st statoMonitor
	chiedi := func(r map[string]any) error {
		var risposta struct {
			Monitor *statoMonitor `json:"monitor"`
		}
		if err := comp.Chiedi(r, &risposta); err != nil {
			return err
		}
		if risposta.Monitor != nil {
			st = *risposta.Monitor
		}
		return nil
	}
	switch cmd {
	case "outputs":
		if err := chiedi(map[string]any{"cmd": "outputs"}); err != nil {
			return err
		}
	case "output-set":
		if len(args) < 2 {
			return errors.New("output-set NOME chiave=valore… (attivo, modo, pos, scala, rotazione, specchio)")
		}
		m := map[string]any{"nome": args[0]}
		for _, a := range args[1:] {
			k, v, ok := strings.Cut(a, "=")
			if !ok {
				return fmt.Errorf("%q: serve chiave=valore", a)
			}
			switch k {
			case "attivo", "on":
				m["attivo"] = v != "off" && v != "false" && v != "no" && v != "0"
			case "modo", "mode":
				mo, err := modoDa(v)
				if err != nil {
					return err
				}
				m["modo"] = mo
			case "pos", "posizione":
				xs, ys, ok := strings.Cut(v, ",")
				x, e1 := strconv.Atoi(strings.TrimSpace(xs))
				y, e2 := strconv.Atoi(strings.TrimSpace(ys))
				if !ok || e1 != nil || e2 != nil {
					return fmt.Errorf("posizione non valida: %s (es. 1920,0)", v)
				}
				m["posizione"] = []int{x, y}
			case "scala", "scale":
				if v == "generale" || v == "auto" {
					m["scala"] = "generale" // quella di Impostazioni → Aspetto
					break
				}
				f, err := strconv.ParseFloat(v, 64)
				if err != nil {
					return fmt.Errorf("scala non valida: %s", v)
				}
				m["scala"] = f
			case "rotazione", "transform":
				m["rotazione"] = v
			case "specchio", "mirror":
				if v == "nessuno" || v == "none" || v == "off" {
					v = ""
				}
				m["specchio"] = v
			default:
				return fmt.Errorf("chiave sconosciuta: %s", k)
			}
		}
		if err := chiedi(map[string]any{"cmd": "output-set", "outputs": []any{m}}); err != nil {
			return err
		}
	case "output-apply":
		if len(args) != 1 {
			return errors.New("output-apply JSON")
		}
		var l []map[string]any
		if err := json.Unmarshal([]byte(args[0]), &l); err != nil {
			return fmt.Errorf("output-apply: JSON non valido: %w", err)
		}
		if err := chiedi(map[string]any{"cmd": "output-set", "outputs": l}); err != nil {
			return err
		}
	case "output-primary":
		nome := ""
		if len(args) > 0 {
			nome = args[0]
		}
		if err := chiedi(map[string]any{"cmd": "output-primary", "nome": nome}); err != nil {
			return err
		}
	case "output-new":
		if len(args) != 1 {
			return errors.New("output-new destra|sinistra|sopra|sotto|duplica")
		}
		if err := chiedi(map[string]any{"cmd": "output-new", "lato": args[0]}); err != nil {
			return err
		}
		return chiedi(map[string]any{"cmd": "outputs"})
	case "output-arrange":
		vert := len(args) > 0 && (args[0] == "verticale" || args[0] == "vertical")
		if err := chiedi(map[string]any{"cmd": "output-arrange", "verticale": vert}); err != nil {
			return err
		}
	}
	if jsonOut {
		return stampaJSON(st)
	}
	stampaMonitor(st)
	return nil
}

func stampaMonitor(st statoMonitor) {
	for _, m := range st.Elenco {
		segni := ""
		if st.Primario != nil && *st.Primario == m.Nome {
			segni += " principale"
		}
		stato := "spento"
		if m.Attivo {
			stato = "acceso"
		}
		if m.Specchio != nil {
			stato = "duplica " + *m.Specchio
		}
		modo := "-"
		if m.Modo != nil {
			modo = *m.Modo
		}
		fmt.Printf("%-10s %-14s %-22s %5d,%-5d scala %.2f %-8s%s\n", m.Nome, stato, modo, m.Posizione[0], m.Posizione[1], m.Scala, m.Rotazione, segni)
	}
	fmt.Printf("monitor nuovi: %s\n", st.Nuovi)
}
