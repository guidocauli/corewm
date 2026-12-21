// Package hosts: inventario degli host di Core:WM.
//
// Le informazioni arrivano da due file nella cartella di configurazione:
//   - hosts.toml        scritto a mano (regole per nome e voci per host)
//   - hosts.local.toml  scritto da Core:WM con le opzioni contestuali delle
//     tessere; vince su hosts.toml e lascia intatti i commenti
//     del file principale.
//
// Core:WM — Guido Cauli <guido.cauli@gmail.com>
// Licenza GPL-3.0
package hosts

import (
	"errors"
	"fmt"
	"io/fs"
	"net/url"
	"os"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"

	"corewm/internal/compat"
	"corewm/internal/i18n"

	"github.com/BurntSushi/toml"
)

// Campi è l'insieme dei valori che una regola o una voce possono impostare.
// I puntatori distinguono "non impostato" da "vuoto".
type Fields struct {
	Address     *string `toml:"address,omitempty"`
	User        *string `toml:"user,omitempty"`
	Port        *int    `toml:"port,omitempty"`
	Environment *string `toml:"environment,omitempty"`
	Kind        *string `toml:"type,omitempty"`
	Purpose     *string `toml:"purpose,omitempty"`
	Color       *string `toml:"color,omitempty"`
	Group       *string `toml:"group,omitempty"`
	Notes       *string `toml:"notes,omitempty"`
	Maintenance *bool   `toml:"maintenance,omitempty"`
	// Chiave: file della chiave privata SSH (~/.ssh/id_ed25519); Salto: host
	// di passaggio (ProxyJump), "-" per nessuno anche se c'è quello di serie.
	Key  *string `toml:"key,omitempty"`
	Jump *string `toml:"jump,omitempty"`
	// Protocollo: ssh (di serie), sftp, ftp, http, https. Gli host web si
	// aprono col browser predefinito, ftp e sftp col file manager.
	Protocol *string `toml:"protocol,omitempty"`
}

// Regola applica dei campi a tutti gli host il cui nome corrisponde a Match
// (sintassi glob: * ? [abc]).
type Rule struct {
	Match string `toml:"match"`
	Fields
}

// File è la forma di hosts.toml e hosts.local.toml.
type File struct {
	Rules []Rule             `toml:"rule,omitempty"`
	Host  map[string]*Fields `toml:"host,omitempty"`
	// Environments: [environment.NOME] (ambienti.go)
	Environments map[string]*EnvFields `toml:"environment,omitempty"`
}

// Host è un host risolto, pronto per la shell.
type Host struct {
	Name        string `json:"name"`
	Address     string `json:"address"`
	User        string `json:"user"`
	Port        int    `json:"port"`
	Environment string `json:"environment"`
	Kind        string `json:"type"`
	Purpose     string `json:"purpose"`
	Color       string `json:"color"`
	Group       string `json:"group"`
	Notes       string `json:"notes"`
	Maintenance bool   `json:"maintenance"`
	Key         string `json:"key"`
	Jump        string `json:"jump"`
	// Protocollo effettivo (ssh se non indicato né dedotto dall'indirizzo) e
	// URL da aprire per gli host non ssh ("" per ssh).
	Protocol string `json:"protocol"`
	URL      string `json:"url"`
	// Stato è l'ambiente effettivo per il colore: "manutenzione" se il flag
	// è acceso, altrimenti Ambiente.
	State string `json:"state"`
	// Dall'ambiente (ambienti.go): colore ("" = tema), etichetta, conferma
	// prima di connettersi, evidenziazione delle barre del titolo.
	EnvColor     string `json:"env_color"`
	EnvLabel     string `json:"env_label"`
	EnvConfirm   bool   `json:"env_confirm"`
	EnvHighlight bool   `json:"env_highlight"`
	// Noto è vero se l'host compare esplicitamente in uno dei file.
	Known bool `json:"known"`
	// Origine: "principale" (hosts.toml), "locale" (solo hosts.local.toml),
	// "entrambi", oppure "" se l'host non è elencato.
	Origin string `json:"origin"`
}

// Inventario tiene insieme i due file.
type Inventory struct {
	Main  File
	Local File
	dir   string
}

