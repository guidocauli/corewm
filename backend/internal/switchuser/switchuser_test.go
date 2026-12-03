// cambio_test.go — Guido Cauli <guido.cauli@gmail.com>

package switchuser

import (
	"errors"
	"strings"
	"testing"
)

// finto sistema: display manager, sessioni logind e comandi eseguiti
type fake struct {
	dm       string
	sessions map[string]string // id -> "Class=…\nSeat=…"
	executed []string
	missing  map[string]bool
	failed   map[string]bool
}

func (f *fake) install(t *testing.T) {
	vc, vfind := command, find
	t.Cleanup(func() { command, find = vc, vfind })
	command = func(name string, arg ...string) ([]byte, error) {
		row := name + " " + strings.Join(arg, " ")
		f.executed = append(f.executed, row)
		if f.failed[name] {
			return nil, errors.New("fallito")
		}
		switch {
		case name == "systemctl":
			if f.dm == "" {
				return nil, errors.New("nessun display manager")
			}
			return []byte(f.dm + ".service\n"), nil
		case name == "loginctl" && arg[0] == "list-sessions":
			var b strings.Builder
			for id := range f.sessions {
				b.WriteString(" " + id + " 1000 utente seat0 tty1\n")
			}
			return []byte(b.String()), nil
		case name == "loginctl" && arg[0] == "show-session":
			if s, ok := f.sessions[arg[1]]; ok {
				return []byte(s + "\n"), nil
			}
			return []byte("seat0\n"), nil
		}
		return nil, nil
	}
	find = func(name string) (string, error) {
		if f.missing[name] {
			return "", errors.New("assente")
		}
		return "/usr/bin/" + name, nil
	}
}

func ran(f *fake, begin string) bool {
	for _, e := range f.executed {
		if strings.HasPrefix(e, begin) {
			return true
		}
	}
	return false
}

func TestLightDMAndSDDM(t *testing.T) {
	for _, dm := range []string{"lightdm", "sddm"} {
		f := &fake{dm: dm}
		f.install(t)
		t.Setenv("XDG_SEAT_PATH", "/org/freedesktop/DisplayManager/Seat0")
		st := Detect()
		if !st.Possible || st.Mode != ModeSeat || st.Handler != dm {
			t.Fatalf("%s: %+v", dm, st)
		}
		if err := Change(); err != nil {
			t.Fatal(err)
		}
		if !ran(f, "busctl --system call org.freedesktop.DisplayManager /org/freedesktop/DisplayManager/Seat0 org.freedesktop.DisplayManager.Seat SwitchToGreeter") {
			t.Fatalf("%s: SwitchToGreeter non chiamato: %v", dm, f.executed)
		}
	}
}

func TestLightDMWithoutBus(t *testing.T) {
	f := &fake{dm: "lightdm", failed: map[string]bool{"busctl": true}, missing: map[string]bool{"gdbus": true}}
	f.install(t)
	t.Setenv("XDG_SEAT_PATH", "/org/freedesktop/DisplayManager/Seat0")
	if err := Change(); err != nil {
		t.Fatal(err)
	}
	if !ran(f, "dm-tool switch-to-greeter") {
		t.Fatalf("niente dm-tool: %v", f.executed)
	}
}

func TestGDM(t *testing.T) {
	t.Setenv("XDG_SEAT_PATH", "")
	t.Setenv("XDG_SEAT", "seat0")
	// greeter già aperto: lo si attiva
	f := &fake{dm: "gdm3", sessions: map[string]string{"c1": "Class=greeter\nSeat=seat0", "2": "Class=user\nSeat=seat0"}}
	f.install(t)
	if st := Detect(); st.Mode != ModeGDM || st.Handler != "gdm" {
		t.Fatalf("%+v", st)
	}
	if err := Change(); err != nil {
		t.Fatal(err)
	}
	if !ran(f, "loginctl activate c1") {
		t.Fatalf("greeter non attivato: %v", f.executed)
	}
	// nessun greeter: GDM ne apre uno
	f = &fake{dm: "gdm", sessions: map[string]string{"2": "Class=user\nSeat=seat0"}}
	f.install(t)
	if err := Change(); err != nil {
		t.Fatal(err)
	}
	if !ran(f, "busctl --system call org.gnome.DisplayManager /org/gnome/DisplayManager/LocalDisplayFactory") {
		t.Fatalf("CreateTransientDisplay non chiamato: %v", f.executed)
	}
}

func TestGreetdNo(t *testing.T) {
	t.Setenv("XDG_SEAT_PATH", "")
	f := &fake{dm: "greetd", sessions: map[string]string{"3": "Class=user\nSeat=seat0"}}
	f.install(t)
	st := Detect()
	if st.Possible || st.Reason == "" {
		t.Fatalf("greetd non dovrebbe permetterlo: %+v", st)
	}
	if Change() == nil {
		t.Fatal("Cambia riuscito senza greeter")
	}
}
