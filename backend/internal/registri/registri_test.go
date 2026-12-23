package registri

import (
	"bufio"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"corewm/internal/remoto"
)

func TestDaJournal(t *testing.T) {
	v, ok := daJournal([]byte(`{"__REALTIME_TIMESTAMP":"1700000000000001","PRIORITY":"3","SYSLOG_IDENTIFIER":"sshd","_PID":"12","_SYSTEMD_UNIT":"ssh.service","MESSAGE":"ciao\u001b[31m rosso\u001b[0m\n"}`))
	if !ok || v.T != 1700000000000001 || v.P != 3 || v.ID != "sshd" || v.Unit != "ssh.service" || v.Msg != "ciao rosso" {
		t.Errorf("%+v", v)
	}
	// byte che non sono testo, campi ripetuti, messaggio che manca
	v, _ = daJournal([]byte(`{"__REALTIME_TIMESTAMP":"1","MESSAGE":[99,195,168,255],"_COMM":"x","UNIT":["a.service","b.service"]}`))
	if v.Msg != "cè\uFFFD" || v.ID != "x" || v.Unit != "b.service" || v.P != 6 {
		t.Errorf("%+v", v)
	}
	if v, ok = daJournal([]byte(`{"__REALTIME_TIMESTAMP":"1","MESSAGE":null}`)); !ok || v.Msg != "" {
		t.Errorf("%+v %v", v, ok)
	}
	for _, x := range []string{"", "{", "[]", `{"MESSAGE":"x"}`} {
		if _, ok := daJournal([]byte(x)); ok {
			t.Errorf("%q accettata", x)
		}
	}
}

func TestDaTesto(t *testing.T) {
	z := time.FixedZone("x", 3600)
	ora := time.Date(2026, 1, 2, 10, 0, 0, 0, z)
	for _, c := range []struct {
		r, tempo, id, pid, msg string
		p                      int
	}{
		{"Jan  2 09:59:58 nodo1 sshd[99]: Failed password", "2026-01-02T09:59:58+01:00", "sshd", "99", "Failed password", 3},
		{"Dec 31 23:00:00 nodo1 cron: ok", "2025-12-31T23:00:00+01:00", "cron", "", "ok", 6},
		{"2026-01-02T08:00:00.5+00:00 nodo prog[1]: warning x", "2026-01-02T09:00:00.5+01:00", "prog", "1", "warning x", 4},
		{"2026-01-02 08:00:00,123 INFO ciao", "2026-01-02T08:00:00.123+01:00", "", "", "2026-01-02 08:00:00,123 INFO ciao", 6},
		{`1.2.3.4 - - [02/Jan/2026:09:00:00 +0100] "GET / HTTP/1.1" 200`, "2026-01-02T09:00:00+01:00", "", "", `1.2.3.4 - - [02/Jan/2026:09:00:00 +0100] "GET / HTTP/1.1" 200`, 6},
		{"senza data", "2026-01-02T10:00:00+01:00", "", "", "senza data", 6},
	} {
		v := daTesto(c.r, ora)
		w, _ := time.Parse(time.RFC3339Nano, c.tempo)
		if v.T != w.UnixMicro() || v.ID != c.id || v.PID != c.pid || v.Msg != c.msg || v.P != c.p {
			t.Errorf("%q: %+v (%v)", c.r, v, time.UnixMicro(v.T).In(z))
		}
	}
}

// --- il servizio, con host finti -----------------------------------------------

type banco struct {
	t   *testing.T
	in  *io.PipeWriter
	out chan map[string]any
	dir string
}

