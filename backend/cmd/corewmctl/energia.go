// corewmctl — Guido Cauli <guido.cauli@gmail.com>
//
// Avvisi della batteria per ION (battery-notify): testi tradotti, notifica
// attraverso il servizio notifiche della sessione (la shell di Core:WM).

package main

import (
	"fmt"
	"os/exec"
	"strconv"
	"strings"

	"corewm/internal/i18n"
)

func avvisoBatteria(livello, percento string) error {
	p, err := strconv.Atoi(percento)
	if err != nil || p < 0 || p > 100 {
		return fmt.Errorf("battery-notify: percentuale da 0 a 100")
	}
	urgenza, titolo, testo := "normal", i18n.T("cli.batteria_bassa"), i18n.T("cli.batteria_bassa_testo", p)
	switch livello {
	case "low":
	case "critical":
		urgenza, titolo, testo = "critical", i18n.T("cli.batteria_critica"), i18n.T("cli.batteria_critica_testo", p)
	default:
		return fmt.Errorf("battery-notify: low o critical")
	}
	n, err := exec.LookPath("notify-send")
	if err != nil {
		return fmt.Errorf("%s: %s (notify-send non disponibile)", titolo, testo)
	}
	if out, err := exec.Command(n, "-a", "Core:WM", "-u", urgenza, "-i", "battery-caution", titolo, testo).CombinedOutput(); err != nil {
		return fmt.Errorf("notify-send: %s", strings.TrimSpace(string(out)))
	}
	return nil
}
