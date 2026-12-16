// sync_test.go — Core:Cal — Guido Cauli

package cal

import (
	"context"
	"fmt"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func portaLibera(t *testing.T) int {
	l, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		t.Fatal(err)
	}
	defer l.Close()
	return l.Addr().(*net.TCPAddr).Port
}

func richiesta(t *testing.T, metodo, url, corpo string, h map[string]string) (int, string) {
	t.Helper()
	req, _ := http.NewRequest(metodo, url, strings.NewReader(corpo))
	req.SetBasicAuth("guido", "segreta")
	for k, v := range h {
		req.Header.Set(k, v)
	}
	res, err := http.DefaultClient.Do(req)
	if err != nil {
		t.Fatal(err)
	}
	defer res.Body.Close()
	b, _ := io.ReadAll(res.Body)
	return res.StatusCode, string(b)
}

func ambienteSync(t *testing.T) {
	ambiente(t)
	dir := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", filepath.Join(dir, "config"))
	t.Setenv("XDG_DATA_HOME", filepath.Join(dir, "data"))
	t.Setenv("COREWM_CAL_NO_KEYRING", "1")
	// solo i calendari degli account
	os.RemoveAll(filepath.Join(Base(), "personale"))
	os.RemoveAll(filepath.Join(Base(), "lavoro"))
}