// host: per ognuno il corpo di un journalctl finto
func nuovoBanco(t *testing.T, host map[string]string) *banco {
	b := &banco{t: t, out: make(chan map[string]any, 1000), dir: t.TempDir()}
	for n, corpo := range host {
		d := filepath.Join(b.dir, n)
		os.MkdirAll(d, 0o755)
		os.WriteFile(filepath.Join(d, "journalctl"), []byte("#!/bin/sh\ncase \"$*\" in *MESSAGE*-n\\ 0) exit 0;; esac\necho \"$*\" >> "+d+"/arg\n"+corpo), 0o755)
		os.WriteFile(filepath.Join(d, "sudo"), []byte("#!/bin/sh\nif [ \"$1\" = -n ]; then echo 'sudo: a password is required' >&2; exit 1; fi\nread p; [ \"$p\" = giusta ] || { echo 'Sorry, try again.' >&2; exit 1; }\nwhile [ \"$1\" != -- ]; do shift; done; shift; exec \"$@\""), 0o755)
		os.WriteFile(filepath.Join(d, "id"), []byte("#!/bin/sh\n[ \"$1\" = -u ] && echo 1000 || echo adm"), 0o755)
		os.WriteFile(filepath.Join(d, "ssh"), []byte("#!/bin/sh\nfor a; do :; done\nPATH="+d+":$PATH exec sh -c \"$a\""), 0o755)
	}
	r, w := io.Pipe()
	r2, w2 := io.Pipe()
	b.in = w
	go func() {
		Servi(context.Background(), r, w2, func(n string) (*remoto.Host, error) {
			if _, ok := host[n]; !ok {
				return nil, fmt.Errorf("host sconosciuto")
			}
			return remoto.Con(n, []string{filepath.Join(b.dir, n, "ssh"), n}), nil
		})
		w2.Close()
	}()
	go func() {
		sc := bufio.NewScanner(r2)
		sc.Buffer(nil, 1<<24)
		for sc.Scan() {
			var m map[string]any
			json.Unmarshal(sc.Bytes(), &m)
			b.out <- m
		}
		close(b.out)
	}()
	t.Cleanup(func() { w.Close() })
	return b
}

func (b *banco) chiedi(s string) { fmt.Fprintln(b.in, s) }

// aspetta l'evento per cui f è vera
func (b *banco) aspetta(cosa string, f func(map[string]any) bool) map[string]any {
	b.t.Helper()
	fine := time.After(12 * time.Second)
	for {
		select {
		case m, ok := <-b.out:
			if !ok {
				b.t.Fatalf("%s: chiuso", cosa)
			}
			if f(m) {
				return m
			}
		case <-fine:
			b.t.Fatalf("%s: tempo scaduto", cosa)
		}
	}
}

func msg(m map[string]any) string {
	var o []string
	l, _ := m["l"].([]any)
	for _, x := range l {
		v := x.(map[string]any)
		o = append(o, fmt.Sprint(v["h"], ":", v["m"]))
	}
	return strings.Join(o, " ")
}

func riga(t int64, m string) string {
	return fmt.Sprintf(`echo '{"__REALTIME_TIMESTAMP":"%d","PRIORITY":"6","SYSLOG_IDENTIFIER":"p","MESSAGE":"%s"}'`, t, m) + "\n"
}

func TestInsieme(t *testing.T) {
	b := nuovoBanco(t, map[string]string{
		"uno": riga(1000, "a") + riga(3000, "c") + "sleep 1\n" + riga(500, "vivo con l'\\''ora indietro") + "sleep 60",
		"due": riga(2000, "b") + riga(4000, "errore d") + "sleep 60",
	})
	b.chiedi(`{"op":"open","hosts":["uno","due","uno"],"priority":4,"unit":"ssh.service","since":"1 hour ago","lines":50}`)
	righe := func(m map[string]any) bool { return m["ev"] == "lines" && len(m["l"].([]any)) > 0 }
	if s := msg(b.aspetta("arretrato", righe)); s != "uno:a due:b uno:c due:errore d" {
		t.Errorf("in ordine di tempo: %s", s)
	}
	if m := b.aspetta("dal vivo", righe); msg(m) != "uno:vivo con l'ora indietro" || m["reset"] == true || m["total"] != 5.0 {
		t.Errorf("dal vivo in fondo: %v", m)
	}
	arg, _ := os.ReadFile(filepath.Join(b.dir, "uno", "arg"))
	if !strings.Contains(string(arg), "-p 4 -u ssh.service --since 1 hour ago -n 50") {
		t.Errorf("argomenti: %s", arg)
	}
	b.chiedi(`{"op":"filter","pattern":"^[ab]$|(?<=errore )d","regex":true}`)
	m := b.aspetta("filtro", func(m map[string]any) bool { return m["reset"] == true })
	if msg(m) != "uno:a due:b due:errore d" || m["hits"] != 3.0 || fmt.Sprint(m["l"].([]any)[2].(map[string]any)["x"]) != "[[7 8]]" {
		t.Errorf("filtro: %v", m)
	}
	b.chiedi(`{"op":"filter","pattern":"errore","exclude":true}`)
	if m = b.aspetta("esclusi", func(m map[string]any) bool { return m["reset"] == true }); m["hits"] != 4.0 {
		t.Errorf("esclusi: %v", m)
	}
	b.chiedi(`{"op":"filter","pattern":"(","regex":true}`)
	if m = b.aspetta("sbagliato", func(m map[string]any) bool { return m["ev"] == "filter" }); m["error"] == "" {
		t.Error("espressione sbagliata: niente errore")
	}
	b.chiedi(`{"op":"filter"}`)
	p := filepath.Join(b.dir, "fuori.log")
	b.chiedi(`{"op":"export","path":"` + p + `"}`)
	m = b.aspetta("salvati", func(m map[string]any) bool { return m["ev"] == "export" })
	x, _ := os.ReadFile(p)
	if m["count"] != 5.0 || !strings.Contains(string(x), "uno p: a\n") {
		t.Errorf("salvati: %v %s", m, x)
	}
	if fi, err := os.Stat(p); err != nil || fi.Mode().Perm() != 0o600 {
		t.Error("permessi del file salvato")
	}
}

