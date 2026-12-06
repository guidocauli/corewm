// Comandi delle notifiche per la shell e per Inti: storico, regole per app,
// Non disturbare a tempo e suoni.
//
// corewmctl — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
package main

import (
	"bufio"
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"strconv"
	"strings"
	"time"

	"corewm/internal/config"
	"corewm/internal/i18n"
	"corewm/internal/notifs"
)

func notifSettingsPath() string { return config.Path("notifications.toml") }

// salvaENotifica: le impostazioni cambiate arrivano alla shell.
func saveNotif(s notifs.Settings) error {
	if err := notifs.Save(notifSettingsPath(), s); err != nil {
		return err
	}
	notifyShell("notifications", "reload")
	return printJSON(s.Filled())
}

func cmdNotif(cmd string, args []string) error {
	path := notifSettingsPath()
	switch cmd {
	case "notif-store":
		return notifStore()

	case "notif-settings":
		s, err := notifs.Load(path)
		if err != nil {
			return err
		}
		return printJSON(s.Filled())

	case "notif-history":
		q := notifs.Query{Limit: 500}
		for i := 0; i < len(args); i++ {
			a := args[i]
			next := func() (string, error) {
				if i+1 >= len(args) {
					return "", i18n.Errorf("notif-history: %s needs a value", a)
				}
				i++
				return args[i], nil
			}
			var err error
			switch a {
			case "--clear":
				if err := notifs.Clear(notifs.HistoryPath()); err != nil {
					return err
				}
				return printJSON([]notifs.Entry{})
			case "--search":
				q.Search, err = next()
			case "--app":
				q.App, err = next()
			case "--critical":
				q.Urgent = true
			case "--limit":
				var v string
				if v, err = next(); err == nil {
					q.Limit, err = strconv.Atoi(v)
				}
			case "--days":
				var v string
				if v, err = next(); err == nil {
					var d int
					if d, err = strconv.Atoi(v); err == nil && d > 0 {
						q.Since = time.Now().AddDate(0, 0, -d)
					}
				}
			default:
				return i18n.Errorf("notif-history: unknown argument: %s", a)
			}
			if err != nil {
				return err
			}
		}
		l, err := notifs.Read(notifs.HistoryPath(), q)
		if err != nil {
			return err
		}
		if jsonOut {
			return printJSON(l)
		}
		for _, e := range l {
			fmt.Printf("%s  %-16s %-8s %s — %s\n", e.Time, e.App, e.Urgency, e.Title, strings.ReplaceAll(e.Text, "\n", " "))
		}
		return nil

	case "notif-apps":
		l, err := notifs.Apps(notifs.HistoryPath())
		if err != nil {
			return err
		}
		if l == nil {
			l = []notifs.AppCount{}
		}
		return printJSON(l)

	case "notif-rule":
		// notif-rule APP [mute=on|off] [priority=low|normal|critical|app] [sound=none|default|FILE]
		if err := atLeast(args, 1, "notif-rule APP [mute=on|off] [priority=P] [sound=S]"); err != nil {
			return err
		}
		s, err := notifs.Load(path)
		if err != nil {
			return err
		}
		r, _ := ruleExact(s, args[0])
		r.App = strings.TrimSpace(args[0])
		if r.App == "" {
			return i18n.Errorf("notif-rule: empty application name")
		}
		for _, kv := range args[1:] {
			k, v, ok := strings.Cut(kv, "=")
			if !ok {
				return i18n.Errorf("notif-rule: expected KEY=VALUE: %s", kv)
			}
			switch k {
			case "mute":
				r.Mute = v == "on" || v == "true" || v == "1"
			case "priority":
				if v == "app" {
					v = ""
				}
				if !notifs.ValidPriority(v) {
					return i18n.Errorf("notif-rule: invalid priority: %s (low, normal, critical, app)", v)
				}
				r.Priority = v
			case "sound":
				if v != "" && v != "none" && v != "default" {
					if st, err := os.Stat(v); err != nil || st.IsDir() {
						return i18n.Errorf("notif-rule: sound file not found: %s", v)
					}
				}
				r.Sound = v
			default:
				return i18n.Errorf("notif-rule: unknown key: %s", k)
			}
		}
		s.SetRule(r)
		return saveNotif(s)

	case "notif-rule-del":
		if err := atLeast(args, 1, "notif-rule-del APP"); err != nil {
			return err
		}
		s, err := notifs.Load(path)
		if err != nil {
			return err
		}
		s.SetRule(notifs.Rule{App: args[0]})
		return saveNotif(s)

	case "notif-set":
		// notif-set history on|off | keep_days N | keep_entries N
		if err := atLeast(args, 2, "notif-set history on|off | keep_days N | keep_entries N"); err != nil {
			return err
		}
		s, err := notifs.Load(path)
		if err != nil {
			return err
		}
		switch args[0] {
		case "history":
			on := args[1] == "on" || args[1] == "true" || args[1] == "1"
			s.History = &on
			if on {
				s.History = nil
			}
		case "keep_days", "keep_entries":
			n, err := strconv.Atoi(args[1])
			if err != nil || n < 0 || n > 100000 {
				return i18n.Errorf("notif-set: invalid number: %s", args[1])
			}
			if args[0] == "keep_days" {
				s.KeepDays = n
			} else {
				s.KeepEntries = n
			}
		default:
			return i18n.Errorf("notif-set: unknown key: %s", args[0])
		}
		return saveNotif(s)

	case "dnd":
		// dnd [status] | off | for MINUTES | until HH:MM
		s, err := notifs.Load(path)
		if err != nil {
			return err
		}
		if len(args) == 0 || args[0] == "status" {
			return printJSON(s.Filled())
		}
		now := time.Now()
		switch args[0] {
		case "off":
			s.DNDUntil = ""
			// anche il Non disturbare acceso a mano nella shell
			notifyShell("notifications", "dnd", "false")
		case "for":
			if err := atLeast(args, 2, "dnd for MINUTES"); err != nil {
				return err
			}
			m, err := strconv.Atoi(args[1])
			if err != nil || m <= 0 || m > 7*24*60 {
				return i18n.Errorf("dnd: invalid minutes: %s", args[1])
			}
			s.DNDUntil = now.Add(time.Duration(m) * time.Minute).Format(time.RFC3339)
		case "until":
			if err := atLeast(args, 2, "dnd until HH:MM"); err != nil {
				return err
			}
			t, err := untilTime(now, args[1])
			if err != nil {
				return err
			}
			s.DNDUntil = t.Format(time.RFC3339)
		default:
			return i18n.Errorf("dnd: unknown argument: %s", args[0])
		}
		return saveNotif(s)

	case "notif-sound":
		// notif-sound [default|FILE]: suona e torna subito
		what := "default"
		if len(args) > 0 {
			what = args[0]
		}
		return playSound(what)
	}
	return i18n.E("cli.unknown", cmd)
}

