// Package bt: il Bluetooth di Core:WM su BlueZ (D-Bus): adattatore,
// dispositivi abbinati e nelle vicinanze, ricerca, abbinamento, connessione.
// Le domande dell'abbinamento (codici, conferme) le fa l'agente: agente.go.
//
// Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
package bt

import (
	"context"
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"time"

	"github.com/godbus/dbus/v5"

	"corewm/internal/i18n"
)

const (
	iAdattatore  = "org.bluez.Adapter1"
	iDispositivo = "org.bluez.Device1"
	iBatteria    = "org.bluez.Battery1"
	iProprieta   = "org.freedesktop.DBus.Properties"
)

var macRe = regexp.MustCompile(`^[0-9A-Fa-f]{2}(:[0-9A-Fa-f]{2}){5}$`)

// MACValido: un indirizzo Bluetooth.
func MACValido(m string) error {
	if !macRe.MatchString(m) {
		return i18n.Errorf("invalid Bluetooth address: %q", m)
	}
	return nil
}

// --- BlueZ non c'è -------------------------------------------------------------------

// Perché BlueZ non risponde
const (
	MancaBluez    = "missing"  // non installato
	ServizioFermo = "inactive" // installato, bluetooth.service non attivo
	NonRisponde   = "error"
)

// ErrBluez: BlueZ non risponde, e perché.
type ErrBluez struct{ Motivo string }

func (e *ErrBluez) Error() string {
	switch e.Motivo {
	case MancaBluez:
		return i18n.Sprintf("BlueZ is not installed (package bluez)")
	case ServizioFermo:
		return i18n.Sprintf("the Bluetooth service is not running")
	}
	return i18n.Sprintf("the Bluetooth service does not answer")
}

// radice dei file di sistema (nei test un'altra)
var radice = "/"

// Installato: c'è l'unità di BlueZ.
func Installato() bool {
	for _, d := range []string{"usr/lib/systemd/system", "lib/systemd/system", "etc/systemd/system"} {
		if _, err := os.Stat(filepath.Join(radice, d, "bluetooth.service")); err == nil {
			return true
		}
	}
	return false
}

// erroreBus: il servizio che non c'è diventa un *ErrBluez
func erroreBus(err error) error {
	var e dbus.Error
	if errors.As(err, &e) {
		switch e.Name {
		case "org.freedesktop.DBus.Error.ServiceUnknown", "org.freedesktop.DBus.Error.NameHasNoOwner":
			if Installato() {
				return &ErrBluez{ServizioFermo}
			}
			return &ErrBluez{MancaBluez}
		}
	}
	if errors.Is(err, context.DeadlineExceeded) {
		return &ErrBluez{NonRisponde}
	}
	return traduci(err)
}

// traduci: gli errori più comuni di BlueZ in parole
func traduci(err error) error {
	var e dbus.Error
	if !errors.As(err, &e) {
		return err
	}
	testo := ""
	if len(e.Body) > 0 {
		testo, _ = e.Body[0].(string)
	}
	ha := func(l ...string) bool {
		for _, s := range l {
			if strings.Contains(e.Name, s) || strings.Contains(testo, s) {
				return true
			}
		}
		return false
	}
	switch {
	case ha("AuthenticationCanceled"):
		return i18n.Errorf("pairing cancelled")
	case ha("AuthenticationTimeout"):
		return i18n.Errorf("no confirmation in time: pair again and confirm on both sides")
	case ha("AuthenticationFailed", "AuthenticationRejected"):
		return i18n.Errorf("the device refused the pairing: put it in pairing mode and try again")
	case ha("key-missing", "br-connection-key-missing"):
		return i18n.Errorf("the device no longer knows this computer: remove the pairing on both sides and pair again")
	case ha("ConnectionAttemptFailed", "Page Timeout", "page-timeout", "connection-timeout", "Host is down", "host-down"):
		return i18n.Errorf("the device does not answer: is it on and nearby?")
	case ha("AlreadyExists"):
		return i18n.Errorf("the device is already paired")
	// il testo fino a BlueZ 5.8x, il nome org.bluez.Error.BREDR.ProfileUnavailable dopo
	case ha("profile-unavailable", "ProfileUnavailable"):
		return i18n.Errorf("no supported profile: for audio devices PipeWire's Bluetooth support is needed")
	case ha("NotReady", "adapter-not-powered"):
		return i18n.Errorf("the Bluetooth adapter is off")
	case ha("connection-refused", "aborted-by-remote", "abort-by-remote"):
		return i18n.Errorf("the device refused the connection")
	case ha("InProgress", "Error.Busy", "connection-busy"):
		return i18n.Errorf("another Bluetooth operation is in progress: try again shortly")
	case ha("Blocked") || ha("rfkill"):
		return i18n.Errorf("the Bluetooth radio is blocked (airplane mode)")
	case testo != "":
		return errors.New(testo)
	}
	return errors.New(e.Name)
}

