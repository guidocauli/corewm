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
	"corewm/internal/i18n"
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

	"github.com/BurntSushi/toml"
)

// Campi è l'insieme dei valori che una regola o una voce possono impostare.
// I puntatori distinguono "non impostato" da "vuoto".
type Campi struct {
	Indirizzo    *string `toml:"indirizzo,omitempty"`
	Utente       *string `toml:"utente,omitempty"`
	Porta        *int    `toml:"porta,omitempty"`
	Ambiente     *string `toml:"ambiente,omitempty"`
	Tipo         *string `toml:"tipo,omitempty"`
	Scopo        *string `toml:"scopo,omitempty"`
	Colore       *string `toml:"colore,omitempty"`
	Gruppo       *string `toml:"gruppo,omitempty"`
	Note         *string `toml:"note,omitempty"`
	Manutenzione *bool   `toml:"manutenzione,omitempty"`
	// Chiave: file della chiave privata SSH (~/.ssh/id_ed25519); Salto: host
	// di passaggio (ProxyJump), "-" per nessuno anche se c'è quello di serie.
	Chiave *string `toml:"chiave,omitempty"`
	Salto  *string `toml:"salto,omitempty"`
	// Protocollo: ssh (di serie), sftp, ftp, http, https. Gli host web si
	// aprono col browser predefinito, ftp e sftp col file manager.
	Protocollo *string `toml:"protocollo,omitempty"`
}

// Regola applica dei campi a tutti gli host il cui nome corrisponde a Match
// (sintassi glob: * ? [abc]).
type Regola struct {
	Match string `toml:"match"`
	Campi
}

// File è la forma di hosts.toml e hosts.local.toml.
type File struct {
	Regole []Regola          `toml:"rule,omitempty"`
	Host   map[string]*Campi `toml:"host,omitempty"`
}

// Host è un host risolto, pronto per la shell.
type Host struct {
	Nome         string `json:"nome"`
	Indirizzo    string `json:"indirizzo"`
	Utente       string `json:"utente"`
	Porta        int    `json:"porta"`
	Ambiente     string `json:"ambiente"`
	Tipo         string `json:"tipo"`
	Scopo        string `json:"scopo"`
	Colore       string `json:"colore"`
	Gruppo       string `json:"gruppo"`
	Note         string `json:"note"`
	Manutenzione bool   `json:"manutenzione"`
	Chiave       string `json:"chiave"`
	Salto        string `json:"salto"`
	// Protocollo effettivo (ssh se non indicato né dedotto dall'indirizzo) e
	// URL da aprire per gli host non ssh ("" per ssh).
	Protocollo string `json:"protocollo"`
	URL        string `json:"url"`
	// Stato è l'ambiente effettivo per il colore: "manutenzione" se il flag
	// è acceso, altrimenti Ambiente.
	Stato string `json:"stato"`
	// Noto è vero se l'host compare esplicitamente in uno dei file.
	Noto bool `json:"noto"`
	// Origine: "principale" (hosts.toml), "locale" (solo hosts.local.toml),
	// "entrambi", oppure "" se l'host non è elencato.
	Origine string `json:"origine"`
}

// Inventario tiene insieme i due file.
type Inventario struct {
	Principale File
	Locale     File
	dir        string
}

// Carica legge hosts.toml e hosts.local.toml da dir. I file mancanti sono vuoti.
func Carica(dir string) (*Inventario, error) {
	inv := &Inventario{dir: dir}
	if err := leggi(filepath.Join(dir, "hosts.toml"), &inv.Principale); err != nil {
		return nil, err
	}
	if err := leggi(filepath.Join(dir, "hosts.local.toml"), &inv.Locale); err != nil {
		return nil, err
	}
	return inv, nil
}

