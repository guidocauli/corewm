// cambio.go — Guido Cauli <guido.cauli@gmail.com>
//
// Cambio utente: si torna alla schermata di accesso del login manager
// lasciando aperta (e bloccata) questa sessione.
//
//   - LightDM e SDDM: org.freedesktop.DisplayManager.Seat.SwitchToGreeter
//     sul percorso in $XDG_SEAT_PATH (con dm-tool come ripiego per LightDM).
//   - GDM: si attiva la sessione del greeter sullo stesso seat, se c'è;
//     altrimenti GDM ne apre una (LocalDisplayFactory.CreateTransientDisplay).
//   - Altri: una sessione logind di classe greeter sullo stesso seat.
//
// greetd, ly e la console non hanno un greeter da raggiungere: il cambio
// utente lì non c'è (si apre un'altra sessione da un'altra console).

package switchuser

import (
	"context"
	"errors"
	"os"
	"os/exec"
	"strings"
	"time"

	"corewm/internal/i18n"
)

// Modi del cambio utente.
const (
	ModeSeat   = "seat"   // LightDM, SDDM
	ModeGDM    = "gdm"    // GDM
	ModeLogind = "logind" // greeter qualsiasi visibile a logind
)

// Stato dice se il cambio utente si può fare e come.
type State struct {
	Possible bool   `json:"possible"`
	Handler  string `json:"handler"` // lightdm, sddm, gdm, greetd… ("" = sconosciuto)
	Mode     string `json:"mode,omitempty"`
	Reason   string `json:"reason,omitempty"`
	greeter  string // sessione logind del greeter (modo logind o gdm)
}

// comando è sostituibile nei test.
var command = func(name string, arg ...string) ([]byte, error) {
	ctx, stop := context.WithTimeout(context.Background(), 10*time.Second)
	defer stop()
	return exec.CommandContext(ctx, name, arg...).Output()
}

var find = exec.LookPath

// gestore: il login manager del sistema (display-manager.service di systemd).
func handler() string {
	out, err := command("systemctl", "show", "display-manager.service", "-p", "Id", "--value")
	if err != nil {
		return ""
	}
	id := strings.TrimSpace(strings.TrimSuffix(strings.TrimSpace(string(out)), ".service"))
	if id == "gdm3" {
		id = "gdm"
	}
	return id
}

// seat di questa sessione (seat0 se non si sa)
func currentSeat() string {
	if s := os.Getenv("XDG_SEAT"); s != "" {
		return s
	}
	if id := os.Getenv("XDG_SESSION_ID"); id != "" {
		if out, err := command("loginctl", "show-session", id, "-p", "Seat", "--value"); err == nil {
			if s := strings.TrimSpace(string(out)); s != "" {
				return s
			}
		}
	}
	return "seat0"
}

// sessioneGreeter: una sessione logind di classe greeter sullo stesso seat.
func greeterSession() string {
	out, err := command("loginctl", "list-sessions", "--no-legend")
	if err != nil {
		return ""
	}
	seat := currentSeat()
	for _, row := range strings.Split(string(out), "\n") {
		c := strings.Fields(row)
		if len(c) == 0 {
			continue
		}
		info, err := command("loginctl", "show-session", c[0], "-p", "Class", "-p", "Seat")
		if err != nil {
			continue
		}
		v := map[string]string{}
		for _, r := range strings.Split(string(info), "\n") {
			if k, x, ok := strings.Cut(strings.TrimSpace(r), "="); ok {
				v[k] = x
			}
		}
		if v["Class"] == "greeter" && (v["Seat"] == "" || v["Seat"] == seat) {
			return c[0]
		}
	}
	return ""
}

// Rileva dice se e come si può cambiare utente da questa sessione.
func Detect() State {
	g := handler()
	st := State{Handler: g}
	if p := os.Getenv("XDG_SEAT_PATH"); strings.HasPrefix(p, "/org/freedesktop/DisplayManager/") && g != "gdm" {
		st.Possible, st.Mode = true, ModeSeat
		return st
	}
	if g == "lightdm" {
		if _, err := find("dm-tool"); err == nil {
			st.Possible, st.Mode = true, ModeSeat
			return st
		}
	}
	if g == "gdm" {
		st.Possible, st.Mode, st.greeter = true, ModeGDM, greeterSession()
		return st
	}
	if s := greeterSession(); s != "" {
		st.Possible, st.Mode, st.greeter = true, ModeLogind, s
		return st
	}
	switch g {
	case "greetd", "ly", "":
		st.Reason = i18n.Msg("the login manager has no screen to return to: open another session from another console (Ctrl+Alt+F2…)")
	default:
		st.Reason = i18n.Sprintf("%s does not allow switching user from an open session", g)
	}
	return st
}

// chiamaBus: un metodo D-Bus di sistema senza argomenti, con busctl o gdbus.
func callBus(dest, path, iface, method string) error {
	if _, err := find("busctl"); err == nil {
		if _, err := command("busctl", "--system", "call", dest, path, iface, method); err == nil {
			return nil
		} else if _, gerr := find("gdbus"); gerr != nil {
			return errMsg("busctl", err)
		}
	}
	if _, err := find("gdbus"); err == nil {
		if _, err := command("gdbus", "call", "--system", "--dest", dest, "--object-path", path, "--method", iface+"."+method); err != nil {
			return errMsg("gdbus", err)
		}
		return nil
	}
	return i18n.Errorf("busctl (systemd) or gdbus (glib2) is required to talk to the login manager")
}

func errMsg(who string, err error) error {
	var e *exec.ExitError
	if errors.As(err, &e) && len(e.Stderr) > 0 {
		return errors.New(who + ": " + strings.TrimSpace(string(e.Stderr)))
	}
	return errors.New(who + ": " + err.Error())
}

// Cambia porta alla schermata di accesso (la sessione resta aperta: la
// shell la blocca prima).
func Change() error {
	st := Detect()
	if !st.Possible {
		return errors.New(st.Reason)
	}
	switch st.Mode {
	case ModeSeat:
		if p := os.Getenv("XDG_SEAT_PATH"); p != "" {
			err := callBus("org.freedesktop.DisplayManager", p, "org.freedesktop.DisplayManager.Seat", "SwitchToGreeter")
			if err == nil {
				return nil
			}
			if _, e := find("dm-tool"); e != nil {
				return err
			}
		}
		if _, err := command("dm-tool", "switch-to-greeter"); err != nil {
			return errMsg("dm-tool", err)
		}
		return nil
	case ModeGDM:
		if st.greeter != "" {
			if _, err := command("loginctl", "activate", st.greeter); err == nil {
				return nil
			}
		}
		return callBus("org.gnome.DisplayManager", "/org/gnome/DisplayManager/LocalDisplayFactory",
			"org.gnome.DisplayManager.LocalDisplayFactory", "CreateTransientDisplay")
	default:
		if _, err := command("loginctl", "activate", st.greeter); err != nil {
			return errMsg("loginctl", err)
		}
		return nil
	}
}
