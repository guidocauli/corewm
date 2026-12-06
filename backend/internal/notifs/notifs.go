// Package notifs: storico delle notifiche, regole per app e Non disturbare
// a tempo (Inti e la shell di Core:WM).
//
// Lo storico è un file JSON Lines in ~/.local/share/corewm (permessi 0600:
// le notifiche possono contenere testi privati); le impostazioni stanno in
// ~/.config/corewm/notifications.toml.
//
// Core:WM — Guido Cauli <guido.cauli@gmail.com>
// Licenza GPL-3.0
package notifs

import (
	"bufio"
	"bytes"
	"encoding/json"
	"errors"
	"io/fs"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"time"

	"github.com/BurntSushi/toml"
)

// Voce: una notifica dello storico.
type Entry struct {
	Time    string `json:"time"` // RFC 3339
	App     string `json:"app"`  // app D-Bus o fonte ([notifications])
	Kind    string `json:"kind"` // "dbus" o "source"
	Title   string `json:"title"`
	Text    string `json:"text"`
	Urgency string `json:"urgency"`         // low, normal, critical (dopo le regole)
	Level   string `json:"level,omitempty"` // syslog, per le fonti
	Muted   bool   `json:"muted,omitempty"` // non mostrata (regola)
	DND     bool   `json:"dnd,omitempty"`   // arrivata con Non disturbare
}

// Regola per un'app (o "*" per tutte quelle senza regola propria).
type Rule struct {
	App string `toml:"app" json:"app"`
	// Muta: la notifica non va nel pannello né suona (resta nello storico).
	Mute bool `toml:"mute,omitempty" json:"mute"`
	// Priorità: "" (quella dell'app), low, normal, critical.
	Priority string `toml:"priority,omitempty" json:"priority"`
	// Suono: "" o "none" nessuno, "default" quello del tema dei suoni, o un file.
	Sound string `toml:"sound,omitempty" json:"sound"`
}

// Impostazioni: notifications.toml.
type Settings struct {
	// Storico: false non registra nulla (nil = sì).
	History *bool `toml:"history,omitempty" json:"-"`
	// Giorni e voci tenuti nello storico (0 = predefinito).
	KeepDays    int `toml:"keep_days,omitzero" json:"keep_days"`
	KeepEntries int `toml:"keep_entries,omitzero" json:"keep_entries"`
	// Non disturbare fino a quest'ora (RFC 3339); vuoto = spento.
	DNDUntil string `toml:"dnd_until,omitempty" json:"dnd_until"`
	Rules    []Rule `toml:"rule,omitempty" json:"rules"`
}

const (
	DefaultKeepDays    = 30
	DefaultKeepEntries = 5000
	maxText            = 4000
)

// StoricoAttivo: lo storico si registra.
func (s Settings) HistoryOn() bool { return s.History == nil || *s.History }

// Valori con i predefiniti, per il JSON.
func (s Settings) Filled() map[string]any {
	days, entries := s.KeepDays, s.KeepEntries
	if days <= 0 {
		days = DefaultKeepDays
	}
	if entries <= 0 {
		entries = DefaultKeepEntries
	}
	rules := s.Rules
	if rules == nil {
		rules = []Rule{}
	}
	until := s.DNDUntil
	if t, err := time.Parse(time.RFC3339, until); err != nil || !t.After(time.Now()) {
		until = ""
	}
	return map[string]any{
		"history": s.HistoryOn(), "keep_days": days, "keep_entries": entries,
		"dnd_until": until, "rules": rules,
	}
}

// --- percorsi ------------------------------------------------------------------

// FileStorico: ~/.local/share/corewm/notifications.jsonl (o XDG_DATA_HOME).
func HistoryPath() string {
	if d := os.Getenv("COREWM_DATA"); d != "" {
		return filepath.Join(d, "notifications.jsonl")
	}
	if x := os.Getenv("XDG_DATA_HOME"); x != "" {
		return filepath.Join(x, "corewm", "notifications.jsonl")
	}
	home, _ := os.UserHomeDir()
	return filepath.Join(home, ".local", "share", "corewm", "notifications.jsonl")
}

// --- impostazioni -----------------------------------------------------------

