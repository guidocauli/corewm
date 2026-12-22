// Package rete: la rete di Core:WM su NetworkManager (nmcli): stato dei
// dispositivi, reti Wi‑Fi, connessioni salvate, indirizzi e DNS, VPN.
//
// Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Si usa nmcli in modo terso (-t): i campi sono separati da «:», con «\:» e
// «\\» per i due puntini e la barra dentro un valore. Le password non
// passano mai sulla riga di comando (visibile a tutti in /proc): vanno a
// nmcli in un file temporaneo leggibile solo dall'utente (passwd-file),
// cancellato subito dopo.
package rete

import (
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strconv"
	"strings"

	"corewm/internal/i18n"
)

// Esegui lancia nmcli con gli argomenti; nei test se ne mette uno finto.
var Esegui = func(args ...string) (string, error) {
	cmd := exec.Command("nmcli", args...)
	cmd.Env = append(os.Environ(), "LC_ALL=C")
	out, err := cmd.Output()
	if err != nil {
		var ee *exec.ExitError
		if errors.As(err, &ee) {
			msg := strings.TrimSpace(string(ee.Stderr))
			msg = strings.TrimPrefix(msg, "Error: ")
			if msg == "" {
				msg = err.Error()
			}
			return string(out), errors.New(msg)
		}
		return "", err
	}
	return string(out), nil
}

// Disponibile: c'è nmcli e NetworkManager risponde.
func Disponibile() error {
	if _, err := exec.LookPath("nmcli"); err != nil {
		return i18n.Errorf("nmcli not found: NetworkManager is needed")
	}
	out, err := Esegui("-t", "-f", "RUNNING", "general")
	if err != nil {
		return err
	}
	if strings.TrimSpace(out) != "running" {
		return i18n.Errorf("NetworkManager is not running")
	}
	return nil
}

// Campi divide una riga tersa di nmcli nei suoi campi.
func Campi(riga string) []string {
	var out []string
	var b strings.Builder
	for i := 0; i < len(riga); i++ {
		c := riga[i]
		switch {
		case c == '\\' && i+1 < len(riga):
			i++
			b.WriteByte(riga[i])
		case c == ':':
			out = append(out, b.String())
			b.Reset()
		default:
			b.WriteByte(c)
		}
	}
	return append(out, b.String())
}

func righe(s string) []string {
	var out []string
	for _, r := range strings.Split(s, "\n") {
		if r = strings.TrimRight(r, "\r"); r != "" {
			out = append(out, r)
		}
	}
	return out
}

// --- stato ---------------------------------------------------------------------

type Dispositivo struct {
	Nome        string   `json:"device"`
	Tipo        string   `json:"type"`
	Stato       string   `json:"state"`
	Connessione string   `json:"connection"`
	MAC         string   `json:"mac,omitempty"`
	IPv4        []string `json:"ipv4"`
	Gateway     string   `json:"gateway,omitempty"`
	DNS         []string `json:"dns"`
	IPv6        []string `json:"ipv6"`
}

type Stato struct {
	Stato        string        `json:"state"`        // connected, connecting, disconnected…
	Connettivita string        `json:"connectivity"` // full, limited, portal, none, unknown
	Rete         bool          `json:"networking"`
	WifiHW       bool          `json:"wifi_hw"`
	Wifi         bool          `json:"wifi"`
	Dispositivi  []Dispositivo `json:"devices"`
}

// tipi di dispositivo che interessano (non loopback, bridge interni, p2p)
var tipiUtili = map[string]bool{"ethernet": true, "wifi": true, "wireguard": true, "tun": true, "vpn": true, "gsm": true, "bt": true, "bridge": true, "bond": true, "vlan": true}

