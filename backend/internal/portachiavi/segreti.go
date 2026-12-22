// Appunti sicuri e servizio dei segreti — Core:WM — Guido Cauli <guido.cauli@gmail.com>
package portachiavi

import (
	"bytes"
	"os"
	"os/exec"
	"regexp"
	"strconv"
	"strings"
	"time"

	"corewm/internal/i18n"
)

// --- appunti ---------------------------------------------------------------------

// CopiaSegreta mette il segreto negli appunti, lo toglie dalla cronologia
// (cliphist) e, dopo durata, cancella gli appunti se contengono ancora il
// segreto. Resta in attesa: va eseguita in un processo staccato.
func CopiaSegreta(segreto string, durata time.Duration) error {
	if _, err := exec.LookPath("wl-copy"); err != nil {
		return i18n.Errorf("%s is not installed", "wl-clipboard")
	}
	// wl-copy resta in background a servire gli appunti: niente pipe sulle
	// uscite, altrimenti l'attesa durerebbe quanto la copia
	c := exec.Command("wl-copy")
	c.Stdin = strings.NewReader(segreto)
	if err := c.Run(); err != nil {
		return i18n.Errorf("wl-copy: %v", err)
	}
	// cliphist registra la copia appena wl-paste --watch la vede
	inizio := time.Now()
	for _, attesa := range []time.Duration{400 * time.Millisecond, 1500 * time.Millisecond} {
		time.Sleep(attesa)
		TogliDallaCronologia(segreto)
	}
	time.Sleep(durata - time.Since(inizio))
	if out, err := exec.Command("wl-paste", "--no-newline").Output(); err == nil && string(out) == segreto {
		_ = exec.Command("wl-copy", "--clear").Run()
	}
	TogliDallaCronologia(segreto)
	return nil
}

// TogliDallaCronologia cancella da cliphist le voci recenti uguali al segreto.
func TogliDallaCronologia(segreto string) {
	if _, err := exec.LookPath("cliphist"); err != nil {
		return
	}
	out, err := exec.Command("cliphist", "list").Output()
	if err != nil {
		return
	}
	righe := strings.Split(string(out), "\n")
	if len(righe) > 20 {
		righe = righe[:20]
	}
	for _, r := range righe {
		id, _, ok := strings.Cut(r, "\t")
		if !ok || id == "" {
			continue
		}
		v, err := exec.Command("cliphist", "decode", id).Output()
		if err != nil {
			continue
		}
		if string(v) == segreto || strings.TrimRight(string(v), "\n") == segreto {
			d := exec.Command("cliphist", "delete")
			d.Stdin = strings.NewReader(r + "\n")
			_ = d.Run()
		}
	}
}

// --- servizio dei segreti ------------------------------------------------------------

// ServizioSegreti: chi fornisce org.freedesktop.secrets nella sessione.
type ServizioSegreti struct {
	Attivo     bool   `json:"running"`
	Attivabile bool   `json:"activatable"` // non avviato, ma D-Bus lo avvia alla prima richiesta
	Programma  string `json:"program"`     // gnome-keyring-daemon, keepassxc, kwalletd6…
}

const nomeSegreti = "org.freedesktop.secrets"

// LeggiServizio interroga il bus di sessione (gdbus o busctl).
func LeggiServizio() ServizioSegreti {
	var s ServizioSegreti
	if pid, ok := pidDelNome(nomeSegreti); ok {
		s.Attivo = true
		if b, err := os.ReadFile("/proc/" + strconv.Itoa(pid) + "/comm"); err == nil {
			s.Programma = strings.TrimSpace(string(b))
		}
		return s
	}
	s.Attivabile = attivabile(nomeSegreti)
	return s
}

var numero = regexp.MustCompile(`\d+`)

func pidDelNome(nome string) (int, bool) {
	var out []byte
	var err error
	if _, e := exec.LookPath("gdbus"); e == nil {
		out, err = exec.Command("gdbus", "call", "--session", "--dest", "org.freedesktop.DBus", "--object-path", "/org/freedesktop/DBus",
			"--method", "org.freedesktop.DBus.GetConnectionUnixProcessID", nome).Output()
	} else if _, e := exec.LookPath("busctl"); e == nil {
		out, err = exec.Command("busctl", "--user", "call", "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
			"GetConnectionUnixProcessID", "s", nome).Output()
	} else {
		return 0, false
	}
	if err != nil {
		return 0, false
	}
	m := numero.FindAll(out, -1)
	if len(m) == 0 {
		return 0, false
	}
	n, err := strconv.Atoi(string(m[len(m)-1]))
	return n, err == nil && n > 0
}

func attivabile(nome string) bool {
	var out []byte
	var err error
	if _, e := exec.LookPath("gdbus"); e == nil {
		out, err = exec.Command("gdbus", "call", "--session", "--dest", "org.freedesktop.DBus", "--object-path", "/org/freedesktop/DBus",
			"--method", "org.freedesktop.DBus.ListActivatableNames").Output()
	} else if _, e := exec.LookPath("busctl"); e == nil {
		out, err = exec.Command("busctl", "--user", "call", "org.freedesktop.DBus", "/org/freedesktop/DBus", "org.freedesktop.DBus",
			"ListActivatableNames").Output()
	} else {
		return false
	}
	return err == nil && bytes.Contains(out, []byte(`"`+nome+`"`))
}