// --- il bus --------------------------------------------------------------------------

type interfacce = map[string]map[string]dbus.Variant
type oggetti map[dbus.ObjectPath]interfacce

type bus struct{ c *dbus.Conn }

func apri() (*bus, error) {
	c, err := dbus.ConnectSystemBus()
	if err != nil {
		// senza il bus di sistema non c'è neanche BlueZ
		return nil, &ErrBluez{NonRisponde}
	}
	return &bus{c}, nil
}

func (b *bus) chiudi() { b.c.Close() }

func (b *bus) chiama(p dbus.ObjectPath, metodo string, entro time.Duration, args ...any) *dbus.Call {
	ctx, fine := context.WithTimeout(context.Background(), entro)
	defer fine()
	return b.c.Object(bluez, p).CallWithContext(ctx, metodo, dbus.FlagNoAutoStart, args...)
}

func (b *bus) oggetti() (oggetti, error) {
	var o oggetti
	if err := b.chiama("/", "org.freedesktop.DBus.ObjectManager.GetManagedObjects", 5*time.Second).Store(&o); err != nil {
		return nil, erroreBus(err)
	}
	return o, nil
}

func (b *bus) imposta(p dbus.ObjectPath, i, nome string, v any) error {
	var err error
	for range 10 {
		err = b.chiama(p, iProprieta+".Set", 15*time.Second, i, nome, dbus.MakeVariant(v)).Err
		// BlueZ sta già cambiando quella proprietà: per esempio Pairable,
		// che accende da sé quando si presenta un agente
		if err == nil || !nomeErrore(err, "org.bluez.Error.Busy") {
			return err
		}
		time.Sleep(200 * time.Millisecond)
	}
	return err
}

func nomeErrore(err error, nome string) bool {
	var e dbus.Error
	return errors.As(err, &e) && e.Name == nome
}

// giaConnesso: Connect su chi lo è già (nome dell'errore, o il suo testo)
func giaConnesso(err error) bool {
	return err != nil && (strings.Contains(err.Error(), "already-connected") || nomeErrore(err, "org.bluez.Error.AlreadyConnected"))
}

func testo(m map[string]dbus.Variant, k string) string { v, _ := m[k].Value().(string); return v }
func vero(m map[string]dbus.Variant, k string) bool    { v, _ := m[k].Value().(bool); return v }

// adattatore: quello acceso, altrimenti il primo ("" senza)
func (o oggetti) adattatore() dbus.ObjectPath {
	var l []string
	for p, i := range o {
		if i[iAdattatore] != nil {
			l = append(l, string(p))
		}
	}
	sort.Strings(l)
	for _, p := range l {
		if vero(o[dbus.ObjectPath(p)][iAdattatore], "Powered") {
			return dbus.ObjectPath(p)
		}
	}
	if len(l) == 0 {
		return ""
	}
	return dbus.ObjectPath(l[0])
}

