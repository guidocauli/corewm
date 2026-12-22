// Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
package bt

import (
	"errors"
	"strings"
	"testing"
)

type finto struct {
	risposte     map[string]string
	errori       map[string]bool
	chiamate     []string
	risposteDate []string
}

func (f *finto) installa(t *testing.T) {
	vi := EseguiInterattivo
	EseguiInterattivo = func(risposta func(string) string, args ...string) (string, error) {
		out, err := Esegui(args...)
		for _, r := range strings.Split(out, "\n") {
			if w := risposta(strings.TrimSpace(r)); w != "" {
				f.risposteDate = append(f.risposteDate, w)
			}
		}
		return out, err
	}
	t.Cleanup(func() { EseguiInterattivo = vi })
	v := Esegui
	Esegui = func(args ...string) (string, error) {
		k := strings.Join(args, " ")
		f.chiamate = append(f.chiamate, k)
		// la chiave più lunga che fa da prefisso
		best := ""
		for p := range f.risposte {
			if strings.HasPrefix(k, p) && len(p) > len(best) {
				best = p
			}
		}
		var err error
		if f.errori[best] {
			err = errors.New("exit status 1")
		}
		return pulisci(f.risposte[best]), err
	}
	t.Cleanup(func() { Esegui = v })
}

const show = "Controller 00:1A:7D:DA:71:13 (public)\n\tName: pc\n\tAlias: guido-pc\n\tPowered: yes\n\tPowerState: on\n\tDiscoverable: no\n\tDiscovering: no\n"

const devices = "Device AA:BB:CC:DD:EE:01 WH-1000XM4\nDevice AA:BB:CC:DD:EE:02 MX Master 3\nDevice 11:22:33:44:55:66 11-22-33-44-55-66\nDevice AA:BB:CC:DD:EE:03 JBL Flip 5\n"

const infoCuffie = "Device AA:BB:CC:DD:EE:01 (public)\n\tName: WH-1000XM4\n\tAlias: Cuffie Guido\n\tIcon: audio-headset\n\tPaired: yes\n\tTrusted: yes\n\tConnected: yes\n\tUUID: Audio Sink                (0000110b-0000-1000-8000-00805f9b34fb)\n\tBattery Percentage: 0x46 (70)\n"

const infoMouse = "Device AA:BB:CC:DD:EE:02 (random)\n\tName: MX Master 3\n\tAlias: MX Master 3\n\tIcon: input-mouse\n\tPaired: yes\n\tTrusted: yes\n\tConnected: no\n"

func TestAdattatore(t *testing.T) {
	f := &finto{risposte: map[string]string{"show": "\x1b[0;94m" + show}}
	f.installa(t)
	a, err := LeggiAdattatore()
	if err != nil || !a.Presente || a.Nome != "guido-pc" || !a.Acceso || a.MAC != "00:1A:7D:DA:71:13" {
		t.Fatalf("%+v %v", a, err)
	}
	f.risposte["show"] = "No default controller available\n"
	if a, _ := LeggiAdattatore(); a.Presente {
		t.Error("senza adattatore")
	}
}

func TestDispositivi(t *testing.T) {
	f := &finto{risposte: map[string]string{
		"devices":                devices,
		"devices Paired":         "Device AA:BB:CC:DD:EE:01 WH-1000XM4\nDevice AA:BB:CC:DD:EE:02 MX Master 3\n",
		"devices Connected":      "Device AA:BB:CC:DD:EE:01 WH-1000XM4\n",
		"info AA:BB:CC:DD:EE:01": infoCuffie,
		"info AA:BB:CC:DD:EE:02": infoMouse,
	}}
	f.installa(t)
	l, err := Dispositivi()
	if err != nil {
		t.Fatal(err)
	}
	if len(l) != 4 {
		t.Fatalf("%+v", l)
	}
	c := l[0]
	if c.Nome != "Cuffie Guido" || !c.Connesso || !c.Audio || c.Batteria != 70 || c.Icona != "audio-headset" {
		t.Errorf("connesso prima: %+v", c)
	}
	if l[1].Nome != "MX Master 3" || !l[1].Abbinato || l[1].Connesso || l[1].Audio || l[1].Batteria != -1 {
		t.Errorf("poi gli abbinati: %+v", l[1])
	}
	if l[2].Nome != "JBL Flip 5" || l[2].Abbinato {
		t.Errorf("poi quelli con un nome: %+v", l[2])
	}
	if !l[3].SoloMAC || l[3].Nome != "11:22:33:44:55:66" {
		t.Errorf("infine senza nome: %+v", l[3])
	}
	for _, k := range f.chiamate {
		if strings.HasPrefix(k, "info AA:BB:CC:DD:EE:03") || strings.HasPrefix(k, "info 11:") {
			t.Error("dettagli anche per chi non è abbinato:", k)
		}
	}
}

