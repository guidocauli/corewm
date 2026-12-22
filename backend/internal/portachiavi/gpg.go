// Package portachiavi — Core:WM — Guido Cauli <guido.cauli@gmail.com>
//
// Impostazioni → Portachiavi: chiavi GnuPG (oltre a elenco, importazione,
// esportazione e creazione di internal/fm), password di pass (password
// store, cifrato con GPG) e stato del servizio dei segreti (Secret
// Service: gnome-keyring, KeePassXC, KWallet). Le passphrase le chiede
// sempre pinentry, mai Core:WM.
package portachiavi

import (
	"bytes"
	"context"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"time"

	"corewm/internal/fm"
	"corewm/internal/i18n"
)

// gpg esegue gpg in modo non interattivo (pinentry resta disponibile per
// le passphrase, tramite gpg-agent).
func gpg(ctx context.Context, stdin string, arg ...string) (string, error) {
	g := fm.GpgPath()
	if g == "" {
		return "", i18n.Errorf("%s is not installed", "gnupg")
	}
	c := exec.CommandContext(ctx, g, append([]string{"--batch", "--no-tty", "--status-fd", "2"}, arg...)...)
	c.Env = append(os.Environ(), "LC_ALL=C")
	if stdin != "" {
		c.Stdin = strings.NewReader(stdin)
	}
	var out, errb bytes.Buffer
	c.Stdout, c.Stderr = &out, &errb
	if err := c.Run(); err != nil {
		return out.String(), fm.GpgError(errb.String(), err)
	}
	return out.String(), nil
}

func controllaImpronta(fpr string) error {
	if !fm.FingerprintValido(fpr) {
		return i18n.Errorf("invalid key: %s", fpr)
	}
	return nil
}

// tempo per le operazioni con pinentry (si aspetta la persona)
const attesaPinentry = 5 * time.Minute

// Elimina una chiave: con segreta=true anche la parte segreta (gpg chiede
// conferma con pinentry per le chiavi segrete).
func Elimina(fpr string, segreta bool) error {
	if err := controllaImpronta(fpr); err != nil {
		return err
	}
	ctx, cancel := context.WithTimeout(context.Background(), attesaPinentry)
	defer cancel()
	op := "--delete-keys"
	if segreta {
		op = "--delete-secret-and-public-key"
	}
	_, err := gpg(ctx, "", "--yes", op, "--", fpr)
	return err
}

var durata = regexp.MustCompile(`^(0|[1-9][0-9]{0,2}[dwmy]?)$`)

// Scadenza cambia la scadenza della chiave e delle sottochiavi ("0" mai,
// "1y", "2y", "6m"…).
func Scadenza(fpr, quando string) error {
	if err := controllaImpronta(fpr); err != nil {
		return err
	}
	if !durata.MatchString(quando) {
		return i18n.Errorf("invalid expiry: %s (0, 6m, 1y, 2y…)", quando)
	}
	ctx, cancel := context.WithTimeout(context.Background(), attesaPinentry)
	defer cancel()
	if _, err := gpg(ctx, "", "--quick-set-expire", fpr, quando); err != nil {
		return err
	}
	_, err := gpg(ctx, "", "--quick-set-expire", fpr, quando, "*")
	return err
}

// Passphrase: cambia la passphrase (la vecchia e la nuova le chiede pinentry).
func Passphrase(fpr string) error {
	if err := controllaImpronta(fpr); err != nil {
		return err
	}
	ctx, cancel := context.WithTimeout(context.Background(), attesaPinentry)
	defer cancel()
	_, err := gpg(ctx, "", "--passwd", fpr)
	return err
}

// Certifica la chiave di un altro con una firma locale (non esportabile):
// gpg la considera verificata. Va fatto dopo aver confrontato l'impronta.
func Certifica(fpr string) error {
	if err := controllaImpronta(fpr); err != nil {
		return err
	}
	ctx, cancel := context.WithTimeout(context.Background(), attesaPinentry)
	defer cancel()
	_, err := gpg(ctx, "", "--yes", "--quick-lsign-key", fpr)
	return err
}

