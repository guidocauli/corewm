// Package testo — Core:Edit — Guido Cauli <guido.cauli@gmail.com>
//
// Lettura e scrittura dei file di testo per Core:Edit, in locale o su un
// host via ssh (si legge tutto il file, si riscrive tutto il file: niente da
// montare).
//
// Il testo viaggia sempre in UTF-8 con gli a capo \n: un file con \r\n o in
// Latin-1 (UTF-8 non valido) si converte leggendo e si riporta com'era
// scrivendo. Un file con byte NUL non è testo.
//
// Scrivere: prima una copia temporanea accanto al file (così un disco pieno o
// una connessione caduta non lasciano il file a metà), poi la si ricopia sul
// file esistente, che resta lo stesso: proprietario, permessi, ACL, contesto
// SELinux e collegamenti fisici non cambiano. Un file nuovo è la copia
// rinominata. Con l'impronta di prima (SHA-256 del contenuto letto) la
// scrittura si rifiuta se nel frattempo il file è cambiato.
package testo

import (
	"bytes"
	"crypto/sha256"
	"encoding/hex"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"syscall"
	"unicode/utf8"

	"corewm/internal/i18n"
)

// Limite: oltre questa misura non si apre (l'editor resta reattivo).
const Limite = 16 << 20

// Assente è l'impronta di un file che non c'è.
const Assente = "absent"

// Errori riconoscibili (la finestra li tratta a parte).
var (
	ErrCambiato = errors.New("the file changed on disk")
	ErrNonTesto = errors.New("not a text file")
	ErrTroppo   = errors.New("the file is too large")
	ErrPermesso = errors.New("permission denied")
	ErrManca    = errors.New("the file does not exist")
)

// File: ciò che si legge.
type File struct {
	Testo    string `json:"text"`
	Impronta string `json:"hash"`
	Modo     string `json:"mode,omitempty"` // permessi in ottale, "" se nuovo
	Scrivib  bool   `json:"writable"`
	Esiste   bool   `json:"exists"`
	Fine     string `json:"eol"`                    // "lf" o "crlf"
	Codifica string `json:"encoding"`               // "utf-8" o "latin1"
	Ora      int64  `json:"mtime,omitempty,string"` // ultima modifica (ns), solo in locale
}

// Stato: ultima modifica e misura di un file locale, per accorgersi senza
// rileggerlo che è cambiato da fuori.
type Stato struct {
	Esiste bool  `json:"exists"`
	Ora    int64 `json:"mtime,string"`
	Misura int64 `json:"size"`
}

// StatoLocale: com'è il file ora.
func StatoLocale(p string) (Stato, error) {
	fi, err := os.Stat(p)
	if errors.Is(err, os.ErrNotExist) {
		return Stato{}, nil
	}
	if err != nil {
		return Stato{}, errLocale(err)
	}
	return Stato{Esiste: true, Ora: fi.ModTime().UnixNano(), Misura: fi.Size()}, nil
}

// Impronta: SHA-256 esadecimale.
func Impronta(b []byte) string {
	s := sha256.Sum256(b)
	return hex.EncodeToString(s[:])
}

// Decodifica porta i byte del file al testo dell'editor.
func Decodifica(b []byte) (File, error) {
	if bytes.IndexByte(b, 0) >= 0 {
		return File{}, ErrNonTesto
	}
	f := File{Impronta: Impronta(b), Esiste: true, Fine: "lf", Codifica: "utf-8"}
	s := ""
	if utf8.Valid(b) {
		s = string(b)
	} else {
		// Latin-1: ogni byte è un carattere
		r := make([]rune, len(b))
		for i, c := range b {
			r[i] = rune(c)
		}
		s = string(r)
		f.Codifica = "latin1"
	}
	// \r\n se tutte le righe finiscono così (un \r\n sparso resta com'è)
	if n := strings.Count(s, "\r\n"); n > 0 && n == strings.Count(s, "\n") {
		s = strings.ReplaceAll(s, "\r\n", "\n")
		f.Fine = "crlf"
	}
	f.Testo = s
	return f, nil
}

