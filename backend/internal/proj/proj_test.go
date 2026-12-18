// Core:Project — Guido Cauli <guido.cauli@gmail.com> — test

package proj

import (
	"bytes"
	"encoding/json"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func nuovo(t *testing.T) *Archivio {
	t.Helper()
	tt = t
	dir := t.TempDir()
	t.Setenv("COREWM_CAL_DIR", filepath.Join(dir, "cal"))
	a, err := Apri(filepath.Join(dir, "p.db"))
	if err != nil {
		t.Fatal(err)
	}
	// mercoledì 16 dicembre 2026, mezzogiorno
	a.Ora = func() time.Time { return time.Date(2026, 12, 16, 12, 0, 0, 0, time.Local) }
	t.Cleanup(func() { a.Chiudi() })
	return a
}

var tt *testing.T

func deve[T any](v T, err error) T {
	if err != nil {
		tt.Helper()
		tt.Fatal(err)
	}
	return v
}

func nessuno(err error) {
	if err != nil {
		tt.Helper()
		tt.Fatal(err)
	}
}

func TestAlberoAvanzamento(t *testing.T) {
	a := nuovo(t)
	p := deve(a.SalvaProgetto(Progetto{Nome: "Storage"}))
	f1 := deve(a.SalvaAttivita(Attivita{Progetto: p.ID, Titolo: "Fase 1"}))
	f2 := deve(a.SalvaAttivita(Attivita{Progetto: p.ID, Titolo: "Fase 2", Scadenza: "2026-12-10"}))
	x := deve(a.SalvaAttivita(Attivita{Progetto: p.ID, Padre: f1.ID, Titolo: "A", Stima: 3}))
	deve(a.SalvaAttivita(Attivita{Progetto: p.ID, Padre: f1.ID, Titolo: "B", Stima: 1, Stato: "done"}))
	deve(a.AggiungiOre(Ore{TaskID: x.ID, Ore: 2}))
	deve(a.AggiungiOre(Ore{TaskID: f1.ID, Ore: 0.5}))

	l := deve(a.Albero(p.ID, true))
	wbs := []string{}
	for _, t := range l {
		wbs = append(wbs, t.WBS+" "+t.Titolo)
	}
	if strings.Join(wbs, "|") != "1 Fase 1|1.1 A|1.2 B|2 Fase 2" {
		t.Fatal(wbs)
	}
	// B chiusa (peso 1) e A al 0% (peso 3): 25%
	if l[0].AvCalcolato != 25 || l[0].Ore != 2.5 || l[0].Figli != 2 {
		t.Fatalf("%+v", l[0])
	}
	if !l[3].Ritardo {
		t.Fatal("Fase 2 in ritardo")
	}
	// senza le chiuse
	if n := len(deve(a.Albero(p.ID, false))); n != 3 {
		t.Fatal(n)
	}
	ps := deve(a.Progetti(false))
	if ps[0].Aperte != 3 || ps[0].Chiuse != 1 || ps[0].InRitardo != 1 || ps[0].Ore != 2.5 || ps[0].Avanzamento != 12 {
		t.Fatalf("%+v", ps[0])
	}
	// eliminare un ramo elimina le sotto-attività e le ore
	nessuno(a.EliminaAttivita(f1.ID))
	if n := len(deve(a.Albero(p.ID, true))); n != 1 {
		t.Fatal(n)
	}
	var ore int
	a.DB.QueryRow(`SELECT COUNT(*) FROM time_entries`).Scan(&ore)
	if ore != 0 {
		t.Fatal("ore rimaste", ore)
	}
	_ = f2
}

func TestValidazioneCicli(t *testing.T) {
	a := nuovo(t)
	p := deve(a.SalvaProgetto(Progetto{Nome: "P"}))
	q := deve(a.SalvaProgetto(Progetto{Nome: "Q"}))
	x := deve(a.SalvaAttivita(Attivita{Progetto: p.ID, Titolo: "x"}))
	y := deve(a.SalvaAttivita(Attivita{Progetto: p.ID, Padre: x.ID, Titolo: "y"}))
	z := deve(a.SalvaAttivita(Attivita{Progetto: p.ID, Padre: y.ID, Titolo: "z"}))
	if _, err := a.Sposta(x.ID, z.ID, ""); err == nil {
		t.Fatal("ciclo nell'albero accettato")
	}
	if _, err := a.SalvaAttivita(Attivita{Progetto: q.ID, Padre: x.ID, Titolo: "w"}); err == nil {
		t.Fatal("padre in un altro progetto accettato")
	}
	for _, c := range []Attivita{{Titolo: " "}, {Titolo: "a", Stato: "boh"}, {Titolo: "a", Inizio: "2026-12-10", Scadenza: "2026-12-01"},
		{Titolo: "a", Scadenza: "12/12/2026"}, {Titolo: "a", Priorita: 4}, {Titolo: "a", Ripeti: "hourly"}} {
		if _, err := a.SalvaAttivita(c); err == nil {
			t.Fatalf("accettata: %+v", c)
		}
	}
	w := deve(a.SalvaAttivita(Attivita{Progetto: p.ID, Titolo: "w"}))
	v := deve(a.SalvaAttivita(Attivita{Progetto: p.ID, Titolo: "v"}))
	nessuno(a.AggiungiDipendenza(w.ID, x.ID, "FS", 0))
	nessuno(a.AggiungiDipendenza(v.ID, w.ID, "", 0))
	if err := a.AggiungiDipendenza(x.ID, v.ID, "FS", 0); err == nil {
		t.Fatal("ciclo di dipendenze accettato")
	}
	if err := a.AggiungiDipendenza(z.ID, x.ID, "FS", 0); err == nil {
		t.Fatal("dipendenza dalla madre accettata")
	}
	if err := a.AggiungiDipendenza(x.ID, z.ID, "SS", 0); err == nil {
		t.Fatal("dipendenza da una sotto-attività accettata")
	}
	if err := a.AggiungiDipendenza(x.ID, x.ID, "FS", 0); err == nil {
		t.Fatal("dipendenza da sé accettata")
	}
	// ordine dell'albero: x, y, z, w, v
	l := deve(a.Albero(p.ID, false))
	if l[0].Bloccata || !l[3].Bloccata || !l[4].Bloccata {
		t.Fatal("bloccate", l[0].Bloccata, l[3].Bloccata, l[4].Bloccata)
	}
	x.Stato = "done"
	deve(a.SalvaAttivita(x))
	l = deve(a.Albero(p.ID, true))
	if l[3].Bloccata || !l[4].Bloccata {
		t.Fatal("w ancora bloccata o v sbloccata")
	}
	nessuno(a.TogliDipendenza(w.ID, x.ID))
	nessuno(a.TogliDipendenza(v.ID, w.ID))
	// spostando x in Q le sotto-attività lo seguono
	m := deve(a.Patch(x.ID, map[string]json.RawMessage{"project": json.RawMessage(`"` + q.ID + `"`)}))
	if m.Progetto != q.ID || len(deve(a.Albero(q.ID, true))) != 3 || len(deve(a.Albero(p.ID, true))) != 2 {
		t.Fatal("spostamento tra progetti")
	}
	if _, err := a.Patch(x.ID, map[string]json.RawMessage{"id": json.RawMessage(`"x"`)}); err == nil {
		t.Fatal("campo id accettato")
	}
}

func TestSposta(t *testing.T) {
	a := nuovo(t)
	var id []string
	for _, n := range []string{"a", "b", "c", "d"} {
		id = append(id, deve(a.SalvaAttivita(Attivita{Titolo: n})).ID)
	}
	deve(a.Sposta(id[3], "", id[0]))
	deve(a.Sposta(id[0], "", ""))
	deve(a.Sposta(id[2], id[1], ""))
	var s []string
	for _, t := range deve(a.Albero("", true)) {
		s = append(s, t.WBS+t.Titolo)
	}
	if strings.Join(s, " ") != "1d 2b 2.1c 3a" {
		t.Fatal(s)
	}
}

func TestRicorrenze(t *testing.T) {
	casi := []struct{ r, i, s, oggi, ni, ns string }{
		{"weekly", "", "2026-12-14", "2026-12-16", "", "2026-12-21"},
		{"daily", "", "2026-12-01", "2026-12-16", "", "2026-12-17"},
		{"monthly", "2026-01-25", "2026-01-31", "2026-01-31", "2026-02-22", "2026-02-28"},
		{"weekly:2", "", "", "2026-12-16", "", "2026-12-30"},
		{"yearly", "2024-02-29", "", "2024-03-01", "2025-02-28", ""},
	}
	for _, c := range casi {
		i, s := prossima(c.r, c.i, c.s, c.oggi)
		if i != c.ni || s != c.ns {
			t.Errorf("%v → %s %s", c, i, s)
		}
	}
	a := nuovo(t)
	x := deve(a.SalvaAttivita(Attivita{Titolo: "backup", Scadenza: "2026-12-14", Ripeti: "weekly"}))
	x.Stato = "done"
	x = deve(a.SalvaAttivita(x))
	if x.Stato != "todo" || x.Scadenza != "2026-12-21" || x.Fatta != "" {
		t.Fatalf("%+v", x)
	}
	if l := deve(a.Registro(x.ID, 10)); l[0].Azione != "update" || l[1].Azione != "repeat" {
		t.Fatal(l)
	}
}

func TestVisteCattura(t *testing.T) {
	a := nuovo(t)
	p := deve(a.SalvaProgetto(Progetto{Nome: "Rete"}))
	pausa := deve(a.SalvaProgetto(Progetto{Nome: "Pausa", Stato: "onhold"}))
	c := deve(a.Cattura("Chiamare #Lavoro il fornitore !3 @venerdì", ""))
	if c.Titolo != "Chiamare il fornitore" || c.Priorita != 3 || c.Scadenza != "2026-12-18" || c.Tag[0] != "lavoro" {
		t.Fatalf("%+v", c)
	}
	deve(a.Cattura("oggi @oggi", p.ID))
	deve(a.Cattura("scaduta @2026-12-01", p.ID))
	deve(a.Cattura("mercoledì prossimo @mer", p.ID))
	deve(a.Cattura("ferma @oggi", pausa.ID))
	deve(a.Cattura("@email", ""))
	conta := func(v string) int { return len(deve(a.Vista(Filtro{Vista: v}))) }
	if conta("inbox") != 2 || conta("today") != 2 || conta("overdue") != 1 || conta("week") != 3 || conta("all") != 5 {
		t.Fatal(conta("inbox"), conta("today"), conta("overdue"), conta("week"), conta("all"))
	}
	if l := deve(a.Vista(Filtro{Vista: "all", Tag: "#lavoro"})); len(l) != 1 {
		t.Fatal(l)
	}
	if l := deve(a.Vista(Filtro{Vista: "all", Query: "FORNITORE"})); len(l) != 1 {
		t.Fatal(l)
	}
	cnt := deve(a.Conteggi())
	if cnt.Inbox != 2 || cnt.Progetti != 1 {
		t.Fatalf("%+v", cnt)
	}
	if p2 := deve(a.TrovaProgetto("re")); p2.ID != p.ID {
		t.Fatal("prefisso del nome")
	}
	if _, err := a.TrovaProgetto("p"); err != nil { // "Pausa" è l'unico con la p
		t.Fatal(err)
	}
	deve(a.TrovaAttivita(c.ID[:8]))
}

func TestScambio(t *testing.T) {
	a := nuovo(t)
	p := deve(a.SalvaProgetto(Progetto{Nome: "Doc, \"citato\""}))
	x := deve(a.SalvaAttivita(Attivita{Progetto: p.ID, Titolo: "x", Tag: []string{"a"}, Note: "riga1\nriga2"}))
	y := deve(a.SalvaAttivita(Attivita{Progetto: p.ID, Padre: x.ID, Titolo: "y; con, virgole", Scadenza: "2026-12-20"}))
	k := deve(a.SalvaAttivita(Attivita{Progetto: p.ID, Titolo: "k"}))
	nessuno(a.AggiungiDipendenza(k.ID, x.ID, "SS", 1))
	deve(a.AggiungiOre(Ore{TaskID: y.ID, Ore: 1.25, Nota: "n"}))

	var js bytes.Buffer
	nessuno(a.EsportaJSON(&js))
	b := nuovo(t)
	e := deve(b.ImportaJSON(bytes.NewReader(js.Bytes())))
	if e.Nuovi != 4 || e.Dipendenze != 1 || e.OreImportat != 1 {
		t.Fatalf("%+v", e)
	}
	// reimportare non duplica
	e = deve(b.ImportaJSON(bytes.NewReader(js.Bytes())))
	if e.Nuovi != 0 || e.Invariati != 4 {
		t.Fatalf("%+v", e)
	}
	l := deve(b.Albero(p.ID, true))
	if len(l) != 3 || l[1].WBS != "1.1" || l[1].Ore != 1.25 || l[0].Note != "riga1\nriga2" {
		t.Fatalf("%+v", l)
	}

	var cs bytes.Buffer
	nessuno(a.EsportaCSV(&cs, p.ID))
	c := nuovo(t)
	e = deve(c.ImportaCSV(bytes.NewReader(cs.Bytes())))
	if e.Nuovi != 3 {
		t.Fatalf("%+v\n%s", e, cs.String())
	}
	pc := deve(c.TrovaProgetto(p.Nome))
	l = deve(c.Albero(pc.ID, true))
	if len(l) != 3 || l[1].WBS != "1.1" || l[1].Titolo != "y; con, virgole" || l[1].Scadenza != "2026-12-20" {
		t.Fatalf("%+v", l)
	}
	// CSV con intestazione italiana e date strane
	e = deve(c.ImportaCSV(strings.NewReader("Titolo;x\nnon conta\n")))
	_ = e
	e = deve(c.ImportaCSV(strings.NewReader("titolo,scadenza,stato,priorità\nuno,31/12/2026,done,9\n")))
	u := deve(c.Vista(Filtro{Vista: "all", Query: "uno", Chiuse: true}))
	if len(u) != 1 || u[0].Scadenza != "" || u[0].Stato != "done" || u[0].Priorita != 0 {
		t.Fatalf("%+v", u)
	}
	if _, err := c.ImportaCSV(strings.NewReader("a,b\n1,2\n")); err == nil {
		t.Fatal("CSV senza titolo accettato")
	}
	if _, err := c.ImportaJSON(strings.NewReader(`{"format":"altro"}`)); err == nil {
		t.Fatal("JSON estraneo accettato")
	}
}

func TestCal(t *testing.T) {
	a := nuovo(t)
	if n := deve(a.PubblicaCal()); n != 0 {
		t.Fatal(n)
	}
	if _, err := os.Stat(filepath.Join(os.Getenv("COREWM_CAL_DIR"), IDCalendario)); err == nil {
		t.Fatal("calendario creato senza scadenze")
	}
	lungo := strings.Repeat("àèìòù ", 30)
	x := deve(a.SalvaAttivita(Attivita{Titolo: lungo, Scadenza: "2026-12-20", Tag: []string{"a,b"}}))
	deve(a.SalvaAttivita(Attivita{Titolo: "senza data"}))
	n := deve(a.PubblicaCal())
	if n != 1 {
		t.Fatal(n)
	}
	dir := filepath.Join(os.Getenv("COREWM_CAL_DIR"), IDCalendario)
	b := deve(os.ReadFile(filepath.Join(dir, x.ID+".ics")))
	for _, r := range strings.Split(string(b), "\r\n") {
		if len(r) > 75 {
			t.Fatal("riga lunga", len(r))
		}
	}
	if !strings.Contains(string(b), `CATEGORIES:a\,b`) || !strings.Contains(string(b), "DUE;VALUE=DATE:20261220") {
		t.Fatal(string(b))
	}
	nessuno(a.EliminaAttivita(x.ID))
	deve(a.PubblicaCal())
	if _, err := os.Stat(filepath.Join(dir, x.ID+".ics")); err == nil {
		t.Fatal("ics rimasto")
	}
}

func TestServer(t *testing.T) {
	a := nuovo(t)
	in := strings.Join([]string{
		`{"id":1,"op":"save-project","project":{"name":"S"}}`,
		`{"id":2,"op":"capture","text":"prima #x"}`,
		`{"id":3,"op":"counts"}`,
		`{"id":4,"op":"nulla"}`,
		`{"id":5,"op":"view","filter":{"view":"inbox"}}`,
		`riga rotta`,
	}, "\n") + "\n"
	var out bytes.Buffer
	nessuno(a.Servi(strings.NewReader(in), &out))
	righe := strings.Split(strings.TrimSpace(out.String()), "\n")
	risposte := map[int]map[string]any{}
	eventi := 0
	for _, r := range righe {
		var m map[string]any
		if err := json.Unmarshal([]byte(r), &m); err != nil {
			t.Fatal(r)
		}
		if m["event"] != nil {
			eventi++
			continue
		}
		re, _ := m["re"].(float64)
		risposte[int(re)] = m
	}
	if risposte[1]["ok"] != true || risposte[4]["error"] == nil || risposte[0]["error"] == nil || eventi != 2 {
		t.Fatal(out.String())
	}
	if c := risposte[3]["data"].(map[string]any); c["inbox"].(float64) != 1 {
		t.Fatal(c)
	}
}
