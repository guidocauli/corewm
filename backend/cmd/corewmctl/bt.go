// corewmctl — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Bluetooth su BlueZ (internal/bt):
//
//	corewmctl bt [status]            adattatore e dispositivi
//	corewmctl bt scan [SECONDI]      ricerca dei vicini (10 s)
//	corewmctl bt pair MAC            abbina, si fida e connette
//	corewmctl bt visible on|off      visibile per 3 minuti, per abbinare dal telefono
//	corewmctl bt agent               le domande degli abbinamenti, per la shell
//	corewmctl bt enable              attiva bluetooth.service (con autorizzazione)
//	corewmctl bt connect|disconnect|remove MAC
//	corewmctl bt trust MAC on|off    si ricollega da solo
//	corewmctl bt power on|off        accende o spegne l'adattatore
//	corewmctl bt audio MAC           uscita audio predefinita sul dispositivo
//
// «corewmctl bluetooth» resta l'interruttore radio (rfkill) dei tasti Fn.
package main

import (
	"bufio"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"strconv"
	"strings"
	"time"

	"corewm/internal/audio"
	"corewm/internal/bt"
	"corewm/internal/i18n"
)

const btForm = "bt [status|scan [SECONDS]|pair MAC|visible on|off|enable|connect MAC|disconnect MAC|remove MAC|trust MAC on|off|power on|off|audio MAC]"

func cmdBt(args []string) error {
	if len(args) == 0 {
		args = []string{"status"}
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
		a, disp, err := bt.Stato()
		if err != nil {
			if jsonOut {
				motivo := bt.NonRisponde
				var e *bt.ErrBluez
				if errors.As(err, &e) {
					motivo = e.Motivo
				}
				return printJSON(map[string]any{"available": false, "reason": motivo, "error": err.Error()})
			}
			return err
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
	case "agent":
		return bt.Agente(os.Stdin, os.Stdout)
	case "enable":
		return fatto(attivaBluetooth())
	case "visible":
		if err := atLeast(args, 2, btForm); err != nil {
			return err
		}
		si, err := siNo(args[1])
		if err != nil {
			return err
		}
		return fatto(bt.Visibile(si, 180))
	case "pair", "connect", "disconnect", "remove":
		if err := atLeast(args, 2, btForm); err != nil {
			return err
		}
		m := strings.ToUpper(args[1])
		switch args[0] {
		case "pair":
			// dal terminale le domande si fanno lì; dalla shell (--json) le
			// mostra lei, con il suo agente
			var chiede bt.Chiede
			if !jsonOut {
				chiede = domandeDaTerminale
			}
			avviso, err := bt.Abbina(m, chiede)
			if err != nil {
				return err
			}
			if jsonOut {
				return printJSON(map[string]any{"ok": true, "warning": avviso})
			}
			if avviso != "" {
				fmt.Println(avviso)
			}
			return nil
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
		if si {
			// spento dai tasti o dalla modalità aereo: prima la radio
			_, _ = setRadio("bluetooth", false)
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

// attivaBluetooth: bluetooth.service subito e a ogni avvio
func attivaBluetooth() error {
	if !bt.Installato() {
		return &bt.ErrBluez{Motivo: bt.MancaBluez}
	}
	c := exec.Command("systemctl", "enable", "--now", "bluetooth.service")
	if os.Getuid() != 0 {
		if _, err := exec.LookPath("pkexec"); err != nil {
			return i18n.Errorf("pkexec not found: polkit is needed")
		}
		c = exec.Command("pkexec", c.Args...)
	}
	if out, err := c.CombinedOutput(); err != nil {
		var ee *exec.ExitError
		if errors.As(err, &ee) && (ee.ExitCode() == 126 || ee.ExitCode() == 127) {
			return i18n.Errorf("authorization denied")
		}
		if t := strings.TrimSpace(string(out)); t != "" {
			return errors.New(t)
		}
		return err
	}
	for range 25 {
		if _, _, err := bt.Stato(); err == nil {
			return nil
		}
		time.Sleep(200 * time.Millisecond)
	}
	return &bt.ErrBluez{Motivo: bt.NonRisponde}
}

// domandeDaTerminale: l'abbinamento da riga di comando
func domandeDaTerminale(d bt.Domanda, rispondi func(bt.Risposta)) {
	leggi := func() string {
		r, _ := bufio.NewReader(os.Stdin).ReadString('\n')
		return strings.TrimSpace(r)
	}
	si := func() {
		r := strings.ToLower(leggi())
		rispondi(bt.Risposta{ID: d.ID, Si: r == "y" || r == "yes" || r == "s" || r == "si" || r == "sì"})
	}
	switch d.Tipo {
	case bt.Mostra:
		fmt.Println(i18n.Sprintf("type %s on the device and press Enter", d.Codice))
	case bt.Conferma:
		fmt.Print(i18n.Sprintf("does %s show the code %s? [y/n] ", d.Nome, d.Codice))
		go si()
	case bt.Consenti, bt.Servizio:
		fmt.Print(i18n.Sprintf("allow %s? [y/n] ", d.Nome))
		go si()
	case bt.ChiediPIN, bt.ChiediNum:
		fmt.Print(i18n.Sprintf("PIN or code of %s: ", d.Nome))
		go func() { rispondi(bt.Risposta{ID: d.ID, Si: true, Valore: leggi()}) }()
	}
}
