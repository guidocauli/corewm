// ssh.go — corewmctl — Guido Cauli <guido.cauli@gmail.com>
//
// Comandi SSH: connessione, sftp, copia della chiave, chiavi, agente,
// importazione da ~/.ssh/config.

package main

import (
	"corewm/internal/comp"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"

	"corewm/internal/config"
	"corewm/internal/hosts"
	"corewm/internal/i18n"
	"corewm/internal/ssh"
)

var nomeChiave = regexp.MustCompile(`^[A-Za-z0-9_.-]{1,64}$`)

// inTerminale apre il terminale con un comando che può chiedere qualcosa
// (passphrase, password) e resta aperto finché non si preme Invio.
func inTerminale(g config.Generale, titolo string, argv ...string) error {
	q := make([]string, len(argv))
	for i, a := range argv {
		q[i] = "'" + strings.ReplaceAll(a, "'", `'\''`) + "'"
	}
	premi := strings.NewReplacer(`"`, "", "`", "", "$", "", `\`, "").Replace(i18n.T("cli.invio_chiude"))
	script := strings.Join(q, " ") + `; echo; printf '%s ' "` + premi + `"; read -r _`
	cmd := config.TerminaleCon(g.Terminale, titolo, "sh", "-c", script)
	return staccato(cmd[0], cmd[1:]...)
}

func comandoSSH(dir, cmd string, args []string) error {
	g, err := config.Carica()
	if err != nil {
		return err
	}
	risolvi := func() (hosts.Host, error) {
		if len(args) < 1 {
			return hosts.Host{}, fmt.Errorf("%s NOME", cmd)
		}
		inv, err := hosts.Carica(dir)
		if err != nil {
			return hosts.Host{}, err
		}
		return inv.Risolvi(args[0]), nil
	}
	switch cmd {
	case "ssh":
		h, err := risolvi()
		if err != nil {
			return err
		}
		argv := ssh.Argomenti(h, g.SSH)
		// il titolo utente@host fa riconoscere l'host della tessera a Core:WM
		titolo := h.Nome
		if u := h.Utente; u != "" {
			titolo = u + "@" + h.Nome
		} else if u := g.SSH["utente"]; u != "" {
			titolo = u + "@" + h.Nome
		}
		// se la connessione non riesce (ssh esce con 255) la shell mostra
		// l'errore in una finestra: il terminale si chiude subito
		if sh, err := exec.LookPath("bash"); err == nil {
			ctl, _ := os.Executable()
			if ctl == "" {
				ctl = "corewmctl"
			}
			script := `nome=$1; ctl=$2; shift 2; err=$(mktemp); "$@" 2> >(tee "$err" >&2); rc=$?; ` +
				`if [ "$rc" = 255 ]; then sleep 0.3; "$ctl" ssh-failed "$nome" "$(tail -n 6 "$err")"; fi; rm -f "$err"; exit $rc`
			argv = append([]string{sh, "-c", script, "corewm-ssh", h.Nome, ctl}, argv...)
		}
		c := config.TerminaleCon(g.Terminale, titolo, argv...)
		return staccato(c[0], c[1:]...)
	case "ssh-failed":
		// dal terminale di "ssh": la connessione non è riuscita
		if len(args) < 1 {
			return errors.New("ssh-failed NOME [MESSAGGIO]")
		}
		msg := strings.TrimSpace(strings.Join(args[1:], " "))
		if q, err := exec.LookPath("qs"); err == nil {
			if exec.Command(q, comp.ArgomentiShell("ssh", "failed", args[0], msg)...).Run() == nil {
				return nil
			}
		}
		if n, err := exec.LookPath("notify-send"); err == nil {
			return exec.Command(n, "-u", "critical", "SSH "+args[0], msg).Run()
		}
		return errors.New(msg)
	case "sftp":
		h, err := risolvi()
		if err != nil {
			return err
		}
		fm := strings.Fields(g.FileManager)
		if len(fm) == 0 {
			fm = []string{"xdg-open"}
		}
		// Core:File apre l'host per nome, con le impostazioni SSH di Core:WM
		if filepath.Base(fm[0]) == "corewm-file" {
			return staccato(fm[0], append(fm[1:], h.Nome+":")...)
		}
		return staccato(fm[0], append(fm[1:], ssh.URISftp(h, g.SSH))...)
	case "ssh-copy-id":
		h, err := risolvi()
		if err != nil {
			return err
		}
		argv := ssh.Argomenti(h, g.SSH)
		// ssh-copy-id accetta le stesse opzioni di ssh tranne -A
		copia := []string{"ssh-copy-id"}
		chiave := ""
		if len(args) > 1 {
			chiave = args[1]
		} else if h.Chiave != "" && h.Chiave != "-" {
			chiave = h.Chiave
		} else if c := g.SSH["chiave"]; c != "" {
			chiave = c
		}
		if chiave != "" {
			copia = append(copia, "-i", ssh.Espandi(strings.TrimSuffix(chiave, ".pub"))+".pub")
		}
		for i := 1; i < len(argv)-1; i++ {
			switch argv[i] {
			case "-A":
			case "-i":
				i++ // la chiave da copiare è già scelta
			case "-p", "-J", "-o":
				copia = append(copia, argv[i], argv[i+1])
				i++
			default:
				copia = append(copia, argv[i])
			}
		}
		copia = append(copia, argv[len(argv)-1])
		return inTerminale(g, "ssh-copy-id "+h.Nome, copia...)
	case "ping":
		h, err := risolvi()
		if err != nil {
			return err
		}
		dest := h.Indirizzo
		if dest == "" {
			dest = h.Nome
		}
		return inTerminale(g, "ping "+h.Nome, "ping", "-c", "5", dest)
	case "ssh-keys":
		k, err := ssh.Chiavi()
		if err != nil {
			return err
		}
		return stampaJSON(k)
	case "ssh-key-new":
		if len(args) < 1 || !nomeChiave.MatchString(args[0]) {
			return errors.New("ssh-key-new NOME [COMMENTO]: nome del file (lettere, cifre, . _ -)")
		}
		path := ssh.Espandi("~/.ssh/" + args[0])
		if _, err := os.Stat(path); err == nil {
			return fmt.Errorf("%s esiste già", path)
		}
		if err := os.MkdirAll(filepath.Dir(path), 0o700); err != nil {
			return err
		}
		commento := strings.Join(args[1:], " ")
		if commento == "" {
			u := os.Getenv("USER")
			h, _ := os.Hostname()
			commento = u + "@" + h
		}
		// la passphrase si sceglie nel terminale
		return inTerminale(g, "ssh-keygen", "ssh-keygen", "-t", "ed25519", "-a", "64", "-f", path, "-C", commento)
	case "ssh-key-add":
		if len(args) < 1 {
			return errors.New("ssh-key-add PERCORSO")
		}
		path := ssh.Espandi(args[0])
		if _, err := ssh.AssicuraAgente(); err != nil {
			return err
		}
		// senza passphrase si carica subito; con la passphrase la chiede il terminale
		if exec.Command("ssh-keygen", "-y", "-P", "", "-f", path).Run() == nil {
			if o, err := exec.Command("ssh-add", path).CombinedOutput(); err != nil {
				return fmt.Errorf("ssh-add: %s", strings.TrimSpace(string(o)))
			}
			return stampaJSON(ssh.Agente())
		}
		return inTerminale(g, "ssh-add", "ssh-add", path)
	case "ssh-agent":
		return stampaJSON(ssh.Agente())
	case "ssh-agent-env":
		// per corewm-session: export SSH_AUTH_SOCK=… (niente se [ssh] agente = false)
		if g.SSH["agente"] == "false" {
			return nil
		}
		sock, err := ssh.AssicuraAgente()
		if err != nil {
			return err
		}
		fmt.Printf("SSH_AUTH_SOCK='%s'; export SSH_AUTH_SOCK\n", strings.ReplaceAll(sock, "'", ""))
		return nil
	case "ssh-import":
		path := "~/.ssh/config"
		if len(args) > 0 {
			path = args[0]
		}
		voci, err := ssh.LeggiConfig(path)
		if err != nil {
			return err
		}
		inv, err := hosts.Carica(dir)
		if err != nil {
			return err
		}
		noti := map[string]bool{}
		for _, h := range inv.Elenco() {
			noti[strings.ToLower(h.Nome)] = true
		}
		n := 0
		for _, v := range voci {
			if noti[strings.ToLower(v.Nome)] {
				continue
			}
			campi := map[string]string{"indirizzo": v.Indirizzo, "utente": v.Utente, "chiave": v.Chiave, "salto": v.Salto, "gruppo": "ssh"}
			if v.Porta > 0 {
				campi["porta"] = strconv.Itoa(v.Porta)
			}
			if campi["indirizzo"] == "" || strings.Contains(campi["indirizzo"], "%") {
				campi["indirizzo"] = v.Nome
			}
			for k, x := range campi {
				if x == "" || strings.ContainsAny(x, " \n\"") && (k == "chiave" || k == "salto") {
					continue
				}
				if err := inv.Imposta(v.Nome, k, x); err != nil {
					return fmt.Errorf("%s: %w", v.Nome, err)
				}
			}
			n++
		}
		if n > 0 {
			if err := inv.SalvaLocale(); err != nil {
				return err
			}
		}
		return stampaJSON(map[string]int{"importati": n, "trovati": len(voci)})
	}
	return nil
}