// LeggiStato: stato generale e dispositivi con indirizzi.
func LeggiStato() (*Stato, error) {
	out, err := Esegui("-t", "-f", "STATE,CONNECTIVITY,NETWORKING,WIFI-HW,WIFI", "general")
	if err != nil {
		return nil, err
	}
	s := &Stato{Dispositivi: []Dispositivo{}}
	if r := righe(out); len(r) > 0 {
		c := Campi(r[0])
		for len(c) < 5 {
			c = append(c, "")
		}
		s.Stato, s.Connettivita = c[0], c[1]
		s.Rete, s.WifiHW, s.Wifi = c[2] == "enabled", c[3] == "enabled", c[4] == "enabled"
	}
	out, err = Esegui("-t", "-f", "DEVICE,TYPE,STATE,CONNECTION", "device")
	if err != nil {
		return nil, err
	}
	for _, r := range righe(out) {
		c := Campi(r)
		if len(c) < 4 || !tipiUtili[c[1]] {
			continue
		}
		d := Dispositivo{Nome: c[0], Tipo: c[1], Stato: c[2], Connessione: c[3], IPv4: []string{}, DNS: []string{}, IPv6: []string{}}
		if d.Stato == "unmanaged" {
			continue
		}
		s.Dispositivi = append(s.Dispositivi, d)
	}
	// indirizzi di tutti i dispositivi in una chiamata sola
	if len(s.Dispositivi) > 0 {
		if det, err := Esegui("-t", "-f", "GENERAL.DEVICE,GENERAL.HWADDR,IP4.ADDRESS,IP4.GATEWAY,IP4.DNS,IP6.ADDRESS", "device", "show"); err == nil {
			per := map[string]*Dispositivo{}
			for i := range s.Dispositivi {
				per[s.Dispositivi[i].Nome] = &s.Dispositivi[i]
			}
			dettagli(per, det)
		}
	}
	// prima le connesse, poi per tipo e nome
	sort.SliceStable(s.Dispositivi, func(i, j int) bool {
		a, b := s.Dispositivi[i], s.Dispositivi[j]
		ca, cb := a.Stato == "connected", b.Stato == "connected"
		if ca != cb {
			return ca
		}
		if a.Tipo != b.Tipo {
			return a.Tipo < b.Tipo
		}
		return a.Nome < b.Nome
	})
	return s, nil
}

// dettagli: righe «CAMPO[n]:valore» di device show -t, un blocco per
// dispositivo che comincia con GENERAL.DEVICE
func dettagli(per map[string]*Dispositivo, out string) {
	var d *Dispositivo
	for _, r := range righe(out) {
		i := strings.IndexByte(r, ':')
		if i < 0 {
			continue
		}
		k, v := r[:i], strings.Join(Campi(r[i+1:]), ":")
		if j := strings.IndexByte(k, '['); j >= 0 {
			k = k[:j]
		}
		if k == "GENERAL.DEVICE" {
			d = per[v]
			continue
		}
		if d == nil || v == "" || v == "--" {
			continue
		}
		switch k {
		case "GENERAL.HWADDR":
			d.MAC = v
		case "IP4.ADDRESS":
			d.IPv4 = append(d.IPv4, v)
		case "IP4.GATEWAY":
			d.Gateway = v
		case "IP4.DNS":
			d.DNS = append(d.DNS, v)
		case "IP6.ADDRESS":
			// i link-local (fe80::) non servono a chi guarda
			if !strings.HasPrefix(strings.ToLower(v), "fe80:") {
				d.IPv6 = append(d.IPv6, v)
			}
		}
	}
}

// --- connessioni salvate -----------------------------------------------------------

type Connessione struct {
	Nome        string `json:"name"`
	UUID        string `json:"uuid"`
	Tipo        string `json:"type"` // wifi, ethernet, vpn, wireguard…
	Dispositivo string `json:"device,omitempty"`
	Auto        bool   `json:"autoconnect"`
	Attiva      bool   `json:"active"`
	Usata       int64  `json:"last_used"` // secondi Unix, 0 = mai
	SSID        string `json:"ssid,omitempty"`
}

// i nomi lunghi dei tipi di nmcli
var tipiCorti = map[string]string{"802-11-wireless": "wifi", "802-3-ethernet": "ethernet", "bluetooth": "bluetooth", "gsm": "gsm"}

func tipoCorto(t string) string {
	if c, ok := tipiCorti[t]; ok {
		return c
	}
	return t
}

