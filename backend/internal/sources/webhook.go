// webhook.go — fonti — Guido Cauli <guido.cauli@gmail.com>
//
// Fonte webhook: un piccolo server HTTP che riceve avvisi (Grafana,
// Alertmanager, Wazuh, Proxmox, script con curl) e li fa diventare notifiche.
//
//	webhook|PORTA[|TOKEN]            ascolta su 127.0.0.1:PORTA
//	webhook|INDIRIZZO:PORTA[|TOKEN]  su un altro indirizzo (con il token!)
//
// Il token, se c'è, va in "Authorization: Bearer TOKEN" o in ?token=TOKEN.
// Il corpo può essere testo, JSON semplice ({"title","message","level"} e
// simili) o il formato di Alertmanager ({"alerts":[…]}).
package sources

import (
	"context"
	"crypto/subtle"
	"encoding/json"
	"io"
	"net"
	"net/http"
	"strconv"
	"strings"
	"time"

	"corewm/internal/config"
)

// Avviso è un avviso ricevuto, prima di diventare notifica.
type Warning struct {
	Title, Text, Level string
}

// primo: il primo valore non vuoto tra le chiavi di un oggetto JSON.
func firstOne(m map[string]any, keys ...string) string {
	for _, k := range keys {
		switch v := m[k].(type) {
		case string:
			if strings.TrimSpace(v) != "" {
				return strings.TrimSpace(v)
			}
		case float64:
			return strconv.FormatFloat(v, 'f', -1, 64)
		}
	}
	return ""
}

// livelloDa: severità di sistemi diversi (critical, warning, P1, 5…) → livello.
func levelFrom(s string) string {
	s = strings.ToLower(strings.TrimSpace(s))
	switch s {
	case "emerg", "emergency", "disaster", "p0":
		return "emerg"
	case "alert", "p1":
		return "alert"
	case "crit", "critical", "high", "fatal", "5", "p2":
		return "crit"
	case "err", "error", "major", "average", "4", "p3":
		return "err"
	case "warn", "warning", "minor", "3", "p4":
		return "warning"
	case "notice", "resolved", "ok", "2", "p5":
		return "notice"
	case "info", "information", "1", "low":
		return "info"
	case "debug":
		return "debug"
	}
	return ""
}

// LeggiAvvisi interpreta il corpo di una richiesta.
func ReadAlerts(body []byte, kind string) []Warning {
	text := strings.TrimSpace(string(body))
	if text == "" {
		return nil
	}
	var m map[string]any
	if strings.Contains(kind, "json") || strings.HasPrefix(text, "{") {
		if json.Unmarshal(body, &m) == nil {
			// Alertmanager / Grafana: un avviso per voce di "alerts"
			if l, ok := m["alerts"].([]any); ok && len(l) > 0 {
				var out []Warning
				for _, x := range l {
					a, _ := x.(map[string]any)
					if a == nil {
						continue
					}
					et, _ := a["labels"].(map[string]any)
					an, _ := a["annotations"].(map[string]any)
					if et == nil {
						et = map[string]any{}
					}
					if an == nil {
						an = map[string]any{}
					}
					ttl := firstOne(an, "summary", "title")
					if ttl == "" {
						ttl = firstOne(et, "alertname")
					}
					lvl := levelFrom(firstOne(et, "severity", "priority"))
					if firstOne(a, "status") == "resolved" {
						lvl = "notice"
						ttl = "✓ " + ttl
					}
					if lvl == "" {
						lvl = LevelOf(ttl)
					}
					out = append(out, Warning{Title: ttl, Text: firstOne(an, "description", "message"), Level: lvl})
				}
				return out
			}
			ttl := firstOne(m, "title", "titolo", "summary", "subject", "oggetto", "name", "rule_name", "alertname")
			msg := firstOne(m, "message", "messaggio", "text", "testo", "body", "description", "descrizione", "msg")
			lvl := levelFrom(firstOne(m, "level", "livello", "severity", "priority", "state", "status"))
			if lvl == "" {
				lvl = LevelOf(ttl + " " + msg)
			}
			if ttl == "" && msg == "" {
				msg = text
			}
			return []Warning{{Title: ttl, Text: msg, Level: lvl}}
		}
	}
	// testo semplice: la prima riga è il titolo
	ttl, rest, _ := strings.Cut(text, "\n")
	return []Warning{{Title: strings.TrimSpace(ttl), Text: strings.TrimSpace(rest), Level: LevelOf(text)}}
}

// Gestore è il gestore HTTP della fonte (anche per le prove).
func Handler(name, token string, u *Output) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost && r.Method != http.MethodPut {
			http.Error(w, "POST", http.StatusMethodNotAllowed)
			return
		}
		if token != "" {
			datum := strings.TrimPrefix(r.Header.Get("Authorization"), "Bearer ")
			if datum == "" {
				datum = r.URL.Query().Get("token")
			}
			if subtle.ConstantTimeCompare([]byte(datum), []byte(token)) != 1 {
				http.Error(w, "token", http.StatusUnauthorized)
				return
			}
		}
		body, err := io.ReadAll(io.LimitReader(r.Body, 256*1024))
		if err != nil {
			http.Error(w, err.Error(), http.StatusBadRequest)
			return
		}
		for _, a := range ReadAlerts(body, r.Header.Get("Content-Type")) {
			ttl := a.Title
			if ttl == "" {
				ttl = name
			}
			urg := "normal"
			if a.Level == "emerg" || a.Level == "alert" || a.Level == "crit" {
				urg = "critical"
			}
			u.Send(Notify{Source: name, Kind: "webhook", Title: ttl, Text: a.Text, Urgency: urg, Level: a.Level})
		}
		w.WriteHeader(http.StatusNoContent)
	})
}

func webhook(ctx context.Context, f config.Source, u *Output) {
	ind := f.Params[0]
	if !strings.Contains(ind, ":") {
		ind = "127.0.0.1:" + ind
	}
	token := ""
	if len(f.Params) > 1 {
		token = f.Params[1]
	}
	l, err := net.Listen("tcp", ind)
	if err != nil {
		u.Send(Notify{Source: f.Name, Kind: "webhook", Title: f.Name, Text: err.Error(), Level: "err"})
		// si riprova più tardi (Avvia richiama la fonte)
		select {
		case <-ctx.Done():
		case <-time.After(5 * time.Minute):
		}
		return
	}
	srv := &http.Server{Handler: Handler(f.Name, token, u), ReadHeaderTimeout: 10 * time.Second}
	go func() {
		<-ctx.Done()
		srv.Close()
	}()
	srv.Serve(l)
}