// Carica legge le impostazioni; un file assente dà quelle predefinite.
func Load(path string) (Settings, error) {
	var s Settings
	b, err := os.ReadFile(path)
	if errors.Is(err, fs.ErrNotExist) {
		return s, nil
	}
	if err != nil {
		return s, err
	}
	if _, err := toml.Decode(string(b), &s); err != nil {
		return s, err
	}
	return s, nil
}

// Salva scrive le impostazioni (file temporaneo e rinomina).
func Save(path string, s Settings) error {
	if err := os.MkdirAll(filepath.Dir(path), 0o755); err != nil {
		return err
	}
	var b bytes.Buffer
	b.WriteString("# Core:WM notifications: history, per-app rules, timed Do Not Disturb (written by Inti)\n")
	if err := toml.NewEncoder(&b).Encode(s); err != nil {
		return err
	}
	tmp := path + ".tmp"
	if err := os.WriteFile(tmp, b.Bytes(), 0o644); err != nil {
		return err
	}
	return os.Rename(tmp, path)
}

// NormalizzaApp: le regole valgono senza distinguere maiuscole e spazi.
func NormApp(a string) string { return strings.ToLower(strings.TrimSpace(a)) }

// ValidaPriorità: "", low, normal, critical.
func ValidPriority(p string) bool {
	switch p {
	case "", "low", "normal", "critical":
		return true
	}
	return false
}

// Imposta la regola di app (la crea se manca). Una regola senza nulla di
// diverso dal normale si toglie.
func (s *Settings) SetRule(r Rule) {
	r.App = strings.TrimSpace(r.App)
	if r.Sound == "none" {
		r.Sound = ""
	}
	empty := !r.Mute && r.Priority == "" && r.Sound == ""
	out := s.Rules[:0:0]
	done := false
	for _, x := range s.Rules {
		if NormApp(x.App) == NormApp(r.App) {
			if !empty && !done {
				out = append(out, r)
			}
			done = true
			continue
		}
		out = append(out, x)
	}
	if !done && !empty {
		out = append(out, r)
	}
	sort.SliceStable(out, func(i, j int) bool {
		if out[i].App == "*" || out[j].App == "*" {
			return out[i].App == "*"
		}
		return NormApp(out[i].App) < NormApp(out[j].App)
	})
	s.Rules = out
}

// Regola: quella dell'app, altrimenti "*", altrimenti nessuna.
func (s Settings) RuleFor(app string) (Rule, bool) {
	var all *Rule
	for i, r := range s.Rules {
		if NormApp(r.App) == NormApp(app) {
			return r, true
		}
		if r.App == "*" {
			all = &s.Rules[i]
		}
	}
	if all != nil {
		return *all, true
	}
	return Rule{}, false
}

// --- storico --------------------------------------------------------------------

// Aggiungi scrive una voce in fondo allo storico (testi troppo lunghi tagliati).
func Append(path string, e Entry) error {
	if err := os.MkdirAll(filepath.Dir(path), 0o700); err != nil {
		return err
	}
	// ora locale senza frazioni: le voci si confrontano anche come testo
	if t, err := time.Parse(time.RFC3339, e.Time); err == nil {
		e.Time = t.Local().Format(time.RFC3339)
	} else {
		e.Time = time.Now().Format(time.RFC3339)
	}
	e.Text = cut(e.Text, maxText)
	e.Title = cut(e.Title, 500)
	b, err := json.Marshal(e)
	if err != nil {
		return err
	}
	f, err := os.OpenFile(path, os.O_APPEND|os.O_CREATE|os.O_WRONLY, 0o600)
	if err != nil {
		return err
	}
	_, err = f.Write(append(b, '\n'))
	if cerr := f.Close(); err == nil {
		err = cerr
	}
	return err
}

func cut(s string, n int) string {
	if len(s) <= n {
		return s
	}
	r := []rune(s)
	if len(r) <= n {
		return s
	}
	return string(r[:n]) + "…"
}

// Domanda: filtri dello storico.
type Query struct {
	Search string // nel titolo, nel testo o nell'app, senza maiuscole
	App    string // app esatta (senza maiuscole)
	Since  time.Time
	Limit  int  // 0 = tutte
	Urgent bool // solo critiche
}

