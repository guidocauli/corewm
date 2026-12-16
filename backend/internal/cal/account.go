// account.go — Core:Cal — Guido Cauli
//
// Account dei calendari online (~/.config/corewm/calendar.toml) e i loro
// segreti: password o token OAuth nel portachiavi (secret-tool, Secret
// Service), altrimenti in un file leggibile solo dall'utente; oppure un
// comando che stampa la password (pass show …, come le fonti IMAP).

package cal

import (
	"bytes"
	"errors"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strings"

	"github.com/BurntSushi/toml"

	"corewm/internal/config"
	"corewm/internal/desktop"
	"corewm/internal/i18n"
)

// Tipi di account.
const (
	TipoCalDAV    = "caldav"
	TipoGoogle    = "google"
	TipoMicrosoft = "microsoft"
	TipoICS       = "ics"
)

// Account: un calendario online.
type Account struct {
	ID           string `toml:"id" json:"id"`
	Nome         string `toml:"name" json:"name"`
	Tipo         string `toml:"type" json:"type"`
	URL          string `toml:"url,omitempty" json:"url,omitempty"`
	Utente       string `toml:"user,omitempty" json:"user,omitempty"`
	ComandoPass  string `toml:"password_command,omitempty" json:"password_command,omitempty"`
	ClientID     string `toml:"client_id,omitempty" json:"client_id,omitempty"`
	ClientSecret string `toml:"client_secret,omitempty" json:"-"`
	Tenant       string `toml:"tenant,omitempty" json:"tenant,omitempty"`
	Ogni         int    `toml:"refresh_minutes,omitempty" json:"refresh_minutes,omitempty"`
	Colore       string `toml:"color,omitempty" json:"color,omitempty"` // abbonamenti
}

type fileAccount struct {
	Account []Account `toml:"account"`
}

// FileAccount: ~/.config/corewm/calendar.toml
func FileAccount() string { return config.Path("calendar.toml") }

// Accounts legge gli account configurati.
func Accounts() []Account {
	var f fileAccount
	if b, err := os.ReadFile(FileAccount()); err == nil {
		toml.Decode(string(b), &f)
	}
	for i := range f.Account {
		if f.Account[i].Ogni <= 0 {
			f.Account[i].Ogni = 15
			if f.Account[i].Tipo == TipoICS {
				f.Account[i].Ogni = 360
			}
		}
	}
	sort.Slice(f.Account, func(i, j int) bool { return strings.ToLower(f.Account[i].Nome) < strings.ToLower(f.Account[j].Nome) })
	return f.Account
}

// TrovaAccount per id.
func TrovaAccount(id string) (Account, bool) {
	for _, a := range Accounts() {
		if a.ID == id {
			return a, true
		}
	}
	return Account{}, false
}

func scriviAccount(l []Account) error {
	var b bytes.Buffer
	b.WriteString("# Core:Cal — account dei calendari online (le password stanno nel portachiavi)\n")
	if err := toml.NewEncoder(&b).Encode(fileAccount{l}); err != nil {
		return err
	}
	if err := os.MkdirAll(filepath.Dir(FileAccount()), 0o755); err != nil {
		return err
	}
	tmp := FileAccount() + ".corewm"
	if err := os.WriteFile(tmp, b.Bytes(), 0o600); err != nil {
		return err
	}
	return os.Rename(tmp, FileAccount())
}

// SalvaAccount aggiunge o aggiorna un account (l'id si sceglie dal nome).
func SalvaAccount(a Account) (Account, error) {
	switch a.Tipo {
	case TipoCalDAV, TipoICS:
		if strings.TrimSpace(a.URL) == "" {
			return a, i18n.Errorf("the address is missing")
		}
	case TipoGoogle, TipoMicrosoft:
		// senza un client proprio si usa quello di Core:Cal, se c'è
		if conClient(a).ClientID == "" {
			return a, i18n.Errorf("no OAuth client for this service: enter a client ID, or see calendar-oauth.toml in the README")
		}
	default:
		return a, i18n.Errorf("%s: unknown account type", a.Tipo)
	}
	if strings.TrimSpace(a.Nome) == "" {
		a.Nome = a.Tipo
	}
	l := Accounts()
	if a.ID == "" {
		a.ID = idAccountLibero(a.Nome, l)
	}
	trovato := false
	for i := range l {
		if l[i].ID == a.ID {
			if a.ClientSecret == "" {
				a.ClientSecret = l[i].ClientSecret
			}
			l[i], trovato = a, true
		}
	}
	if !trovato {
		l = append(l, a)
	}
	return a, scriviAccount(l)
}

func idAccountLibero(nome string, l []Account) string {
	base := IDLibero(nome)
	usati := map[string]bool{}
	for _, a := range l {
		usati[a.ID] = true
	}
	id, n := base, 2
	for usati[id] {
		id = base + "-" + itoa(n)
		n++
	}
	return id
}

// TogliAccount toglie l'account, il suo segreto e i suoi calendari locali.
func TogliAccount(id string) error {
	l := Accounts()
	var resto []Account
	for _, a := range l {
		if a.ID != id {
			resto = append(resto, a)
		}
	}
	if len(resto) == len(l) {
		return i18n.Errorf("%s: account not found", id)
	}
	cs, _ := Calendari()
	for _, c := range cs {
		if c.Account == id {
			os.RemoveAll(c.Dir)
		}
	}
	CancellaSegreto(id)
	return scriviAccount(resto)
}

// ---------------------------------------------------------------- segreti

func fileSegreto(id string) string {
	return filepath.Join(desktop.DataHome(), "corewm", "calendar-secrets", id)
}

func secretTool() bool {
	if os.Getenv("COREWM_CAL_NO_KEYRING") != "" {
		return false
	}
	_, err := exec.LookPath("secret-tool")
	return err == nil && os.Getenv("DBUS_SESSION_BUS_ADDRESS") != ""
}

// SalvaSegreto: nel portachiavi, altrimenti in un file 0600.
func SalvaSegreto(id, valore string) error {
	if secretTool() {
		cmd := exec.Command("secret-tool", "store", "--label", "Core:Cal "+id, "service", "corewm-cal", "account", id)
		cmd.Stdin = strings.NewReader(valore)
		if err := cmd.Run(); err == nil {
			os.Remove(fileSegreto(id))
			return nil
		}
	}
	p := fileSegreto(id)
	if err := os.MkdirAll(filepath.Dir(p), 0o700); err != nil {
		return err
	}
	return os.WriteFile(p, []byte(valore), 0o600)
}

// Segreto: la password o il token di un account.
func Segreto(a Account) (string, error) {
	if a.ComandoPass != "" {
		out, err := exec.Command("sh", "-c", a.ComandoPass).Output()
		if err != nil {
			return "", i18n.Errorf("password command failed: %v", err)
		}
		return strings.TrimRight(strings.SplitN(string(out), "\n", 2)[0], "\r"), nil
	}
	if secretTool() {
		if out, err := exec.Command("secret-tool", "lookup", "service", "corewm-cal", "account", a.ID).Output(); err == nil && len(out) > 0 {
			return string(out), nil
		}
	}
	b, err := os.ReadFile(fileSegreto(a.ID))
	if errors.Is(err, os.ErrNotExist) {
		return "", i18n.Errorf("%s: no password or login saved", a.Nome)
	}
	return string(b), err
}

func CancellaSegreto(id string) {
	if secretTool() {
		exec.Command("secret-tool", "clear", "service", "corewm-cal", "account", id).Run()
	}
	os.Remove(fileSegreto(id))
}