// regolaEsatta: la regola proprio di quell'app (non quella per tutte).
func ruleExact(s notifs.Settings, app string) (notifs.Rule, bool) {
	for _, r := range s.Rules {
		if notifs.NormApp(r.App) == notifs.NormApp(app) {
			return r, true
		}
	}
	return notifs.Rule{}, false
}

// oraFinale: HH:MM di oggi, o di domani se è già passata.
func untilTime(now time.Time, hhmm string) (time.Time, error) {
	t, err := time.ParseInLocation("15:04", hhmm, now.Location())
	if err != nil {
		return time.Time{}, i18n.Errorf("dnd: invalid time: %s (HH:MM)", hhmm)
	}
	out := time.Date(now.Year(), now.Month(), now.Day(), t.Hour(), t.Minute(), 0, 0, now.Location())
	if !out.After(now) {
		out = out.AddDate(0, 0, 1)
	}
	return out, nil
}

// archivioNotifiche: righe JSON dalla shell, una per notifica, finché la
// shell non chiude. Rispetta history = false e sfoltisce lo storico
// all'avvio e ogni 200 voci.
func notifStore() error {
	path := notifs.HistoryPath()
	setPath := notifSettingsPath()
	var s notifs.Settings
	var mod time.Time
	reload := func() {
		st, err := os.Stat(setPath)
		var m time.Time
		if err == nil {
			m = st.ModTime()
		}
		if m.Equal(mod) && !mod.IsZero() {
			return
		}
		mod = m
		if x, err := notifs.Load(setPath); err == nil {
			s = x
		}
	}
	prune := func() {
		f := s.Filled()
		_ = notifs.Prune(path, f["keep_entries"].(int), time.Duration(f["keep_days"].(int))*24*time.Hour)
	}
	reload()
	prune()
	n := 0
	sc := bufio.NewScanner(os.Stdin)
	sc.Buffer(make([]byte, 64<<10), 1<<20)
	for sc.Scan() {
		var e notifs.Entry
		if json.Unmarshal(sc.Bytes(), &e) != nil {
			continue
		}
		reload()
		if !s.HistoryOn() {
			continue
		}
		if err := notifs.Append(path, e); err != nil {
			fmt.Fprintln(os.Stderr, "corewmctl: notif-store:", err)
			continue
		}
		if n++; n%200 == 0 {
			prune()
		}
	}
	return sc.Err()
}

// suona: un file con il primo lettore disponibile (PipeWire, PulseAudio,
// libcanberra); "default" è il suono dei messaggi del tema dei suoni.
func playSound(what string) error {
	if what == "" || what == "none" {
		return nil
	}
	file := what
	if what == "default" {
		file = ""
		for _, f := range []string{
			"/usr/share/sounds/freedesktop/stereo/message-new-instant.oga",
			"/usr/share/sounds/freedesktop/stereo/message.oga",
			"/usr/share/sounds/freedesktop/stereo/bell.oga",
		} {
			if _, err := os.Stat(f); err == nil {
				file = f
				break
			}
		}
		if file == "" {
			// senza file: libcanberra con il nome del suono
			if p, err := exec.LookPath("canberra-gtk-play"); err == nil {
				return exec.Command(p, "-i", "message-new-instant").Start()
			}
			return i18n.Errorf("notif-sound: no sound player or sound file found")
		}
	} else if _, err := os.Stat(file); err != nil {
		return err
	}
	for _, p := range []struct {
		cmd  string
		args []string
	}{
		{"pw-play", []string{file}},
		{"paplay", []string{file}},
		{"canberra-gtk-play", []string{"-f", file}},
	} {
		if exe, err := exec.LookPath(p.cmd); err == nil {
			return exec.Command(exe, p.args...).Start()
		}
	}
	return i18n.Errorf("notif-sound: no sound player found (pw-play, paplay, canberra-gtk-play)")
}
