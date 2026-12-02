package fonti

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"net"
	"net/http"
	"net/http/httptest"
	"strings"
	"testing"
	"time"
)

func TestLeggiAvvisi(t *testing.T) {
	a := LeggiAvvisi([]byte(`{"title":"Disco pieno","message":"/data al 97%","severity":"critical"}`), "application/json")
	if len(a) != 1 || a[0].Titolo != "Disco pieno" || a[0].Livello != "crit" {
		t.Errorf("json: %+v", a)
	}
	am := `{"alerts":[{"status":"firing","labels":{"alertname":"NodeDown","severity":"warning"},"annotations":{"summary":"pve-02 giù"}},
	{"status":"resolved","labels":{"alertname":"Disk"},"annotations":{"description":"ok"}}]}`
	a = LeggiAvvisi([]byte(am), "application/json")
	if len(a) != 2 || a[0].Titolo != "pve-02 giù" || a[0].Livello != "warning" || a[1].Livello != "notice" || !strings.HasPrefix(a[1].Titolo, "✓") {
		t.Errorf("alertmanager: %+v", a)
	}
	a = LeggiAvvisi([]byte("ERROR backup fallito\nsu pve-01"), "text/plain")
	if len(a) != 1 || a[0].Titolo != "ERROR backup fallito" || a[0].Testo != "su pve-01" || a[0].Livello != "err" {
		t.Errorf("testo: %+v", a)
	}
}

func TestGestoreWebhook(t *testing.T) {
	var buf bytes.Buffer
	u := NuovaUscita(&buf)
	srv := httptest.NewServer(Gestore("grafana", "segreto", u))
	defer srv.Close()
	r, _ := http.Post(srv.URL, "text/plain", strings.NewReader("ciao"))
	if r.StatusCode != http.StatusUnauthorized {
		t.Errorf("senza token: %d", r.StatusCode)
	}
	r, _ = http.Post(srv.URL+"?token=segreto", "application/json", strings.NewReader(`{"title":"x","level":"err"}`))
	if r.StatusCode != http.StatusNoContent {
		t.Errorf("con token: %d", r.StatusCode)
	}
	var n Notifica
	if err := json.Unmarshal(bytes.TrimSpace(buf.Bytes()), &n); err != nil || n.Titolo != "x" || n.Livello != "err" || n.Fonte != "grafana" {
		t.Errorf("notifica: %+v %v", n, err)
	}
}

// server IMAP finto: login, examine, idle che annuncia una mail, fetch
func TestIMAP(t *testing.T) {
	l, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer l.Close()
	servi := func(c net.Conn) {
		defer c.Close()
		r := bufio.NewReader(c)
		fmt.Fprintf(c, "* OK finto\r\n")
		for {
			riga, err := r.ReadString('\n')
			if err != nil {
				return
			}
			p := strings.Fields(riga)
			if len(p) < 2 {
				continue
			}
			tag, cmd := p[0], strings.ToUpper(p[1])
			switch cmd {
			case "LOGIN":
				if !strings.Contains(riga, `"pw"`) {
					fmt.Fprintf(c, "%s NO password\r\n", tag)
					continue
				}
				fmt.Fprintf(c, "%s OK\r\n", tag)
			case "EXAMINE":
				fmt.Fprintf(c, "* 3 EXISTS\r\n* OK [UIDNEXT 41] prossimo\r\n%s OK [READ-ONLY]\r\n", tag)
			case "IDLE":
				fmt.Fprintf(c, "+ idling\r\n")
				time.Sleep(50 * time.Millisecond)
				fmt.Fprintf(c, "* 4 EXISTS\r\n")
				r.ReadString('\n') // DONE
				fmt.Fprintf(c, "%s OK IDLE finito\r\n", tag)
			case "UID":
				h := "From: Proxmox <root@pve-01>\r\nSubject: =?UTF-8?Q?CRITICAL:_backup_fallito?=\r\n\r\n"
				fmt.Fprintf(c, "* 4 FETCH (UID 41 BODY[HEADER.FIELDS (FROM SUBJECT)] {%d}\r\n%s)\r\n%s OK\r\n", len(h), h, tag)
			case "LOGOUT":
				return
			}
		}
	}
	go func() {
		for {
			c, err := l.Accept()
			if err != nil {
				return
			}
			go servi(c)
		}
	}()
	ctx := context.Background()
	if _, _, err := ApriIMAP(ctx, l.Addr().String(), "u", "sbagliata", "INBOX", true); err == nil {
		t.Error("login con password sbagliata riuscito")
	}
	x, prossimo, err := ApriIMAP(ctx, l.Addr().String(), "u", "pw", "INBOX", true)
	if err != nil {
		t.Fatal(err)
	}
	defer x.Chiudi()
	if prossimo != 41 {
		t.Errorf("UIDNEXT %d", prossimo)
	}
	if err := x.Aspetta(ctx, time.Second); err != nil {
		t.Fatal(err)
	}
	m, err := x.Nuove(prossimo)
	if err != nil || len(m) != 1 || m[0].UID != 41 || m[0].Oggetto != "CRITICAL: backup fallito" || !strings.Contains(m[0].Da, "root@pve-01") {
		t.Fatalf("nuove: %+v %v", m, err)
	}
	if LivelloDi(m[0].Oggetto) != "crit" {
		t.Error("livello")
	}
}
