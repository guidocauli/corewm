// corewmctl — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Bluetooth su BlueZ (internal/bt):
//
//	corewmctl bt [status]            adattatore e dispositivi
//	corewmctl bt scan [SECONDI]      ricerca dei vicini (10 s)
//	corewmctl bt pair MAC            abbina, si fida e connette
//	corewmctl bt connect|disconnect|remove MAC
//	corewmctl bt trust MAC on|off    si ricollega da solo
//	corewmctl bt power on|off        accende o spegne l'adattatore
//	corewmctl bt audio MAC           uscita audio predefinita sul dispositivo
//
// «corewmctl bluetooth» resta l'interruttore radio (rfkill) dei tasti Fn.
package main

import (
	"fmt"
	"strconv"
	"strings"

	"corewm/internal/audio"
	"corewm/internal/bt"
	"corewm/internal/i18n"
)

const btForm = "bt [status|scan [SECONDS]|pair MAC|connect MAC|disconnect MAC|remove MAC|trust MAC on|off|power on|off|audio MAC]"

func cmdBt(args []string) error {
	if len(args) == 0 {
		args = []string{"status"}
	}
	if err := bt.Disponibile(); err != nil {
		if args[0] == "status" && jsonOut {
			return printJSON(map[string]any{"available": false, "error": err.Error()})
		}
		return err
	}
	fatto := func(err error) error {
		if err != nil {
			return err
		}
		if jsonOut {
			return printJSON(map[string]any{"ok": true})
		}
		return nil
	}
	switch args[0] {
	case "status":
		a, err := bt.LeggiAdattatore()
		if err != nil {
			return err
		}
		disp := []bt.Dispositivo{}
		if a.Presente {
			if disp, err = bt.Dispositivi(); err != nil {
				return err
			}
		}
		if jsonOut {
			return printJSON(map[string]any{"available": true, "adapter": a, "devices": disp})
		}
		if !a.Presente {
			fmt.Println(i18n.Sprintf("no Bluetooth adapter"))
			return nil
		}
		fmt.Printf("%s %s  powered: %v\n", a.Nome, a.MAC, a.Acceso)
		for _, d := range disp {
			s := ""
			if d.Connesso {
				s = "connected"
			} else if d.Abbinato {
				s = "paired"
			}
			fmt.Printf("  %s  %-10s %s\n", d.MAC, s, d.Nome)
		}
		return nil
	case "scan":
		sec := 10
		if len(args) > 1 {
			if n, err := strconv.Atoi(args[1]); err == nil {
				sec = n
			}
		}
		return fatto(bt.Cerca(sec))
	case "pair", "connect", "disconnect", "remove":
		if err := atLeast(args, 2, btForm); err != nil {
			return err
		}
		m := strings.ToUpper(args[1])
		switch args[0] {
		case "pair":
			// il codice da digitare sul dispositivo (tastiere) esce subito,
			// su una riga a sé, mentre l'abbinamento aspetta
			codice := func(c string) {
				if jsonOut {
					printJSON(map[string]any{"passkey": c})
				} else {
					fmt.Println(i18n.Sprintf("type %s on the device and press Enter", c))
				}
			}
			return fatto(bt.Abbina(m, codice))
		case "remove":
			return fatto(bt.Rimuovi(m))
		}
		return fatto(bt.Collega(m, args[0] == "connect"))
	case "trust":
		if err := atLeast(args, 3, btForm); err != nil {
			return err
		}
		si, err := siNo(args[2])
		if err != nil {
			return err
		}
		return fatto(bt.Fida(strings.ToUpper(args[1]), si))
	case "power":
		if err := atLeast(args, 2, btForm); err != nil {
			return err
		}
		si, err := siNo(args[1])
		if err != nil {
			return err
		}
		return fatto(bt.Accendi(si))
	case "audio":
		if err := atLeast(args, 2, btForm); err != nil {
			return err
		}
		if err := bt.MACValido(args[1]); err != nil {
			return err
		}
		d, err := audio.Detect()
		if err != nil {
			return err
		}
		st, err := d.State()
		if err != nil {
			return err
		}
		pezzo := bt.NomeAudio(args[1])
		for _, o := range st.Outputs {
			if strings.Contains(strings.ToUpper(o.Name), pezzo) {
				id := o.ID
				if d.Name() == "pactl" {
					id = o.Name
				}
				return fatto(d.SetDefault("output", id))
			}
		}
		return i18n.Errorf("the device has no audio output yet: connect it, and check that PipeWire has Bluetooth support")
	}
	return i18n.Errorf("usage: %s", btForm)
}
