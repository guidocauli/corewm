// Core:WM — Guido Cauli — Licenza GPL-3.0
package notifs

import (
	"os"
	"path/filepath"
	"testing"
	"time"
)

func TestRules(t *testing.T) {
	var s Settings
	s.SetRule(Rule{App: "Firefox", Mute: true})
	s.SetRule(Rule{App: "*", Sound: "default"})
	s.SetRule(Rule{App: "thunderbird", Priority: "critical"})
	if len(s.Rules) != 3 || s.Rules[0].App != "*" {
		t.Fatalf("%+v", s.Rules)
	}
	if r, ok := s.RuleFor("firefox "); !ok || !r.Mute {
		t.Fatal("regola di firefox", r)
	}
	if r, ok := s.RuleFor("altro"); !ok || r.Sound != "default" {
		t.Fatal("regola per tutte", r)
	}
	// regola vuota: si toglie
	s.SetRule(Rule{App: "FIREFOX", Sound: "none"})
	if len(s.Rules) != 2 {
		t.Fatalf("%+v", s.Rules)
	}
	p := filepath.Join(t.TempDir(), "n.toml")
	if err := Save(p, s); err != nil {
		t.Fatal(err)
	}
	x, err := Load(p)
	if err != nil || len(x.Rules) != 2 || !x.HistoryOn() {
		t.Fatal(err, x)
	}
	if x.Filled()["dnd_until"] != "" {
		t.Fatal("dnd")
	}
	x.DNDUntil = time.Now().Add(time.Hour).Format(time.RFC3339)
	if x.Filled()["dnd_until"] == "" {
		t.Fatal("dnd attivo")
	}
}

func TestHistory(t *testing.T) {
	p := filepath.Join(t.TempDir(), "sub", "h.jsonl")
	old := time.Now().AddDate(0, 0, -40).Format(time.RFC3339)
	Append(p, Entry{Time: old, App: "vecchia", Title: "x"})
	for _, e := range []Entry{
		{App: "Firefox", Title: "Download finito", Text: "report.pdf", Urgency: "normal"},
		{App: "journal", Kind: "source", Title: "sshd", Text: "Failed password for root", Urgency: "critical"},
		{App: "Firefox", Title: "Altro", Text: "niente", Urgency: "low"},
	} {
		if err := Append(p, e); err != nil {
			t.Fatal(err)
		}
	}
	os.WriteFile(p+".x", nil, 0o600)
	// riga rovinata
	f, _ := os.OpenFile(p, os.O_APPEND|os.O_WRONLY, 0)
	f.WriteString("{rotta\n")
	f.Close()
	if st, _ := os.Stat(p); st.Mode().Perm() != 0o600 {
		t.Fatal("permessi", st.Mode())
	}
	l, _ := Read(p, Query{})
	if len(l) != 4 || l[0].Title != "Altro" {
		t.Fatalf("%+v", l)
	}
	l, _ = Read(p, Query{Search: "FAILED root"})
	if len(l) != 1 || l[0].App != "journal" {
		t.Fatalf("%+v", l)
	}
	l, _ = Read(p, Query{App: "firefox", Limit: 1})
	if len(l) != 1 || l[0].Title != "Altro" {
		t.Fatalf("%+v", l)
	}
	l, _ = Read(p, Query{Urgent: true})
	if len(l) != 1 {
		t.Fatalf("%+v", l)
	}
	a, _ := Apps(p)
	if len(a) != 3 || a[0].App != "Firefox" || a[0].Count != 2 {
		t.Fatalf("%+v", a)
	}
	if err := Prune(p, 2, 30*24*time.Hour); err != nil {
		t.Fatal(err)
	}
	l, _ = Read(p, Query{})
	if len(l) != 2 || l[1].App != "journal" {
		t.Fatalf("%+v", l)
	}
	Clear(p)
	if l, err := Read(p, Query{}); err != nil || len(l) != 0 {
		t.Fatal(err, l)
	}
}
