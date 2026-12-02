// Package fonti — Guido Cauli <guido.cauli@gmail.com>
//
// Fonti di notifiche oltre al servizio D-Bus: journal di systemd, comandi
// periodici, file di log, argomenti ntfy. Ogni notifica esce come una riga
// JSON; la shell le mostra con le altre.
package fonti

import (
	"bufio"
	"context"
	"encoding/json"
	"io"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"sync"
	"time"

	"corewm/internal/config"
)

// Notifica è una riga dell'uscita.
type Notifica struct {
	Fonte   string `json:"fonte"`
	Tipo    string `json:"tipo"`
	Titolo  string `json:"titolo"`
	Testo   string `json:"testo"`
	Urgenza string `json:"urgenza"` // bassa, normale, critica
	// Livello come le priorità di syslog (emerg … debug), "" se non si sa:
	// la shell ne colora il titolo ([colori_notifiche]).
	Livello string `json:"livello,omitempty"`
	Ora     string `json:"ora"`
}

// livelloSyslog sono i livelli nell'ordine delle priorità di syslog (0…7).
var livelloSyslog = []string{"emerg", "alert", "crit", "err", "warning", "notice", "info", "debug"}

// paroleLivello riconosce il livello in una riga di log o di un comando
// (ERROR, WARN, [crit], level=warning…), la parola più grave per prima.
var paroleLivello = []struct {
	re      *regexp.Regexp
	livello string
}{
	{regexp.MustCompile(`(?i)\b(emerg|emergency|panic)\b`), "emerg"},
	{regexp.MustCompile(`(?i)\balert\b`), "alert"},
	{regexp.MustCompile(`(?i)\b(crit|critical|critico|fatal)\b`), "crit"},
	{regexp.MustCompile(`(?i)\b(err|error|errore|errors|failed|failure)\b`), "err"},
	{regexp.MustCompile(`(?i)\b(warn|warning|warnings|attenzione|avviso)\b`), "warning"},
	{regexp.MustCompile(`(?i)\bnotice\b`), "notice"},
	{regexp.MustCompile(`(?i)\binfo\b`), "info"},
	{regexp.MustCompile(`(?i)\bdebug\b`), "debug"},
}

// LivelloDi trova il livello di una riga di testo ("" se nessuna parola nota).
func LivelloDi(r string) string {
	for _, p := range paroleLivello {
		if p.re.MatchString(r) {
			return p.livello
		}
	}
	return ""
}

// Uscita scrive le notifiche, una per riga, con un limite per fonte (30 al
// minuto: un log impazzito non deve sommergere la barra).
type Uscita struct {
	mu     sync.Mutex
	w      io.Writer
	conti  map[string][]time.Time
	Limite int
}

func NuovaUscita(w io.Writer) *Uscita {
	return &Uscita{w: w, conti: map[string][]time.Time{}, Limite: 30}
}

func (u *Uscita) Invia(n Notifica) {
	u.mu.Lock()
	defer u.mu.Unlock()
	ora := time.Now()
	recenti := u.conti[n.Fonte][:0]
	for _, t := range u.conti[n.Fonte] {
		if ora.Sub(t) < time.Minute {
			recenti = append(recenti, t)
		}
	}
	if len(recenti) >= u.Limite {
		u.conti[n.Fonte] = recenti
		return
	}
	u.conti[n.Fonte] = append(recenti, ora)
	if n.Urgenza == "" {
		n.Urgenza = "normale"
	}
	n.Ora = ora.Format(time.RFC3339)
	if r := []rune(n.Testo); len(r) > 600 {
		n.Testo = string(r[:600]) + "…"
	}
	b, _ := json.Marshal(n)
	u.w.Write(append(b, '\n'))
}