// dispositivo con quell'indirizzo: abbinato su un adattatore qualsiasi, o
// visto da quello in uso
func (o oggetti) dispositivo(mac string) dbus.ObjectPath {
	ad, trovato := o.adattatore(), dbus.ObjectPath("")
	for p, i := range o {
		d := i[iDispositivo]
		if d == nil || !strings.EqualFold(testo(d, "Address"), mac) {
			continue
		}
		if vero(d, "Paired") {
			return p
		}
		if strings.HasPrefix(string(p), string(ad)+"/") {
			trovato = p
		}
	}
	return trovato
}

// --- adattatore ------------------------------------------------------------------

type Adattatore struct {
	Presente  bool   `json:"present"`
	MAC       string `json:"address,omitempty"`
	Nome      string `json:"name,omitempty"`
	Acceso    bool   `json:"powered"`
	Visibile  bool   `json:"discoverable"`
	InRicerca bool   `json:"discovering"`
	Bloccato  bool   `json:"blocked,omitempty"` // rfkill: si sblocca con «acceso»
	// senza adattatore, il motivo se si capisce: kernel | firmware
	Motivo    string `json:"reason,omitempty"`
	Dettaglio string `json:"detail,omitempty"`
}

// Stato: l'adattatore e i dispositivi che BlueZ conosce (abbinati e visti
// nella ricerca), in una domanda sola.
func Stato() (*Adattatore, []Dispositivo, error) {
	b, err := apri()
	if err != nil {
		return nil, nil, err
	}
	defer b.chiudi()
	o, err := b.oggetti()
	if err != nil {
		return nil, nil, err
	}
	p := o.adattatore()
	if p == "" {
		a := &Adattatore{}
		a.Motivo, a.Dettaglio = perche()
		return a, []Dispositivo{}, nil
	}
	m := o[p][iAdattatore]
	a := &Adattatore{Presente: true, MAC: testo(m, "Address"), Nome: testo(m, "Alias"), Acceso: vero(m, "Powered"),
		Visibile: vero(m, "Discoverable"), InRicerca: vero(m, "Discovering"), Bloccato: strings.Contains(testo(m, "PowerState"), "blocked")}
	return a, dispositiviDi(o, p), nil
}

// perche: BlueZ è attivo ma il kernel non gli dà adattatori
func perche() (motivo, dettaglio string) {
	if b, err := os.ReadFile(filepath.Join(radice, "proc/sys/kernel/osrelease")); err == nil {
		v := strings.TrimSpace(string(b))
		_, e1 := os.Stat(filepath.Join(radice, "usr/lib/modules", v))
		_, e2 := os.Stat(filepath.Join(radice, "lib/modules", v))
		if v != "" && os.IsNotExist(e1) && os.IsNotExist(e2) {
			// aggiornato senza riavviare: i moduli del kernel in uso non ci sono più
			return "kernel", v
		}
	}
	ctx, fine := context.WithTimeout(context.Background(), 3*time.Second)
	defer fine()
	out, _ := exec.CommandContext(ctx, "journalctl", "-k", "-b", "-o", "cat", "--no-pager", "-q", "-g", "^Bluetooth: hci").Output()
	if r := rigaFirmware(string(out)); r != "" {
		return "firmware", r
	}
	return "", ""
}

var firmwareRe = regexp.MustCompile(`(?i)(failed to load|direct firmware load|firmware file .*not found|no firmware|failed to request).*`)

// rigaFirmware: l'ultima lamentela del kernel per un firmware mancante
func rigaFirmware(s string) string {
	r := ""
	for _, l := range strings.Split(s, "\n") {
		if strings.Contains(strings.ToLower(l), "firmware") || strings.Contains(l, "patch") {
			if firmwareRe.MatchString(l) {
				r = strings.TrimSpace(l)
			}
		}
	}
	return r
}

// conAdattatore apre il bus e trova l'adattatore
func conAdattatore(f func(b *bus, o oggetti, ad dbus.ObjectPath) error) error {
	b, err := apri()
	if err != nil {
		return err
	}
	defer b.chiudi()
	o, err := b.oggetti()
	if err != nil {
		return err
	}
	ad := o.adattatore()
	if ad == "" {
		return i18n.Errorf("no Bluetooth adapter")
	}
	return f(b, o, ad)
}

