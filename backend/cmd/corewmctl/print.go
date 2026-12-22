// corewmctl — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Stampanti e scanner (internal/stampa), per Impostazioni → Stampanti:
//
//	corewmctl print printers | jobs
//	corewmctl print cancel ID
//	corewmctl print default NOME
//	corewmctl print options NOME
//	corewmctl print option-set NOME CHIAVE VALORE
//	corewmctl print test NOME
//	corewmctl print drivers [TESTO]
//	corewmctl print devices                      (root)
//	corewmctl print add NOME URI [DRIVER] [--description D] [--location L]  (root)
//	corewmctl print remove NOME                  (root)
//	corewmctl print enable|disable NOME          (root)
//	corewmctl print describe NOME DESCRIZIONE LUOGO  (root)
//	corewmctl scan devices
//	corewmctl scan options DISPOSITIVO
//	corewmctl scan run DISPOSITIVO [--mode M] [--resolution N] [--source S] [--format pdf|png|jpeg|tiff] [--dir CARTELLA]
//
// Le operazioni da root rilanciano corewmctl con pkexec. La scansione
// scrive l'avanzamento di scanimage e, alla fine, il percorso del file.
package main

import (
	"context"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"

	"corewm/internal/i18n"
	"corewm/internal/stampa"
)

const printForm = "print printers|jobs|cancel|default|options|option-set|test|drivers|devices|add|remove|enable|disable|describe …"
const scanForm = "scan devices|options|run …"

func cmdPrint(args []string) error {
	if len(args) == 0 {
		return i18n.Errorf("usage: corewmctl %s", printForm)
	}
	if !stampa.Presente() {
		return i18n.Errorf("CUPS not found (lpstat): install cups")
	}
	ctx := context.Background()
	arg := func(i int) string {
		if i < len(args) {
			return args[i]
		}
		return ""
	}
	fatto := func(err error) error {
		if err != nil {
			return err
		}
		return printJSON(map[string]bool{"ok": true})
	}
	switch args[0] {
	case "printers":
		s, err := stampa.Stampanti(ctx)
		if err != nil {
			return err
		}
		return printJSON(s)
	case "jobs":
		l, err := stampa.Lavori(ctx)
		if err != nil {
			return err
		}
		return printJSON(l)
	case "cancel":
		return fatto(stampa.Annulla(ctx, arg(1)))
	case "default":
		return fatto(stampa.ImpostaDefault(ctx, arg(1)))
	case "options":
		o, err := stampa.Opzioni(ctx, arg(1))
		if err != nil {
			return err
		}
		return printJSON(o)
	case "option-set":
		return fatto(stampa.ImpostaOpzione(ctx, arg(1), arg(2), arg(3)))
	case "test":
		id, err := stampa.PaginaDiProva(ctx, arg(1))
		if err != nil {
			return err
		}
		return printJSON(map[string]string{"job": id})
	case "drivers":
		d, err := stampa.Drivers(ctx, strings.Join(args[1:], " "), 200)
		if err != nil {
			return err
		}
		return printJSON(d)
	case "devices", "add", "remove", "enable", "disable", "describe":
		if os.Geteuid() != 0 {
			return comeRoot("print", args)
		}
		switch args[0] {
		case "devices":
			d, err := stampa.Dispositivi(ctx)
			if err != nil {
				return err
			}
			return printJSON(d)
		case "add":
			var pos []string
			descr, luogo := "", ""
			for i := 1; i < len(args); i++ {
				switch {
				case args[i] == "--description" && i+1 < len(args):
					i++
					descr = args[i]
				case args[i] == "--location" && i+1 < len(args):
					i++
					luogo = args[i]
				default:
					pos = append(pos, args[i])
				}
			}
			if len(pos) < 2 {
				return i18n.Errorf("usage: corewmctl print add NAME URI [DRIVER] [--description D] [--location L]")
			}
			drv := ""
			if len(pos) > 2 {
				drv = pos[2]
			}
			return fatto(stampa.Aggiungi(ctx, pos[0], pos[1], drv, descr, luogo))
		case "remove":
			return fatto(stampa.Togli(ctx, arg(1)))
		case "enable", "disable":
			return fatto(stampa.Abilita(ctx, arg(1), args[0] == "enable"))
		case "describe":
			return fatto(stampa.Descrivi(ctx, arg(1), arg(2), arg(3)))
		}
	}
	return i18n.Errorf("usage: corewmctl %s", printForm)
}

func cmdScan(args []string) error {
	if len(args) == 0 {
		return i18n.Errorf("usage: corewmctl %s", scanForm)
	}
	if !stampa.ScanimagePresente() {
		return i18n.Errorf("SANE not found (scanimage): install sane-utils / sane-backends / sane")
	}
	ctx := context.Background()
	switch args[0] {
	case "devices":
		s, err := stampa.Scanners(ctx)
		if err != nil {
			return err
		}
		return printJSON(s)
	case "options":
		if len(args) < 2 {
			return i18n.Errorf("usage: corewmctl scan options DEVICE")
		}
		o, err := stampa.LeggiOpzioniScanner(ctx, args[1])
		if err != nil {
			return err
		}
		return printJSON(o)
	case "run":
		if len(args) < 2 {
			return i18n.Errorf("usage: corewmctl %s", scanForm)
		}
		modo, sorgente, formato, cartella, ris := "", "", "pdf", "", 0
		for i := 2; i+1 < len(args); i += 2 {
			v := args[i+1]
			switch args[i] {
			case "--mode":
				modo = v
			case "--source":
				sorgente = v
			case "--format":
				formato = v
			case "--dir":
				cartella = v
			case "--resolution":
				n, err := strconv.Atoi(v)
				if err != nil {
					return i18n.Errorf("invalid resolution: %s", v)
				}
				ris = n
			default:
				return i18n.Errorf("usage: corewmctl %s", scanForm)
			}
		}
		if cartella == "" {
			cartella = cartellaScansioni()
		}
		a, file, err := stampa.ArgScansione(args[1], modo, ris, sorgente, formato, cartella)
		if err != nil {
			return err
		}
		c := exec.Command("scanimage", a...)
		// l'avanzamento ("Progress: 42.3%") va su stderr
		c.Stdout, c.Stderr = os.Stderr, os.Stderr
		if err := c.Run(); err != nil {
			os.Remove(file)
			return i18n.Errorf("scan failed: %v", err)
		}
		if st, err := os.Stat(file); err != nil || st.Size() == 0 {
			os.Remove(file)
			return i18n.Errorf("scan failed: empty file")
		}
		if jsonOut {
			return printJSON(map[string]string{"file": file})
		}
		fmt.Println(file)
		return nil
	}
	return i18n.Errorf("usage: corewmctl %s", scanForm)
}

// la cartella delle scansioni: Immagini/Scansioni (xdg-user-dir PICTURES)
func cartellaScansioni() string {
	base := ""
	if out, err := exec.Command("xdg-user-dir", "PICTURES").Output(); err == nil {
		base = strings.TrimSpace(string(out))
	}
	home, _ := os.UserHomeDir()
	if base == "" || base == home {
		base = filepath.Join(home, "Pictures")
	}
	return filepath.Join(base, i18n.T("cli.scans_folder"))
}
