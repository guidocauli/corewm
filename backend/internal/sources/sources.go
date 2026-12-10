// Package fonti — Guido Cauli <guido.cauli@gmail.com>
//
// Fonti di notifiche oltre al servizio D-Bus: journal di systemd, comandi
// periodici, file di log, argomenti ntfy. Ogni notifica esce come una riga
// JSON; la shell le mostra con le altre.
package sources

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
type Notify struct {
	Source  string `json:"source"`
	Kind    string `json:"type"`
	Title   string `json:"title"`
	Text    string `json:"text"`
	Urgency string `json:"urgency"` // bassa, normale, critica
	// Livello come le priorità di syslog (emerg … debug), "" se non si sa:
	// la shell ne colora il titolo ([colori_notifiche]).
	Level string `json:"level,omitempty"`
	Now   string `json:"time"`
}

// livelloSyslog sono i livelli nell'ordine delle priorità di syslog (0…7).
var syslogLevel = []string{"emerg", "alert", "crit", "err", "warning", "notice", "info", "debug"}

// paroleLivello riconosce il livello in una riga di log o di un comando
// (ERROR, WARN, [crit], level=warning…), la parola più grave per prima.
var levelWords = []struct {
	re    *regexp.Regexp
	level string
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
func LevelOf(r string) string {
	for _, p := range levelWords {
		if p.re.MatchString(r) {
			return p.level
		}
	}
	return ""
}

// Uscita scrive le notifiche, una per riga, con un limite per fonte (30 al
// minuto: un log impazzito non deve sommergere la barra).
type Output struct {
	mu      sync.Mutex
	w       io.Writer
	tallies map[string][]time.Time
	Limit   int
}

func NewOutput(w io.Writer) *Output {
	return &Output{w: w, tallies: map[string][]time.Time{}, Limit: 30}
}

func (u *Output) Send(n Notify) {
	u.mu.Lock()
	defer u.mu.Unlock()
	now := time.Now()
	recents := u.tallies[n.Source][:0]
	for _, t := range u.tallies[n.Source] {
		if now.Sub(t) < time.Minute {
			recents = append(recents, t)
		}
	}
	if len(recents) >= u.Limit {
		u.tallies[n.Source] = recents
		return
	}
	u.tallies[n.Source] = append(recents, now)
	if n.Urgency == "" {
		n.Urgency = "normal"
	}
	n.Now = now.Format(time.RFC3339)
	if r := []rune(n.Text); len(r) > 600 {
		n.Text = string(r[:600]) + "…"
	}
	b, _ := json.Marshal(n)
	u.w.Write(append(b, '\n'))
}

// Avvia fa partire tutte le fonti e ritorna quando ctx finisce.
func Start(ctx context.Context, l []config.Source, u *Output) {
	var wg sync.WaitGroup
	for _, f := range l {
		f := f
		wg.Add(1)
		go func() {
			defer wg.Done()
			for ctx.Err() == nil {
				switch f.Kind {
				case "journal":
					journal(ctx, f, u)
				case "command":
					command(ctx, f, u)
				case "file":
					file(ctx, f, u)
				case "ntfy":
					ntfy(ctx, f, u)
				case "webhook":
					webhook(ctx, f, u)
				case "imap":
					imapSource(ctx, f, u)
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

// Righe del journal note per essere innocue, che non si notificano: il
// programma (SYSLOG_IDENTIFIER) e un pezzo del messaggio. Su sistemi senza
// systemd-homed o senza /etc/tcb (Arch, Debian…) accounts-daemon le scrive a
// ogni avvio o accesso.
var harmlessJournal = []struct{ ident, text string }{
	{"accounts-daemon", "couldn't list homed users"},
	{"accounts-daemon", "Unable to open /etc/tcb"},
	{"accounts-daemon", "Impossibile aprire /etc/tcb"},
}

// innocua: la riga è tra quelle note per essere innocue
func harmless(ident, text string) bool {
	for _, h := range harmlessJournal {
		if ident == h.ident && strings.Contains(text, h.text) {
			return true
		}
	}
	return false
}

var priority = map[string]string{"emerg": "0", "alert": "1", "crit": "2", "err": "3", "warning": "4", "notice": "5", "info": "6"}

func journal(ctx context.Context, f config.Source, u *Output) {
	p := f.Params[0]
	if n, ok := priority[p]; ok {
		p = n
	}
	args := []string{"-f", "-n", "0", "-o", "json", "-p", p}
	if len(f.Params) > 1 && f.Params[1] != "" {
		args = append(args, "-u", f.Params[1])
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
		text := journalText(r["MESSAGE"])
		if text == "" {
			continue
		}
		title := strVal(r["SYSLOG_IDENTIFIER"])
		if title == "" {
			title = strings.TrimSuffix(strVal(r["_SYSTEMD_UNIT"]), ".service")
		}
		if harmless(title, text) {
			continue
		}
		pr, err := strconv.Atoi(strVal(r["PRIORITY"]))
		urg := "normal"
		if pr <= 2 {
			urg = "critical"
		}
		lvl := ""
		if err == nil && pr >= 0 && pr < len(syslogLevel) {
			lvl = syslogLevel[pr]
		}
		u.Send(Notify{Source: f.Name, Kind: "journal", Title: title, Text: text, Urgency: urg, Level: lvl})
	}
	cmd.Wait()
}

func strVal(v any) string {
	s, _ := v.(string)
	return s
}

// testoJournal: MESSAGE è una stringa o, se non è testo valido, un array di byte.
func journalText(v any) string {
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

func command(ctx context.Context, f config.Source, u *Output) {
	sec, _ := strconv.Atoi(f.Params[0])
	if sec < 5 {
		sec = 5
	}
	cmdline := f.Params[1]
	first := map[string]bool{}
	for {
		c, erase := context.WithTimeout(ctx, time.Duration(sec)*time.Second)
		out, _ := exec.CommandContext(c, "sh", "-c", cmdline).Output()
		erase()
		now := map[string]bool{}
		for _, r := range strings.Split(string(out), "\n") {
			r = strings.TrimSpace(r)
			if r == "" {
				continue
			}
			now[r] = true
			if !first[r] {
				urg := "normal"
				l := strings.ToLower(r)
				if strings.Contains(l, "critical") || strings.Contains(l, "critical") || strings.HasPrefix(l, "!") {
					urg = "critical"
				}
				lvl := LevelOf(r)
				if lvl == "" && strings.HasPrefix(r, "!") {
					lvl = "crit"
				}
				u.Send(Notify{Source: f.Name, Kind: "command", Title: f.Name, Text: strings.TrimPrefix(r, "!"), Urgency: urg, Level: lvl})
			}
		}
		first = now
		select {
		case <-ctx.Done():
			return
		case <-time.After(time.Duration(sec) * time.Second):
		}
	}
}

func file(ctx context.Context, f config.Source, u *Output) {
	path := f.Params[0]
	if strings.HasPrefix(path, "~/") {
		h, _ := os.UserHomeDir()
		path = filepath.Join(h, path[2:])
	}
	var re *regexp.Regexp
	if len(f.Params) > 1 && f.Params[1] != "" {
		re, _ = regexp.Compile(f.Params[1])
	}
	var pos int64 = -1
	var ino uint64
	rest := ""
	for {
		if st, err := os.Stat(path); err == nil {
			n := inode(st)
			if pos < 0 {
				pos, ino = st.Size(), n // si parte dalla fine
			} else if n != ino || st.Size() < pos {
				pos, ino, rest = 0, n, "" // ruotato o troncato
			}
			if st.Size() > pos {
				if fh, err := os.Open(path); err == nil {
					fh.Seek(pos, io.SeekStart)
					b, _ := io.ReadAll(io.LimitReader(fh, 1<<20))
					fh.Close()
					pos += int64(len(b))
					text := rest + string(b)
					rows := strings.Split(text, "\n")
					rest = rows[len(rows)-1]
					for _, r := range rows[:len(rows)-1] {
						r = strings.TrimSpace(r)
						if r == "" || (re != nil && !re.MatchString(r)) {
							continue
						}
						urg := "normal"
						l := strings.ToLower(r)
						if strings.Contains(l, "crit") || strings.Contains(l, "fatal") || strings.Contains(l, "emerg") {
							urg = "critical"
						}
						u.Send(Notify{Source: f.Name, Kind: "file", Title: f.Name, Text: r, Urgency: urg, Level: LevelOf(r)})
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

func ntfy(ctx context.Context, f config.Source, u *Output) {
	url := strings.TrimRight(f.Params[0], "/") + "/json"
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, url, nil)
	if err != nil {
		return
	}
	resp, err := http.DefaultClient.Do(req)
	if err != nil {
		return
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return
	}
	sc := bufio.NewScanner(resp.Body)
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
		title := m.Title
		if title == "" {
			title = m.Topic
		}
		urg := "normal"
		switch {
		case m.Priority >= 5:
			urg = "critical"
		case m.Priority > 0 && m.Priority <= 2:
			urg = "low"
		}
		// priorità di ntfy: 5 massima, 4 alta, 3 normale, 2 bassa, 1 minima
		lvl := map[int]string{5: "crit", 4: "warning", 3: "notice", 2: "info", 1: "info"}[m.Priority]
		if lvl == "" {
			lvl = LevelOf(title + " " + m.Message)
		}
		u.Send(Notify{Source: f.Name, Kind: "ntfy", Title: title, Text: m.Message, Urgency: urg, Level: lvl})
	}
}