// Accendi accende o spegne l'adattatore.
func Accendi(si bool) error {
	return conAdattatore(func(b *bus, _ oggetti, ad dbus.ObjectPath) error {
		var err error
		// appena sbloccata la radio l'adattatore può metterci un momento
		for range 5 {
			if err = b.imposta(ad, iAdattatore, "Powered", si); err == nil {
				return nil
			}
			time.Sleep(400 * time.Millisecond)
		}
		return traduci(err)
	})
}

// Visibile per n secondi agli altri dispositivi, che possono chiedere
// l'abbinamento (lo conferma l'utente); no: subito invisibile.
func Visibile(si bool, secondi int) error {
	return conAdattatore(func(b *bus, _ oggetti, ad dbus.ObjectPath) error {
		if si {
			if secondi < 30 || secondi > 600 {
				secondi = 180
			}
			for _, k := range []string{"DiscoverableTimeout", "PairableTimeout"} {
				if err := b.imposta(ad, iAdattatore, k, uint32(secondi)); err != nil {
					return traduci(err)
				}
			}
		}
		for _, k := range []string{"Pairable", "Discoverable"} {
			if err := b.imposta(ad, iAdattatore, k, si); err != nil {
				return traduci(err)
			}
		}
		return nil
	})
}

// --- dispositivi ---------------------------------------------------------------------

type Dispositivo struct {
	MAC      string `json:"address"`
	Nome     string `json:"name"`
	Icona    string `json:"icon"` // audio-headset, input-mouse, phone…
	Abbinato bool   `json:"paired"`
	Fidato   bool   `json:"trusted"`
	Connesso bool   `json:"connected"`
	Batteria int    `json:"battery"` // -1: non nota
	Audio    bool   `json:"audio"`   // cuffie, altoparlanti
	SoloMAC  bool   `json:"unnamed"` // senza nome (solo l'indirizzo): di solito non interessa
}

// senzaNome: BlueZ dà come nome l'indirizzo con i trattini
func senzaNome(mac, nome string) bool {
	return nome == "" || strings.EqualFold(strings.ReplaceAll(nome, "-", ":"), mac)
}

func descrivi(i interfacce) Dispositivo {
	m := i[iDispositivo]
	d := Dispositivo{MAC: strings.ToUpper(testo(m, "Address")), Nome: testo(m, "Alias"), Icona: testo(m, "Icon"), Batteria: -1,
		Abbinato: vero(m, "Paired"), Fidato: vero(m, "Trusted"), Connesso: vero(m, "Connected")}
	if d.SoloMAC = senzaNome(d.MAC, d.Nome); d.SoloMAC {
		d.Nome = d.MAC
	}
	if d.Icona == "" {
		// la classe c'è anche quando BlueZ non ne ricava un'icona
		if cl, _ := m["Class"].Value().(uint32); cl>>8&0x1F == 2 {
			d.Icona = "phone"
		}
	}
	if v, ok := i[iBatteria]["Percentage"].Value().(byte); ok {
		d.Batteria = int(v)
	}
	d.Audio = strings.HasPrefix(d.Icona, "audio-")
	if uu, _ := m["UUIDs"].Value().([]string); d.Icona != "phone" && d.Icona != "computer" {
		for _, u := range uu {
			d.Audio = d.Audio || strings.HasPrefix(strings.ToLower(u), "0000110b-")
		}
	}
	return d
}