// Carica legge hosts.toml e hosts.local.toml da dir. I file mancanti sono vuoti.
func Load(dir string) (*Inventory, error) {
	inv := &Inventory{dir: dir}
	if err := read(filepath.Join(dir, "hosts.toml"), &inv.Main); err != nil {
		return nil, err
	}
	if err := read(filepath.Join(dir, "hosts.local.toml"), &inv.Local); err != nil {
		return nil, err
	}
	return inv, nil
}

func read(path string, f *File) error {
	_, err := compat.DecodeFile(path, Schema, f)
	if err != nil && !errors.Is(err, fs.ErrNotExist) {
		return fmt.Errorf("%s: %w", path, err)
	}
	if f.Host == nil {
		f.Host = map[string]*Fields{}
	}
	return nil
}

// applica copia sui campi di dst quelli impostati in src.
func apply(dst *Host, src *Fields) {
	if src == nil {
		return
	}
	if src.Address != nil {
		dst.Address = *src.Address
	}
	if src.User != nil {
		dst.User = *src.User
	}
	if src.Port != nil {
		dst.Port = *src.Port
	}
	if src.Environment != nil {
		dst.Environment = *src.Environment
	}
	if src.Kind != nil {
		dst.Kind = *src.Kind
	}
	if src.Purpose != nil {
		dst.Purpose = *src.Purpose
	}
	if src.Color != nil {
		dst.Color = *src.Color
	}
	if src.Group != nil {
		dst.Group = *src.Group
	}
	if src.Notes != nil {
		dst.Notes = *src.Notes
	}
	if src.Maintenance != nil {
		dst.Maintenance = *src.Maintenance
	}
	if src.Key != nil {
		dst.Key = *src.Key
	}
	if src.Jump != nil {
		dst.Jump = *src.Jump
	}
	if src.Protocol != nil {
		dst.Protocol = *src.Protocol
	}
}

// Protocolli accettati nel campo protocollo.
var Protocols = []string{"ssh", "sftp", "ftp", "http", "https"}

func validProtocol(p string) bool {
	for _, x := range Protocols {
		if x == p {
			return true
		}
	}
	return false
}

// PortaDi è la porta di serie di un protocollo.
func PortOf(protocol string) int {
	switch protocol {
	case "ftp":
		return 21
	case "http":
		return 80
	case "https":
		return 443
	}
	return 22
}

// completa deduce protocollo e URL. Un indirizzo con lo schema
// ("https://wiki.lan/pagina") dà il protocollo e si apre così com'è.
func complete(h *Host) {
	h.Protocol = strings.ToLower(strings.TrimSpace(h.Protocol))
	// solo gli schemi gestiti: "rdp://…" resta un indirizzo qualsiasi
	if u, err := url.Parse(h.Address); err == nil && u.Host != "" && validProtocol(strings.ToLower(u.Scheme)) {
		h.Protocol = strings.ToLower(u.Scheme)
		h.URL = h.Address
		return
	}
	if !validProtocol(h.Protocol) {
		h.Protocol = "ssh"
	}
	if h.Protocol == "ssh" {
		return
	}
	dest := h.Address
	if dest == "" {
		dest = h.Name
	}
	// IPv6 tra parentesi; "nome:porta" scritto nell'indirizzo resta com'è
	if strings.Count(dest, ":") > 1 && !strings.HasPrefix(dest, "[") {
		dest = "[" + dest + "]"
	}
	if h.Port != 0 && h.Port != PortOf(h.Protocol) {
		dest += ":" + strconv.Itoa(h.Port)
	}
	if h.User != "" && (h.Protocol == "ftp" || h.Protocol == "sftp") {
		dest = url.PathEscape(h.User) + "@" + dest
	}
	h.URL = h.Protocol + "://" + dest + "/"
}

// Destinazione: nome di rete e porta da controllare (porta 0 = quella di
// serie di ssh, decisa da chi chiama).
func (h Host) Destination() (string, int) {
	dest := h.Address
	if dest == "" {
		dest = h.Name
	}
	port := h.Port
	if u, err := url.Parse(h.Address); err == nil && u.Host != "" && validProtocol(strings.ToLower(u.Scheme)) {
		dest = u.Hostname()
		if p, err := strconv.Atoi(u.Port()); err == nil {
			port = p
		}
	}
	// ssh e sftp: porta 0 = quella di serie di SSH (Impostazioni → SSH)
	if port == 0 && h.Protocol != "" && h.Protocol != "ssh" && h.Protocol != "sftp" {
		port = PortOf(h.Protocol)
	}
	return dest, port
}