func leggi(path string, f *File) error {
	_, err := toml.DecodeFile(path, f)
	if err != nil && !errors.Is(err, fs.ErrNotExist) {
		return fmt.Errorf("%s: %w", path, err)
	}
	if f.Host == nil {
		f.Host = map[string]*Campi{}
	}
	return nil
}

// applica copia sui campi di dst quelli impostati in src.
func applica(dst *Host, src *Campi) {
	if src == nil {
		return
	}
	if src.Indirizzo != nil {
		dst.Indirizzo = *src.Indirizzo
	}
	if src.Utente != nil {
		dst.Utente = *src.Utente
	}
	if src.Porta != nil {
		dst.Porta = *src.Porta
	}
	if src.Ambiente != nil {
		dst.Ambiente = *src.Ambiente
	}
	if src.Tipo != nil {
		dst.Tipo = *src.Tipo
	}
	if src.Scopo != nil {
		dst.Scopo = *src.Scopo
	}
	if src.Colore != nil {
		dst.Colore = *src.Colore
	}
	if src.Gruppo != nil {
		dst.Gruppo = *src.Gruppo
	}
	if src.Note != nil {
		dst.Note = *src.Note
	}
	if src.Manutenzione != nil {
		dst.Manutenzione = *src.Manutenzione
	}
	if src.Chiave != nil {
		dst.Chiave = *src.Chiave
	}
	if src.Salto != nil {
		dst.Salto = *src.Salto
	}
	if src.Protocollo != nil {
		dst.Protocollo = *src.Protocollo
	}
}

// Protocolli accettati nel campo protocollo.
var Protocolli = []string{"ssh", "sftp", "ftp", "http", "https"}

func protocolloValido(p string) bool {
	for _, x := range Protocolli {
		if x == p {
			return true
		}
	}
	return false
}