// Connessioni: le connessioni salvate (non quelle interne: loopback, bridge
// di docker e libvirt), con l'SSID per le Wi‑Fi.
func Connessioni() ([]Connessione, error) {
	out, err := Esegui("-t", "-f", "NAME,UUID,TYPE,DEVICE,AUTOCONNECT,ACTIVE,TIMESTAMP", "connection", "show")
	if err != nil {
		return nil, err
	}
	l := []Connessione{}
	for _, r := range righe(out) {
		c := Campi(r)
		if len(c) < 7 {
			continue
		}
		x := Connessione{Nome: c[0], UUID: c[1], Tipo: tipoCorto(c[2]), Dispositivo: c[3], Auto: c[4] == "yes", Attiva: c[5] == "yes"}
		if x.Dispositivo == "--" {
			x.Dispositivo = ""
		}
		x.Usata, _ = strconv.ParseInt(c[6], 10, 64)
		switch x.Tipo {
		case "loopback", "bridge", "tun", "dummy", "veth", "generic":
			continue // interne (loopback, docker, libvirt)
		}
		l = append(l, x)
	}
	// gli SSID delle Wi‑Fi in una chiamata sola
	var wifi []string
	for _, x := range l {
		if x.Tipo == "wifi" {
			wifi = append(wifi, "uuid", x.UUID)
		}
	}
	if len(wifi) > 0 {
		args := append([]string{"-t", "-f", "connection.uuid,802-11-wireless.ssid", "connection", "show"}, wifi...)
		if out, err := Esegui(args...); err == nil {
			ssid := map[string]string{}
			u := ""
			for _, r := range righe(out) {
				i := strings.IndexByte(r, ':')
				if i < 0 {
					continue
				}
				k, v := r[:i], strings.Join(Campi(r[i+1:]), ":")
				switch k {
				case "connection.uuid":
					u = v
				case "802-11-wireless.ssid":
					if u != "" {
						ssid[u] = v
					}
				}
			}
			for i := range l {
				l[i].SSID = ssid[l[i].UUID]
			}
		}
	}
	sort.SliceStable(l, func(i, j int) bool {
		if l[i].Attiva != l[j].Attiva {
			return l[i].Attiva
		}
		return l[i].Usata > l[j].Usata
	})
	return l, nil
}

// --- Wi‑Fi -------------------------------------------------------------------------

type ReteWifi struct {
	SSID      string `json:"ssid"`
	Segnale   int    `json:"signal"`   // 0-100
	Sicurezza string `json:"security"` // come la dice nmcli: «WPA2», «WPA1 WPA2», «WPA3», «» (aperta)
	InUso     bool   `json:"in_use"`
	Canale    int    `json:"channel"`
	Banda     string `json:"band"`            // 2.4 GHz, 5 GHz, 6 GHz
	Nota      string `json:"known,omitempty"` // UUID della connessione salvata
	Aziendale bool   `json:"enterprise"`      // 802.1X: serve un profilo a parte
}

// RetiWifi: le reti in vista, una per SSID (la più forte), con le salvate
// segnate. scansiona: chiede una scansione nuova (qualche secondo).
func RetiWifi(scansiona bool) ([]ReteWifi, error) {
	args := []string{"-t", "-f", "IN-USE,SSID,CHAN,SIGNAL,SECURITY", "device", "wifi", "list"}
	if scansiona {
		args = append(args, "--rescan", "yes")
	}
	out, err := Esegui(args...)
	if err != nil {
		return nil, err
	}
	salvate := map[string]string{}
	if c, err := Connessioni(); err == nil {
		for _, x := range c {
			if x.Tipo == "wifi" && x.SSID != "" {
				if _, ok := salvate[x.SSID]; !ok {
					salvate[x.SSID] = x.UUID
				}
			}
		}
	}
	per := map[string]*ReteWifi{}
	var ordine []string
	for _, r := range righe(out) {
		c := Campi(r)
		if len(c) < 5 || c[1] == "" { // nascoste: si aggiungono a mano
			continue
		}
		seg, _ := strconv.Atoi(c[3])
		can, _ := strconv.Atoi(c[2])
		w := ReteWifi{SSID: c[1], Segnale: seg, Sicurezza: strings.TrimSpace(strings.ReplaceAll(c[4], "--", "")), InUso: c[0] == "*", Canale: can, Banda: banda(can)}
		w.Aziendale = strings.Contains(w.Sicurezza, "802.1X")
		w.Nota = salvate[w.SSID]
		if v, ok := per[w.SSID]; ok {
			if w.InUso || (!v.InUso && w.Segnale > v.Segnale) {
				*v = w
			}
			continue
		}
		ww := w
		per[w.SSID] = &ww
		ordine = append(ordine, w.SSID)
	}
	l := make([]ReteWifi, 0, len(ordine))
	for _, s := range ordine {
		l = append(l, *per[s])
	}
	sort.SliceStable(l, func(i, j int) bool {
		if l[i].InUso != l[j].InUso {
			return l[i].InUso
		}
		if (l[i].Nota != "") != (l[j].Nota != "") {
			return l[i].Nota != ""
		}
		return l[i].Segnale > l[j].Segnale
	})
	return l, nil
}