func readAll(path string) ([]Entry, error) {
	f, err := os.Open(path)
	if errors.Is(err, fs.ErrNotExist) {
		return nil, nil
	}
	if err != nil {
		return nil, err
	}
	defer f.Close()
	var out []Entry
	sc := bufio.NewScanner(f)
	sc.Buffer(make([]byte, 64<<10), 1<<20)
	for sc.Scan() {
		var e Entry
		// righe rovinate (scrittura interrotta): si saltano
		if json.Unmarshal(sc.Bytes(), &e) == nil && e.Time != "" {
			out = append(out, e)
		}
	}
	return out, sc.Err()
}

// Leggi restituisce le voci che passano i filtri, dalla più recente.
func Read(path string, q Query) ([]Entry, error) {
	all, err := readAll(path)
	if err != nil {
		return nil, err
	}
	words := strings.Fields(strings.ToLower(q.Search))
	app := NormApp(q.App)
	out := []Entry{}
	for i := len(all) - 1; i >= 0; i-- {
		e := all[i]
		if app != "" && NormApp(e.App) != app {
			continue
		}
		if q.Urgent && e.Urgency != "critical" {
			continue
		}
		if !q.Since.IsZero() {
			if t, err := time.Parse(time.RFC3339, e.Time); err != nil || t.Before(q.Since) {
				continue
			}
		}
		if len(words) > 0 {
			hay := strings.ToLower(e.App + "\n" + e.Title + "\n" + e.Text)
			ok := true
			for _, w := range words {
				if !strings.Contains(hay, w) {
					ok = false
					break
				}
			}
			if !ok {
				continue
			}
		}
		out = append(out, e)
		if q.Limit > 0 && len(out) >= q.Limit {
			break
		}
	}
	return out, nil
}

// App dello storico: quante notifiche e l'ultima, dalla più recente.
type AppCount struct {
	App   string `json:"app"`
	Kind  string `json:"kind"`
	Count int    `json:"count"`
	Last  string `json:"last"`
}

func Apps(path string) ([]AppCount, error) {
	all, err := readAll(path)
	if err != nil {
		return nil, err
	}
	idx := map[string]int{}
	out := []AppCount{}
	for _, e := range all {
		k := NormApp(e.App)
		if k == "" {
			continue
		}
		i, ok := idx[k]
		if !ok {
			i = len(out)
			idx[k] = i
			out = append(out, AppCount{App: e.App, Kind: e.Kind})
		}
		out[i].Count++
		out[i].Last = e.Time
	}
	sort.SliceStable(out, func(i, j int) bool { return out[i].Last > out[j].Last })
	return out, nil
}

// Sfoltisci tiene al più maxEntries voci, non più vecchie di maxAge.
// Riscrive il file solo se c'è qualcosa da togliere. Va chiamata solo da chi
// scrive lo storico (notif-store): una scrittura nel mezzo andrebbe persa.
func Prune(path string, maxEntries int, maxAge time.Duration) error {
	all, err := readAll(path)
	if err != nil || all == nil {
		return err
	}
	limit := time.Now().Add(-maxAge)
	keep := all[:0:0]
	for _, e := range all {
		if t, err := time.Parse(time.RFC3339, e.Time); err == nil && t.Before(limit) {
			continue
		}
		keep = append(keep, e)
	}
	if maxEntries > 0 && len(keep) > maxEntries {
		keep = keep[len(keep)-maxEntries:]
	}
	if len(keep) == len(all) {
		return nil
	}
	return writeAll(path, keep)
}

func writeAll(path string, l []Entry) error {
	var b bytes.Buffer
	for _, e := range l {
		j, err := json.Marshal(e)
		if err != nil {
			return err
		}
		b.Write(j)
		b.WriteByte('\n')
	}
	tmp := path + ".tmp"
	if err := os.WriteFile(tmp, b.Bytes(), 0o600); err != nil {
		return err
	}
	return os.Rename(tmp, path)
}

// Svuota toglie tutto lo storico.
func Clear(path string) error {
	err := os.Remove(path)
	if errors.Is(err, fs.ErrNotExist) {
		return nil
	}
	return err
}
