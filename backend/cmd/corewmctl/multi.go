// multi.go — corewmctl — Guido Cauli <guido.cauli@gmail.com>
//
// multi BERSAGLI -- COMANDO: lo stesso comando su più host in parallelo.

package main

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os"
	"os/exec"
	"os/signal"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"syscall"
	"time"

	"corewm/internal/comp"
	"corewm/internal/config"
	"corewm/internal/desktop"
	"corewm/internal/hosts"
	"corewm/internal/multi"
	"corewm/internal/scenari"
	"corewm/internal/ssh"
	"corewm/internal/stato"
	"corewm/internal/tunnel"
)

func comandoMulti(dir string, args []string) error {
	parallelo, limite := 8, 60*time.Second
	var resto []string
	for i := 0; i < len(args); i++ {
		a := args[i]
		switch {
		case a == "--":
			resto = append(resto, args[i:]...)
			i = len(args)
		case a == "--parallel" && i+1 < len(args):
			n, err := strconv.Atoi(args[i+1])
			if err != nil || n < 1 || n > 64 {
				return errors.New("--parallel da 1 a 64")
			}
			parallelo = n
			i++
		case a == "--timeout" && i+1 < len(args):
			n, err := strconv.Atoi(args[i+1])
			if err != nil || n < 1 || n > 3600 {
				return errors.New("--timeout da 1 a 3600 secondi")
			}
			limite = time.Duration(n) * time.Second
			i++
		default:
			resto = append(resto, a)
		}
	}
	// BERSAGLI [--] COMANDO...
	if len(resto) < 2 {
		return errors.New("multi BERSAGLI -- COMANDO")
	}
	scelta := resto[0]
	parole := resto[1:]
	if len(parole) > 0 && parole[0] == "--" {
		parole = parole[1:]
	}
	comando := strings.TrimSpace(strings.Join(parole, " "))
	if comando == "" {
		return errors.New("multi BERSAGLI -- COMANDO: manca il comando")
	}
	g, err := config.Carica()
	if err != nil {
		return err
	}
	inv, err := hosts.Carica(dir)
	if err != nil {
		return err
	}
	elenco := multi.Bersagli(inv, scelta)
	if len(elenco) == 0 {
		return fmt.Errorf("nessun host per %q", scelta)
	}
	ctx, ferma := signal.NotifyContext(context.Background(), os.Interrupt)
	defer ferma()

	enc := json.NewEncoder(os.Stdout)
	if jsonOut {
		// prima riga: gli host scelti, così la shell li mostra subito
		enc.Encode(map[string]any{"host": nomi(elenco), "comando": comando})
	}
	largo := 0
	for _, h := range elenco {
		largo = max(largo, len(h.Nome))
	}
	falliti := 0
	multi.Esegui(ctx, elenco, g.SSH, comando, parallelo, limite, func(e multi.Evento) {
		if e.Fine && e.Codice != 0 {
			falliti++
		}
		if jsonOut {
			enc.Encode(e)
			return
		}
		pre := fmt.Sprintf("%-*s │ ", largo, e.Host)
		switch {
		case e.Fine && e.Codice == 0:
			fmt.Printf("%s✓ (%d ms)\n", pre, e.Durata)
		case e.Fine:
			fmt.Printf("%s✗ codice %d (%d ms)\n", pre, e.Codice, e.Durata)
		case e.Errore:
			fmt.Fprintf(os.Stdout, "%s! %s\n", pre, e.Riga)
		default:
			fmt.Printf("%s%s\n", pre, e.Riga)
		}
	})
	if !jsonOut {
		fmt.Printf("%d host, %d con errori\n", len(elenco), falliti)
	}
	if falliti > 0 {
		os.Exit(1)
	}
	return nil
}

func nomi(l []hosts.Host) []string {
	out := make([]string, len(l))
	for i, h := range l {
		out[i] = h.Nome
	}
	return out
}

// hosts-status [--watch S]: se gli host rispondono (ssh, poi ping). Con
// --watch ripete ogni S secondi e scrive un JSON per riga con tutti gli stati.
func comandoStatoHost(dir string, args []string) error {
	ogni := 0
	for i := 0; i < len(args); i++ {
		if args[i] == "--watch" && i+1 < len(args) {
			n, err := strconv.Atoi(args[i+1])
			if err != nil || n < 15 || n > 3600 {
				return errors.New("--watch da 15 a 3600 secondi")
			}
			ogni = n
			i++
		}
	}
	g, err := config.Carica()
	if err != nil {
		return err
	}
	portaSerie, _ := strconv.Atoi(g.SSH["porta"])
	giro := func() ([]stato.Stato, error) {
		inv, err := hosts.Carica(dir)
		if err != nil {
			return nil, err
		}
		var elenco []hosts.Host
		for _, h := range inv.Elenco() {
			if h.Noto {
				elenco = append(elenco, h)
			}
		}
		return stato.Predefinita.Tutti(context.Background(), elenco, portaSerie), nil
	}
	if ogni == 0 {
		r, err := giro()
		if err != nil {
			return err
		}
		if jsonOut {
			return stampaJSON(r)
		}
		for _, s := range r {
			fmt.Printf("%-20s %-13s %d ms\n", s.Host, s.Stato, s.Ms)
		}
		return nil
	}
	legaAlGenitore()
	enc := json.NewEncoder(os.Stdout)
	for {
		r, err := giro()
		if err == nil {
			if enc.Encode(r) != nil {
				return nil // la shell ha chiuso
			}
		}
		time.Sleep(time.Duration(ogni) * time.Second)
	}
}

