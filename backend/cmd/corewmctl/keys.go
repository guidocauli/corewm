// corewmctl — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Portachiavi (internal/portachiavi, internal/fm), per Impostazioni →
// Portachiavi:
//
//	corewmctl keys list | secrets
//	corewmctl keys new "NOME" EMAIL | import FILE | export FPR [CARTELLA] | copy FPR
//	corewmctl keys delete FPR [--secret] | expire FPR 0|6m|1y|2y | passwd FPR
//	corewmctl keys certify FPR | backup FPR CARTELLA | search EMAIL|FPR | publish FPR
//	corewmctl pass status | init FPR… | show NOME | copy NOME [--seconds N]
//	corewmctl pass insert NOME [--new] < contenuto | generate NOME LUNGHEZZA [--no-symbols] [--in-place]
//	corewmctl pass remove NOME | sync
//
// Le passphrase le chiede pinentry; le password di pass copiate negli
// appunti escono dalla cronologia e si cancellano dopo N secondi (45).
package main

import (
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"
	"time"

	"corewm/internal/fm"
	"corewm/internal/i18n"
	"corewm/internal/portachiavi"
)

const keysForm = "keys list|secrets|new|import|export|copy|delete|expire|passwd|certify|backup|search|publish …"
const passForm = "pass status|init|show|copy|insert|generate|remove|sync …"