func dispositiviDi(o oggetti, ad dbus.ObjectPath) []Dispositivo {
	l := []Dispositivo{}
	for p, i := range o {
		if i[iDispositivo] == nil || !strings.HasPrefix(string(p), string(ad)+"/") || MACValido(testo(i[iDispositivo], "Address")) != nil {
			continue
		}
		l = append(l, descrivi(i))
	}
	sort.Slice(l, func(i, j int) bool {
		a, b := l[i], l[j]
		if a.Connesso != b.Connesso {
			return a.Connesso
		}
		if a.Abbinato != b.Abbinato {
			return a.Abbinato
		}
		if a.SoloMAC != b.SoloMAC {
			return !a.SoloMAC
		}
		if x, y := strings.ToLower(a.Nome), strings.ToLower(b.Nome); x != y {
			return x < y
		}
		return a.MAC < b.MAC
	})
	return l
}

// Cerca: ricerca dei dispositivi vicini per qualche secondo. BlueZ dimentica
// presto quelli non abbinati: per abbinarli dopo, Abbina li ricerca.
func Cerca(secondi int) error {
	if secondi < 3 || secondi > 60 {
		secondi = 10
	}
	return conAdattatore(func(b *bus, _ oggetti, ad dbus.ObjectPath) error {
		if err := b.chiama(ad, iAdattatore+".StartDiscovery", 15*time.Second).Err; err != nil && !nomeErrore(err, "org.bluez.Error.InProgress") {
			return traduci(err)
		}
		time.Sleep(time.Duration(secondi) * time.Second)
		_ = b.chiama(ad, iAdattatore+".StopDiscovery", 5*time.Second).Err
		return nil
	})
}

// quanto si cerca un dispositivo che BlueZ ha già dimenticato, e quanto si
// aspettano le conferme dell'abbinamento
var (
	attesaRicerca     = 25 * time.Second
	attesaAbbinamento = 90 * time.Second
)

// Abbina: abbinamento, fiducia (si ricollega da solo) e connessione. Le
// domande vanno all'agente di chiede (per il terminale), o con nil a quello
// di default: la shell di Core:WM. Se l'abbinamento riesce e la connessione
// no, avviso dice perché: non è un abbinamento fallito.
func Abbina(mac string, chiede Chiede) (avviso string, err error) {
	if err := MACValido(mac); err != nil {
		return "", err
	}
	err = conAdattatore(func(b *bus, o oggetti, ad dbus.ObjectPath) error {
		if !vero(o[ad][iAdattatore], "Powered") {
			return i18n.Errorf("the Bluetooth adapter is off")
		}
		p := o.dispositivo(mac)
		if p == "" {
			var err error
			if p, o, err = b.ritrova(ad, mac); err != nil {
				return err
			}
		}
		if chiede != nil {
			a := nuovoAgente(b, chiede)
			if err := a.registra(false); err != nil {
				return traduci(err)
			}
		}
		if !vero(o[p][iDispositivo], "Paired") {
			// Pairable (per il kernel "bondable") regola le richieste in
			// arrivo, ma senza le chiavi possono non essere conservate
			if !vero(o[ad][iAdattatore], "Pairable") {
				if err := b.imposta(ad, iAdattatore, "Pairable", true); err != nil {
					return traduci(err)
				}
				defer func() { _ = b.imposta(ad, iAdattatore, "Pairable", false) }()
			}
			// la nostra ricerca (ritrova) rallenta la connessione; quella di
			// un altro programma può fermarla solo lui
			_ = b.chiama(ad, iAdattatore+".StopDiscovery", 5*time.Second).Err
			if err := b.chiama(p, iDispositivo+".Pair", attesaAbbinamento).Err; err != nil && !nomeErrore(err, "org.bluez.Error.AlreadyExists") {
				if errors.Is(err, context.DeadlineExceeded) {
					_ = b.chiama(p, iDispositivo+".CancelPairing", 5*time.Second).Err
					return i18n.Errorf("no confirmation in time: pair again and confirm on both sides")
				}
				return traduci(err)
			}
		}
		if err := b.imposta(p, iDispositivo, "Trusted", true); err != nil {
			return traduci(err)
		}
		// "Bonded" (da BlueZ 5.66): le chiavi sono state conservate
		if x, err := b.oggetti(); err == nil {
			if v, c := x[p][iDispositivo]["Bonded"]; c && v.Value() == false {
				avviso = i18n.Sprintf("paired only until it disconnects: remove it and pair again")
				return nil
			}
		}
		// un telefono non ha bisogno di restare connesso: ai suoi file ci si
		// collega quando si aprono
		tel := descrivi(o[p]).Icona == "phone"
		var e error
		for i := range 2 {
			// subito dopo l'abbinamento a volte il dispositivo sta ancora
			// negoziando: un secondo tentativo
			if i > 0 {
				time.Sleep(2 * time.Second)
			}
			if e = b.chiama(p, iDispositivo+".Connect", 25*time.Second).Err; e == nil || tel || giaConnesso(e) {
				return nil
			}
		}
		avviso = i18n.Sprintf("paired, but not connected: %s", i18n.Msg(traduci(e).Error()))
		return nil
	})
	return avviso, err
}