// tunnel [list] | up NOME | down NOME | toggle NOME: i tunnel di [tunnel].
func comandoTunnel(dir string, args []string) error {
	g, err := config.Carica()
	if err != nil {
		return err
	}
	if len(args) == 0 || args[0] == "list" {
		l := tunnel.Elenco(g.Tunnel)
		if jsonOut {
			if l == nil {
				l = []tunnel.Tunnel{}
			}
			return stampaJSON(l)
		}
		for _, t := range l {
			stato := "spento"
			if t.Attivo {
				stato = fmt.Sprintf("attivo (pid %d)", t.Pid)
			}
			fmt.Printf("%-16s %-12s %s %-24s %s\n", t.Nome, t.Host, t.Tipo, t.Spec, stato)
		}
		return nil
	}
	if len(args) < 2 {
		return errors.New("tunnel up|down|toggle NOME")
	}
	v, ok := g.Tunnel[args[1]]
	if !ok {
		return fmt.Errorf("tunnel %q non c'è in [tunnel]", args[1])
	}
	t, err := tunnel.Leggi(args[1], v)
	if err != nil {
		return err
	}
	attivo := false
	for _, x := range tunnel.Elenco(g.Tunnel) {
		if x.Nome == t.Nome {
			attivo = x.Attivo
		}
	}
	azione := args[0]
	if azione == "toggle" {
		azione = "up"
		if attivo {
			azione = "down"
		}
	}
	switch azione {
	case "up":
		inv, err := hosts.Carica(dir)
		if err != nil {
			return err
		}
		return tunnel.Apri(t, inv.Risolvi(t.Host), g.SSH)
	case "down":
		return tunnel.Chiudi(t.Nome)
	}
	return errors.New("tunnel up|down|toggle NOME")
}

// snippet [list] | run NOME [HOST]: i comandi di [snippet]; run li esegue
// in un terminale, sull'host (ssh -t) se c'è, e il terminale resta aperto.
func comandoSnippet(dir string, args []string) error {
	g, err := config.Carica()
	if err != nil {
		return err
	}
	if len(args) == 0 || args[0] == "list" {
		type voce struct {
			Nome    string `json:"nome"`
			Comando string `json:"comando"`
		}
		l := []voce{}
		for n, c := range g.Snippet {
			l = append(l, voce{n, c})
		}
		sort.Slice(l, func(i, j int) bool { return l[i].Nome < l[j].Nome })
		if jsonOut {
			return stampaJSON(l)
		}
		for _, v := range l {
			fmt.Printf("%-20s %s\n", v.Nome, v.Comando)
		}
		return nil
	}
	if args[0] != "run" || len(args) < 2 {
		return errors.New("snippet [list] | run NOME [HOST]")
	}
	cmd, ok := g.Snippet[args[1]]
	if !ok {
		return fmt.Errorf("snippet %q non c'è in [snippet]", args[1])
	}
	if len(args) >= 3 && args[2] != "" {
		inv, err := hosts.Carica(dir)
		if err != nil {
			return err
		}
		h := inv.Risolvi(args[2])
		argv := ssh.Argomenti(h, g.SSH)
		dest := argv[len(argv)-1]
		argv = append(argv[:len(argv)-1:len(argv)-1], "-t", dest, cmd+`; exec "${SHELL:-sh}" -l`)
		titolo := h.Nome
		if u := h.Utente; u != "" {
			titolo = u + "@" + h.Nome
		} else if u := g.SSH["utente"]; u != "" {
			titolo = u + "@" + h.Nome
		}
		t := config.TerminaleCon(g.Terminale, titolo, argv...)
		return staccato(t[0], t[1:]...)
	}
	t := config.TerminaleCon(g.Terminale, args[1], "sh", "-c", cmd+`; exec "${SHELL:-sh}"`)
	return staccato(t[0], t[1:]...)
}