func banda(canale int) string {
	switch {
	case canale <= 0:
		return ""
	case canale <= 14:
		return "2.4 GHz"
	case canale <= 177:
		return "5 GHz"
	}
	return "6 GHz"
}

// gestioneChiave: il key-mgmt di NetworkManager per la sicurezza annunciata
func gestioneChiave(sicurezza string) (string, error) {
	s := strings.ToUpper(sicurezza)
	switch {
	case s == "":
		return "", nil
	case strings.Contains(s, "802.1X"):
		return "", i18n.Errorf("enterprise network (802.1X): it needs a profile with certificates or a user, not just a password")
	case strings.Contains(s, "WPA2") || strings.Contains(s, "WPA1"):
		return "wpa-psk", nil // anche le miste WPA2/WPA3
	case strings.Contains(s, "WPA3") || strings.Contains(s, "SAE"):
		return "sae", nil
	case strings.Contains(s, "OWE"):
		return "owe", nil
	case strings.Contains(s, "WEP"):
		return "", i18n.Errorf("WEP network: obsolete protection, not supported")
	}
	return "wpa-psk", nil
}

// conPassword: scrive i segreti in un file temporaneo (0600, nella cartella
// di runtime dell'utente) e chiama f con il suo percorso; il file si
// cancella comunque alla fine.
func conPassword(righe []string, f func(percorso string) error) error {
	dir := os.Getenv("XDG_RUNTIME_DIR")
	if dir == "" {
		dir = os.TempDir()
	}
	t, err := os.CreateTemp(dir, "corewm-nm-*")
	if err != nil {
		return err
	}
	defer os.Remove(t.Name())
	if err := t.Chmod(0o600); err != nil {
		t.Close()
		return err
	}
	_, err = t.WriteString(strings.Join(righe, "\n") + "\n")
	if cerr := t.Close(); err == nil {
		err = cerr
	}
	if err != nil {
		return err
	}
	return f(t.Name())
}

// ConnettiWifi: si collega a una rete. Già salvata e senza password nuova:
// la riattiva. Aperta: si collega e basta. Protetta: crea il profilo, lo
// attiva con la password (passwd-file) e, se non va, lo toglie.
func ConnettiWifi(ssid, password string, nascosta bool) error {
	if ssid == "" {
		return i18n.Errorf("empty network name")
	}
	// già salvata
	if password == "" {
		if c, err := Connessioni(); err == nil {
			for _, x := range c {
				if x.Tipo == "wifi" && x.SSID == ssid {
					_, err := Esegui("connection", "up", "uuid", x.UUID)
					return err
				}
			}
		}
	}
	sicurezza := ""
	if !nascosta {
		reti, err := RetiWifi(false)
		if err != nil {
			return err
		}
		trovata := false
		for _, w := range reti {
			if w.SSID == ssid {
				sicurezza, trovata = w.Sicurezza, true
				break
			}
		}
		if !trovata {
			return i18n.Errorf("network %q is not in range", ssid)
		}
	} else if password != "" {
		sicurezza = "WPA2"
	}
	km, err := gestioneChiave(sicurezza)
	if err != nil {
		return err
	}
	if km != "" && km != "owe" && password == "" {
		return i18n.Errorf("the password is needed")
	}
	// un profilo nuovo, con il nome della rete (nmcli aggiunge un numero se c'è già)
	args := []string{"-t", "connection", "add", "type", "wifi", "ifname", "*", "con-name", ssid, "ssid", ssid, "connection.autoconnect", "yes"}
	if nascosta {
		args = append(args, "802-11-wireless.hidden", "yes")
	}
	if km != "" {
		args = append(args, "wifi-sec.key-mgmt", km)
	}
	out, err := Esegui(args...)
	if err != nil {
		return err
	}
	uuid := uuidDa(out)
	if uuid == "" {
		return i18n.Errorf("NetworkManager did not report the UUID of the new profile")
	}
	attiva := func() error {
		if km == "" || km == "owe" {
			_, err := Esegui("connection", "up", "uuid", uuid)
			return err
		}
		return conPassword([]string{"802-11-wireless-security.psk:" + password}, func(p string) error {
			// la password resta salvata nel profilo (segreto di sistema)
			if _, err := Esegui("connection", "modify", "uuid", uuid, "802-11-wireless-security.psk-flags", "0"); err != nil {
				return err
			}
			_, err := Esegui("connection", "up", "uuid", uuid, "passwd-file", p)
			return err
		})
	}
	if err := attiva(); err != nil {
		Esegui("connection", "delete", "uuid", uuid)
		// il messaggio di NetworkManager per la password rifiutata
		if strings.Contains(err.Error(), "Secrets were required") {
			return i18n.Errorf("the network refused the password: check it and try again")
		}
		return err
	}
	return nil
}