// Codifica riporta il testo ai byte del file.
func Codifica(testo, fine, codifica string) ([]byte, error) {
	if fine == "crlf" {
		testo = strings.ReplaceAll(testo, "\n", "\r\n")
	}
	if codifica != "latin1" {
		return []byte(testo), nil
	}
	out := make([]byte, 0, len(testo))
	for _, r := range testo {
		if r > 0xFF {
			return nil, i18n.Errorf("the character %q does not exist in Latin-1: save as UTF-8", r)
		}
		out = append(out, byte(r))
	}
	return out, nil
}

// --- in locale --------------------------------------------------------------

// Leggi legge un file locale. Un file che non c'è non è un errore: Esiste
// resta falso (si crea salvando).
func Leggi(p string) (File, error) {
	fi, err := os.Stat(p)
	if errors.Is(err, os.ErrNotExist) {
		dir := filepath.Dir(p)
		if st, e := os.Stat(dir); e != nil || !st.IsDir() {
			return File{}, i18n.Errorf("the folder %s does not exist", dir)
		}
		return File{Impronta: Assente, Scrivib: scrivibile(dir), Fine: "lf", Codifica: "utf-8"}, nil
	}
	if err != nil {
		return File{}, errLocale(err)
	}
	if fi.IsDir() {
		return File{}, i18n.Errorf("%s is a folder", p)
	}
	if !fi.Mode().IsRegular() {
		return File{}, ErrNonTesto
	}
	if fi.Size() > Limite {
		return File{}, ErrTroppo
	}
	b, err := os.ReadFile(p)
	if err != nil {
		return File{}, errLocale(err)
	}
	f, err := Decodifica(b)
	if err != nil {
		return File{}, err
	}
	f.Modo = strconv.FormatUint(uint64(fi.Mode().Perm()), 8)
	f.Ora = fi.ModTime().UnixNano()
	f.Scrivib = scrivibile(p)
	return f, nil
}

// ImprontaLocale: l'impronta attuale del file (Assente se non c'è).
func ImprontaLocale(p string) (string, error) {
	b, err := os.ReadFile(p)
	if errors.Is(err, os.ErrNotExist) {
		return Assente, nil
	}
	if err != nil {
		return "", errLocale(err)
	}
	return Impronta(b), nil
}

func scrivibile(p string) bool {
	// access(2) con W_OK: tiene conto di proprietario, gruppi e root
	return accesso(p) == nil
}

func errLocale(err error) error {
	if errors.Is(err, os.ErrPermission) {
		return ErrPermesso
	}
	return err
}

// Scrivi scrive un file locale. prima: l'impronta letta ("" = non
// controllare; Assente = il file non deve esserci).
func Scrivi(p string, dati []byte, prima string) (string, error) {
	// un collegamento simbolico resta tale: si scrive il file a cui porta
	if r, err := filepath.EvalSymlinks(p); err == nil {
		p = r
	}
	if prima != "" {
		ora, err := ImprontaLocale(p)
		if err != nil {
			return "", err
		}
		if ora != prima {
			return "", ErrCambiato
		}
	}
	fi, errSt := os.Stat(p)
	esiste := errSt == nil
	if esiste && !fi.Mode().IsRegular() {
		return "", ErrNonTesto
	}
	dir := filepath.Dir(p)
	t, err := os.CreateTemp(dir, ".corewm-edit-*")
	if err != nil {
		if esiste && errors.Is(err, os.ErrPermission) {
			// cartella non scrivibile ma file sì (p.es. un file di gruppo
			// in /etc): si scrive direttamente
			return Impronta(dati), sovrascrivi(p, dati)
		}
		return "", errLocale(err)
	}
	tmp := t.Name()
	_, err = t.Write(dati)
	if err == nil {
		err = t.Sync()
	}
	if e := t.Close(); err == nil {
		err = e
	}
	if err != nil {
		os.Remove(tmp)
		return "", errLocale(err)
	}
	if !esiste {
		os.Chmod(tmp, 0o644&^umask())
		if err := os.Rename(tmp, p); err != nil {
			os.Remove(tmp)
			return "", errLocale(err)
		}
		return Impronta(dati), nil
	}
	// la copia è completa: ora il file vero, che resta lo stesso inode
	err = sovrascrivi(p, dati)
	if errors.Is(err, errAMeta) {
		// disco pieno a metà scrittura: il file è troncato, la copia no. Al
		// suo posto la copia (con permessi e, se si può, proprietario)
		os.Chmod(tmp, fi.Mode().Perm())
		if st, ok := fi.Sys().(*syscall.Stat_t); ok {
			os.Lchown(tmp, int(st.Uid), int(st.Gid))
		}
		if e := os.Rename(tmp, p); e != nil {
			return "", i18n.Errorf("%v (the complete text is in %s)", err, tmp)
		}
		return Impronta(dati), nil
	}
	os.Remove(tmp)
	if err != nil {
		return "", err
	}
	return Impronta(dati), nil
}