func TestCalDAVRadicale(t *testing.T) {
	if _, err := exec.LookPath("radicale"); err != nil {
		t.Skip("radicale non installato")
	}
	ambienteSync(t)
	roma := Locale()
	porta := portaLibera(t)
	srv := exec.Command("radicale", "--server-hosts", fmt.Sprintf("127.0.0.1:%d", porta), "--storage-filesystem-folder", t.TempDir(),
		"--auth-type", "none", "--rights-type", "owner_only", "--logging-level", "warning")
	if err := srv.Start(); err != nil {
		t.Fatal(err)
	}
	defer srv.Process.Kill()
	base := fmt.Sprintf("http://127.0.0.1:%d", porta)
	for i := 0; i < 50; i++ {
		if c, err := net.Dial("tcp", fmt.Sprintf("127.0.0.1:%d", porta)); err == nil {
			c.Close()
			break
		}
		time.Sleep(100 * time.Millisecond)
	}
	if c, _ := richiesta(t, "MKCALENDAR", base+"/guido/lavoro/", `<?xml version="1.0"?><C:mkcalendar xmlns:D="DAV:" xmlns:C="urn:ietf:params:xml:ns:caldav" xmlns:I="http://apple.com/ns/ical/"><D:set><D:prop><D:displayname>Lavoro</D:displayname><I:calendar-color>#ff8800ff</I:calendar-color></D:prop></D:set></C:mkcalendar>`, map[string]string{"Content-Type": "application/xml"}); c != 201 {
		t.Fatalf("MKCALENDAR: %d", c)
	}
	a, err := SalvaAccount(Account{Nome: "Radicale", Tipo: TipoCalDAV, URL: base + "/", Utente: "guido"})
	if err != nil {
		t.Fatal(err)
	}
	SalvaSegreto(a.ID, "segreta")
	ctx := context.Background()
	e := SincronizzaAccount(ctx, a)
	if len(e.Errori) > 0 || e.Calendari != 1 {
		t.Fatalf("prima sincronia: %+v", e)
	}
	cs, _ := Calendari()
	if len(cs) != 1 || cs[0].Nome != "Lavoro" || cs[0].Colore != "#ff8800" || cs[0].Account != a.ID {
		t.Fatalf("calendario: %+v", cs)
	}
	cal := cs[0]
	// evento locale → server
	ev, err := Salva(Elemento{Calendario: cal.ID, Titolo: "Manutenzione Isilon", Inizio: ora(roma, 2026, 12, 18, 9, 0), Fine: ora(roma, 2026, 12, 18, 12, 0)}, "", "")
	if err != nil {
		t.Fatal(err)
	}
	if st := StatiAccount(); len(st) != 1 || st[0].InAttesa != 1 {
		t.Fatalf("in attesa: %+v", st)
	}
	if e := SincronizzaAccount(ctx, a); e.Inviati != 1 || len(e.Errori) > 0 {
		t.Fatalf("invio: %+v", e)
	}
	_, corpo := richiesta(t, "GET", base+"/guido/lavoro/"+nomeFile(ev.UID), "", nil)
	if !strings.Contains(corpo, "SUMMARY:Manutenzione Isilon") {
		t.Fatalf("sul server: %s", corpo)
	}
	// un altro client aggiunge un evento e un'attività
	altro := "BEGIN:VCALENDAR\r\nVERSION:2.0\r\nPRODID:-//altro//IT\r\nBEGIN:VEVENT\r\nUID:da-thunderbird\r\nDTSTAMP:20261216T100000Z\r\nDTSTART:20261219T140000Z\r\nDTEND:20261219T150000Z\r\nSUMMARY:Call FreeIPA\r\nEND:VEVENT\r\nEND:VCALENDAR\r\n"
	if c, _ := richiesta(t, "PUT", base+"/guido/lavoro/da-thunderbird.ics", altro, map[string]string{"Content-Type": "text/calendar"}); c >= 300 {
		t.Fatalf("PUT esterno: %d", c)
	}
	todo := "BEGIN:VCALENDAR\r\nVERSION:2.0\r\nPRODID:-//altro//IT\r\nBEGIN:VTODO\r\nUID:todo-esterno\r\nDTSTAMP:20261216T100000Z\r\nSUMMARY:Aggiornare Proxmox\r\nPRIORITY:1\r\nEND:VTODO\r\nEND:VCALENDAR\r\n"
	richiesta(t, "PUT", base+"/guido/lavoro/todo-esterno.ics", todo, map[string]string{"Content-Type": "text/calendar"})
	if e := SincronizzaAccount(ctx, a); e.Scaricati != 2 {
		t.Fatalf("scarico: %+v", e)
	}
	l, _ := Eventi(time.Date(2026, 12, 18, 0, 0, 0, 0, roma), time.Date(2026, 12, 20, 0, 0, 0, 0, roma), nil)
	if len(l) != 2 || l[1].Titolo != "Call FreeIPA" {
		t.Fatalf("eventi: %+v", l)
	}
	if at, _ := Attivita(false, nil); len(at) != 1 || at[0].Priorita != 1 {
		t.Fatalf("attività: %+v", at)
	}
	// conflitto: modifica qui e sul server
	x := l[1]
	x.Titolo = "Call FreeIPA (qui)"
	Salva(x, "all", "")
	richiesta(t, "PUT", base+"/guido/lavoro/da-thunderbird.ics", strings.Replace(altro, "Call FreeIPA", "Call FreeIPA (server)", 1), map[string]string{"Content-Type": "text/calendar"})
	if e := SincronizzaAccount(ctx, a); e.Conflitti != 1 {
		t.Fatalf("conflitto: %+v", e)
	}
	if v, _ := Leggi(cal.ID, "da-thunderbird"); v.Titolo != "Call FreeIPA (server)" {
		t.Fatalf("vince il server: %q", v.Titolo)
	}
	if m, _ := filepath.Glob(filepath.Join(cal.Dir, ".conflitti", "*")); len(m) != 1 {
		t.Fatalf("copia del conflitto: %v", m)
	}
	// dopo il conflitto la modifica locale successiva va
	v, _ := Leggi(cal.ID, "da-thunderbird")
	v.Luogo = "Sala riunioni"
	Salva(v, "all", "")
	if e := SincronizzaAccount(ctx, a); e.Inviati != 1 || len(e.Errori) > 0 {
		t.Fatalf("dopo il conflitto: %+v", e)
	}
	// cancellazioni nei due sensi
	if err := Elimina(cal.ID, ev.UID, "", ""); err != nil {
		t.Fatal(err)
	}
	richiesta(t, "DELETE", base+"/guido/lavoro/todo-esterno.ics", "", nil)
	e = SincronizzaAccount(ctx, a)
	if e.Inviati != 1 || e.Tolti != 1 {
		t.Fatalf("cancellazioni: %+v", e)
	}
	if c, _ := richiesta(t, "GET", base+"/guido/lavoro/"+nomeFile(ev.UID), "", nil); c != 404 {
		t.Fatalf("ancora sul server: %d", c)
	}
	if at, _ := Attivita(true, nil); len(at) != 0 {
		t.Fatalf("attività rimasta: %+v", at)
	}
	// password sbagliata: errore chiaro, niente danni
	SalvaSegreto(a.ID, "")
}

