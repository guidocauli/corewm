// Password di pass (password store) — Core:WM — Guido Cauli <guido.cauli@gmail.com>
package portachiavi

import (
	"bytes"
	"context"
	"io/fs"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"time"

	"corewm/internal/i18n"
)

// Archivio: lo stato del password store.
type Archivio struct {
	Presente bool     `json:"installed"`   // pass installato
	Cartella string   `json:"dir"`         // ~/.password-store o $PASSWORD_STORE_DIR
	Pronto   bool     `json:"initialized"` // c'è .gpg-id
	Chiavi   []string `json:"keys"`        // gli id di .gpg-id
	Git      bool     `json:"git"`         // la cartella è un repository git
	Voci     []string `json:"entries"`
}

// CartellaPass: dove pass tiene le password.
func CartellaPass() string {
	if d := os.Getenv("PASSWORD_STORE_DIR"); d != "" {
		return d
	}
	home, _ := os.UserHomeDir()
	return filepath.Join(home, ".password-store")
}

// LeggiArchivio: stato e voci (nomi dei file .gpg, senza estensione).
func LeggiArchivio() Archivio {
	_, err := exec.LookPath("pass")
	a := Archivio{Presente: err == nil, Cartella: CartellaPass(), Voci: []string{}, Chiavi: []string{}}
	if b, err := os.ReadFile(filepath.Join(a.Cartella, ".gpg-id")); err == nil {
		a.Pronto = true
		for _, r := range strings.Split(string(b), "\n") {
			if r = strings.TrimSpace(r); r != "" {
				a.Chiavi = append(a.Chiavi, r)
			}
		}
	}
	if st, err := os.Stat(filepath.Join(a.Cartella, ".git")); err == nil && st.IsDir() {
		a.Git = true
	}
	a.Voci = voci(a.Cartella)
	return a
}

func voci(dir string) []string {
	r := []string{}
	_ = filepath.WalkDir(dir, func(p string, d fs.DirEntry, err error) error {
		if err != nil {
			return nil
		}
		if d.IsDir() && strings.HasPrefix(d.Name(), ".") && p != dir {
			return filepath.SkipDir
		}
		if !d.IsDir() && strings.HasSuffix(d.Name(), ".gpg") {
			rel, _ := filepath.Rel(dir, p)
			r = append(r, strings.TrimSuffix(filepath.ToSlash(rel), ".gpg"))
		}
		return nil
	})
	sort.Strings(r)
	return r
}

var nomeVoce = regexp.MustCompile(`^[A-Za-z0-9_@+.,=%-][A-Za-z0-9_@+.,=% -]*(/[A-Za-z0-9_@+.,=%-][A-Za-z0-9_@+.,=% -]*)*$`)

// VoceValida: un nome di voce (cartelle con /), senza "..", senza "-"
// all'inizio e senza caratteri di controllo.
func VoceValida(n string) bool {
	if n == "" || len(n) > 200 || !nomeVoce.MatchString(n) || strings.HasPrefix(n, "-") {
		return false
	}
	for _, p := range strings.Split(n, "/") {
		if p == "." || p == ".." || strings.HasSuffix(p, " ") {
			return false
		}
	}
	return true
}

func controllaVoce(n string) error {
	if !VoceValida(n) {
		return i18n.Errorf("invalid entry name: %s", n)
	}
	return nil
}

// pass esegue pass con stdin e restituisce stdout
func pass(ctx context.Context, stdin string, arg ...string) (string, error) {
	if _, err := exec.LookPath("pass"); err != nil {
		return "", i18n.Errorf("%s is not installed", "pass")
	}
	c := exec.CommandContext(ctx, "pass", arg...)
	c.Env = append(os.Environ(), "LC_ALL=C")
	if stdin != "" {
		c.Stdin = strings.NewReader(stdin)
	}
	var out, errb bytes.Buffer
	c.Stdout, c.Stderr = &out, &errb
	if err := c.Run(); err != nil {
		msg := strings.TrimSpace(errb.String())
		if msg == "" {
			msg = strings.TrimSpace(out.String())
		}
		// pass ripete gli errori di gpg: l'ultima riga è la più utile
		if i := strings.LastIndex(msg, "\n"); i >= 0 {
			msg = strings.TrimSpace(msg[i+1:])
		}
		msg = strings.TrimPrefix(msg, "gpg: ")
		if strings.Contains(msg, "decryption failed") || strings.Contains(msg, "canceled") || strings.Contains(msg, "cancelled") {
			return "", i18n.Errorf("decryption canceled or failed (passphrase?)")
		}
		if msg == "" {
			return "", err
		}
		return "", i18n.Errorf("pass: %s", msg)
	}
	return out.String(), nil
}

