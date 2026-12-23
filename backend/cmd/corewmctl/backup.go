// corewmctl — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Backup con restic (internal/backup), per Impostazioni → Backup:
//
//	corewmctl backup list
//	corewmctl backup save < profilo.json
//	corewmctl backup password NOME < password
//	corewmctl backup remove NOME
//	corewmctl backup init NOME
//	corewmctl backup run NOME [--notify]
//	corewmctl backup snapshots NOME
//	corewmctl backup ls NOME ID [CARTELLA]
//	corewmctl backup restore NOME ID [--path P] [--target CARTELLA]
//	corewmctl backup check NOME | unlock NOME
//
// run scrive una riga JSON per ogni avanzamento ({"progress": …}) e alla
// fine l'esito; con --notify (il timer di systemd) un errore diventa una
// notifica.
package main

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"os/exec"
	"os/signal"
	"syscall"

	"corewm/internal/backup"
	"corewm/internal/i18n"
)

const backupForm = "backup list|save|password|remove|init|run|snapshots|ls|restore|check|unlock …"

func cmdBackup(args []string) error {
	if len(args) == 0 {
		return i18n.Errorf("usage: corewmctl %s", backupForm)
	}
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
	profilo := func() (backup.Profilo, error) {
		if arg(1) == "" {
			return backup.Profilo{}, i18n.Errorf("usage: corewmctl %s", backupForm)
		}
		return backup.Trova(arg(1))
	}
	// le operazioni lunghe si fermano con SIGTERM (Annulla nella pagina)
	ctx, stop := signal.NotifyContext(context.Background(), os.Interrupt, syscall.SIGTERM)
	defer stop()
	switch args[0] {
	case "list":
		s, err := backup.Stati()
		if err != nil {
			return err
		}
		return printJSON(map[string]any{"backups": s, "restic": backup.Presente()})
	case "save":
		b, err := io.ReadAll(io.LimitReader(os.Stdin, 256*1024))
		if err != nil {
			return err
		}
		var p backup.Profilo
		if err := json.Unmarshal(b, &p); err != nil {
			return i18n.Errorf("invalid backup profile: %v", err)
		}
		return fatto(backup.Salva(p))
	case "password":
		b, err := io.ReadAll(io.LimitReader(os.Stdin, 4096))
		if err != nil {
			return err
		}
		return fatto(backup.ImpostaPassword(arg(1), string(b)))
	case "remove":
		return fatto(backup.Togli(arg(1)))
	case "init":
		p, err := profilo()
		if err != nil {
			return err
		}
		nuovo, err := backup.Inizializza(p)
		if err != nil {
			return err
		}
		return printJSON(map[string]bool{"created": nuovo})
	case "run":
		p, err := profilo()
		if err != nil {
			return err
		}
		if arg(2) == "--notify" && backup.ABatteria() {
			// pianificato e a batteria: systemd riprova fra poco
			fmt.Println(i18n.T("cli.backup_battery", p.Nome))
			os.Exit(backup.UscitaBatteria)
		}
		enc := json.NewEncoder(os.Stdout)
		e, err := backup.Esegui(ctx, p, func(a backup.Avanzamento) {
			if jsonOut {
				_ = enc.Encode(map[string]any{"progress": a})
			}
		})
		if err != nil {
			if arg(2) == "--notify" {
				notifica(i18n.T("cli.backup_failed", p.Nome), err.Error())
			}
			return err
		}
		if e.Avviso != "" && arg(2) == "--notify" {
			notifica(i18n.T("cli.backup_done", p.Nome, e.Istantanea), e.Avviso)
		}
		if jsonOut {
			return enc.Encode(map[string]any{"result": e})
		}
		fmt.Println(i18n.T("cli.backup_done", p.Nome, e.Istantanea))
		return nil
	case "snapshots":
		p, err := profilo()
		if err != nil {
			return err
		}
		l, err := backup.Istantanee(p)
		if err != nil {
			return err
		}
		return printJSON(l)
	case "ls":
		p, err := profilo()
		if err != nil {
			return err
		}
		l, err := backup.Contenuto(p, arg(2), arg(3))
		if err != nil {
			return err
		}
		return printJSON(l)
	case "restore":
		p, err := profilo()
		if err != nil {
			return err
		}
		percorso, dest := "", ""
		for i := 3; i+1 < len(args); i += 2 {
			switch args[i] {
			case "--path":
				percorso = args[i+1]
			case "--target":
				dest = args[i+1]
			}
		}
		d, err := backup.Ripristina(ctx, p, arg(2), percorso, dest)
		if err != nil {
			return err
		}
		return printJSON(map[string]string{"target": d})
	case "check":
		p, err := profilo()
		if err != nil {
			return err
		}
		out, err := backup.Verifica(ctx, p)
		if err != nil {
			return err
		}
		return printJSON(map[string]string{"output": out})
	case "unlock":
		p, err := profilo()
		if err != nil {
			return err
		}
		return fatto(backup.Sblocca(p))
	}
	return i18n.Errorf("usage: corewmctl %s", backupForm)
}

// notifica con notify-send (il timer non ha la shell davanti)
func notifica(titolo, testo string) {
	if _, err := exec.LookPath("notify-send"); err == nil {
		_ = exec.Command("notify-send", "-u", "critical", "-a", "Core:WM", "--", titolo, testo).Run()
	}
}