// errAMeta: il file si è aperto (e svuotato) ma non si è scritto tutto
var errAMeta = errors.New("incomplete write")

func sovrascrivi(p string, dati []byte) error {
	f, err := os.OpenFile(p, os.O_WRONLY|os.O_TRUNC, 0)
	if err != nil {
		return errLocale(err)
	}
	_, err = f.Write(dati)
	if err == nil {
		err = f.Sync()
	}
	if e := f.Close(); err == nil {
		err = e
	}
	if err != nil {
		return fmt.Errorf("%w: %w", errAMeta, err)
	}
	return nil
}

// --- via ssh ------------------------------------------------------------------

// Quota: una parola per la shell remota (fra apici).
func Quota(s string) string {
	return "'" + strings.ReplaceAll(s, "'", `'\''`) + "'"
}

// ~ e ~/… restano alla shell remota: la home dell'utente remoto
func percorsoRemoto(p string) string {
	if p == "~" {
		return `"$HOME"`
	}
	if strings.HasPrefix(p, "~/") {
		return `"$HOME"/` + Quota(p[2:])
	}
	// relativo alla home; «-…» non deve sembrare un'opzione dei comandi
	if strings.HasPrefix(p, "-") {
		p = "./" + p
	}
	return Quota(p)
}

// codici d'uscita degli script remoti
const (
	escManca    = 3
	escPermesso = 4
	escTroppo   = 5
	escCambiato = 6
	escCartella = 7
	escNonFile  = 8
	escMeta     = 9
)

// lo script di lettura: un'intestazione (permessi, w/r) e poi il file
const scriptLeggi = `f=$1
if [ ! -e "$f" ]; then
  d=$(dirname -- "$f"); [ -d "$d" ] || exit 7
  [ -w "$d" ] && echo "absent w" || echo "absent r"; exit 0
fi
[ -d "$f" ] && exit 7
[ -f "$f" ] || exit 8
[ -r "$f" ] || exit 4
s=$(wc -c < "$f") || exit 4
[ "$s" -le LIMITE ] || exit 5
m=$(stat -L -c %a -- "$f" 2>/dev/null) || m=?
[ -w "$f" ] && echo "$m w" || echo "$m r"
exec cat -- "$f"`

// lo script di scrittura: $2 è l'impronta attesa ("" = non controllare), $3
// la misura del testo: se la connessione cade lo script vede solo la fine
// dell'ingresso, e senza la misura metterebbe un testo a metà nel file
const scriptScrivi = `f=$1; h=$2; n=$3
if [ -e "$f" ]; then f=$(readlink -f -- "$f") || exit 4; fi
if [ -n "$h" ]; then
  if [ -e "$f" ]; then c=$(sha256sum < "$f" | cut -c1-64) || { cat >/dev/null; exit 4; }; else c=absent; fi
  [ "$c" = "$h" ] || { cat >/dev/null; exit 6; }
fi
[ -d "$f" ] && { cat >/dev/null; exit 7; }
d=$(dirname -- "$f")
t=$(mktemp "$d/.corewm-edit-XXXXXX" 2>/dev/null) || t=
if [ -z "$t" ]; then
  # cartella non scrivibile ma file sì: la copia sta nei temporanei
  [ -e "$f" ] && [ -w "$f" ] || { cat >/dev/null; exit 4; }
  t=$(mktemp) || { cat >/dev/null; exit 4; }
fi
cat > "$t" || { rm -f -- "$t"; exit 9; }
[ "$(wc -c < "$t")" -eq "$n" ] || { rm -f -- "$t"; exit 9; }
if [ -e "$f" ]; then
  [ -w "$f" ] || { rm -f -- "$t"; exit 4; }
  cat -- "$t" > "$f" || { chmod --reference="$f" -- "$t" 2>/dev/null; chown --reference="$f" -- "$t" 2>/dev/null; mv -f -- "$t" "$f" || exit 9; exit 0; }
  rm -f -- "$t"
else
  chmod 644 -- "$t"; mv -f -- "$t" "$f" || { rm -f -- "$t"; exit 4; }
fi`