// scenarioDaFinestre: lo stato attuale (finestre, spazi, monitor) come
// scenario. Le sessioni ssh si riaprono con "corewmctl ssh HOST", le app
// dalla loro voce .desktop; le finestre della shell si saltano.
func scenarioDaFinestre(nome, descrizione string) (scenari.Scenario, error) {
	l, err := comp.Finestre()
	if err != nil {
		return scenari.Scenario{}, err
	}
	var f []scenari.Finestra
	for _, x := range l {
		if strings.HasPrefix(x.Titolo, "Core:WM — ") || x.App == "org.quickshell" || x.App == "" {
			continue
		}
		f = append(f, scenari.Finestra{App: x.App, Titolo: x.Titolo, Monitor: x.Monitor, Spazio: x.Spazio,
			Fluttuante: x.Fluttuante, Massimizzata: x.Massimizzata, Min: x.Minimizzata})
	}
	return scenari.DaFinestre(nome, descrizione, f, comandoPerRiaprire), nil
}

func comandoPerRiaprire(f scenari.Finestra) string {
	if h := hosts.DaTitolo(f.Titolo); h != "" {
		return "corewmctl ssh " + h
	}
	if v, err := desktop.Trova(f.App); err == nil && v != nil {
		return "corewmctl launch " + strings.TrimSuffix(v.ID, ".desktop")
	}
	if p, err := exec.LookPath(f.App); err == nil {
		return p
	}
	return ""
}

// fileSessione: dove si ricordano le finestre della sessione.
func fileSessione() string {
	d := os.Getenv("XDG_STATE_HOME")
	if d == "" {
		h, _ := os.UserHomeDir()
		d = filepath.Join(h, ".local", "state")
	}
	return filepath.Join(d, "corewm", "sessione.toml")
}

// session-save | session-restore [--force]: le finestre della sessione si
// ricordano (la shell lo fa ogni tanto e all'uscita) e si riaprono al login
// se [servizi] sessione = "ripristina" (--force lo fa comunque).
func comandoSessione(cmd string, args []string) error {
	if err := richiediION(); err != nil {
		return err
	}
	switch cmd {
	case "session-save":
		s, err := scenarioDaFinestre("sessione", time.Now().Format(time.RFC3339))
		if err != nil {
			return err
		}
		if len(s.Passi) == 0 {
			return nil // niente da ricordare: si tiene la sessione precedente
		}
		if err := os.MkdirAll(filepath.Dir(fileSessione()), 0o700); err != nil {
			return err
		}
		os.Remove(fileSessione())
		return scenari.Salva(fileSessione(), s)
	case "session-restore":
		g, err := config.Carica()
		if err != nil {
			return err
		}
		forza := len(args) > 0 && args[0] == "--force"
		if g.Servizi["sessione"] != "ripristina" && !forza {
			return nil
		}
		l, err := scenari.Carica(fileSessione())
		if err != nil || len(l) == 0 {
			return err
		}
		// le app già aperte (avvio automatico) non si raddoppiano; le sessioni
		// ssh sì, una per finestra salvata
		aperte := map[string]int{}
		if f, err := comp.Finestre(); err == nil {
			for _, x := range f {
				aperte[x.App]++
			}
		}
		for _, p := range l[0].Passi {
			if p.App != "" && aperte[p.App] > 0 && !strings.HasPrefix(p.Exec, "corewmctl ssh ") && !terminali[strings.ToLower(p.App)] {
				aperte[p.App]--
				continue
			}
			regola := p.Posto
			if p.Workspace != "" {
				regola = strings.TrimPrefix(strings.Join([]string{"spazio=" + p.Workspace, regola}, ", "), ", ")
				regola = strings.TrimSuffix(regola, ", ")
			}
			if p.App != "" && regola != "" {
				comp.Comando("place", map[string]any{"app": p.App, "rule": regola, "timeout": 30})
			}
			if err := comp.Comando("exec", map[string]any{"command": p.Exec}); err != nil {
				return err
			}
			time.Sleep(400 * time.Millisecond)
		}
	}
	return nil
}

// terminali: di questi se ne aprono quanti erano (non si raddoppiano le app
// a finestra unica, aperte magari dall'avvio automatico).
var terminali = map[string]bool{
	"foot": true, "footclient": true, "kitty": true, "alacritty": true, "org.wezfurlong.wezterm": true,
	"xterm": true, "org.kde.konsole": true, "konsole": true, "org.gnome.terminal": true, "gnome-terminal-server": true,
	"org.gnome.ptyxis": true, "com.mitchellh.ghostty": true, "ghostty": true, "xfce4-terminal": true, "terminator": true,
}

// legaAlGenitore: i comandi che restano accesi per la shell (fonti delle
// notifiche, stato degli host, spazi) finiscono quando finisce lei, anche se
// cade o viene riavviata senza chiuderli (niente processi orfani).
func legaAlGenitore() {
	syscall.Syscall(syscall.SYS_PRCTL, syscall.PR_SET_PDEATHSIG, uintptr(syscall.SIGTERM), 0)
	// il genitore potrebbe essere già morto tra l'avvio e qui
	if os.Getppid() == 1 {
		os.Exit(0)
	}
}
