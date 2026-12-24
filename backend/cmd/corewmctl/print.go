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
//	corewmctl print drivers-for URI [--make M] [--model X] [--languages PS,PCL] [--driverless]
//	corewmctl print driver-packages [MARCA]      pacchetti con altri driver
//	corewmctl print devices                      (root)
//	corewmctl print discover [HOST|URI]          stampanti con le loro connessioni
//	corewmctl print add NOME URI [DRIVER] [--ppd FILE] [--description D] [--location L]  (root)
//	corewmctl print set NOME URI [DRIVER] [--ppd FILE]   connessione e driver (root)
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
	"encoding/json"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"

	"corewm/internal/i18n"
	"corewm/internal/pacchetti"
	"corewm/internal/stampa"
)

const printForm = "print printers|jobs|cancel|default|options|option-set|test|drivers|drivers-for|driver-packages|devices|discover|add|set|remove|enable|disable|describe …"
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
	case "drivers-for":
		q := stampa.Richiesta{}
		for i := 1; i < len(args); i++ {
			v := arg(i + 1)
			switch args[i] {
			case "--make":
				q.Marca = v
				i++
			case "--model":
				q.Modello = v
				i++
			case "--languages":
				if v != "" {
					q.Lingue = strings.Split(v, ",")
				}
				i++
			case "--driverless":
				q.SenzaDriver = true
			default:
				q.URI = args[i]
			}
		}
		d, err := stampa.DriverPer(ctx, q)
		if err != nil {
			return err
		}
		return printJSON(d)
	case "driver-packages":
		return printJSON(stampa.PacchettiPer(ctx, pacchetti.Rileva().Sistema, strings.Join(args[1:], " ")))
	case "discover":
		// lpinfo chiede root (pkexec); le domande alle stampanti le fa l'utente
		if len(args) > 1 {
			a, err := stampa.ApparecchioDa(ctx, args[1])
			if err != nil {
				return err
			}
			return printJSON([]stampa.Apparecchio{a})
		}
		var d []stampa.Dispositivo
		if os.Geteuid() == 0 {
			var err error
			if d, err = stampa.Dispositivi(ctx); err != nil {
				return err
			}
		} else {
			out, err := uscitaComeRoot(nil, "print", "devices")
			if err != nil {
				return err
			}
			if err := json.Unmarshal(out, &d); err != nil {
				return err
			}
		}
		return printJSON(stampa.Apparecchi(ctx, d))
	case "add", "set":
		return cmdPrintCoda(ctx, args)
	case "devices", "remove", "enable", "disable", "describe":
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

// cmdPrintCoda: print add e print set. Il PPD lo legge l'utente, con i suoi
// permessi, e a corewmctl come root arriva dallo stdin ("--ppd -").
func cmdPrintCoda(ctx context.Context, args []string) error {
	var pos []string
	q, ppd := stampa.Coda{}, ""
	for i := 1; i < len(args); i++ {
		switch {
		case args[i] == "--description" && i+1 < len(args):
			i++
			q.Descrizione = args[i]
		case args[i] == "--location" && i+1 < len(args):
			i++
			q.Luogo = args[i]
		case args[i] == "--ppd" && i+1 < len(args):
			i++
			ppd = args[i]
		default:
			pos = append(pos, args[i])
		}
	}
	if len(pos) < 2 || len(pos) > 3 {
		return i18n.Errorf("usage: corewmctl print %s NAME URI [DRIVER] [--ppd FILE] [--description D] [--location L]", args[0])
	}
	q.Nome, q.URI = pos[0], pos[1]
	if len(pos) > 2 {
		q.Driver = pos[2]
	}
	if ppd != "" {
		var r io.Reader = os.Stdin
		if ppd != "-" {
			f, err := os.Open(ppd)
			if err != nil {
				return err
			}
			defer f.Close()
			r = f
		}
		var err error
		if q.PPD, err = stampa.LeggiPPD(r); err != nil {
			return err
		}
	}
	if os.Geteuid() != 0 {
		a := []string{args[0], q.Nome, q.URI}
		if q.Driver != "" {
			a = append(a, q.Driver)
		}
		a = append(a, "--description", q.Descrizione, "--location", q.Luogo)
		if len(q.PPD) > 0 {
			a = append(a, "--ppd", "-")
		}
		out, err := uscitaComeRoot(q.PPD, "print", a...)
		if err != nil {
			return err
		}
		_, err = os.Stdout.Write(out)
		return err
	}
	opera := stampa.Aggiungi
	if args[0] == "set" {
		opera = stampa.Cambia
	}
	if err := opera(ctx, q); err != nil {
		return err
	}
	return printJSON(map[string]bool{"ok": true})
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
