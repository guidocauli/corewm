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

func batteryNotify(level, percent string) error {
	p, err := strconv.Atoi(percent)
	if err != nil || p < 0 || p > 100 {
		return fmt.Errorf("battery-notify: percentuale da 0 a 100")
	}
	urgency, title, text := "normal", i18n.T("cli.batteria_bassa"), i18n.T("cli.batteria_bassa_testo", p)
	switch level {
	case "low":
	case "critical":
		urgency, title, text = "critical", i18n.T("cli.batteria_critica"), i18n.T("cli.batteria_critica_testo", p)
	default:
		return fmt.Errorf("battery-notify: low o critical")
	}
	n, err := exec.LookPath("notify-send")
	if err != nil {
		return fmt.Errorf("%s: %s (notify-send non disponibile)", title, text)
	}
	if out, err := exec.Command(n, "-a", "Core:WM", "-u", urgency, "-i", "battery-caution", title, text).CombinedOutput(); err != nil {
		return fmt.Errorf("notify-send: %s", strings.TrimSpace(string(out)))
	}
	return nil
}
