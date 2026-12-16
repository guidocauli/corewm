// servizio.go — Core:Cal — Guido Cauli
//
// Il servizio (corewm-cal serve): ogni 30 s i promemoria arrivati
// (notifica con "Apri", "Rimanda 10 min" e, per le attività, "Fatto"); al
// riavvio o dopo una sospensione recupera quelli dell'ultima ora senza
// ripeterli. Sincronizza ogni account con la sua cadenza (refresh_minutes)
// e subito quando glielo chiede l'app (file .sync-ora).

package cal

import (
	"context"
	"encoding/json"
	"errors"
	"log"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"sync"
	"time"

	"corewm/internal/i18n"
)

type statoAvvisi struct {
	Ultimo  time.Time            `json:"last"`
	Inviati map[string]time.Time `json:"sent"`
}

func fileAvvisi() string { return filepath.Join(Base(), ".corewm-reminders.json") }

// FileSyncOra: l'app lo tocca per chiedere una sincronia subito.
func FileSyncOra() string { return filepath.Join(Base(), ".sync-ora") }

func chiaveAvviso(a Avviso) string {
	return a.Elemento.Calendario + "|" + a.Elemento.UID + "|" + a.Elemento.Occorrenza + "|" + a.Quando.UTC().Format(time.RFC3339)
}

// testi della notifica: titolo e quando/dove
func testiAvviso(a Avviso) (string, string) {
	e := a.Elemento
	corpo := []string{}
	rif := e.Inizio
	if e.Tipo == "todo" && e.Scadenza != nil {
		rif = e.Scadenza
	}
	if rif != nil {
		oggi := time.Now().In(Locale())
		r := rif.In(Locale())
		quando := r.Format("15:04")
		switch {
		case (e.Giorno && e.Tipo == "event") || (e.Tipo == "todo" && e.ScadGiorno):
			quando = i18n.T("ui.cal_tutto_il_giorno")
			if r.Format("20060102") != oggi.Format("20060102") {
				quando = r.Format("2006-01-02")
			}
		case r.Format("20060102") != oggi.Format("20060102"):
			quando = r.Format("2006-01-02 15:04")
		}
		if e.Tipo == "todo" {
			quando = i18n.T("ui.cal_scade", quando)
		}
		corpo = append(corpo, quando)
	}
	if e.Luogo != "" {
		corpo = append(corpo, e.Luogo)
	}
	return e.Titolo, strings.Join(corpo, " · ")
}

// notifica con azioni (notify-send le aspetta: in una goroutine)
func notifica(a Avviso, rimanda func(Avviso)) {
	titolo, corpo := testiAvviso(a)
	args := []string{"-a", "Core:Cal", "-i", "x-office-calendar", "-u", "normal",
		"-A", "open=" + i18n.T("ui.cal_apri"), "-A", "snooze=" + i18n.T("ui.cal_rimanda")}
	if a.Elemento.Tipo == "todo" {
		args = append(args, "-A", "done="+i18n.T("ui.cal_fatto"))
	}
	args = append(args, titolo, corpo)
	out, err := exec.Command("notify-send", args...).Output()
	if err != nil {
		return
	}
	switch strings.TrimSpace(string(out)) {
	case "open":
		data := time.Now().Format("2006-01-02")
		if a.Elemento.Inizio != nil {
			data = a.Elemento.Inizio.Format("2006-01-02")
		}
		// l'app accanto a corewm-cal (anche fuori dal PATH), poi nel PATH
		app := ""
		if exe, err := os.Executable(); err == nil {
			if p := filepath.Join(filepath.Dir(exe), "corewm-calendar"); eseguibile(p) {
				app = p
			}
		}
		if app == "" {
			app, _ = exec.LookPath("corewm-calendar")
		}
		if app != "" {
			cmd := exec.Command(app, "--date", data)
			if cmd.Start() == nil {
				go cmd.Wait()
			}
		}
	case "snooze":
		x := a
		x.Quando = time.Now().Add(10 * time.Minute)
		rimanda(x)
	case "done":
		Completa(a.Elemento.Calendario, a.Elemento.UID, true)
	}
}

