// corewmctl — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Data e ora, lingua, utenti (internal/sistema), per Impostazioni → Sistema:
//
//	corewmctl system time | timezones
//	corewmctl system time-set [--timezone Z] [--ntp on|off] [--time "AAAA-MM-GG HH:MM"]
//	corewmctl system locale
//	corewmctl system locale-set LANG [FORMATI]
//	corewmctl system keymap-set LAYOUT
//	corewmctl system users
//	corewmctl system user-add NOME [--full NOME] [--admin] < password
//	corewmctl system user-del NOME [--home]
//	corewmctl system user-admin NOME on|off
//	corewmctl system user-password NOME < password
//	corewmctl system user-name NOME "Nome completo"
//
// Le operazioni sugli utenti si fanno da root: corewmctl si rilancia con
// pkexec (una richiesta per operazione) e passa lo stdin.
package main

import (
	"bytes"
	"errors"
	"io"
	"os"
	"os/exec"
	"os/user"
	"strings"

	"corewm/internal/i18n"
	"corewm/internal/sistema"
)

const systemForm = "system time|timezones|time-set|locale|locale-set|keymap-set|users|user-add|user-del|user-admin|user-password|user-name …"

func cmdSystem(args []string) error {
	if len(args) == 0 {
		return i18n.Errorf("usage: corewmctl %s", systemForm)
	}
	fatto := func(err error) error {
		if err != nil {
			return err
		}
		if jsonOut {
			return printJSON(map[string]bool{"ok": true})
		}
		return nil
	}
	arg := func(i int) string {
		if i < len(args) {
			return args[i]
		}
		return ""
	}
	switch args[0] {
	case "time":
		o, err := sistema.LeggiOra()
		if err != nil && o.Fuso == "" {
			return err
		}
		return printJSON(o)
	case "timezones":
		l, err := sistema.Fusi()
		if err != nil {
			return err
		}
		return printJSON(l)
	case "time-set":
		for i := 1; i < len(args); i++ {
			v := arg(i + 1)
			var err error
			switch args[i] {
			case "--timezone":
				err = sistema.ImpostaFuso(v)
			case "--ntp":
				err = sistema.ImpostaNTP(v == "on")
			case "--time":
				err = sistema.ImpostaOra(v)
			default:
				return i18n.Errorf("unknown option: %s", args[i])
			}
			if err != nil {
				return err
			}
			i++
		}
		return fatto(nil)
	case "locale":
		l, err := sistema.LeggiLingua()
		if err != nil && l.Lang == "" {
			return err
		}
		return printJSON(l)
	case "locale-set":
		return fatto(sistema.ImpostaLingua(arg(1), arg(2)))
	case "keymap-set":
		return fatto(sistema.ImpostaTastiera(arg(1)))
	case "users":
		u, err := sistema.Utenti("/etc/passwd", "/etc/group")
		if err != nil {
			return err
		}
		return printJSON(map[string]any{"users": u, "admin_group": sistema.GruppoAdmin("/etc/group")})
	case "user-add", "user-del", "user-admin", "user-password", "user-name":
		if os.Geteuid() != 0 {
			return comeRoot("system", args)
		}
		chi := chiHaChiesto()
		nome := arg(1)
		switch args[0] {
		case "user-add":
			completo, admin := "", false
			for i := 2; i < len(args); i++ {
				switch args[i] {
				case "--full":
					completo = arg(i + 1)
					i++
				case "--admin":
					admin = true
				}
			}
			pw, err := leggiPassword()
			if err != nil {
				return err
			}
			return fatto(sistema.AggiungiUtente(nome, completo, pw, admin))
		case "user-del":
			return fatto(sistema.TogliUtente(nome, chi, arg(2) == "--home"))
		case "user-admin":
			return fatto(sistema.Amministratore(nome, chi, arg(2) == "on"))
		case "user-password":
			pw, err := leggiPassword()
			if err != nil {
				return err
			}
			return fatto(sistema.Password(nome, pw))
		case "user-name":
			return fatto(sistema.NomeCompleto(nome, arg(2)))
		}
	}
	return i18n.Errorf("usage: corewmctl %s", systemForm)
}

func leggiPassword() (string, error) {
	b, err := io.ReadAll(io.LimitReader(os.Stdin, 4096))
	if err != nil {
		return "", err
	}
	return strings.TrimRight(string(b), "\r\n"), nil
}

// chi ha chiesto l'operazione (sotto pkexec: PKEXEC_UID)
func chiHaChiesto() string {
	if id := os.Getenv("PKEXEC_UID"); id != "" {
		if u, err := user.LookupId(id); err == nil {
			return u.Username
		}
	}
	if u := os.Getenv("SUDO_USER"); u != "" {
		return u
	}
	return "root"
}

// comeRoot: la stessa riga (corewmctl SOTTO ARGS) con pkexec (stdin compreso); esce con il suo codice
func comeRoot(sotto string, args []string) error {
	self, err := os.Executable()
	if err != nil {
		return err
	}
	if _, err := exec.LookPath("pkexec"); err != nil {
		return i18n.Errorf("pkexec not found: polkit is needed")
	}
	a := []string{self}
	if jsonOut {
		a = append(a, "--json")
	}
	c := exec.Command("pkexec", append(append(a, sotto), args...)...)
	c.Stdin, c.Stdout, c.Stderr = os.Stdin, os.Stdout, os.Stderr
	err = c.Run()
	var ee *exec.ExitError
	if errors.As(err, &ee) {
		// 126/127: autorizzazione negata o annullata
		if ee.ExitCode() == 126 || ee.ExitCode() == 127 {
			return i18n.Errorf("authorization denied")
		}
		os.Exit(ee.ExitCode())
	}
	return err
}

// uscitaComeRoot: come comeRoot, ma con l'uscita (JSON) al chiamante e dati
// sullo stdin.
func uscitaComeRoot(dati []byte, sotto string, args ...string) ([]byte, error) {
	self, err := os.Executable()
	if err != nil {
		return nil, err
	}
	if _, err := exec.LookPath("pkexec"); err != nil {
		return nil, i18n.Errorf("pkexec not found: polkit is needed")
	}
	c := exec.Command("pkexec", append([]string{self, "--json", sotto}, args...)...)
	c.Stdin, c.Stderr = bytes.NewReader(dati), os.Stderr
	out, err := c.Output()
	var ee *exec.ExitError
	if errors.As(err, &ee) {
		if ee.ExitCode() == 126 || ee.ExitCode() == 127 {
			return nil, i18n.Errorf("authorization denied")
		}
		os.Exit(ee.ExitCode()) // il motivo è già sullo stderr
	}
	return out, err
}