// ritrova un dispositivo che BlueZ ha dimenticato (dopo una trentina di
// secondi senza vederlo): lo cerca finché ricompare
func (b *bus) ritrova(ad dbus.ObjectPath, mac string) (dbus.ObjectPath, oggetti, error) {
	if err := b.chiama(ad, iAdattatore+".StartDiscovery", 15*time.Second).Err; err != nil && !nomeErrore(err, "org.bluez.Error.InProgress") {
		return "", nil, traduci(err)
	}
	for fine := time.Now().Add(attesaRicerca); time.Now().Before(fine); time.Sleep(500 * time.Millisecond) {
		o, err := b.oggetti()
		if err != nil {
			return "", nil, err
		}
		if p := o.dispositivo(mac); p != "" {
			return p, o, nil
		}
	}
	_ = b.chiama(ad, iAdattatore+".StopDiscovery", 5*time.Second).Err
	return "", nil, i18n.Errorf("the device is no longer in sight: put it in pairing mode (on a phone, keep its Bluetooth settings open) and try again")
}

func conDispositivo(mac string, f func(b *bus, ad, p dbus.ObjectPath) error) error {
	if err := MACValido(mac); err != nil {
		return err
	}
	return conAdattatore(func(b *bus, o oggetti, ad dbus.ObjectPath) error {
		p := o.dispositivo(mac)
		if p == "" {
			return i18n.Errorf("unknown Bluetooth device: %s", mac)
		}
		return f(b, ad, p)
	})
}

// Collega connette o disconnette un dispositivo abbinato.
func Collega(mac string, si bool) error {
	return conDispositivo(mac, func(b *bus, _, p dbus.ObjectPath) error {
		if !si {
			return traduci(b.chiama(p, iDispositivo+".Disconnect", 10*time.Second).Err)
		}
		err := b.chiama(p, iDispositivo+".Connect", 25*time.Second).Err
		if errors.Is(err, context.DeadlineExceeded) {
			return i18n.Errorf("the device does not answer: is it on and nearby?")
		}
		if giaConnesso(err) {
			return nil
		}
		return traduci(err)
	})
}

// Rimuovi: dimentica un dispositivo (abbinamento compreso).
func Rimuovi(mac string) error {
	return conDispositivo(mac, func(b *bus, _, p dbus.ObjectPath) error {
		// l'adattatore del dispositivo, che può non essere quello in uso
		ad := p[:strings.LastIndexByte(string(p), '/')]
		return traduci(b.chiama(ad, iAdattatore+".RemoveDevice", 10*time.Second, p).Err)
	})
}

// Fida: il dispositivo si ricollega da solo (trust) o no.
func Fida(mac string, si bool) error {
	return conDispositivo(mac, func(b *bus, _, p dbus.ObjectPath) error {
		return traduci(b.imposta(p, iDispositivo, "Trusted", si))
	})
}

// NomeAudio: il pezzo che PipeWire e PulseAudio mettono nel nome del
// dispositivo audio Bluetooth (bluez_output.AA_BB_CC_DD_EE_FF.1)
func NomeAudio(mac string) string { return strings.ReplaceAll(strings.ToUpper(mac), ":", "_") }