// PortaDi è la porta di serie di un protocollo.
func PortaDi(protocollo string) int {
	switch protocollo {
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
func completa(h *Host) {
	h.Protocollo = strings.ToLower(strings.TrimSpace(h.Protocollo))
	// solo gli schemi gestiti: "rdp://…" resta un indirizzo qualsiasi
	if u, err := url.Parse(h.Indirizzo); err == nil && u.Host != "" && protocolloValido(strings.ToLower(u.Scheme)) {
		h.Protocollo = strings.ToLower(u.Scheme)
		h.URL = h.Indirizzo
		return
	}
	if !protocolloValido(h.Protocollo) {
		h.Protocollo = "ssh"
	}
	if h.Protocollo == "ssh" {
		return
	}
	dest := h.Indirizzo
	if dest == "" {
		dest = h.Nome
	}
	// IPv6 tra parentesi; "nome:porta" scritto nell'indirizzo resta com'è
	if strings.Count(dest, ":") > 1 && !strings.HasPrefix(dest, "[") {
		dest = "[" + dest + "]"
	}
	if h.Porta != 0 && h.Porta != PortaDi(h.Protocollo) {
		dest += ":" + strconv.Itoa(h.Porta)
	}
	if h.Utente != "" && (h.Protocollo == "ftp" || h.Protocollo == "sftp") {
		dest = url.PathEscape(h.Utente) + "@" + dest
	}
	h.URL = h.Protocollo + "://" + dest + "/"
}

// Destinazione: nome di rete e porta da controllare (porta 0 = quella di
// serie di ssh, decisa da chi chiama).
func (h Host) Destinazione() (string, int) {
	dest := h.Indirizzo
	if dest == "" {
		dest = h.Nome
	}
	porta := h.Porta
	if u, err := url.Parse(h.Indirizzo); err == nil && u.Host != "" && protocolloValido(strings.ToLower(u.Scheme)) {
		dest = u.Hostname()
		if p, err := strconv.Atoi(u.Port()); err == nil {
			porta = p
		}
	}
	// ssh e sftp: porta 0 = quella di serie di SSH (Impostazioni → SSH)
	if porta == 0 && h.Protocollo != "" && h.Protocollo != "ssh" && h.Protocollo != "sftp" {
		porta = PortaDi(h.Protocollo)
	}
	return dest, porta
}

// corrisponde confronta il nome con un glob; senza distinzione maiuscole.
// Un nome completo (ldap01.elixirservices.lan) corrisponde anche se il glob
// descrive solo il nome breve.
func corrisponde(glob, nome string) bool {
	glob = strings.ToLower(glob)
	nome = strings.ToLower(nome)
	if ok, _ := filepath.Match(glob, nome); ok {
		return true
	}
	if i := strings.IndexByte(nome, '.'); i > 0 {
		ok, _ := filepath.Match(glob, nome[:i])
		return ok
	}
	return false
}

// voce cerca una voce esplicita per nome, anche per nome breve.
func voce(m map[string]*Campi, nome string) *Campi {
	if c, ok := m[nome]; ok {
		return c
	}
	l := strings.ToLower(nome)
	for k, c := range m {
		if strings.ToLower(k) == l {
			return c
		}
	}
	if i := strings.IndexByte(nome, '.'); i > 0 {
		return voce(m, nome[:i])
	}
	return nil
}

// Risolvi calcola i valori di un host qualsiasi, anche non elencato:
// regole del file principale, poi regole locali, poi voce principale, poi voce
// locale. L'ultima che imposta un campo vince.
func (inv *Inventario) Risolvi(nome string) Host {
	h := Host{Nome: nome, Indirizzo: nome}
	for i := range inv.Principale.Regole {
		if corrisponde(inv.Principale.Regole[i].Match, nome) {
			applica(&h, &inv.Principale.Regole[i].Campi)
		}
	}
	for i := range inv.Locale.Regole {
		if corrisponde(inv.Locale.Regole[i].Match, nome) {
			applica(&h, &inv.Locale.Regole[i].Campi)
		}
	}
	if c := voce(inv.Principale.Host, nome); c != nil {
		applica(&h, c)
		h.Noto = true
	}
	if c := voce(inv.Locale.Host, nome); c != nil {
		applica(&h, c)
		h.Noto = true
	}
	inP := voce(inv.Principale.Host, nome) != nil
	inL := voce(inv.Locale.Host, nome) != nil
	switch {
	case inP && inL:
		h.Origine = "entrambi"
	case inP:
		h.Origine = "principale"
	case inL:
		h.Origine = "locale"
	}
	completa(&h)
	h.Stato = h.Ambiente
	if h.Manutenzione {
		h.Stato = "manutenzione"
	}
	return h
}

// Elenco restituisce tutti gli host esplicitamente noti, risolti e ordinati
// per gruppo e poi per nome.
func (inv *Inventario) Elenco() []Host {
	nomi := map[string]bool{}
	for k := range inv.Principale.Host {
		nomi[k] = true
	}
	for k := range inv.Locale.Host {
		if voce(inv.Principale.Host, k) == nil {
			nomi[k] = true
		}
	}
	out := make([]Host, 0, len(nomi))
	for n := range nomi {
		out = append(out, inv.Risolvi(n))
	}
	sort.Slice(out, func(i, j int) bool {
		if out[i].Gruppo != out[j].Gruppo {
			return out[i].Gruppo < out[j].Gruppo
		}
		return out[i].Nome < out[j].Nome
	})
	return out
}

// ErrPrincipale indica un host scritto in hosts.toml, che Core:WM non modifica.
var ErrPrincipale = errors.New("principale")

// Elimina toglie un host aggiunto da Core:WM (hosts.local.toml). Gli host di
// hosts.toml vanno tolti a mano da quel file: si restituisce ErrPrincipale.
// Con soloLocale=true, per un host presente in entrambi i file, toglie solo
// le modifiche locali.
func (inv *Inventario) Elimina(nome string, soloLocale bool) error {
	if voce(inv.Principale.Host, nome) != nil && !soloLocale {
		return ErrPrincipale
	}
	trovato := false
	for k := range inv.Locale.Host {
		if strings.EqualFold(k, nome) {
			delete(inv.Locale.Host, k)
			trovato = true
		}
	}
	if !trovato {
		return nil
	}
	return inv.SalvaLocale()
}

// CampiValidi sono le chiavi accettate da Imposta.
var CampiValidi = []string{"indirizzo", "utente", "porta", "ambiente", "tipo", "scopo", "colore", "gruppo", "note", "manutenzione", "chiave", "salto", "protocollo"}

// Imposta modifica un campo dell'host nel file locale e lo salva.
// valore vuoto = rimuove l'impostazione locale per quel campo.
func (inv *Inventario) Imposta(nome, campo, valore string) error {
	c := inv.Locale.Host[nome]
	if c == nil {
		c = &Campi{}
		inv.Locale.Host[nome] = c
	}
	var s *string
	if valore != "" {
		v := valore
		s = &v
	}
	switch campo {
	case "indirizzo":
		c.Indirizzo = s
	case "utente":
		c.Utente = s
	case "ambiente":
		c.Ambiente = s
	case "tipo":
		c.Tipo = s
	case "scopo":
		c.Scopo = s
	case "colore":
		if valore != "" && !coloreValido(valore) {
			return i18n.E("hosts.colore_non_valido", valore)
		}
		c.Colore = s
	case "gruppo":
		c.Gruppo = s
	case "note":
		c.Note = s
	case "chiave", "salto":
		if strings.ContainsAny(valore, " \n\"") {
			return fmt.Errorf("%s: un solo valore senza spazi", campo)
		}
		if campo == "chiave" {
			c.Chiave = s
		} else {
			c.Salto = s
		}
	case "protocollo":
		if valore != "" {
			v := strings.ToLower(valore)
			if !protocolloValido(v) {
				return i18n.E("hosts.protocollo_non_valido", valore, strings.Join(Protocolli, ", "))
			}
			s = &v
		}
		c.Protocollo = s
	case "porta":
		if valore == "" {
			c.Porta = nil
			break
		}
		var p int
		if _, err := fmt.Sscanf(valore, "%d", &p); err != nil || p < 1 || p > 65535 {
			return i18n.E("hosts.porta_non_valida", valore)
		}
		c.Porta = &p
	case "manutenzione":
		switch strings.ToLower(valore) {
		case "", "off", "false", "no", "0":
			if valore == "" {
				c.Manutenzione = nil
			} else {
				f := false
				c.Manutenzione = &f
			}
		case "on", "true", "si", "sì", "1":
			t := true
			c.Manutenzione = &t
		default:
			return i18n.E("hosts.manutenzione_valori")
		}
	default:
		return i18n.E("hosts.campo_sconosciuto", campo, strings.Join(CampiValidi, ", "))
	}
	if *c == (Campi{}) {
		delete(inv.Locale.Host, nome)
	}
	return inv.SalvaLocale()
}

func coloreValido(s string) bool {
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
func (inv *Inventario) SalvaLocale() error {
	if err := os.MkdirAll(inv.dir, 0o755); err != nil {
		return err
	}
	path := filepath.Join(inv.dir, "hosts.local.toml")
	tmp, err := os.CreateTemp(inv.dir, ".hosts.local.*.toml")
	if err != nil {
		return err
	}
	defer os.Remove(tmp.Name())
	fmt.Fprintln(tmp, "# "+i18n.T("hosts.file_locale_1"))
	fmt.Fprintln(tmp, "# "+i18n.T("hosts.file_locale_2"))
	fmt.Fprintln(tmp)
	if err := toml.NewEncoder(tmp).Encode(inv.Locale); err != nil {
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
func DaTitolo(titolo string) string {
	m := reHost.FindStringSubmatch(titolo)
	if m == nil {
		return ""
	}
	return m[1]
}
