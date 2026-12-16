// formati_test.go — Core:Cal — Guido Cauli <guido.cauli@gmail.com>

package cal

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func scriviFile(t *testing.T, nome, testo string) string {
	p := filepath.Join(t.TempDir(), nome)
	os.WriteFile(p, []byte(testo), 0o644)
	return p
}

func TestImportFormati(t *testing.T) {
	roma := ambiente(t)
	// todo.txt
	p := scriviFile(t, "todo.txt", "(A) 2026-01-02 Rinnovare certificati +elixir @lavoro due:2026-01-20\nx 2026-01-05 2026-01-01 Backup Isilon +storage\nComprare pane\n")
	e, err := Importa("personale", p, "")
	if err != nil || e.Nuovi != 3 {
		t.Fatalf("todo.txt: %+v %v", e, err)
	}
	if e, _ := Importa("personale", p, ""); e.Nuovi != 0 || e.Aggiornati != 3 {
		t.Fatalf("todo.txt di nuovo: %+v", e)
	}
	at, _ := Attivita(true, []string{"personale"})
	if len(at) != 3 || at[0].Titolo != "Rinnovare certificati" || at[0].Priorita != 1 || at[0].Scadenza.Day() != 20 ||
		strings.Join(at[0].Categorie, ",") != "elixir,@lavoro" || at[2].Fatto == nil {
		t.Fatalf("todo.txt: %+v", at)
	}
	// CSV di Outlook in italiano (punto e virgola, date europee)
	p = scriviFile(t, "outlook.csv", "\xef\xbb\xbfOggetto;Data inizio;Ora inizio;Data fine;Ora fine;Evento giornata intera;Descrizione;Luogo\n"+
		"Riunione Elixir;15/01/2026;10:00;15/01/2026;11:30;False;Ordine del giorno;Bari\nFerie;20/01/2026;;22/01/2026;;True;;\n")
	if e, err := Importa("lavoro", p, ""); err != nil || e.Nuovi != 2 {
		t.Fatalf("csv: %+v %v", e, err)
	}
	ev, _ := Eventi(time.Date(2026, 1, 1, 0, 0, 0, 0, roma), time.Date(2026, 2, 1, 0, 0, 0, 0, roma), []string{"lavoro"})
	if len(ev) != 2 || ev[0].Inizio.Hour() != 10 || ev[0].Fine.Sub(*ev[0].Inizio) != 90*time.Minute || ev[0].Luogo != "Bari" ||
		!ev[1].Giorno || ev[1].Fine.Day() != 23 {
		t.Fatalf("csv: %+v", ev)
	}
	// Markdown (Obsidian Tasks)
	p = scriviFile(t, "note.md", "# Progetto GDI\n\n- [ ] Configurare LS-AAI ⏫ 📅 2026-02-01 #auth\n- [x] Installare REMS ✅ 2026-01-10\n- testo normale\n")
	if e, _ := Importa("personale", p, ""); e.Nuovi != 2 {
		t.Fatalf("markdown: %+v", e)
	}
	// Org-mode
	p = scriviFile(t, "agenda.org", "* TODO [#A] Aggiornare Proxmox :lavoro:\n  DEADLINE: <2026-02-10 Tue>\n* Riunione CNR\n  <2026-02-03 Tue 09:00-10:30>\n  :PROPERTIES:\n  :LOCATION: Bari\n  :END:\n  Note della riunione\n* DONE Backup\n  CLOSED: [2026-01-30 Fri 18:00]\n")
	if e, _ := Importa("lavoro", p, ""); e.Nuovi != 3 {
		t.Fatalf("org: %+v", e)
	}
	ev, _ = Eventi(time.Date(2026, 2, 3, 0, 0, 0, 0, roma), time.Date(2026, 2, 4, 0, 0, 0, 0, roma), []string{"lavoro"})
	if len(ev) != 1 || ev[0].Inizio.Hour() != 9 || ev[0].Fine.Minute() != 30 || ev[0].Luogo != "Bari" || ev[0].Note != "Note della riunione" {
		t.Fatalf("org evento: %+v", ev)
	}
}

func TestEsportaReimporta(t *testing.T) {
	roma := ambiente(t)
	SalvaCalendario(Calendario{ID: "copia", Nome: "Copia"})
	Salva(Elemento{Calendario: "personale", Titolo: "Riunione", Luogo: "Bari", Inizio: ora(roma, 2026, 3, 2, 9, 0), Fine: ora(roma, 2026, 3, 2, 10, 0)}, "", "")
	g := time.Date(2026, 3, 5, 0, 0, 0, 0, roma)
	f := g.AddDate(0, 0, 2)
	Salva(Elemento{Calendario: "personale", Titolo: "Convegno", Inizio: &g, Fine: &f, Giorno: true}, "", "")
	s := time.Date(2026, 3, 10, 0, 0, 0, 0, roma)
	Salva(Elemento{Calendario: "personale", Tipo: "todo", Titolo: "Relazione", Scadenza: &s, ScadGiorno: true, Priorita: 1, Categorie: []string{"cnr"}}, "", "")
	for _, formato := range []string{"ics", "csv", "org", "markdown", "todotxt"} {
		os.RemoveAll(filepath.Join(Base(), "copia"))
		SalvaCalendario(Calendario{ID: "copia", Nome: "Copia"})
		b, err := Esporta([]string{"personale"}, formato)
		if err != nil {
			t.Fatalf("%s: %v", formato, err)
		}
		ext := map[string]string{"ics": "x.ics", "csv": "x.csv", "org": "x.org", "markdown": "x.md", "todotxt": "todo.txt"}[formato]
		p := scriviFile(t, ext, string(b))
		e, err := Importa("copia", p, "")
		if err != nil {
			t.Fatalf("%s import: %v\n%s", formato, err, b)
		}
		ev, _ := Eventi(time.Date(2026, 3, 1, 0, 0, 0, 0, roma), time.Date(2026, 4, 1, 0, 0, 0, 0, roma), []string{"copia"})
		at, _ := Attivita(true, []string{"copia"})
		attesi := map[string][2]int{"ics": {3, 1}, "csv": {3, 1}, "org": {3, 1}, "markdown": {1, 1}, "todotxt": {1, 1}}[formato]
		if len(ev) != attesi[0] || len(at) != attesi[1] {
			t.Fatalf("%s: %d eventi (con l'attività), %d attività, esito %+v\n%s", formato, len(ev), len(at), e, b)
		}
		if at[0].Priorita != 1 || at[0].Scadenza == nil || at[0].Scadenza.Day() != 10 {
			t.Fatalf("%s attività: %+v", formato, at[0])
		}
		if formato != "markdown" && formato != "todotxt" {
			for _, x := range ev {
				if x.Titolo == "Convegno" && (!x.Giorno || x.Fine.Day() != 7) {
					t.Fatalf("%s giorno intero: %+v", formato, x)
				}
				if x.Titolo == "Riunione" && (x.Inizio.Hour() != 9 || x.Fine.Hour() != 10) {
					t.Fatalf("%s orari: %+v", formato, x)
				}
			}
		}
	}
}