// Avvia fa partire tutte le fonti e ritorna quando ctx finisce.
func Avvia(ctx context.Context, l []config.Fonte, u *Uscita) {
	var wg sync.WaitGroup
	for _, f := range l {
		f := f
		wg.Add(1)
		go func() {
			defer wg.Done()
			for ctx.Err() == nil {
				switch f.Tipo {
				case "journal":
					journal(ctx, f, u)
				case "comando":
					comando(ctx, f, u)
				case "file":
					file(ctx, f, u)
				case "ntfy":
					ntfy(ctx, f, u)
				case "webhook":
					webhook(ctx, f, u)
				case "imap":
					imapFonte(ctx, f, u)
				default:
					return
				}
				// la fonte si è fermata (journalctl uscito, rete caduta): si riprova
				select {
				case <-ctx.Done():
				case <-time.After(10 * time.Second):
				}
			}
		}()
	}
	wg.Wait()
}

var priorita = map[string]string{"emerg": "0", "alert": "1", "crit": "2", "err": "3", "warning": "4", "notice": "5", "info": "6"}

func journal(ctx context.Context, f config.Fonte, u *Uscita) {
	p := f.Parametri[0]
	if n, ok := priorita[p]; ok {
		p = n
	}
	args := []string{"-f", "-n", "0", "-o", "json", "-p", p}
	if len(f.Parametri) > 1 && f.Parametri[1] != "" {
		args = append(args, "-u", f.Parametri[1])
	}
	cmd := exec.CommandContext(ctx, "journalctl", args...)
	out, err := cmd.StdoutPipe()
	if err != nil {
		return
	}
	if cmd.Start() != nil {
		return
	}
	sc := bufio.NewScanner(out)
	sc.Buffer(make([]byte, 64*1024), 4*1024*1024)
	for sc.Scan() {
		var r map[string]any
		if json.Unmarshal(sc.Bytes(), &r) != nil {
			continue
		}
		testo := testoJournal(r["MESSAGE"])
		if testo == "" {
			continue
		}
		titolo := stringa(r["SYSLOG_IDENTIFIER"])
		if titolo == "" {
			titolo = strings.TrimSuffix(stringa(r["_SYSTEMD_UNIT"]), ".service")
		}
		pr, err := strconv.Atoi(stringa(r["PRIORITY"]))
		urg := "normale"
		if pr <= 2 {
			urg = "critica"
		}
		liv := ""
		if err == nil && pr >= 0 && pr < len(livelloSyslog) {
			liv = livelloSyslog[pr]
		}
		u.Invia(Notifica{Fonte: f.Nome, Tipo: "journal", Titolo: titolo, Testo: testo, Urgenza: urg, Livello: liv})
	}
	cmd.Wait()
}

func stringa(v any) string {
	s, _ := v.(string)
	return s
}

// testoJournal: MESSAGE è una stringa o, se non è testo valido, un array di byte.
func testoJournal(v any) string {
	switch x := v.(type) {
	case string:
		return strings.TrimSpace(x)
	case []any:
		b := make([]byte, 0, len(x))
		for _, c := range x {
			if f, ok := c.(float64); ok {
				b = append(b, byte(f))
			}
		}
		return strings.TrimSpace(strings.ToValidUTF8(string(b), "?"))
	}
	return ""
}

func comando(ctx context.Context, f config.Fonte, u *Uscita) {
	sec, _ := strconv.Atoi(f.Parametri[0])
	if sec < 5 {
		sec = 5
	}
	cmdline := f.Parametri[1]
	prima := map[string]bool{}
	for {
		c, cancella := context.WithTimeout(ctx, time.Duration(sec)*time.Second)
		out, _ := exec.CommandContext(c, "sh", "-c", cmdline).Output()
		cancella()
		ora := map[string]bool{}
		for _, r := range strings.Split(string(out), "\n") {
			r = strings.TrimSpace(r)
			if r == "" {
				continue
			}
			ora[r] = true
			if !prima[r] {
				urg := "normale"
				l := strings.ToLower(r)
				if strings.Contains(l, "critical") || strings.Contains(l, "critico") || strings.HasPrefix(l, "!") {
					urg = "critica"
				}
				liv := LivelloDi(r)
				if liv == "" && strings.HasPrefix(r, "!") {
					liv = "crit"
				}
				u.Invia(Notifica{Fonte: f.Nome, Tipo: "comando", Titolo: f.Nome, Testo: strings.TrimPrefix(r, "!"), Urgenza: urg, Livello: liv})
			}
		}
		prima = ora
		select {
		case <-ctx.Done():
			return
		case <-time.After(time.Duration(sec) * time.Second):
		}
	}
}

