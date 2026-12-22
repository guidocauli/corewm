// Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
package rete

import (
	"os"
	"reflect"
	"strings"
	"testing"
)

// finto: risposte di nmcli per argomenti; registra le chiamate
type finto struct {
	risposte map[string]string
	errori   map[string]string
	chiamate []string
	file     []string // contenuto dei passwd-file visti
}

func (f *finto) installa(t *testing.T) {
	vecchio := Esegui
	Esegui = func(args ...string) (string, error) {
		k := strings.Join(args, " ")
		f.chiamate = append(f.chiamate, k)
		for i, a := range args {
			if a == "passwd-file" && i+1 < len(args) {
				b, _ := os.ReadFile(args[i+1])
				f.file = append(f.file, string(b))
			}
		}
		for p, e := range f.errori {
			if strings.HasPrefix(k, p) {
				return "", errorString(e)
			}
		}
		for p, r := range f.risposte {
			if strings.HasPrefix(k, p) {
				return r, nil
			}
		}
		return "", nil
	}
	t.Cleanup(func() { Esegui = vecchio })
}

type errorString string

func (e errorString) Error() string { return string(e) }

func TestCampi(t *testing.T) {
	got := Campi(`*:Casa\: piano 2:6:78:WPA2`)
	want := []string{"*", "Casa: piano 2", "6", "78", "WPA2"}
	if !reflect.DeepEqual(got, want) {
		t.Fatalf("%q", got)
	}
	if got := Campi(`a\\b:`); !reflect.DeepEqual(got, []string{`a\b`, ""}) {
		t.Fatalf("%q", got)
	}
}

const connessioni = "Casa:11111111-1111-1111-1111-111111111111:802-11-wireless:wlan0:yes:yes:1766400000\n" +
	"Ufficio:22222222-2222-2222-2222-222222222222:802-11-wireless:--:yes:no:1766000000\n" +
	"Cablata 1:33333333-3333-3333-3333-333333333333:802-3-ethernet:--:yes:no:0\n" +
	"lo:44444444-4444-4444-4444-444444444444:loopback:lo:no:yes:0\n" +
	"wg0:55555555-5555-5555-5555-555555555555:wireguard:--:no:no:0\n"

func TestStatoEConnessioni(t *testing.T) {
	f := &finto{risposte: map[string]string{
		"-t -f STATE,CONNECTIVITY":                   "connected:full:enabled:enabled:enabled\n",
		"-t -f DEVICE,TYPE,STATE,CONNECTION":         "wlan0:wifi:connected:Casa\nenp3s0:ethernet:unavailable:\nlo:loopback:connected (externally):lo\nvirbr0:bridge:unmanaged:\n",
		"-t -f GENERAL.DEVICE,":                      "GENERAL.DEVICE:wlan0\nGENERAL.HWADDR:AA\\:BB\\:CC\\:DD\\:EE\\:FF\nIP4.ADDRESS[1]:192.168.1.20/24\nIP4.GATEWAY:192.168.1.1\nIP4.DNS[1]:192.168.1.1\nIP4.DNS[2]:9.9.9.9\nIP6.ADDRESS[1]:fe80::1/64\nIP6.ADDRESS[2]:2001:db8::5/64\n\nGENERAL.DEVICE:enp3s0\nGENERAL.HWADDR:11\\:22\\:33\\:44\\:55\\:66\nIP4.GATEWAY:--\n",
		"-t -f NAME,UUID":                            connessioni,
		"-t -f connection.uuid,802-11-wireless.ssid": "connection.uuid:11111111-1111-1111-1111-111111111111\n802-11-wireless.ssid:Casa\n\nconnection.uuid:22222222-2222-2222-2222-222222222222\n802-11-wireless.ssid:Ufficio WiFi\n",
	}}
	f.installa(t)
	s, err := LeggiStato()
	if err != nil {
		t.Fatal(err)
	}
	if !s.Wifi || s.Connettivita != "full" || len(s.Dispositivi) != 2 || s.Dispositivi[1].MAC != "11:22:33:44:55:66" {
		t.Fatalf("%+v", s)
	}
	d := s.Dispositivi[0]
	if d.Nome != "wlan0" || d.MAC != "AA:BB:CC:DD:EE:FF" || !reflect.DeepEqual(d.IPv4, []string{"192.168.1.20/24"}) ||
		!reflect.DeepEqual(d.DNS, []string{"192.168.1.1", "9.9.9.9"}) || !reflect.DeepEqual(d.IPv6, []string{"2001:db8::5/64"}) {
		t.Errorf("%+v", d)
	}
	c, err := Connessioni()
	if err != nil {
		t.Fatal(err)
	}
	if len(c) != 4 || c[0].Nome != "Casa" || !c[0].Attiva || c[0].SSID != "Casa" || c[1].SSID != "Ufficio WiFi" || c[3].Tipo != "wireguard" && c[2].Tipo != "wireguard" {
		t.Errorf("%+v", c)
	}
}