// Armatura: la chiave pubblica in testo (per gli appunti).
func Armatura(fpr string) (string, error) {
	if err := controllaImpronta(fpr); err != nil {
		return "", err
	}
	out, err := gpg(context.Background(), "", "--armor", "--export", fpr)
	if err == nil && out == "" {
		err = i18n.Errorf("invalid key: %s", fpr)
	}
	return out, err
}

// CopiaDiSicurezza esporta la chiave segreta in cartella (file 0600, con
// la passphrase chiesta da pinentry); restituisce il file.
func CopiaDiSicurezza(fpr, cartella string) (string, error) {
	if err := controllaImpronta(fpr); err != nil {
		return "", err
	}
	ctx, cancel := context.WithTimeout(context.Background(), attesaPinentry)
	defer cancel()
	out, err := gpg(ctx, "", "--armor", "--export-secret-keys", fpr)
	if err != nil {
		return "", err
	}
	if out == "" {
		return "", i18n.Errorf("no secret key for %s", fpr)
	}
	if err := os.MkdirAll(cartella, 0o700); err != nil {
		return "", err
	}
	nome := filepath.Join(cartella, fm.FreeName(fm.Local{}, cartella, "secret-"+fpr[len(fpr)-16:]+".asc"))
	f, err := os.OpenFile(nome, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0o600)
	if err != nil {
		return "", err
	}
	if _, err := f.WriteString(out); err != nil {
		f.Close()
		os.Remove(nome)
		return "", err
	}
	return nome, f.Close()
}

// Revoca: il certificato di revoca che GnuPG crea con la chiave, se c'è.
func Revoca(fpr string) string {
	if controllaImpronta(fpr) != nil {
		return ""
	}
	p := filepath.Join(gnupgHome(), "openpgp-revocs.d", fpr+".rev")
	if _, err := os.Stat(p); err == nil {
		return p
	}
	return ""
}

func gnupgHome() string {
	if h := os.Getenv("GNUPGHOME"); h != "" {
		return h
	}
	home, _ := os.UserHomeDir()
	return filepath.Join(home, ".gnupg")
}

var (
	emailValida = regexp.MustCompile(`^[^@\s<>]+@[^@\s<>]+\.[^@\s<>]+$`)
)

// Cerca e importa una chiave: un indirizzo email (WKD del dominio, poi il
// keyserver) o un'impronta (keyserver). Restituisce quante chiavi.
func Cerca(chi string) (int, error) {
	chi = strings.TrimSpace(chi)
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	var arg []string
	switch {
	case emailValida.MatchString(chi):
		arg = []string{"--auto-key-locate", "clear,wkd,keyserver", "--locate-external-keys", "--", chi}
	case fm.FingerprintValido(strings.ToUpper(strings.ReplaceAll(chi, " ", ""))):
		arg = []string{"--recv-keys", "--", strings.ToUpper(strings.ReplaceAll(chi, " ", ""))}
	default:
		return 0, i18n.Errorf("an email address or a fingerprint is needed")
	}
	g := fm.GpgPath()
	if g == "" {
		return 0, i18n.Errorf("%s is not installed", "gnupg")
	}
	c := exec.CommandContext(ctx, g, append([]string{"--batch", "--no-tty", "--status-fd", "1"}, arg...)...)
	c.Env = append(os.Environ(), "LC_ALL=C")
	out, err := c.CombinedOutput()
	n := contaImportate(string(out))
	if n == 0 {
		if err == nil || strings.Contains(string(out), "No data") || strings.Contains(string(out), "not found") {
			return 0, i18n.Errorf("no key found for %s", chi)
		}
		return 0, fm.GpgError(string(out), err)
	}
	return n, nil
}

func contaImportate(out string) int {
	n := 0
	for _, r := range strings.Split(out, "\n") {
		w := strings.Fields(strings.TrimPrefix(r, "[GNUPG:] "))
		if len(w) > 1 && w[0] == "IMPORT_RES" {
			n, _ = strconv.Atoi(w[1])
		}
	}
	return n
}

// Pubblica la chiave sul keyserver di GnuPG (keys.openpgp.org chiede poi
// di confermare l'indirizzo per email).
func Pubblica(fpr string) error {
	if err := controllaImpronta(fpr); err != nil {
		return err
	}
	ctx, cancel := context.WithTimeout(context.Background(), 60*time.Second)
	defer cancel()
	_, err := gpg(ctx, "", "--send-keys", "--", fpr)
	return err
}