func cmdKeys(args []string) error {
	if len(args) == 0 {
		return i18n.Errorf("usage: corewmctl %s", keysForm)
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
	switch args[0] {
	case "list":
		l, err := fm.PgpKeys()
		if err != nil {
			return err
		}
		type chiave struct {
			fm.PgpKey
			Revoca string `json:"revocation,omitempty"`
		}
		r := make([]chiave, 0, len(l))
		for _, k := range l {
			c := chiave{PgpKey: k}
			if k.Secret {
				c.Revoca = portachiavi.Revoca(k.Fingerprint)
			}
			r = append(r, c)
		}
		return printJSON(r)
	case "secrets":
		return printJSON(portachiavi.LeggiServizio())
	case "new":
		f, err := fm.PgpGenerate(arg(1), arg(2))
		if err != nil {
			return err
		}
		return printJSON(map[string]string{"fingerprint": f})
	case "import":
		n, err := fm.PgpImport(arg(1))
		if err != nil {
			return err
		}
		return printJSON(map[string]int{"imported": n})
	case "export":
		dir := arg(2)
		if dir == "" {
			dir = cartellaDocumenti()
		}
		p, err := fm.PgpExport(arg(1), dir)
		if err != nil {
			return err
		}
		return printJSON(map[string]string{"file": p})
	case "copy":
		t, err := portachiavi.Armatura(arg(1))
		if err != nil {
			return err
		}
		c := exec.Command("wl-copy")
		c.Stdin = strings.NewReader(t)
		if err := c.Run(); err != nil {
			return i18n.Errorf("%s is not installed", "wl-clipboard")
		}
		return printJSON(map[string]bool{"ok": true})
	case "delete":
		return fatto(portachiavi.Elimina(arg(1), arg(2) == "--secret"))
	case "expire":
		return fatto(portachiavi.Scadenza(arg(1), arg(2)))
	case "passwd":
		return fatto(portachiavi.Passphrase(arg(1)))
	case "certify":
		return fatto(portachiavi.Certifica(arg(1)))
	case "backup":
		dir := arg(2)
		if dir == "" {
			dir = cartellaDocumenti()
		}
		p, err := portachiavi.CopiaDiSicurezza(arg(1), dir)
		if err != nil {
			return err
		}
		return printJSON(map[string]string{"file": p})
	case "search":
		n, err := portachiavi.Cerca(strings.Join(args[1:], " "))
		if err != nil {
			return err
		}
		return printJSON(map[string]int{"imported": n})
	case "publish":
		return fatto(portachiavi.Pubblica(arg(1)))
	}
	return i18n.Errorf("usage: corewmctl %s", keysForm)
}

func cmdPass(args []string) error {
	if len(args) == 0 {
		return i18n.Errorf("usage: corewmctl %s", passForm)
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
	switch args[0] {
	case "status":
		return printJSON(portachiavi.LeggiArchivio())
	case "init":
		return fatto(portachiavi.Inizializza(args[1:]))
	case "show":
		t, err := portachiavi.Mostra(arg(1))
		if err != nil {
			return err
		}
		return printJSON(map[string]string{"content": t})
	case "copy":
		secondi := 45
		if arg(2) == "--seconds" {
			n, err := strconv.Atoi(arg(3))
			if err != nil || n < 5 || n > 600 {
				return i18n.Errorf("--seconds: from 5 to 600")
			}
			secondi = n
		}
		p, err := portachiavi.Password(arg(1))
		if err != nil {
			return err
		}
		if err := guardiaAppunti(p, secondi); err != nil {
			return err
		}
		return printJSON(map[string]int{"seconds": secondi})
	case "clip-guard":
		// processo staccato: il segreto arriva su stdin
		secondi, _ := strconv.Atoi(arg(1))
		b, err := io.ReadAll(io.LimitReader(os.Stdin, 64*1024))
		if err != nil || len(b) == 0 {
			return err
		}
		return portachiavi.CopiaSegreta(string(b), time.Duration(secondi)*time.Second)
	case "insert":
		// insert NOME [--generate N [--no-symbols]]: con --generate lo stdin
		// sono solo le righe in più e la password la genera pass; con
		// --new o --generate una voce che c'è già non si sostituisce
		if arg(2) == "--new" || arg(2) == "--generate" {
			if err := portachiavi.Nuova(arg(1)); err != nil {
				return err
			}
		}
		b, err := io.ReadAll(io.LimitReader(os.Stdin, 64*1024))
		if err != nil {
			return err
		}
		if arg(2) != "--generate" {
			return fatto(portachiavi.Inserisci(arg(1), string(b)))
		}
		n, err := strconv.Atoi(arg(3))
		if err != nil || n < 8 || n > 128 {
			return i18n.Errorf("password length: from 8 to 128")
		}
		if err := portachiavi.Inserisci(arg(1), "-\n"+string(b)); err != nil {
			return err
		}
		if err := portachiavi.Genera(arg(1), n, arg(4) != "--no-symbols", true); err != nil {
			// niente voce a metà, con "-" come password
			_ = portachiavi.Togli(arg(1))
			return err
		}
		return fatto(nil)
	case "generate":
		n, err := strconv.Atoi(arg(2))
		if err != nil {
			return i18n.Errorf("password length: from 8 to 128")
		}
		simboli, sostituisci := true, false
		for _, a := range args[3:] {
			switch a {
			case "--no-symbols":
				simboli = false
			case "--in-place":
				sostituisci = true
			}
		}
		return fatto(portachiavi.Genera(arg(1), n, simboli, sostituisci))
	case "remove":
		return fatto(portachiavi.Togli(arg(1)))
	case "sync":
		out, err := portachiavi.Sincronizza()
		if err != nil {
			return err
		}
		return printJSON(map[string]string{"output": out})
	}
	return i18n.Errorf("usage: corewmctl %s", passForm)
}

// guardiaAppunti avvia "pass clip-guard" staccato (nuova sessione, senza
// le uscite del chiamante) e gli passa il segreto su stdin.
func guardiaAppunti(segreto string, secondi int) error {
	// il processo staccato non può dire che manca
	if _, err := exec.LookPath("wl-copy"); err != nil {
		return i18n.Errorf("%s is not installed", "wl-clipboard")
	}
	self, err := os.Executable()
	if err != nil {
		return err
	}
	c := exec.Command(self, "pass", "clip-guard", strconv.Itoa(secondi))
	c.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	in, err := c.StdinPipe()
	if err != nil {
		return err
	}
	if err := c.Start(); err != nil {
		return err
	}
	_, werr := io.WriteString(in, segreto)
	in.Close()
	_ = c.Process.Release()
	return werr
}

// la cartella Documenti (xdg-user-dir DOCUMENTS)
func cartellaDocumenti() string {
	if out, err := exec.Command("xdg-user-dir", "DOCUMENTS").Output(); err == nil {
		if d := strings.TrimSpace(string(out)); d != "" {
			return d
		}
	}
	home, _ := os.UserHomeDir()
	return filepath.Join(home, "Documents")
}