// uuidDa: «Connection 'x' (UUID) successfully added.»
func uuidDa(out string) string {
	i := strings.LastIndexByte(out, '(')
	j := strings.LastIndexByte(out, ')')
	if i < 0 || j < i {
		return ""
	}
	u := out[i+1 : j]
	if len(u) != 36 || strings.Count(u, "-") != 4 {
		return ""
	}
	return u
}

// --- azioni sulle connessioni -------------------------------------------------------

func uuidValido(u string) error {
	if len(u) != 36 || strings.Count(u, "-") != 4 {
		return i18n.Errorf("invalid UUID: %q", u)
	}
	return nil
}

func Attiva(uuid string) error {
	if err := uuidValido(uuid); err != nil {
		return err
	}
	_, err := Esegui("connection", "up", "uuid", uuid)
	return err
}

func Disattiva(uuid string) error {
	if err := uuidValido(uuid); err != nil {
		return err
	}
	_, err := Esegui("connection", "down", "uuid", uuid)
	return err
}

func Dimentica(uuid string) error {
	if err := uuidValido(uuid); err != nil {
		return err
	}
	_, err := Esegui("connection", "delete", "uuid", uuid)
	return err
}

func Automatica(uuid string, si bool) error {
	if err := uuidValido(uuid); err != nil {
		return err
	}
	v := "no"
	if si {
		v = "yes"
	}
	_, err := Esegui("connection", "modify", "uuid", uuid, "connection.autoconnect", v)
	return err
}

// Dispositivo: collega o scollega un dispositivo (cablata, Wi‑Fi).
func CollegaDispositivo(dev string, si bool) error {
	if dev == "" || strings.ContainsAny(dev, " /") {
		return i18n.Errorf("invalid device: %q", dev)
	}
	a := "disconnect"
	if si {
		a = "connect"
	}
	_, err := Esegui("device", a, dev)
	return err
}

// WifiRadio accende o spegne il Wi‑Fi.
func WifiRadio(si bool) error {
	v := "off"
	if si {
		v = "on"
	}
	_, err := Esegui("radio", "wifi", v)
	return err
}

// --- IPv4 e DNS -------------------------------------------------------------------------

type IPv4 struct {
	Metodo    string   `json:"method"` // auto | manual
	Indirizzi []string `json:"addresses"`
	Gateway   string   `json:"gateway"`
	DNS       []string `json:"dns"`
	DNSAuto   bool     `json:"dns_auto"` // anche i DNS del DHCP
}

// LeggiIPv4: le impostazioni IPv4 salvate di una connessione.
func LeggiIPv4(uuid string) (*IPv4, error) {
	if err := uuidValido(uuid); err != nil {
		return nil, err
	}
	out, err := Esegui("-t", "-f", "ipv4.method,ipv4.addresses,ipv4.gateway,ipv4.dns,ipv4.ignore-auto-dns", "connection", "show", "uuid", uuid)
	if err != nil {
		return nil, err
	}
	ip := &IPv4{Metodo: "auto", Indirizzi: []string{}, DNS: []string{}, DNSAuto: true}
	for _, r := range righe(out) {
		i := strings.IndexByte(r, ':')
		if i < 0 {
			continue
		}
		k, v := r[:i], strings.Join(Campi(r[i+1:]), ":")
		if v == "--" {
			v = ""
		}
		switch k {
		case "ipv4.method":
			ip.Metodo = v
		case "ipv4.addresses":
			ip.Indirizzi = lista(v)
		case "ipv4.gateway":
			ip.Gateway = v
		case "ipv4.dns":
			ip.DNS = lista(v)
		case "ipv4.ignore-auto-dns":
			ip.DNSAuto = v != "yes"
		}
	}
	return ip, nil
}

