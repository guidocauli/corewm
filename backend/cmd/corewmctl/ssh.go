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

var keyName = regexp.MustCompile(`^[A-Za-z0-9_.-]{1,64}$`)

// inTerminale apre il terminale con un comando che può chiedere qualcosa
// (passphrase, password) e resta aperto finché non si preme Invio.
func inTerminal(g config.General, title string, argv ...string) error {
	q := make([]string, len(argv))
	for i, a := range argv {
		q[i] = "'" + strings.ReplaceAll(a, "'", `'\''`) + "'"
	}
	press := strings.NewReplacer(`"`, "", "`", "", "$", "", `\`, "").Replace(i18n.T("cli.invio_chiude"))
	script := strings.Join(q, " ") + `; echo; printf '%s ' "` + press + `"; read -r _`
	cmd := config.TerminalWith(g.Terminal, title, "sh", "-c", script)
	return detached(cmd[0], cmd[1:]...)
}

func cmdSSH(dir, cmd string, args []string) error {
	g, err := config.Load()
	if err != nil {
		return err
	}
	resolve := func() (hosts.Host, error) {
		if len(args) < 1 {
			return hosts.Host{}, fmt.Errorf("%s NOME", cmd)
		}
		inv, err := hosts.Load(dir)
		if err != nil {
			return hosts.Host{}, err
		}
		return inv.Resolve(args[0]), nil
	}
	switch cmd {
	case "ssh":
		h, err := resolve()
		if err != nil {
			return err
		}
		argv := ssh.Args(h, g.SSH)
		// il titolo utente@host fa riconoscere l'host della tessera a Core:WM
		title := h.Name
		if u := h.User; u != "" {
			title = u + "@" + h.Name
		} else if u := g.SSH["utente"]; u != "" {
			title = u + "@" + h.Name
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
			argv = append([]string{sh, "-c", script, "corewm-ssh", h.Name, ctl}, argv...)
		}
		c := config.TerminalWith(g.Terminal, title, argv...)
		return detached(c[0], c[1:]...)
	case "ssh-failed":
		// dal terminale di "ssh": la connessione non è riuscita
		if len(args) < 1 {
			return errors.New("ssh-failed NOME [MESSAGGIO]")
		}
		msg := strings.TrimSpace(strings.Join(args[1:], " "))
		if q, err := exec.LookPath("qs"); err == nil {
			if exec.Command(q, comp.ShellArgs("ssh", "failed", args[0], msg)...).Run() == nil {
				return nil
			}
		}
		if n, err := exec.LookPath("notify-send"); err == nil {
			return exec.Command(n, "-u", "critical", "SSH "+args[0], msg).Run()
		}
		return errors.New(msg)
	case "sftp":
		h, err := resolve()
		if err != nil {
			return err
		}
		fm := strings.Fields(g.FileManager)
		if len(fm) == 0 {
			fm = []string{"xdg-open"}
		}
		// Core:File apre l'host per nome, con le impostazioni SSH di Core:WM
		if filepath.Base(fm[0]) == "corewm-file" {
			return detached(fm[0], append(fm[1:], h.Name+":")...)
		}
		return detached(fm[0], append(fm[1:], ssh.URISftp(h, g.SSH))...)
	case "ssh-copy-id":
		h, err := resolve()
		if err != nil {
			return err
		}
		argv := ssh.Args(h, g.SSH)
		// ssh-copy-id accetta le stesse opzioni di ssh tranne -A
		copyOf := []string{"ssh-copy-id"}
		key := ""
		if len(args) > 1 {
			key = args[1]
		} else if h.Key != "" && h.Key != "-" {
			key = h.Key
		} else if c := g.SSH["chiave"]; c != "" {
			key = c
		}
		if key != "" {
			copyOf = append(copyOf, "-i", ssh.Expand(strings.TrimSuffix(key, ".pub"))+".pub")
		}
		for i := 1; i < len(argv)-1; i++ {
			switch argv[i] {
			case "-A":
			case "-i":
				i++ // la chiave da copiare è già scelta
			case "-p", "-J", "-o":
				copyOf = append(copyOf, argv[i], argv[i+1])
				i++
			default:
				copyOf = append(copyOf, argv[i])
			}
		}
		copyOf = append(copyOf, argv[len(argv)-1])
		return inTerminal(g, "ssh-copy-id "+h.Name, copyOf...)
	case "ping":
		h, err := resolve()
		if err != nil {
			return err
		}
		dest := h.Address
		if dest == "" {
			dest = h.Name
		}
		return inTerminal(g, "ping "+h.Name, "ping", "-c", "5", dest)
	case "ssh-keys":
		k, err := ssh.Keys()
		if err != nil {
			return err
		}
		return printJSON(k)
	case "ssh-key-new":
		if len(args) < 1 || !keyName.MatchString(args[0]) {
			return errors.New("ssh-key-new NOME [COMMENTO]: nome del file (lettere, cifre, . _ -)")
		}
		path := ssh.Expand("~/.ssh/" + args[0])
		if _, err := os.Stat(path); err == nil {
			return fmt.Errorf("%s esiste già", path)
		}
		if err := os.MkdirAll(filepath.Dir(path), 0o700); err != nil {
			return err
		}
		comment := strings.Join(args[1:], " ")
		if comment == "" {
			u := os.Getenv("USER")
			h, _ := os.Hostname()
			comment = u + "@" + h
		}
		// la passphrase si sceglie nel terminale
		return inTerminal(g, "ssh-keygen", "ssh-keygen", "-t", "ed25519", "-a", "64", "-f", path, "-C", comment)
	case "ssh-key-add":
		if len(args) < 1 {
			return errors.New("ssh-key-add PERCORSO")
		}
		path := ssh.Expand(args[0])
		if _, err := ssh.EnsureAgent(); err != nil {
			return err
		}
		// senza passphrase si carica subito; con la passphrase la chiede il terminale
		if exec.Command("ssh-keygen", "-y", "-P", "", "-f", path).Run() == nil {
			if o, err := exec.Command("ssh-add", path).CombinedOutput(); err != nil {
				return fmt.Errorf("ssh-add: %s", strings.TrimSpace(string(o)))
			}
			return printJSON(ssh.Agent())
		}
		return inTerminal(g, "ssh-add", "ssh-add", path)
	case "ssh-agent":
		return printJSON(ssh.Agent())
	case "ssh-agent-env":
		// per corewm-session: export SSH_AUTH_SOCK=… (niente se [ssh] agente = false)
		if g.SSH["agente"] == "false" {
			return nil
		}
		sock, err := ssh.EnsureAgent()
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
		entries, err := ssh.ReadConfig(path)
		if err != nil {
			return err
		}
		inv, err := hosts.Load(dir)
		if err != nil {
			return err
		}
		known := map[string]bool{}
		for _, h := range inv.List() {
			known[strings.ToLower(h.Name)] = true
		}
		n := 0
		for _, v := range entries {
			if known[strings.ToLower(v.Name)] {
				continue
			}
			fields := map[string]string{"indirizzo": v.Address, "utente": v.User, "chiave": v.Key, "salto": v.Jump, "gruppo": "ssh"}
			if v.Port > 0 {
				fields["porta"] = strconv.Itoa(v.Port)
			}
			if fields["indirizzo"] == "" || strings.Contains(fields["indirizzo"], "%") {
				fields["indirizzo"] = v.Name
			}
			for k, x := range fields {
				if x == "" || strings.ContainsAny(x, " \n\"") && (k == "chiave" || k == "salto") {
					continue
				}
				if err := inv.Set(v.Name, k, x); err != nil {
					return fmt.Errorf("%s: %w", v.Name, err)
				}
			}
			n++
		}
		if n > 0 {
			if err := inv.SaveLocal(); err != nil {
				return err
			}
		}
		return printJSON(map[string]int{"importati": n, "trovati": len(entries)})
	}
	return nil
}