func TestAzioni(t *testing.T) {
	f := &finto{risposte: map[string]string{
		"--agent KeyboardDisplay --timeout 45 pair": "Attempting to pair with AA:BB:CC:DD:EE:03\nPairing successful\n",
		"trust":                "Changing AA:BB:CC:DD:EE:03 trust succeeded\n",
		"--timeout 20 connect": "Attempting to connect to AA:BB:CC:DD:EE:03\nConnection successful\n",
	}}
	f.installa(t)
	if err := Abbina("AA:BB:CC:DD:EE:03", nil); err != nil {
		t.Fatal(err)
	}
	if got := strings.Join(f.chiamate, "|"); got != "--agent KeyboardDisplay --timeout 45 pair AA:BB:CC:DD:EE:03|trust AA:BB:CC:DD:EE:03|--timeout 20 connect AA:BB:CC:DD:EE:03" {
		t.Errorf("%s", got)
	}
	// tastiera: il codice da digitare; telefono: la conferma
	f.risposte["--agent KeyboardDisplay --timeout 45 pair"] = "Attempting to pair\n[agent] Passkey: 482913\nPairing successful\n"
	visto := ""
	if err := Abbina("AA:BB:CC:DD:EE:03", func(c string) { visto = c }); err != nil || visto != "482913" {
		t.Errorf("codice %q %v", visto, err)
	}
	f.risposteDate = nil
	f.risposte["--agent KeyboardDisplay --timeout 45 pair"] = "[agent] Confirm passkey 123456 (yes/no): \nPairing successful\n"
	if err := Abbina("AA:BB:CC:DD:EE:03", nil); err != nil || len(f.risposteDate) != 1 || f.risposteDate[0] != "yes" {
		t.Errorf("conferma %v %v", f.risposteDate, err)
	}
	f.risposteDate = nil
	f.risposte["--agent KeyboardDisplay --timeout 45 pair"] = "[agent] Enter PIN code: \nPairing successful\n"
	if err := Abbina("AA:BB:CC:DD:EE:03", nil); err != nil || len(f.risposteDate) != 1 || f.risposteDate[0] != "0000" {
		t.Errorf("pin %v %v", f.risposteDate, err)
	}
	// errore nel testo, codice 0
	f.risposte["--agent KeyboardDisplay --timeout 45 pair"] = "Attempting to pair with AA:BB:CC:DD:EE:03\nFailed to pair: org.bluez.Error.AuthenticationFailed\n"
	if err := Abbina("AA:BB:CC:DD:EE:03", nil); err == nil || !strings.Contains(err.Error(), "pairing") && !strings.Contains(err.Error(), "abbinamento") {
		t.Errorf("errore: %v", err)
	}
	// già abbinato: si va avanti
	f.risposte["--agent KeyboardDisplay --timeout 45 pair"] = "Failed to pair: org.bluez.Error.AlreadyExists\n"
	if err := Abbina("AA:BB:CC:DD:EE:03", nil); err != nil {
		t.Errorf("già abbinato: %v", err)
	}
	f.risposte["--timeout 20 connect"] = "Failed to connect: org.bluez.Error.Failed br-connection-page-timeout\n"
	if err := Collega("AA:BB:CC:DD:EE:03", true); err == nil {
		t.Error("connessione fallita")
	}
	if err := Rimuovi("AA:BB:CC:DD:EE"); err == nil {
		t.Error("indirizzo non valido accettato")
	}
	if err := Collega("aa:bb:cc:dd:ee:ff; reboot", true); err == nil {
		t.Error("indirizzo non valido accettato")
	}
	if NomeAudio("aa:bb:cc:dd:ee:01") != "AA_BB_CC_DD_EE_01" {
		t.Error("nome audio")
	}
}