// Servizio: promemoria e sincronia finché ctx non finisce.
func Servizio(ctx context.Context) error {
	os.MkdirAll(Base(), 0o755)
	sblocca, err := bloccaNB(Base(), ".serve.lock")
	if err != nil {
		return err
	}
	defer sblocca()
	var st statoAvvisi
	if b, err := os.ReadFile(fileAvvisi()); err == nil {
		json.Unmarshal(b, &st)
	}
	if st.Inviati == nil {
		st.Inviati = map[string]time.Time{}
	}
	ora := time.Now()
	if st.Ultimo.IsZero() || ora.Sub(st.Ultimo) > time.Hour {
		st.Ultimo = ora.Add(-time.Hour) // al più un'ora di promemoria persi
	}
	var mu sync.Mutex
	var rimandati []Avviso
	rimanda := func(a Avviso) { mu.Lock(); rimandati = append(rimandati, a); mu.Unlock() }
	prossima := map[string]time.Time{}
	var inSync sync.Mutex
	sincronizza := func(forza bool) {
		if !inSync.TryLock() {
			return
		}
		go func() {
			defer inSync.Unlock()
			for _, a := range Accounts() {
				if !forza && time.Now().Before(prossima[a.ID]) {
					continue
				}
				prossima[a.ID] = time.Now().Add(time.Duration(a.Ogni) * time.Minute)
				sctx, stop := context.WithTimeout(ctx, 5*time.Minute)
				e := SincronizzaAccount(sctx, a)
				stop()
				if len(e.Errori) > 0 {
					log.Printf("%s: %s", a.ID, strings.Join(e.Errori, "; "))
				}
			}
		}()
	}
	sincronizza(true)
	giro := time.NewTicker(30 * time.Second)
	defer giro.Stop()
	controlla := func() {
		ora := time.Now()
		l, err := Avvisi(st.Ultimo, ora)
		if err != nil {
			log.Printf("reminders: %v", err)
		}
		mu.Lock()
		var resto []Avviso
		for _, a := range rimandati {
			if !a.Quando.After(ora) {
				l = append(l, a)
			} else {
				resto = append(resto, a)
			}
		}
		rimandati = resto
		mu.Unlock()
		for _, a := range l {
			k := chiaveAvviso(a)
			if _, gia := st.Inviati[k]; gia {
				continue
			}
			st.Inviati[k] = ora
			go notifica(a, rimanda)
		}
		st.Ultimo = ora
		for k, t := range st.Inviati {
			if ora.Sub(t) > 72*time.Hour {
				delete(st.Inviati, k)
			}
		}
		if b, err := json.Marshal(st); err == nil {
			scriviAtomico(fileAvvisi(), b)
		}
		if _, err := os.Stat(FileSyncOra()); err == nil {
			os.Remove(FileSyncOra())
			sincronizza(true)
		} else {
			sincronizza(false)
		}
	}
	controlla()
	for {
		select {
		case <-ctx.Done():
			return nil
		case <-giro.C:
			controlla()
		}
	}
}

// bloccaNB: il blocco senza attesa (un solo servizio)
func bloccaNB(dir, nome string) (func(), error) {
	f, err := os.OpenFile(filepath.Join(dir, nome), os.O_CREATE|os.O_RDWR, 0o644)
	if err != nil {
		return nil, err
	}
	if err := flockNB(f); err != nil {
		f.Close()
		return nil, ErrServizioAttivo
	}
	return func() { f.Close() }, nil
}

// ServizioAttivo: c'è un corewm-cal serve?
func ServizioAttivo() bool {
	f, err := os.OpenFile(filepath.Join(Base(), ".serve.lock"), os.O_CREATE|os.O_RDWR, 0o644)
	if err != nil {
		return false
	}
	defer f.Close()
	if flockNB(f) != nil {
		return true
	}
	return false
}

// ErrServizioAttivo: un altro "corewm-cal serve" è già in esecuzione
// (della sessione o di systemd): non è un errore di chi lo avvia
var ErrServizioAttivo = errors.New("the service is already running")

func eseguibile(p string) bool {
	st, err := os.Stat(p)
	return err == nil && !st.IsDir() && st.Mode()&0o111 != 0
}
