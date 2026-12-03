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
		return i18n.Errorf("battery-notify: percentage from 0 to 100")
	}
	urgency, title, text := "normal", i18n.T("cli.battery_low"), i18n.T("cli.battery_low_text", p)
	switch level {
	case "low":
	case "critical":
		urgency, title, text = "critical", i18n.T("cli.battery_critical"), i18n.T("cli.battery_critical_text", p)
	default:
		return i18n.Errorf("battery-notify: low or critical")
	}
	n, err := exec.LookPath("notify-send")
	if err != nil {
		return i18n.Errorf("%s: %s (notify-send not available)", title, text)
	}
	if out, err := exec.Command(n, "-a", "Core:WM", "-u", urgency, "-i", "battery-caution", title, text).CombinedOutput(); err != nil {
		return fmt.Errorf("notify-send: %s", strings.TrimSpace(string(out)))
	}
	return nil
}