const wifiList = "*:Casa:6:78:WPA2\n" +
	" :Casa:36:60:WPA2\n" +
	" :Ufficio WiFi:11:40:WPA1 WPA2\n" +
	" :Bar:1:90:\n" +
	" ::6:50:WPA2\n" +
	" :Azienda:44:70:WPA2 802.1X\n" +
	" :Nuova:149:55:WPA3\n"

func TestRetiWifi(t *testing.T) {
	f := &finto{risposte: map[string]string{
		"-t -f IN-USE,SSID":                          wifiList,
		"-t -f NAME,UUID":                            connessioni,
		"-t -f connection.uuid,802-11-wireless.ssid": "connection.uuid:11111111-1111-1111-1111-111111111111\n802-11-wireless.ssid:Casa\n\nconnection.uuid:22222222-2222-2222-2222-222222222222\n802-11-wireless.ssid:Ufficio WiFi\n",
	}}
	f.installa(t)
	l, err := RetiWifi(true)
	if err != nil {
		t.Fatal(err)
	}
	if len(l) != 5 {
		t.Fatalf("%d reti: %+v", len(l), l)
	}
	if l[0].SSID != "Casa" || !l[0].InUso || l[0].Banda != "2.4 GHz" || l[0].Nota == "" {
		t.Errorf("in uso prima, la sua banda: %+v", l[0])
	}
	if l[1].SSID != "Ufficio WiFi" || l[1].Nota == "" {
		t.Errorf("poi le salvate: %+v", l[1])
	}
	if l[2].SSID != "Bar" || l[2].Sicurezza != "" {
		t.Errorf("poi per segnale: %+v", l[2])
	}
	for _, w := range l {
		if w.SSID == "Azienda" && !w.Aziendale {
			t.Error("802.1X")
		}
		if w.SSID == "Nuova" && w.Banda != "5 GHz" {
			t.Error("banda", w.Banda)
		}
	}
	if !strings.Contains(strings.Join(f.chiamate, "|"), "--rescan yes") {
		t.Error("scansione")
	}
}

func TestConnettiWifi(t *testing.T) {
	f := &finto{risposte: map[string]string{
		"-t -f IN-USE,SSID":                          wifiList,
		"-t -f NAME,UUID":                            connessioni,
		"-t -f connection.uuid,802-11-wireless.ssid": "connection.uuid:11111111-1111-1111-1111-111111111111\n802-11-wireless.ssid:Casa\n\nconnection.uuid:22222222-2222-2222-2222-222222222222\n802-11-wireless.ssid:Ufficio WiFi\n",
		"-t connection add":                          "Connection 'Nuova' (66666666-6666-6666-6666-666666666666) successfully added.\n",
	}}
	f.installa(t)
	// salvata: si riattiva
	if err := ConnettiWifi("Ufficio WiFi", "", false); err != nil {
		t.Fatal(err)
	}
	if last := f.chiamate[len(f.chiamate)-1]; last != "connection up uuid 22222222-2222-2222-2222-222222222222" {
		t.Errorf("%q", last)
	}
	// protetta senza password
	if err := ConnettiWifi("Nuova", "", false); err == nil {
		t.Error("serve la password")
	}
	// WPA3 con password: profilo sae, password solo nel file
	f.chiamate, f.file = nil, nil
	if err := ConnettiWifi("Nuova", "segreta 123", false); err != nil {
		t.Fatal(err)
	}
	tutte := strings.Join(f.chiamate, "|")
	if strings.Contains(tutte, "segreta") {
		t.Error("la password è finita sulla riga di comando")
	}
	if !strings.Contains(tutte, "wifi-sec.key-mgmt sae") || !strings.Contains(tutte, "passwd-file") {
		t.Errorf("%s", tutte)
	}
	if len(f.file) != 1 || f.file[0] != "802-11-wireless-security.psk:segreta 123\n" {
		t.Errorf("file: %q", f.file)
	}
	// il file temporaneo non resta
	if m, _ := os.ReadDir(os.TempDir()); m != nil {
		for _, e := range m {
			if strings.HasPrefix(e.Name(), "corewm-nm-") {
				t.Error("file della password rimasto:", e.Name())
			}
		}
	}
	// attivazione fallita: il profilo nuovo si toglie
	f.chiamate = nil
	f.errori = map[string]string{"connection up uuid 6666": "Secrets were required, but not provided"}
	if err := ConnettiWifi("Nuova", "sbagliata", false); err == nil {
		t.Fatal("errore atteso")
	}
	if last := f.chiamate[len(f.chiamate)-1]; last != "connection delete uuid 66666666-6666-6666-6666-666666666666" {
		t.Errorf("profilo non tolto: %q", last)
	}
	// aziendale e WEP rifiutate prima di creare profili
	f.chiamate, f.errori = nil, nil
	if err := ConnettiWifi("Azienda", "x", false); err == nil || strings.Contains(strings.Join(f.chiamate, "|"), "connection add") {
		t.Error("802.1X:", err)
	}
	if err := ConnettiWifi("Inesistente", "x", false); err == nil {
		t.Error("non in vista")
	}
	// aperta
	f.chiamate = nil
	f.risposte["-t connection add"] = "Connection 'Bar' (77777777-7777-7777-7777-777777777777) successfully added.\n"
	if err := ConnettiWifi("Bar", "", false); err != nil {
		t.Fatal(err)
	}
	if strings.Contains(strings.Join(f.chiamate, "|"), "key-mgmt") {
		t.Error("aperta senza sicurezza")
	}
}

