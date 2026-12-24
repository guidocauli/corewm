// Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
package bt

import (
	"bufio"
	"encoding/json"
	"errors"
	"io"
	"os"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

// guscio: la shell finta che ascolta l'agente
type guscio struct {
	t   *testing.T
	in  *io.PipeWriter
	ch  chan Domanda
	esc chan error
}

func avviaGuscio(t *testing.T) *guscio {
	t.Helper()
	ir, iw := io.Pipe()
	or, ow := io.Pipe()
	g := &guscio{t, iw, make(chan Domanda, 16), make(chan error, 1)}
	go func() { g.esc <- Agente(ir, ow); ow.Close() }()
	go func() {
		sc := bufio.NewScanner(or)
		for sc.Scan() {
			var d Domanda
			if json.Unmarshal(sc.Bytes(), &d) != nil {
				t.Error("riga strana:", sc.Text())
			}
			g.ch <- d
		}
	}()
	t.Cleanup(func() {
		iw.Close()
		select {
		case <-g.esc:
		case <-time.After(3 * time.Second):
			t.Error("l'agente non finisce con lo stdin chiuso")
		}
	})
	return g
}

func (g *guscio) aspetta(tipo string) Domanda {
	g.t.Helper()
	select {
	case d := <-g.ch:
		if d.Tipo != tipo {
			g.t.Fatalf("atteso %s, arrivato %+v", tipo, d)
		}
		return d
	case <-time.After(4 * time.Second):
		g.t.Fatalf("nessuna domanda %s", tipo)
	}
	return Domanda{}
}

func (g *guscio) rispondi(id int, si bool, v string) {
	b, _ := json.Marshal(Risposta{ID: id, Si: si, Valore: v})
	g.in.Write(append(b, '\n'))
}

func (f *bluezFinto) aspettaAgente(t *testing.T) {
	t.Helper()
	for range 60 {
		f.mu.Lock()
		ok := f.default_ != ""
		f.mu.Unlock()
		if ok {
			return
		}
		time.Sleep(50 * time.Millisecond)
	}
	t.Fatal("agente non registrato")
}

func (f *bluezFinto) fatte() string {
	f.mu.Lock()
	defer f.mu.Unlock()
	return strings.Join(f.chiamate, "|")
}

func TestStato(t *testing.T) {
	f := conFinto(t)
	f.vicini()
	a, l, err := Stato()
	if err != nil || !a.Presente || !a.Acceso || a.Nome != "guido-pc" || a.Visibile {
		t.Fatalf("%+v %v", a, err)
	}
	if len(l) != 5 || l[0].MAC != macCuff || !l[0].Connesso || l[0].Batteria != 70 || !l[0].Audio || l[1].Batteria != -1 {
		t.Fatalf("%+v", l)
	}
	if err := Visibile(true, 0); err != nil {
		t.Fatal(err)
	}
	if s := f.fatte(); !strings.Contains(s, "PairableTimeout=@u 180") || !f.prop(hci, iAdattatore, "Pairable") || !f.prop(hci, iAdattatore, "Discoverable") {
		t.Errorf("visibile: %s", s)
	}
	if err := Visibile(false, 0); err != nil || f.prop(hci, iAdattatore, "Discoverable") || f.prop(hci, iAdattatore, "Pairable") {
		t.Error("non torna invisibile", err)
	}
	if err := Collega(macCuff, true); err != nil {
		t.Error("già connesso non è un errore:", err)
	}
	if err := Collega(macCuff, false); err != nil || f.prop(dev(macCuff), iDispositivo, "Connected") {
		t.Error("disconnetti", err)
	}
	if err := Collega(macTel, true); err == nil {
		t.Error("connessione senza profili riuscita")
	}
	if err := Rimuovi(macCuff); err != nil {
		t.Error(err)
	}
	if err := Rimuovi(macCuff); err == nil {
		t.Error("tolto due volte")
	}
	if Rimuovi("AA:BB") == nil || Fida("x", true) == nil {
		t.Error("indirizzo non valido accettato")
	}
}

func TestAbbinaTelefono(t *testing.T) {
	f := conFinto(t)
	g := avviaGuscio(t)
	f.aspettaAgente(t)
	time.Sleep(50 * time.Millisecond)
	// finito il tempo di «Visibile», e BlueZ occupato a cambiarla
	f.metti(hci, iAdattatore, "Pairable", false)
	f.mu.Lock()
	f.busy = 2
	f.mu.Unlock()
	// il telefono non è in elenco: lo ricerca da sé
	type esito struct {
		avviso string
		err    error
	}
	ch := make(chan esito, 1)
	abbina := func(mac string) { a, e := Abbina(mac, nil); ch <- esito{a, e} }
	go abbina(macTel)
	d := g.aspetta(Conferma)
	if d.Codice != "042913" || d.Nome != "Pixel di Guido" || d.MAC != macTel || d.Icona != "phone" {
		t.Errorf("%+v", d)
	}
	g.rispondi(d.ID, true, "")
	// la connessione senza profili non è un abbinamento fallito
	if e := <-ch; e.err != nil || e.avviso != "" {
		t.Errorf("%+v", e)
	}
	if !f.prop(dev(macTel), iDispositivo, "Trusted") || !f.prop(dev(macTel), iDispositivo, "Paired") {
		t.Error("non abbinato o non fidato")
	}
	if !strings.Contains(f.fatte(), "pair pairable=si") || f.prop(hci, iAdattatore, "Pairable") {
		t.Errorf("abbinabile solo durante: %s", f.fatte())
	}
	// già abbinato: nessuna domanda
	go abbina(macTel)
	if e := <-ch; e.err != nil {
		t.Error(e.err)
	}
	// rifiutato qui
	_ = Rimuovi(macTel)
	go abbina(macTel)
	g.rispondi(g.aspetta(Conferma).ID, false, "")
	if e := <-ch; e.err == nil {
		t.Error("rifiutato, ma abbinato")
	}
	// rifiutato là
	go abbina(macNo)
	if e := <-ch; e.err == nil {
		t.Error("rifiutato dal dispositivo, ma abbinato")
	}
}

func TestAbbinaCodici(t *testing.T) {
	f := conFinto(t)
	g := avviaGuscio(t)
	f.aspettaAgente(t)
	ch := make(chan error, 1)
	var avviso string
	go func() { _, e := Abbina(macTast, nil); ch <- e }()
	d := g.aspetta(Mostra) // una volta sola, anche se BlueZ la ripete
	if d.Codice != "002913" {
		t.Errorf("%+v", d)
	}
	if x := g.aspetta(Fine); x.ID != d.ID {
		t.Errorf("chiude %+v", x)
	}
	if e := <-ch; e != nil {
		t.Error(e)
	}
	go func() { a, e := Abbina(macVecch, nil); avviso = a; ch <- e }()
	g.rispondi(g.aspetta(ChiediPIN).ID, true, "0000")
	if e := <-ch; e != nil || !strings.Contains(avviso, "PipeWire") {
		t.Errorf("PIN: %v, avviso %q", e, avviso)
	}
	// chiavi non conservate
	_ = Rimuovi(macVecch)
	f.mu.Lock()
	f.effimero = true
	f.mu.Unlock()
	go func() { a, e := Abbina(macVecch, nil); avviso = a; ch <- e }()
	g.rispondi(g.aspetta(ChiediPIN).ID, true, "0000")
	if e := <-ch; e != nil || !strings.Contains(avviso, "until it disconnects") && !strings.Contains(avviso, "fino alla disconnessione") {
		t.Errorf("non conservato: %v, avviso %q", e, avviso)
	}
	f.mu.Lock()
	f.effimero = false
	f.mu.Unlock()
	_ = Rimuovi(macVecch)
	go func() { _, e := Abbina(macVecch, nil); ch <- e }()
	g.rispondi(g.aspetta(ChiediPIN).ID, true, "")
	if e := <-ch; e == nil {
		t.Error("PIN vuoto accettato")
	}
	// tastiera: rinuncia mentre si aspetta il codice
	_ = Rimuovi(macTast)
	go func() { _, e := Abbina(macTast, nil); ch <- e }()
	g.rispondi(g.aspetta(Mostra).ID, false, "")
	<-ch
	if !strings.Contains(f.fatte(), "cancelpairing") {
		t.Error("abbinamento non annullato")
	}
}

// chiesto dal telefono, e BlueZ che ci ripensa
func TestInArrivo(t *testing.T) {
	f := conFinto(t)
	g := avviaGuscio(t)
	f.aspettaAgente(t)
	f.vicini()
	go f.abbina("", dev(macTel))
	g.rispondi(g.aspetta(Conferma).ID, true, "")
	for i := 0; !f.prop(dev(macTel), iDispositivo, "Trusted"); i++ {
		if i > 60 {
			t.Fatal("abbinato dal telefono ma non fidato")
		}
		time.Sleep(50 * time.Millisecond)
	}
	// un servizio chiesto da chi non è fidato
	a := f.agente("")
	ch := make(chan error, 1)
	go func() {
		ch <- a.Call(iAgente+".AuthorizeService", 0, dev(macVecch), "0000110b-0000-1000-8000-00805f9b34fb").Err
	}()
	d := g.aspetta(Servizio)
	if d.Servizio != "audio" {
		t.Errorf("%+v", d)
	}
	g.rispondi(d.ID, false, "")
	if <-ch == nil {
		t.Error("servizio rifiutato, ma concesso")
	}
	go func() { ch <- a.Call(iAgente+".RequestAuthorization", 0, dev(macNo)).Err }()
	d = g.aspetta(Consenti)
	a.Call(iAgente+".Cancel", 0)
	if x := g.aspetta(Fine); x.ID != d.ID || <-ch == nil {
		t.Error("annullata male")
	}
	// una risposta in ritardo non fa danni
	g.rispondi(d.ID, true, "")
	g.in.Write([]byte("non è JSON\n"))
	// fuori intervallo
	go func() { var n uint32; ch <- a.Call(iAgente+".RequestPasskey", 0, dev(macNo)).Store(&n) }()
	g.rispondi(g.aspetta(ChiediNum).ID, true, "1234567")
	if <-ch == nil {
		t.Error("codice di 7 cifre accettato")
	}
}

// BlueZ che parte dopo la shell
func TestBluezDopo(t *testing.T) {
	busFinto(t)
	if _, _, err := Stato(); err == nil {
		t.Fatal("stato senza BlueZ")
	} else {
		var e *ErrBluez
		if !errors.As(err, &e) {
			t.Errorf("%T %v", err, err)
		}
	}
	avviaGuscio(t)
	time.Sleep(200 * time.Millisecond)
	b, err := apri()
	if err != nil {
		t.Fatal(err)
	}
	defer b.chiudi()
	f, err := avviaFinto(b.c)
	if err != nil {
		t.Fatal(err)
	}
	f.aspettaAgente(t)
}

func TestMotivi(t *testing.T) {
	v := radice
	defer func() { radice = v }()
	radice = t.TempDir()
	if Installato() {
		t.Error("installato")
	}
	d := filepath.Join(radice, "usr/lib/systemd/system")
	os.MkdirAll(d, 0o755)
	os.WriteFile(filepath.Join(d, "bluetooth.service"), nil, 0o644)
	if !Installato() {
		t.Error("non installato")
	}
	os.MkdirAll(filepath.Join(radice, "proc/sys/kernel"), 0o755)
	os.WriteFile(filepath.Join(radice, "proc/sys/kernel/osrelease"), []byte("6.18.1-arch1-1\n"), 0o644)
	if m, x := perche(); m != "kernel" || x != "6.18.1-arch1-1" {
		t.Error(m, x)
	}
	if r := rigaFirmware("Bluetooth: hci0: Found device firmware: intel/a.sfi\nBluetooth: hci0: Failed to load Intel firmware file intel/ibt-0041-0041.sfi (-2)\n"); !strings.Contains(r, "ibt-0041") {
		t.Error(r)
	}
	if r := rigaFirmware("Bluetooth: hci0: Found device firmware: intel/a.sfi\nBluetooth: hci0: Firmware loaded in 12 usecs"); r != "" {
		t.Error(r)
	}
}