// corrisponde confronta il nome con un glob; senza distinzione maiuscole.
// Un nome completo (ldap01.elixirservices.lan) corrisponde anche se il glob
// descrive solo il nome breve.
func matches(glob, name string) bool {
	glob = strings.ToLower(glob)
	name = strings.ToLower(name)
	if ok, _ := filepath.Match(glob, name); ok {
		return true
	}
	if i := strings.IndexByte(name, '.'); i > 0 {
		ok, _ := filepath.Match(glob, name[:i])
		return ok
	}
	return false
}

// voce cerca una voce esplicita per nome, anche per nome breve.
func entry(m map[string]*Fields, name string) *Fields {
	if c, ok := m[name]; ok {
		return c
	}
	l := strings.ToLower(name)
	for k, c := range m {
		if strings.ToLower(k) == l {
			return c
		}
	}
	if i := strings.IndexByte(name, '.'); i > 0 {
		return entry(m, name[:i])
	}
	return nil
}

// Risolvi calcola i valori di un host qualsiasi, anche non elencato:
// regole del file principale, poi regole locali, poi voce principale, poi voce
// locale. L'ultima che imposta un campo vince.
func (inv *Inventory) Resolve(name string) Host {
	h := Host{Name: name, Address: name}
	for i := range inv.Main.Rules {
		if matches(inv.Main.Rules[i].Match, name) {
			apply(&h, &inv.Main.Rules[i].Fields)
		}
	}
	for i := range inv.Local.Rules {
		if matches(inv.Local.Rules[i].Match, name) {
			apply(&h, &inv.Local.Rules[i].Fields)
		}
	}
	if c := entry(inv.Main.Host, name); c != nil {
		apply(&h, c)
		h.Known = true
	}
	if c := entry(inv.Local.Host, name); c != nil {
		apply(&h, c)
		h.Known = true
	}
	inP := entry(inv.Main.Host, name) != nil
	inL := entry(inv.Local.Host, name) != nil
	switch {
	case inP && inL:
		h.Origin = "both"
	case inP:
		h.Origin = "primary"
	case inL:
		h.Origin = "local"
	}
	complete(&h)
	h.State = h.Environment
	if h.Maintenance {
		h.State = "maintenance"
	}
	if h.Environment != "" {
		e := inv.Env(h.Environment)
		h.EnvColor, h.EnvLabel, h.EnvConfirm, h.EnvHighlight = e.Color, e.Label, e.Confirm, e.Highlight
	}
	return h
}

// Elenco restituisce tutti gli host esplicitamente noti, risolti e ordinati
// per gruppo e poi per nome.
func (inv *Inventory) List() []Host {
	names := map[string]bool{}
	for k := range inv.Main.Host {
		names[k] = true
	}
	for k := range inv.Local.Host {
		if entry(inv.Main.Host, k) == nil {
			names[k] = true
		}
	}
	out := make([]Host, 0, len(names))
	for n := range names {
		out = append(out, inv.Resolve(n))
	}
	sort.Slice(out, func(i, j int) bool {
		if out[i].Group != out[j].Group {
			return out[i].Group < out[j].Group
		}
		return out[i].Name < out[j].Name
	})
	return out
}

// ErrPrincipale indica un host scritto in hosts.toml, che Core:WM non modifica.
var ErrMain = errors.New("primary")

// Elimina toglie un host aggiunto da Core:WM (hosts.local.toml). Gli host di
// hosts.toml vanno tolti a mano da quel file: si restituisce ErrPrincipale.
// Con soloLocale=true, per un host presente in entrambi i file, toglie solo
// le modifiche locali.
func (inv *Inventory) Delete(name string, localOnly bool) error {
	if entry(inv.Main.Host, name) != nil && !localOnly {
		return ErrMain
	}
	foundIt := false
	for k := range inv.Local.Host {
		if strings.EqualFold(k, name) {
			delete(inv.Local.Host, k)
			foundIt = true
		}
	}
	if !foundIt {
		return nil
	}
	return inv.SaveLocal()
}

// CampiValidi sono le chiavi accettate da Imposta.
var ValidFields = []string{"address", "user", "port", "environment", "type", "purpose", "color", "group", "notes", "maintenance", "key", "jump", "protocol"}