func comando(script, percorso string, extra ...string) string {
	cmd := "sh -c " + Quota(script) + " sh " + percorsoRemoto(percorso)
	for _, e := range extra {
		cmd += " " + Quota(e)
	}
	return cmd
}

// errRemoto traduce l'uscita di ssh e degli script.
func errRemoto(err error, stderr []byte, p string) error {
	var ee *exec.ExitError
	if !errors.As(err, &ee) {
		return err
	}
	switch ee.ExitCode() {
	case escManca:
		return ErrManca
	case escPermesso:
		return ErrPermesso
	case escTroppo:
		return ErrTroppo
	case escCambiato:
		return ErrCambiato
	case escCartella:
		return i18n.Errorf("the folder %s does not exist", filepath.Dir(p))
	case escNonFile:
		return ErrNonTesto
	case escMeta:
		return i18n.Errorf("the text did not reach the host completely: the file was not changed")
	}
	msg := strings.TrimSpace(string(stderr))
	if i := strings.LastIndexByte(msg, '\n'); i >= 0 {
		msg = msg[i+1:]
	}
	if msg == "" {
		msg = ee.Error()
	}
	return i18n.Errorf("ssh: %s", msg)
}

// sshArgs: la riga di ssh per l'host (senza il comando); niente domande
// (BatchMode): la password o la passphrase non avrebbero dove apparire.
func sshArgs(base []string) []string {
	a := append([]string{}, base[:len(base)-1]...)
	a = append(a, "-o", "BatchMode=yes", "-o", "ConnectTimeout=10")
	return append(a, base[len(base)-1])
}

// LeggiRemoto legge un file su un host; base è la riga di ssh per l'host
// (ssh … utente@host).
func LeggiRemoto(base []string, p string) (File, error) {
	argv := append(sshArgs(base), "--", comando(strings.Replace(scriptLeggi, "LIMITE", strconv.Itoa(Limite), 1), p))
	c := exec.Command(argv[0], argv[1:]...)
	var out, er bytes.Buffer
	c.Stdout, c.Stderr = &out, &er
	if err := c.Run(); err != nil {
		return File{}, errRemoto(err, er.Bytes(), p)
	}
	b := out.Bytes()
	i := bytes.IndexByte(b, '\n')
	if i < 0 {
		return File{}, i18n.Errorf("ssh: unexpected answer from the host")
	}
	testa := strings.Fields(string(b[:i]))
	b = b[i+1:]
	if len(testa) != 2 {
		return File{}, i18n.Errorf("ssh: unexpected answer from the host")
	}
	if testa[0] == Assente {
		// file nuovo: si crea salvando
		return File{Impronta: Assente, Scrivib: testa[1] == "w", Fine: "lf", Codifica: "utf-8"}, nil
	}
	f, err := Decodifica(b)
	if err != nil {
		return File{}, err
	}
	if testa[0] != "?" {
		f.Modo = testa[0]
	}
	f.Scrivib = testa[1] == "w"
	return f, nil
}

// ScriviRemoto scrive un file su un host (prima come per Scrivi).
func ScriviRemoto(base []string, p string, dati []byte, prima string) (string, error) {
	argv := append(sshArgs(base), "--", comando(scriptScrivi, p, prima, strconv.Itoa(len(dati))))
	c := exec.Command(argv[0], argv[1:]...)
	c.Stdin = bytes.NewReader(dati)
	var er bytes.Buffer
	c.Stdout, c.Stderr = io.Discard, &er
	if err := c.Run(); err != nil {
		return "", errRemoto(err, er.Bytes(), p)
	}
	return Impronta(dati), nil
}