func TestAbbonamentoICS(t *testing.T) {
	ambienteSync(t)
	contenuto := strings.ReplaceAll(outlook, "\n", "\r\n")
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.Header().Set("Content-Type", "text/calendar")
		io.WriteString(w, contenuto)
	}))
	defer srv.Close()
	a, _ := SalvaAccount(Account{Nome: "Festività", Tipo: TipoICS, URL: srv.URL + "/festivita.ics", Colore: "#ffb020"})
	e := SincronizzaAccount(context.Background(), a)
	if e.Scaricati != 2 || len(e.Errori) > 0 {
		t.Fatalf("abbonamento: %+v", e)
	}
	if e := SincronizzaAccount(context.Background(), a); e.Scaricati != 0 {
		t.Fatalf("seconda volta: %+v", e)
	}
	cs, _ := Calendari()
	if len(cs) != 1 || !cs[0].SolaLettura || cs[0].Colore != "#ffb020" {
		t.Fatalf("calendario: %+v", cs)
	}
	ev, _ := Eventi(time.Date(2026, 1, 1, 0, 0, 0, 0, time.UTC), time.Date(2027, 1, 1, 0, 0, 0, 0, time.UTC), nil)
	if len(ev) != 2 {
		t.Fatalf("eventi: %d", len(ev))
	}
	if _, err := Salva(ev[0], "all", ""); err == nil {
		t.Fatal("modifica in sola lettura")
	}
	contenuto = strings.Replace(contenuto, "Call con Elixir", "Call con Elixir Italy", 1)
	if e := SincronizzaAccount(context.Background(), a); e.Scaricati != 1 {
		t.Fatalf("cambio: %+v", e)
	}
}

func TestConversioniGraphGoogle(t *testing.T) {
	ambiente(t)
	inizio := time.Date(2026, 3, 2, 9, 0, 0, 0, Locale())
	for _, rr := range []string{"FREQ=WEEKLY;BYDAY=MO,WE;INTERVAL=2;COUNT=10", "FREQ=MONTHLY;BYDAY=-1FR", "FREQ=YEARLY;BYMONTH=12;BYMONTHDAY=25", "FREQ=DAILY;UNTIL=20261231T235959Z", "FREQ=MONTHLY;BYMONTHDAY=15"} {
		g, err := graphDaRRULE(rr, inizio)
		if err != nil {
			t.Fatalf("%s: %v", rr, err)
		}
		back := rruleDaGraph(g)
		for _, parte := range strings.Split(rr, ";") {
			if !strings.Contains(back, parte) {
				t.Fatalf("%s → %+v → %s (manca %s)", rr, g, back, parte)
			}
		}
	}
	if _, err := graphDaRRULE("FREQ=HOURLY", inizio); err == nil {
		t.Fatal("ricorrenza oraria accettata")
	}
	ev := gEvento{ID: "AAMk", ICalUID: "040000008200E", Subject: "Riunione", IsAllDay: false,
		Start: &gData{DateTime: "2026-03-02T09:00:00.0000000", TimeZone: "W. Europe Standard Time"},
		End:   &gData{DateTime: "2026-03-02T10:00:00.0000000", TimeZone: "W. Europe Standard Time"},
		Body:  &gCorpo{ContentType: "html", Content: "<p>Ordine del giorno<br>punto 1</p>"}, IsReminderOn: true, ReminderMinutes: 15}
	cal := gEventoInICS(ev)
	e := dalComponente(cal.Children[0], nil)
	if e.UID != "040000008200E" || e.Inizio.Hour() != 9 || e.Note != "Ordine del giorno\npunto 1" || len(e.Promemoria) != 1 || e.Promemoria[0].Minuti != 15 {
		t.Fatalf("evento: %+v", e)
	}
	g, err := icsInGEvento(cal)
	if err != nil || g.Start.TimeZone != "UTC" || g.Start.DateTime != "2026-03-02T08:00:00" || !g.IsReminderOn {
		t.Fatalf("ritorno: %+v %v", g, err)
	}
	td := gTodoInICS(gTodo{ID: "t1", Title: "Ordinare dischi", Importance: "high", Status: "completed",
		Due: &gData{DateTime: "2026-03-05T00:00:00", TimeZone: "UTC"}, Completed: &gData{DateTime: "2026-03-04T10:00:00", TimeZone: "UTC"}})
	et := dalComponente(td.Children[0], nil)
	if et.Priorita != 1 || et.Stato != "COMPLETED" || et.Scadenza.Day() != 5 {
		t.Fatalf("todo: %+v", et)
	}
	if b := icsInGTodo(td); b.Importance != "high" || b.Status != "completed" || b.Due.DateTime != "2026-03-05T00:00:00" {
		t.Fatalf("todo ritorno: %+v", b)
	}
	gt := gTaskInICS(gTask{ID: "x1", Title: "Pagare bolletta", Due: "2026-03-10T00:00:00.000Z", Status: "needsAction"})
	if t2 := icsInGTask(gt); t2.Title != "Pagare bolletta" || t2.Due != "2026-03-10T00:00:00Z" || t2.Status != "needsAction" {
		t.Fatalf("google tasks: %+v", t2)
	}
}
