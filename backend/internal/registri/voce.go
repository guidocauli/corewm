// Package registri: i log di più host insieme, per Monarch.
//
// Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Da ogni host (e da questa macchina) arrivano le righe del journal, o di un
// file, via ssh; qui si mettono in ordine di tempo, si tengono le ultime e si
// filtrano. Sugli host non si installa niente.
package registri

import (
	"encoding/json"
	"regexp"
	"strconv"
	"strings"
	"time"
	"unicode/utf8"
)

// Voce: una riga di log.
type Voce struct {
	N    int64  `json:"n"`           // di seguito, la identifica
	Host string `json:"h"`           // "" = questa macchina
	T    int64  `json:"t"`           // microsecondi dal 1970
	P    int    `json:"p"`           // gravità di syslog, 0-7
	Unit string `json:"u,omitempty"` // unità systemd
	ID   string `json:"i,omitempty"` // programma
	PID  string `json:"pid,omitempty"`
	Msg  string `json:"m"`
	// Tagliata: Msg è solo l'inizio (tutto con la richiesta «details»)
	Tagliata bool     `json:"cut,omitempty"`
	Trovato  [][2]int `json:"x,omitempty"` // dove corrisponde al filtro (UTF-16)

	vecchia bool // dell'arretrato chiesto all'inizio
}

const massimoMsg = 64 << 10

// daJournal legge una riga di «journalctl -o json».
func daJournal(riga []byte) (Voce, bool) {
	var j map[string]json.RawMessage
	if len(riga) == 0 || riga[0] != '{' || json.Unmarshal(riga, &j) != nil {
		return Voce{}, false
	}
	t, err := strconv.ParseInt(campo(j["__REALTIME_TIMESTAMP"]), 10, 64)
	if err != nil {
		return Voce{}, false
	}
	v := Voce{T: t, P: 6, Unit: campo(j["UNIT"]), ID: campo(j["SYSLOG_IDENTIFIER"]), PID: campo(j["_PID"]), Msg: campo(j["MESSAGE"])}
	if n, err := strconv.Atoi(campo(j["PRIORITY"])); err == nil && n >= 0 && n <= 7 {
		v.P = n
	}
	// UNIT: di chi parla systemd; altrimenti chi ha scritto
	if v.Unit == "" {
		v.Unit = campo(j["_SYSTEMD_UNIT"])
	}
	if v.ID == "" {
		v.ID = campo(j["_COMM"])
	}
	return pulita(v), true
}

// campo: una stringa, i byte uno per uno (se non è testo) o l'ultimo di più
// valori
func campo(r json.RawMessage) string {
	if len(r) == 0 {
		return ""
	}
	var s string
	if json.Unmarshal(r, &s) == nil {
		return s
	}
	// (non []byte: per JSON sarebbe base64)
	var n []int
	if json.Unmarshal(r, &n) == nil {
		b := make([]byte, len(n))
		for i, x := range n {
			b[i] = byte(x)
		}
		return strings.ToValidUTF8(string(b), "\uFFFD")
	}
	var l []json.RawMessage
	if json.Unmarshal(r, &l) == nil && len(l) > 0 {
		return campo(l[len(l)-1])
	}
	return ""
}

var colori = regexp.MustCompile("\x1b\\[[0-9;?]*[A-Za-z]")

// pulita toglie i colori del terminale e i caratteri di controllo
func pulita(v Voce) Voce {
	if len(v.Msg) > massimoMsg {
		v.Msg = strings.ToValidUTF8(v.Msg[:massimoMsg], "") + "…"
	}
	if strings.IndexByte(v.Msg, 0x1b) >= 0 {
		v.Msg = colori.ReplaceAllString(v.Msg, "")
	}
	v.Msg = strings.Map(func(r rune) rune {
		if r < 32 && r != '\n' && r != '\t' || r == 0x7f {
			return -1
		}
		return r
	}, v.Msg)
	v.Msg = strings.TrimRight(v.Msg, "\n")
	return v
}

var (
	reSyslog = regexp.MustCompile(`^([A-Z][a-z]{2} [ \d]\d \d\d:\d\d:\d\d) (\S+) ([^\s:\[]+)(?:\[(\d+)\])?: ?(.*)$`)
	reISO    = regexp.MustCompile(`^\[?(\d{4}-\d\d-\d\d[T ]\d\d:\d\d:\d\d(?:[.,]\d+)?(?: ?(?:Z|[+-]\d\d:?\d\d))?)\]?`)
	reWeb    = regexp.MustCompile(`\[(\d\d/[A-Z][a-z]{2}/\d{4}:\d\d:\d\d:\d\d [+-]\d{4})\]`)
	reRFC    = regexp.MustCompile(`^(\S+) ([^\s:\[]+)(?:\[(\d+)\])?: (.*)$`)
	reMale   = regexp.MustCompile(`(?i)\b(emerg|alert|crit(ical)?|fatal|panic|err(or)?|fail(ed|ure)?)\b`)
	reAvviso = regexp.MustCompile(`(?i)\b(warn(ing)?|denied|refused)\b`)
)

// daTesto legge una riga di un file di log: l'ora se si riconosce, il
// programma se è syslog, la gravità dalle parole.
func daTesto(riga string, ora time.Time) Voce {
	riga = strings.TrimRight(riga, "\r")
	if !utf8.ValidString(riga) {
		riga = strings.ToValidUTF8(riga, "\uFFFD")
	}
	v := Voce{T: ora.UnixMicro(), P: 6, Msg: riga}
	if m := reSyslog.FindStringSubmatch(riga); m != nil {
		if t, err := time.ParseInLocation("Jan _2 15:04:05", m[1], ora.Location()); err == nil {
			// senza anno: quello di adesso, o il precedente se sarebbe nel futuro
			t = time.Date(ora.Year(), t.Month(), t.Day(), t.Hour(), t.Minute(), t.Second(), 0, ora.Location())
			if t.After(ora.Add(48 * time.Hour)) {
				t = t.AddDate(-1, 0, 0)
			}
			v.T = t.UnixMicro()
		}
		v.ID, v.PID, v.Msg = m[3], m[4], m[5]
	} else if m := reISO.FindStringSubmatch(riga); m != nil {
		s := strings.Replace(strings.Replace(m[1], ",", ".", 1), " ", "T", 1)
		s = strings.Replace(s, " ", "", 1)
		for _, f := range []string{time.RFC3339Nano, "2006-01-02T15:04:05.999999999Z0700"} {
			if t, err := time.Parse(f, s); err == nil {
				v.T = t.UnixMicro()
				s = ""
				break
			}
		}
		if s != "" {
			if t, err := time.ParseInLocation("2006-01-02T15:04:05.999999999", s, ora.Location()); err == nil {
				v.T = t.UnixMicro()
			}
		}
		// syslog con la data ISO: host programma[pid]: messaggio
		resto := strings.TrimSpace(riga[len(m[0]):])
		if x := reRFC.FindStringSubmatch(resto); x != nil {
			v.ID, v.PID, v.Msg = x[2], x[3], x[4]
		}
	} else if m := reWeb.FindStringSubmatch(riga); m != nil {
		if t, err := time.Parse("02/Jan/2006:15:04:05 -0700", m[1]); err == nil {
			v.T = t.UnixMicro()
		}
	}
	if reMale.MatchString(v.Msg) {
		v.P = 3
	} else if reAvviso.MatchString(v.Msg) {
		v.P = 4
	}
	return pulita(v)
}