func TestIPv4(t *testing.T) {
	f := &finto{risposte: map[string]string{
		"-t -f ipv4.method": "ipv4.method:manual\nipv4.addresses:192.168.1.20/24, 10.0.0.2/8\nipv4.gateway:192.168.1.1\nipv4.dns:9.9.9.9,1.1.1.1\nipv4.ignore-auto-dns:yes\n",
		"-t -f NAME,UUID":   connessioni,
	}}
	f.installa(t)
	ip, err := LeggiIPv4("11111111-1111-1111-1111-111111111111")
	if err != nil {
		t.Fatal(err)
	}
	if ip.Metodo != "manual" || len(ip.Indirizzi) != 2 || ip.Gateway != "192.168.1.1" || len(ip.DNS) != 2 || ip.DNSAuto {
		t.Fatalf("%+v", ip)
	}
	f.chiamate = nil
	if err := ScriviIPv4("11111111-1111-1111-1111-111111111111", IPv4{Metodo: "manual", Indirizzi: []string{"192.168.1.30/24"}, Gateway: "192.168.1.1", DNS: []string{"9.9.9.9"}}); err != nil {
		t.Fatal(err)
	}
	tutte := strings.Join(f.chiamate, "|")
	if !strings.Contains(tutte, "ipv4.addresses 192.168.1.30/24") || !strings.Contains(tutte, "ipv4.ignore-auto-dns yes") ||
		!strings.HasSuffix(tutte, "connection up uuid 11111111-1111-1111-1111-111111111111") {
		t.Errorf("%s", tutte)
	}
	for _, sbagliato := range []IPv4{
		{Metodo: "manual"},
		{Metodo: "manual", Indirizzi: []string{"192.168.1.300/24"}},
		{Metodo: "manual", Indirizzi: []string{"192.168.1.3"}},
		{Metodo: "auto", DNS: []string{"9.9.9"}},
		{Metodo: "boh"},
	} {
		if err := ScriviIPv4("11111111-1111-1111-1111-111111111111", sbagliato); err == nil {
			t.Errorf("accettato: %+v", sbagliato)
		}
	}
	if err := Attiva("x; rm -rf"); err == nil {
		t.Error("uuid non valido accettato")
	}
}

func TestImportaVPN(t *testing.T) {
	f := &finto{risposte: map[string]string{"connection import type wireguard": "Connection 'wg-casa' (88888888-8888-8888-8888-888888888888) successfully added.\n"}}
	f.installa(t)
	d := t.TempDir()
	conf := d + "/wg-casa.conf"
	os.WriteFile(conf, []byte("[Interface]\n"), 0o600)
	if n, err := ImportaVPN(conf); err != nil || n != "wg-casa" {
		t.Fatal(n, err)
	}
	if _, err := ImportaVPN(d + "/x.txt"); err == nil {
		t.Error("formato sconosciuto")
	}
	ovpn := d + "/u.ovpn"
	os.WriteFile(ovpn, []byte("client\n"), 0o600)
	f.errori = map[string]string{"connection import type openvpn": "Error: failed to find VPN plugin for openvpn."}
	if _, err := ImportaVPN(ovpn); err == nil || !strings.Contains(err.Error(), "OpenVPN plugin") {
		t.Error(err)
	}
}
