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
	Name        string   `json:"name"`
	Description string   `json:"description"`
	Active      bool     `json:"active"`
	Mirror      *string  `json:"mirror"`
	Mode        *string  `json:"mode"`
	Modes       []string `json:"modes"`
	Position    [2]int   `json:"position"`
	Logical     [2]int   `json:"logical"`
	Scale       float64  `json:"scale"`
	// ScalaPropria: scelta per questo monitor (altrimenti vale quella generale)
	OwnScale bool   `json:"own_scale"`
	Rotation string `json:"rotation"`
	Space    *int   `json:"workspace"`
}

type monitorState struct {
	Primary       *string       `json:"primary"`
	PrimaryChosen *string       `json:"primary_chosen"`
	NewItems      string        `json:"new_outputs"`
	Nested        bool          `json:"nested"`
	List          []monitorInfo `json:"list"`
}

// modoDa: "2560x1440", "2560x1440@60", "2560x1440@59.95" o "…@59951" (mHz).
func modeFrom(s string) (string, error) {
	dim, f, hasRate := strings.Cut(s, "@")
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
	if hasRate {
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

func cmdMonitor(cmd string, args []string) error {
	if err := requireION(); err != nil {
		return err
	}
	var st monitorState
	ask := func(r map[string]any) error {
		var response struct {
			Monitor *monitorState `json:"monitor"`
		}
		if err := comp.Ask(r, &response); err != nil {
			return err
		}
		if response.Monitor != nil {
			st = *response.Monitor
		}
		return nil
	}
	switch cmd {
	case "outputs":
		if err := ask(map[string]any{"cmd": "outputs"}); err != nil {
			return err
		}
	case "output-set":
		if len(args) < 2 {
			return errors.New("output-set NOME chiave=valore… (attivo, modo, pos, scala, rotazione, specchio)")
		}
		m := map[string]any{"name": args[0]}
		for _, a := range args[1:] {
			k, v, ok := strings.Cut(a, "=")
			if !ok {
				return fmt.Errorf("%q: serve chiave=valore", a)
			}
			switch k {
			case "active", "attivo", "on":
				m["active"] = v != "off" && v != "false" && v != "no" && v != "0"
			case "mode", "modo":
				mo, err := modeFrom(v)
				if err != nil {
					return err
				}
				m["mode"] = mo
			case "pos", "position", "posizione":
				xs, ys, ok := strings.Cut(v, ",")
				x, e1 := strconv.Atoi(strings.TrimSpace(xs))
				y, e2 := strconv.Atoi(strings.TrimSpace(ys))
				if !ok || e1 != nil || e2 != nil {
					return fmt.Errorf("posizione non valida: %s (es. 1920,0)", v)
				}
				m["position"] = []int{x, y}
			case "scale", "scala":
				if v == "general" || v == "generale" || v == "auto" {
					m["scale"] = "general" // quella di Impostazioni → Aspetto
					break
				}
				f, err := strconv.ParseFloat(v, 64)
				if err != nil {
					return fmt.Errorf("scala non valida: %s", v)
				}
				m["scale"] = f
			case "rotation", "rotazione", "transform":
				m["rotation"] = v
			case "mirror", "specchio":
				if v == "none" || v == "nessuno" || v == "off" {
					v = ""
				}
				m["mirror"] = v
			default:
				return fmt.Errorf("chiave sconosciuta: %s", k)
			}
		}
		if err := ask(map[string]any{"cmd": "output-set", "outputs": []any{m}}); err != nil {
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
		if err := ask(map[string]any{"cmd": "output-set", "outputs": l}); err != nil {
			return err
		}
	case "output-primary":
		name := ""
		if len(args) > 0 {
			name = args[0]
		}
		if err := ask(map[string]any{"cmd": "output-primary", "name": name}); err != nil {
			return err
		}
	case "output-new":
		if len(args) != 1 {
			return errors.New("output-new destra|sinistra|sopra|sotto|duplica")
		}
		if err := ask(map[string]any{"cmd": "output-new", "side": args[0]}); err != nil {
			return err
		}
		return ask(map[string]any{"cmd": "outputs"})
	case "output-arrange":
		vertical := len(args) > 0 && (args[0] == "vertical" || args[0] == "verticale")
		if err := ask(map[string]any{"cmd": "output-arrange", "vertical": vertical}); err != nil {
			return err
		}
	}
	if jsonOut {
		return printJSON(st)
	}
	printMonitor(st)
	return nil
}

func printMonitor(st monitorState) {
	for _, m := range st.List {
		marks := ""
		if st.Primary != nil && *st.Primary == m.Name {
			marks += " principale"
		}
		state := "off"
		if m.Active {
			state = "on"
		}
		if m.Mirror != nil {
			state = "duplica " + *m.Mirror
		}
		mode := "-"
		if m.Mode != nil {
			mode = *m.Mode
		}
		fmt.Printf("%-10s %-14s %-22s %5d,%-5d scala %.2f %-8s%s\n", m.Name, state, mode, m.Position[0], m.Position[1], m.Scale, m.Rotation, marks)
	}
	fmt.Printf("monitor nuovi: %s\n", st.NewItems)
}
