// cambio_test.go — Guido Cauli <guido.cauli@gmail.com>

package cambio

import (
	"errors"
	"strings"
	"testing"
)

// finto sistema: display manager, sessioni logind e comandi eseguiti
type finto struct {
	dm       string
	sessioni map[string]string // id -> "Class=…\nSeat=…"
	eseguiti []string
	assenti  map[string]bool
	falliti  map[string]bool
}

func (f *finto) installa(t *testing.T) {
	vc, vcerca := comando, cerca
	t.Cleanup(func() { comando, cerca = vc, vcerca })
	comando = func(nome string, arg ...string) ([]byte, error) {
		riga := nome + " " + strings.Join(arg, " ")
		f.eseguiti = append(f.eseguiti, riga)
		if f.falliti[nome] {
			return nil, errors.New("fallito")
		}
		switch {
		case nome == "systemctl":
			if f.dm == "" {
				return nil, errors.New("nessun display manager")
			}
			return []byte(f.dm + ".service\n"), nil
		case nome == "loginctl" && arg[0] == "list-sessions":
			var b strings.Builder
			for id := range f.sessioni {
				b.WriteString(" " + id + " 1000 utente seat0 tty1\n")
			}
			return []byte(b.String()), nil
		case nome == "loginctl" && arg[0] == "show-session":
			if s, ok := f.sessioni[arg[1]]; ok {
				return []byte(s + "\n"), nil
			}
			return []byte("seat0\n"), nil
		}
		return nil, nil
	}
	cerca = func(nome string) (string, error) {
		if f.assenti[nome] {
			return "", errors.New("assente")
		}
		return "/usr/bin/" + nome, nil
	}
}

func eseguito(f *finto, inizio string) bool {
	for _, e := range f.eseguiti {
		if strings.HasPrefix(e, inizio) {
			return true
		}
	}
	return false
}

func TestLightDMeSDDM(t *testing.T) {
	for _, dm := range []string{"lightdm", "sddm"} {
		f := &finto{dm: dm}
		f.installa(t)
		t.Setenv("XDG_SEAT_PATH", "/org/freedesktop/DisplayManager/Seat0")
		st := Rileva()
		if !st.Possibile || st.Modo != ModoSeat || st.Gestore != dm {
			t.Fatalf("%s: %+v", dm, st)
		}
		if err := Cambia(); err != nil {
			t.Fatal(err)
		}
		if !eseguito(f, "busctl --system call org.freedesktop.DisplayManager /org/freedesktop/DisplayManager/Seat0 org.freedesktop.DisplayManager.Seat SwitchToGreeter") {
			t.Fatalf("%s: SwitchToGreeter non chiamato: %v", dm, f.eseguiti)
		}
	}
}

func TestLightDMSenzaBus(t *testing.T) {
	f := &finto{dm: "lightdm", falliti: map[string]bool{"busctl": true}, assenti: map[string]bool{"gdbus": true}}
	f.installa(t)
	t.Setenv("XDG_SEAT_PATH", "/org/freedesktop/DisplayManager/Seat0")
	if err := Cambia(); err != nil {
		t.Fatal(err)
	}
	if !eseguito(f, "dm-tool switch-to-greeter") {
		t.Fatalf("niente dm-tool: %v", f.eseguiti)
	}
}

func TestGDM(t *testing.T) {
	t.Setenv("XDG_SEAT_PATH", "")
	t.Setenv("XDG_SEAT", "seat0")
	// greeter già aperto: lo si attiva
	f := &finto{dm: "gdm3", sessioni: map[string]string{"c1": "Class=greeter\nSeat=seat0", "2": "Class=user\nSeat=seat0"}}
	f.installa(t)
	if st := Rileva(); st.Modo != ModoGDM || st.Gestore != "gdm" {
		t.Fatalf("%+v", st)
	}
	if err := Cambia(); err != nil {
		t.Fatal(err)
	}
	if !eseguito(f, "loginctl activate c1") {
		t.Fatalf("greeter non attivato: %v", f.eseguiti)
	}
	// nessun greeter: GDM ne apre uno
	f = &finto{dm: "gdm", sessioni: map[string]string{"2": "Class=user\nSeat=seat0"}}
	f.installa(t)
	if err := Cambia(); err != nil {
		t.Fatal(err)
	}
	if !eseguito(f, "busctl --system call org.gnome.DisplayManager /org/gnome/DisplayManager/LocalDisplayFactory") {
		t.Fatalf("CreateTransientDisplay non chiamato: %v", f.eseguiti)
	}
}

func TestGreetdNo(t *testing.T) {
	t.Setenv("XDG_SEAT_PATH", "")
	f := &finto{dm: "greetd", sessioni: map[string]string{"3": "Class=user\nSeat=seat0"}}
	f.installa(t)
	st := Rileva()
	if st.Possibile || st.Motivo == "" {
		t.Fatalf("greetd non dovrebbe permetterlo: %+v", st)
	}
	if Cambia() == nil {
		t.Fatal("Cambia riuscito senza greeter")
	}
}