// Inizializza il password store per una o più chiavi GPG (impronte).
func Inizializza(impronte []string) error {
	if len(impronte) == 0 {
		return i18n.Errorf("choose at least one GPG key")
	}
	for _, f := range impronte {
		if err := controllaImpronta(f); err != nil {
			return err
		}
	}
	_, err := pass(context.Background(), "", append([]string{"init", "--"}, impronte...)...)
	return err
}

// Mostra il contenuto di una voce (la prima riga è la password).
func Mostra(nome string) (string, error) {
	if err := controllaVoce(nome); err != nil {
		return "", err
	}
	ctx, cancel := context.WithTimeout(context.Background(), attesaPinentry)
	defer cancel()
	return pass(ctx, "", "show", "--", nome)
}

// Password: la prima riga di una voce.
func Password(nome string) (string, error) {
	t, err := Mostra(nome)
	if err != nil {
		return "", err
	}
	p, _, _ := strings.Cut(t, "\n")
	if p == "" {
		return "", i18n.Errorf("the entry %s has no password", nome)
	}
	return p, nil
}

// Esiste: la voce c'è già nell'archivio.
func Esiste(nome string) bool {
	if !VoceValida(nome) {
		return false
	}
	_, err := os.Stat(filepath.Join(CartellaPass(), nome+".gpg"))
	return err == nil
}

// Nuova: errore se la voce c'è già (pass, senza terminale, la
// sostituirebbe senza chiedere).
func Nuova(nome string) error {
	if err := controllaVoce(nome); err != nil {
		return err
	}
	if Esiste(nome) {
		return i18n.Errorf("the entry %s already exists", nome)
	}
	return nil
}

// Inserisci (o sostituisci) una voce: contenuto = password e, sotto, le
// righe in più (utente, url, note).
func Inserisci(nome, contenuto string) error {
	if err := controllaVoce(nome); err != nil {
		return err
	}
	if strings.TrimSpace(contenuto) == "" || strings.ContainsRune(contenuto, 0) {
		return i18n.Errorf("the password cannot be empty")
	}
	if !strings.HasSuffix(contenuto, "\n") {
		contenuto += "\n"
	}
	_, err := pass(context.Background(), contenuto, "insert", "--multiline", "--force", "--", nome)
	return err
}

// Genera una password casuale per una voce (nuova o sostituita solo nella
// prima riga, con --in-place).
func Genera(nome string, lunghezza int, simboli, sostituisci bool) error {
	if err := controllaVoce(nome); err != nil {
		return err
	}
	if lunghezza < 8 || lunghezza > 128 {
		return i18n.Errorf("password length: from 8 to 128")
	}
	if !sostituisci {
		if err := Nuova(nome); err != nil {
			return err
		}
	}
	a := []string{"generate"}
	if !simboli {
		a = append(a, "--no-symbols")
	}
	if sostituisci {
		a = append(a, "--in-place")
	}
	a = append(a, "--", nome, strconv.Itoa(lunghezza))
	_, err := pass(context.Background(), "", a...)
	return err
}

// Togli una voce.
func Togli(nome string) error {
	if err := controllaVoce(nome); err != nil {
		return err
	}
	_, err := pass(context.Background(), "", "rm", "--force", "--", nome)
	return err
}

// Sincronizza: pass git pull --rebase e poi push (solo se è un repository).
func Sincronizza() (string, error) {
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
	defer cancel()
	a, err := pass(ctx, "", "git", "pull", "--rebase")
	if err != nil {
		return a, err
	}
	b, err := pass(ctx, "", "git", "push")
	return strings.TrimSpace(a + "\n" + b), err
}