// Imposta modifica un campo dell'host nel file locale e lo salva.
// valore vuoto = rimuove l'impostazione locale per quel campo.
func (inv *Inventory) Set(name, field, value string) error {
	c := inv.Local.Host[name]
	if c == nil {
		c = &Fields{}
		inv.Local.Host[name] = c
	}
	var s *string
	if value != "" {
		v := value
		s = &v
	}
	switch field {
	case "address":
		c.Address = s
	case "user":
		c.User = s
	case "environment":
		c.Environment = s
	case "type":
		c.Kind = s
	case "purpose":
		c.Purpose = s
	case "color":
		if value != "" && !validColor(value) {
			return i18n.E("hosts.invalid_color", value)
		}
		c.Color = s
	case "group":
		c.Group = s
	case "notes":
		c.Notes = s
	case "key", "jump":
		if strings.ContainsAny(value, " \n\"") {
			return i18n.Errorf("%s: a single value without spaces", field)
		}
		if field == "key" {
			c.Key = s
		} else {
			c.Jump = s
		}
	case "protocol":
		if value != "" {
			v := strings.ToLower(value)
			if !validProtocol(v) {
				return i18n.E("hosts.invalid_protocol", value, strings.Join(Protocols, ", "))
			}
			s = &v
		}
		c.Protocol = s
	case "port":
		if value == "" {
			c.Port = nil
			break
		}
		var p int
		if _, err := fmt.Sscanf(value, "%d", &p); err != nil || p < 1 || p > 65535 {
			return i18n.E("hosts.invalid_port", value)
		}
		c.Port = &p
	case "maintenance":
		switch strings.ToLower(value) {
		case "", "off", "false", "no", "0":
			if value == "" {
				c.Maintenance = nil
			} else {
				f := false
				c.Maintenance = &f
			}
		case "on", "true", "si", "sì", "1":
			t := true
			c.Maintenance = &t
		default:
			return i18n.E("hosts.maintenance_values")
		}
	default:
		return i18n.E("hosts.unknown_field", field, strings.Join(ValidFields, ", "))
	}
	if *c == (Fields{}) {
		delete(inv.Local.Host, name)
	}
	return inv.SaveLocal()
}

func validColor(s string) bool {
	if len(s) != 7 || s[0] != '#' {
		return false
	}
	for _, r := range s[1:] {
		if !strings.ContainsRune("0123456789abcdefABCDEF", r) {
			return false
		}
	}
	return true
}

// SalvaLocale riscrive hosts.local.toml in modo atomico.
func (inv *Inventory) SaveLocal() error {
	if err := os.MkdirAll(inv.dir, 0o755); err != nil {
		return err
	}
	path := filepath.Join(inv.dir, "hosts.local.toml")
	tmp, err := os.CreateTemp(inv.dir, ".hosts.local.*.toml")
	if err != nil {
		return err
	}
	defer os.Remove(tmp.Name())
	fmt.Fprintln(tmp, "# "+i18n.T("hosts.local_file_1"))
	fmt.Fprintln(tmp, "# "+i18n.T("hosts.local_file_2"))
	fmt.Fprintln(tmp)
	if err := toml.NewEncoder(tmp).Encode(inv.Local); err != nil {
		tmp.Close()
		return err
	}
	if err := tmp.Close(); err != nil {
		return err
	}
	return os.Rename(tmp.Name(), path)
}

var reHost = regexp.MustCompile(`[A-Za-z0-9._-]+@([A-Za-z0-9][A-Za-z0-9.-]*[A-Za-z0-9])`)

// DaTitolo estrae il nome dell'host da un titolo di finestra come
// "root@pve-01: ~" o "ssh guido@ldap01.elixirservices.lan". Vuoto se assente.
// corewm-ion usa la stessa regola (ambienti.rs).
func FromTitle(title string) string {
	m := reHost.FindStringSubmatch(title)
	if m == nil {
		return ""
	}
	return m[1]
}

// Schema: hosts.toml delle versioni precedenti (chiavi e ambienti in italiano).
var Schema = func() *compat.Schema {
	voce := &compat.Schema{Children: map[string]*compat.Schema{"environment": {Values: true}}}
	return &compat.Schema{Children: map[string]*compat.Schema{
		"host": {Free: true, Children: map[string]*compat.Schema{"*": voce}},
		"rule": voce,
		// i nomi degli ambienti restano come sono scritti
		"environment": {Free: true},
	}}
}()
