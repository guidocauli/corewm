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
package fonti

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
type Avviso struct {
	Titolo, Testo, Livello string
}

// primo: il primo valore non vuoto tra le chiavi di un oggetto JSON.
func primo(m map[string]any, chiavi ...string) string {
	for _, k := range chiavi {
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
func livelloDa(s string) string {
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
func LeggiAvvisi(corpo []byte, tipo string) []Avviso {
	testo := strings.TrimSpace(string(corpo))
	if testo == "" {
		return nil
	}
	var m map[string]any
	if strings.Contains(tipo, "json") || strings.HasPrefix(testo, "{") {
		if json.Unmarshal(corpo, &m) == nil {
			// Alertmanager / Grafana: un avviso per voce di "alerts"
			if l, ok := m["alerts"].([]any); ok && len(l) > 0 {
				var out []Avviso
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
					tit := primo(an, "summary", "title")
					if tit == "" {
						tit = primo(et, "alertname")
					}
					liv := livelloDa(primo(et, "severity", "priority"))
					if primo(a, "status") == "resolved" {
						liv = "notice"
						tit = "✓ " + tit
					}
					if liv == "" {
						liv = LivelloDi(tit)
					}
					out = append(out, Avviso{Titolo: tit, Testo: primo(an, "description", "message"), Livello: liv})
				}
				return out
			}
			tit := primo(m, "title", "titolo", "summary", "subject", "oggetto", "name", "rule_name", "alertname")
			msg := primo(m, "message", "messaggio", "text", "testo", "body", "description", "descrizione", "msg")
			liv := livelloDa(primo(m, "level", "livello", "severity", "priority", "state", "status"))
			if liv == "" {
				liv = LivelloDi(tit + " " + msg)
			}
			if tit == "" && msg == "" {
				msg = testo
			}
			return []Avviso{{Titolo: tit, Testo: msg, Livello: liv}}
		}
	}
	// testo semplice: la prima riga è il titolo
	tit, resto, _ := strings.Cut(testo, "\n")
	return []Avviso{{Titolo: strings.TrimSpace(tit), Testo: strings.TrimSpace(resto), Livello: LivelloDi(testo)}}
}

// Gestore è il gestore HTTP della fonte (anche per le prove).
func Gestore(nome, token string, u *Uscita) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		if r.Method != http.MethodPost && r.Method != http.MethodPut {
			http.Error(w, "POST", http.StatusMethodNotAllowed)
			return
		}
		if token != "" {
			dato := strings.TrimPrefix(r.Header.Get("Authorization"), "Bearer ")
			if dato == "" {
				dato = r.URL.Query().Get("token")
			}
			if subtle.ConstantTimeCompare([]byte(dato), []byte(token)) != 1 {
				http.Error(w, "token", http.StatusUnauthorized)
				return
			}
		}
		corpo, err := io.ReadAll(io.LimitReader(r.Body, 256*1024))
		if err != nil {
			http.Error(w, err.Error(), http.StatusBadRequest)
			return
		}
		for _, a := range LeggiAvvisi(corpo, r.Header.Get("Content-Type")) {
			tit := a.Titolo
			if tit == "" {
				tit = nome
			}
			urg := "normale"
			if a.Livello == "emerg" || a.Livello == "alert" || a.Livello == "crit" {
				urg = "critica"
			}
			u.Invia(Notifica{Fonte: nome, Tipo: "webhook", Titolo: tit, Testo: a.Testo, Urgenza: urg, Livello: a.Livello})
		}
		w.WriteHeader(http.StatusNoContent)
	})
}

func webhook(ctx context.Context, f config.Fonte, u *Uscita) {
	ind := f.Parametri[0]
	if !strings.Contains(ind, ":") {
		ind = "127.0.0.1:" + ind
	}
	token := ""
	if len(f.Parametri) > 1 {
		token = f.Parametri[1]
	}
	l, err := net.Listen("tcp", ind)
	if err != nil {
		u.Invia(Notifica{Fonte: f.Nome, Tipo: "webhook", Titolo: f.Nome, Testo: err.Error(), Livello: "err"})
		// si riprova più tardi (Avvia richiama la fonte)
		select {
		case <-ctx.Done():
		case <-time.After(5 * time.Minute):
		}
		return
	}
	srv := &http.Server{Handler: Gestore(f.Nome, token, u), ReadHeaderTimeout: 10 * time.Second}
	go func() {
		<-ctx.Done()
		srv.Close()
	}()
	srv.Serve(l)
}