func TestPasswordErroriPausa(t *testing.T) {
	b := nuovoBanco(t, map[string]string{"uno": riga(1000, "a") + "sleep 60", "rotto": "echo 'boh' >&2; exit 1"})
	b.chiedi(`{"op":"open","hosts":["uno","nessuno"],"priority":7,"root":true}`)
	b.aspetta("sconosciuto", func(m map[string]any) bool { return m["host"] == "nessuno" && m["state"] == "error" })
	b.chiedi(`{"op":"password","host":"uno","password":"sbagliata"}`)
	b.aspetta("password sbagliata", func(m map[string]any) bool { return m["state"] == "badpassword" })
	b.chiedi(`{"op":"password","host":"uno","password":"giusta"}`)
	if s := msg(b.aspetta("con sudo", func(m map[string]any) bool { return m["ev"] == "lines" && len(m["l"].([]any)) > 0 })); s != "uno:a" {
		t.Error(s)
	}
	b.chiedi(`{"op":"open","hosts":["rotto"],"priority":7}`)
	if m := b.aspetta("rotto", func(m map[string]any) bool { return m["state"] == "error" }); m["error"] != "boh" {
		t.Errorf("%v", m)
	}
	// un file che cresce
	f := filepath.Join(b.dir, "x.log")
	os.WriteFile(f, []byte("prima\n"), 0o644)
	b.chiedi(`{"op":"open","hosts":["uno"],"priority":7,"file":"` + f + `"}`)
	b.aspetta("file", func(m map[string]any) bool { return msg(m) == "uno:prima" })
	b.chiedi(`{"op":"pause"}`)
	time.Sleep(100 * time.Millisecond)
	g, _ := os.OpenFile(f, os.O_APPEND|os.O_WRONLY, 0)
	g.WriteString("dopo\n")
	g.Close()
	b.aspetta("in pausa", func(m map[string]any) bool { return m["ev"] == "held" && m["count"] == 2.0 })
	b.chiedi(`{"op":"resume"}`)
	b.aspetta("ripresa", func(m map[string]any) bool { return msg(m) == "uno:prima uno:dopo" })
	b.chiedi(`{"op":"open","hosts":["uno"],"priority":7,"file":"/non/esiste"}`)
	b.aspetta("file che manca", func(m map[string]any) bool {
		return m["state"] == "error" && strings.Contains(m["error"].(string), "/non/esiste")
	})
}

// un host che non smette mai non blocca l'arretrato, e la memoria ha un limite
func TestTanti(t *testing.T) {
	b := nuovoBanco(t, map[string]string{"uno": `awk 'BEGIN { for (i = 1; i <= 70000; i++) printf "{\"__REALTIME_TIMESTAMP\":\"%d\",\"MESSAGE\":\"n %d\"}\n", i, i }'; sleep 60`})
	b.chiedi(`{"op":"open","hosts":["uno"],"priority":7,"lines":100}`)
	m := b.aspetta("tutte", func(m map[string]any) bool {
		l, _ := m["l"].([]any)
		return len(l) > 0 && l[len(l)-1].(map[string]any)["m"] == "n 70000"
	})
	if m["total"] != float64(massimeTenute) || len(m["l"].([]any)) > massimeMandate {
		t.Errorf("tenute %v mandate %d", m["total"], len(m["l"].([]any)))
	}
}