func lista(v string) []string {
	out := []string{}
	for _, x := range strings.FieldsFunc(v, func(r rune) bool { return r == ',' || r == ' ' }) {
		if x != "" {
			out = append(out, x)
		}
	}
	return out
}

// ScriviIPv4: metodo, indirizzi (CIDR), gateway, DNS; se la connessione è
// attiva la si riattiva per applicarle.
func ScriviIPv4(uuid string, ip IPv4) error {
	if err := uuidValido(uuid); err != nil {
		return err
	}
	if ip.Metodo != "auto" && ip.Metodo != "manual" {
		return i18n.Errorf("invalid method: %q", ip.Metodo)
	}
	if ip.Metodo == "manual" && len(ip.Indirizzi) == 0 {
		return i18n.Errorf("at least one address is needed (e.g. 192.168.1.20/24)")
	}
	for _, a := range ip.Indirizzi {
		if err := cidrValido(a); err != nil {
			return err
		}
	}
	for _, d := range append(append([]string{}, ip.DNS...), ip.Gateway) {
		if d != "" && !ipValido(d) {
			return i18n.Errorf("invalid address: %q", d)
		}
	}
	args := []string{"connection", "modify", "uuid", uuid, "ipv4.method", ip.Metodo}
	if ip.Metodo == "manual" {
		args = append(args, "ipv4.addresses", strings.Join(ip.Indirizzi, ","), "ipv4.gateway", ip.Gateway)
	} else {
		args = append(args, "ipv4.addresses", "", "ipv4.gateway", "")
	}
	ignora := "no"
	if !ip.DNSAuto {
		ignora = "yes"
	}
	args = append(args, "ipv4.dns", strings.Join(ip.DNS, ","), "ipv4.ignore-auto-dns", ignora)
	if _, err := Esegui(args...); err != nil {
		return err
	}
	if c, err := Connessioni(); err == nil {
		for _, x := range c {
			if x.UUID == uuid && x.Attiva {
				_, err := Esegui("connection", "up", "uuid", uuid)
				return err
			}
		}
	}
	return nil
}

func ipValido(s string) bool {
	p := strings.Split(s, ".")
	if len(p) != 4 {
		return strings.Contains(s, ":") && !strings.ContainsAny(s, " ,") // IPv6: lo controlla NetworkManager
	}
	for _, x := range p {
		n, err := strconv.Atoi(x)
		if err != nil || n < 0 || n > 255 || (len(x) > 1 && x[0] == '0') {
			return false
		}
	}
	return true
}

func cidrValido(s string) error {
	i := strings.IndexByte(s, '/')
	if i < 0 || !ipValido(s[:i]) {
		return i18n.Errorf("invalid address: %q (e.g. 192.168.1.20/24)", s)
	}
	n, err := strconv.Atoi(s[i+1:])
	if err != nil || n < 0 || n > 32 {
		return i18n.Errorf("invalid prefix: %q", s)
	}
	return nil
}

// --- VPN -------------------------------------------------------------------------------

// ImportaVPN: un file WireGuard (.conf) o OpenVPN (.ovpn) diventa una
// connessione; restituisce il nome che le ha dato NetworkManager.
func ImportaVPN(file string) (string, error) {
	st, err := os.Stat(file)
	if err != nil {
		return "", err
	}
	if st.IsDir() {
		return "", i18n.Errorf("%s is a folder", file)
	}
	tipo := ""
	switch strings.ToLower(filepath.Ext(file)) {
	case ".conf":
		tipo = "wireguard"
	case ".ovpn":
		tipo = "openvpn"
	default:
		return "", i18n.Errorf("unknown format: .conf (WireGuard) or .ovpn (OpenVPN)")
	}
	out, err := Esegui("connection", "import", "type", tipo, "file", file)
	if err != nil {
		if tipo == "openvpn" && strings.Contains(strings.ToLower(err.Error()), "plugin") {
			return "", i18n.Errorf("the NetworkManager OpenVPN plugin is missing (networkmanager-openvpn / NetworkManager-openvpn)")
		}
		return "", err
	}
	// «Connection 'nome' (UUID) successfully added.»
	if i, j := strings.IndexByte(out, '\''), strings.LastIndexByte(out, '\''); i >= 0 && j > i {
		return out[i+1 : j], nil
	}
	return strings.TrimSpace(out), nil
}