func file(ctx context.Context, f config.Fonte, u *Uscita) {
	path := f.Parametri[0]
	if strings.HasPrefix(path, "~/") {
		h, _ := os.UserHomeDir()
		path = filepath.Join(h, path[2:])
	}
	var re *regexp.Regexp
	if len(f.Parametri) > 1 && f.Parametri[1] != "" {
		re, _ = regexp.Compile(f.Parametri[1])
	}
	var pos int64 = -1
	var ino uint64
	resto := ""
	for {
		if st, err := os.Stat(path); err == nil {
			n := inode(st)
			if pos < 0 {
				pos, ino = st.Size(), n // si parte dalla fine
			} else if n != ino || st.Size() < pos {
				pos, ino, resto = 0, n, "" // ruotato o troncato
			}
			if st.Size() > pos {
				if fh, err := os.Open(path); err == nil {
					fh.Seek(pos, io.SeekStart)
					b, _ := io.ReadAll(io.LimitReader(fh, 1<<20))
					fh.Close()
					pos += int64(len(b))
					testo := resto + string(b)
					righe := strings.Split(testo, "\n")
					resto = righe[len(righe)-1]
					for _, r := range righe[:len(righe)-1] {
						r = strings.TrimSpace(r)
						if r == "" || (re != nil && !re.MatchString(r)) {
							continue
						}
						urg := "normale"
						l := strings.ToLower(r)
						if strings.Contains(l, "crit") || strings.Contains(l, "fatal") || strings.Contains(l, "emerg") {
							urg = "critica"
						}
						u.Invia(Notifica{Fonte: f.Nome, Tipo: "file", Titolo: f.Nome, Testo: r, Urgenza: urg, Livello: LivelloDi(r)})
					}
				}
			}
		}
		select {
		case <-ctx.Done():
			return
		case <-time.After(2 * time.Second):
		}
	}
}

func ntfy(ctx context.Context, f config.Fonte, u *Uscita) {
	url := strings.TrimRight(f.Parametri[0], "/") + "/json"
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, url, nil)
	if err != nil {
		return
	}
	risp, err := http.DefaultClient.Do(req)
	if err != nil {
		return
	}
	defer risp.Body.Close()
	if risp.StatusCode != http.StatusOK {
		return
	}
	sc := bufio.NewScanner(risp.Body)
	sc.Buffer(make([]byte, 64*1024), 1024*1024)
	for sc.Scan() {
		var m struct {
			Event    string `json:"event"`
			Topic    string `json:"topic"`
			Title    string `json:"title"`
			Message  string `json:"message"`
			Priority int    `json:"priority"`
		}
		if json.Unmarshal(sc.Bytes(), &m) != nil || m.Event != "message" {
			continue
		}
		titolo := m.Title
		if titolo == "" {
			titolo = m.Topic
		}
		urg := "normale"
		switch {
		case m.Priority >= 5:
			urg = "critica"
		case m.Priority > 0 && m.Priority <= 2:
			urg = "bassa"
		}
		// priorità di ntfy: 5 massima, 4 alta, 3 normale, 2 bassa, 1 minima
		liv := map[int]string{5: "crit", 4: "warning", 3: "notice", 2: "info", 1: "info"}[m.Priority]
		if liv == "" {
			liv = LivelloDi(titolo + " " + m.Message)
		}
		u.Invia(Notifica{Fonte: f.Nome, Tipo: "ntfy", Titolo: titolo, Testo: m.Message, Urgenza: urg, Livello: liv})
	}
}
