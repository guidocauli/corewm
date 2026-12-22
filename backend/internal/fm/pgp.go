// pgp.go — Core:File, Guido Cauli <guido.cauli@gmail.com>
//
// Cifratura a chiave pubblica OpenPGP con GnuPG: si apre con Gpg4win
// (Windows), GPG Suite (macOS), gpg (Linux), OpenKeychain (Android).
//
//	cifra:   un file da solo così com'è, più elementi in uno zip (si apre
//	         ovunque) o in un tar; per uno o più destinatari, con firma
//	         facoltativa; .gpg binario o .asc in testo (per la posta)
//	decifra: .gpg, .pgp, .asc; un .zip.gpg o .tar.gpg si estrae; dice chi
//	         ha firmato e se la firma è valida
//	chiavi:  elenco, importazione da file, esportazione della chiave
//	         pubblica, nuova coppia di chiavi (ed25519/cv25519)
//
// Le passphrase le chiede l'agente di GnuPG (pinentry): Core:File non le vede.

package fm

import (
	"bufio"
	"context"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"
	"time"

	"corewm/internal/i18n"
)

// PgpKey è una chiave del portachiavi.
type PgpKey struct {
	Fingerprint string   `json:"fingerprint"`
	KeyID       string   `json:"keyid"`
	UIDs        []string `json:"uids"`
	Algo        string   `json:"algo"`
	Created     int64    `json:"created"`
	Expires     int64    `json:"expires"`
	Secret      bool     `json:"secret"`  // c'è anche la chiave segreta (è tua)
	Encrypt     bool     `json:"encrypt"` // si può cifrare per questa chiave
	Sign        bool     `json:"sign"`
	// Validity: u (assoluta, tua), f (piena), m (marginale), - o q (non
	// verificata), e (scaduta), r (revocata)
	Validity string `json:"validity"`
}

// PgpEncrypt: come cifrare.
type PgpEncrypt struct {
	Recipients []string `json:"recipients"` // impronte
	Signer     string   `json:"signer"`     // impronta della chiave che firma ("" niente firma)
	Container  string   `json:"container"`  // auto, zip, tar
	Armor      bool     `json:"armor"`
	Name       string   `json:"name"`
}

var fingerprint = regexp.MustCompile(`^[0-9A-F]{16,40}$`)

func gpgPath() string {
	if p, err := exec.LookPath("gpg"); err == nil {
		return p
	}
	if p, err := exec.LookPath("gpg2"); err == nil {
		return p
	}
	return ""
}

func gpgMissing() error { return i18n.Errorf("%s is not installed", "gnupg") }

// PgpKeys elenca le chiavi pubbliche, segnando quelle con la segreta.
func PgpKeys() ([]PgpKey, error) {
	g := gpgPath()
	if g == "" {
		return nil, gpgMissing()
	}
	secret := map[string]bool{}
	if out, err := exec.Command(g, "--batch", "--with-colons", "--fixed-list-mode", "--list-secret-keys").Output(); err == nil {
		for _, k := range parseColons(string(out), "sec") {
			secret[k.Fingerprint] = true
		}
	}
	out, err := exec.Command(g, "--batch", "--with-colons", "--fixed-list-mode", "--list-keys").Output()
	if err != nil {
		return nil, err
	}
	l := parseColons(string(out), "pub")
	for i := range l {
		l[i].Secret = secret[l[i].Fingerprint]
	}
	return l, nil
}

// parseColons legge il formato --with-colons di gpg (prim: "pub" o "sec").
func parseColons(s, prim string) []PgpKey {
	l := []PgpKey{}
	var k *PgpKey
	fprOf := "" // l'ultima chiave o sottochiave vista: l'impronta che segue è sua
	for _, r := range strings.Split(s, "\n") {
		c := strings.Split(r, ":")
		if len(c) < 10 {
			continue
		}
		switch c[0] {
		case prim:
			if k != nil {
				l = append(l, *k)
			}
			k = &PgpKey{KeyID: c[4], Validity: c[1], Algo: algoName(c[3], ""), UIDs: []string{}}
			if len(c) > 16 {
				k.Algo = algoName(c[3], c[16])
			}
			k.Created, _ = strconv.ParseInt(c[5], 10, 64)
			k.Expires, _ = strconv.ParseInt(c[6], 10, 64)
			if len(c) > 11 {
				caps := c[11]
				k.Encrypt = strings.Contains(caps, "E")
				k.Sign = strings.Contains(caps, "S")
			}
			fprOf = "prim"
		case "sub", "ssb":
			fprOf = "sub"
		case "fpr":
			if k != nil && fprOf == "prim" && k.Fingerprint == "" {
				k.Fingerprint = c[9]
			}
			fprOf = ""
		case "uid":
			if k != nil && c[1] != "r" {
				k.UIDs = append(k.UIDs, unescapeColons(c[9]))
			}
		}
	}
	if k != nil {
		l = append(l, *k)
	}
	return l
}

func algoName(n, curve string) string {
	switch n {
	case "1":
		return "RSA"
	case "17":
		return "DSA"
	case "22":
		return "EdDSA " + curve
	case "18", "19":
		return "ECC " + curve
	}
	return n
}

// unescapeColons: gpg scrive \x3a per ":" e simili.
func unescapeColons(s string) string {
	var b strings.Builder
	for i := 0; i < len(s); i++ {
		if s[i] == '\\' && i+3 < len(s) && s[i+1] == 'x' {
			if v, err := strconv.ParseUint(s[i+2:i+4], 16, 8); err == nil {
				b.WriteByte(byte(v))
				i += 3
				continue
			}
		}
		b.WriteByte(s[i])
	}
	return b.String()
}

// PgpEncryptFiles cifra paths in folder per i destinatari; restituisce il file creato.
func PgpEncryptFiles(ctx context.Context, spec PgpEncrypt, paths []string, folder string, advance func(Progress)) (string, error) {
	g := gpgPath()
	if g == "" {
		return "", gpgMissing()
	}
	if len(spec.Recipients) == 0 {
		return "", i18n.Errorf("choose at least one recipient")
	}
	for _, r := range append(append([]string{}, spec.Recipients...), spec.Signer) {
		if r != "" && !fingerprint.MatchString(r) {
			return "", i18n.Errorf("invalid key: %s", r)
		}
	}
	if len(paths) == 0 {
		return "", i18n.Errorf("nothing to compress")
	}
	if st, err := os.Stat(folder); err != nil || !st.IsDir() {
		return "", i18n.Errorf("%s is not a folder", folder)
	}
	container := spec.Container
	single := false
	if container == "" || container == "auto" {
		container = "zip"
		if len(paths) == 1 {
			if st, err := os.Lstat(paths[0]); err == nil && st.Mode().IsRegular() {
				single = true
			}
		}
	}
	if container != "zip" && container != "tar" {
		return "", i18n.Errorf("unknown archive format: %s", container)
	}
	name := strings.TrimSpace(spec.Name)
	if name == "" {
		name = filepath.Base(paths[0])
		if len(paths) > 1 {
			name = filepath.Base(filepath.Dir(paths[0]))
		}
	}
	if strings.ContainsAny(name, "/\x00") || name == "." || name == ".." {
		return "", i18n.Errorf("invalid name")
	}
	ext := ".gpg"
	if spec.Armor {
		ext = ".asc"
	}
	if !single && !strings.HasSuffix(strings.ToLower(name), "."+container) {
		name += "." + container
	}
	dest := filepath.Join(folder, FreeName(Local{}, folder, name+ext))

	_, _, total, err := Count(ctx, Local{}, paths)
	if err != nil {
		return "", err
	}
	var done int64
	tick := throttled(func() { advance(Progress{BytesDone: done, BytesTotal: total, Current: filepath.Base(dest)}) })

	args := []string{"--batch", "--yes", "--no-tty", "--trust-model", "always", "--status-fd", "2", "--output", dest, "--encrypt"}
	for _, r := range spec.Recipients {
		args = append(args, "--recipient", r)
	}
	if spec.Signer != "" {
		args = append(args, "--sign", "--local-user", spec.Signer)
	}
	if spec.Armor {
		args = append(args, "--armor")
	}
	if single {
		args = append(args, "--set-filename", filepath.Base(paths[0]))
	}
	c := exec.CommandContext(ctx, g, args...)
	var stderr strings.Builder
	c.Stderr = &stderr
	in, err := c.StdinPipe()
	if err != nil {
		return "", err
	}
	if err := c.Start(); err != nil {
		return "", err
	}
	// dentro gpg: il file così com'è, o lo zip/tar scritti al volo
	var werr error
	switch {
	case single:
		var f *os.File
		if f, werr = os.Open(paths[0]); werr == nil {
			_, werr = io.Copy(in, &counter{r: f, done: &done, tick: tick})
			f.Close()
		}
	default:
		werr = streamArchive(ctx, container, paths, in, &done, tick)
	}
	in.Close()
	err = c.Wait()
	if werr == nil {
		werr = err
	}
	if werr != nil {
		_ = os.Remove(dest)
		if ctx.Err() != nil {
			return "", ctx.Err()
		}
		return "", gpgError(stderr.String(), werr)
	}
	advance(Progress{BytesDone: total, BytesTotal: total})
	return dest, nil
}

// streamArchive scrive un zip o un tar dei percorsi su w (senza file temporanei).
func streamArchive(ctx context.Context, container string, paths []string, w io.Writer, done *int64, tick func()) error {
	pr, pw := io.Pipe()
	errc := make(chan error, 1)
	go func() {
		_, err := io.Copy(w, pr)
		pr.CloseWithError(err)
		errc <- err
	}()
	var err error
	if container == "zip" {
		err = writeZip(ctx, 6, paths, pw, done, tick)
	} else {
		err = writeTar(ctx, paths, pw, done, tick)
	}
	pw.CloseWithError(err)
	if cerr := <-errc; err == nil {
		err = cerr
	}
	return err
}

// gpgError: un messaggio leggibile dallo stato di gpg.
func gpgError(stderr string, err error) error {
	switch {
	case strings.Contains(stderr, "NO_SECKEY"), strings.Contains(stderr, "No secret key"):
		return i18n.Errorf("no secret key to decrypt this file")
	case strings.Contains(stderr, "BAD_PASSPHRASE"), strings.Contains(stderr, "Bad passphrase"):
		return i18n.Errorf("wrong passphrase")
	case strings.Contains(stderr, "PINENTRY_LAUNCHED") && strings.Contains(stderr, "canceled"),
		strings.Contains(stderr, "Operation cancelled"):
		return context.Canceled
	case strings.Contains(stderr, "INV_RECP"):
		return i18n.Errorf("a recipient key cannot encrypt (expired or revoked?)")
	case strings.Contains(stderr, "INV_SGNR"):
		return i18n.Errorf("the signing key cannot sign (expired or revoked?)")
	case strings.Contains(stderr, "NODATA"):
		return i18n.Errorf("not an OpenPGP file")
	}
	// l'ultima riga che non è di stato
	lines := strings.Split(strings.TrimSpace(stderr), "\n")
	for i := len(lines) - 1; i >= 0; i-- {
		if l := strings.TrimSpace(lines[i]); l != "" && !strings.HasPrefix(l, "[GNUPG:]") {
			return errors.New(strings.TrimPrefix(l, "gpg: "))
		}
	}
	return err
}

// PgpResult: cosa dice gpg di un file decifrato.
type PgpResult struct {
	Output    string `json:"output"`
	Signed    bool   `json:"signed"`
	GoodSig   bool   `json:"good_signature"`
	Signer    string `json:"signer"`
	Validated bool   `json:"validated"` // la chiave che firma è verificata nel portachiavi
	NoPubkey  bool   `json:"no_pubkey"` // firmato con una chiave che non hai
}

// PgpDecryptFile decifra p in folder; uno zip o un tar dentro si estrae.
func PgpDecryptFile(ctx context.Context, p, folder string, advance func(Progress)) (PgpResult, error) {
	res := PgpResult{}
	g := gpgPath()
	if g == "" {
		return res, gpgMissing()
	}
	if folder == "" {
		folder = filepath.Dir(p)
	}
	if st, err := os.Stat(folder); err != nil || !st.IsDir() {
		return res, i18n.Errorf("%s is not a folder", folder)
	}
	st, err := os.Stat(p)
	if err != nil {
		return res, err
	}
	// il nome di uscita: senza .gpg/.pgp/.asc
	name := filepath.Base(p)
	for _, e := range []string{".gpg", ".pgp", ".asc"} {
		if strings.HasSuffix(strings.ToLower(name), e) {
			name = name[:len(name)-len(e)]
			break
		}
	}
	if name == "" || name == filepath.Base(p) {
		name += ".decifrato"
	}
	dest := filepath.Join(folder, FreeName(Local{}, folder, name))
	var done int64
	total := st.Size()
	tick := throttled(func() { advance(Progress{BytesDone: done, BytesTotal: total, Current: filepath.Base(p)}) })
	f, err := os.Open(p)
	if err != nil {
		return res, err
	}
	defer f.Close()
	c := exec.CommandContext(ctx, g, "--batch", "--yes", "--no-tty", "--status-fd", "2", "--output", dest, "--decrypt")
	c.Stdin = &counter{r: f, done: &done, tick: tick}
	var stderr strings.Builder
	c.Stderr = &stderr
	err = c.Run()
	status := stderr.String()
	named := false
	for _, r := range strings.Split(status, "\n") {
		w := strings.Fields(strings.TrimPrefix(r, "[GNUPG:] "))
		if len(w) == 0 {
			continue
		}
		switch w[0] {
		case "GOODSIG":
			res.Signed, res.GoodSig = true, true
			res.Signer = strings.Join(w[2:], " ")
		case "BADSIG":
			res.Signed = true
			res.Signer = strings.Join(w[2:], " ")
		case "ERRSIG":
			res.Signed = true
		case "NO_PUBKEY":
			res.NoPubkey = true
		case "TRUST_FULLY", "TRUST_ULTIMATE":
			res.Validated = true
		case "PLAINTEXT":
			// il nome registrato nel file: c'è per un file cifrato da solo,
			// manca per gli zip e tar che Core:File scrive al volo
			if len(w) > 3 && w[3] != "" {
				named = true
			}
		}
	}
	if err != nil {
		_ = os.Remove(dest)
		if ctx.Err() != nil {
			return res, ctx.Err()
		}
		return res, gpgError(status, err)
	}
	if res.Signed && !res.GoodSig && !res.NoPubkey {
		// firma sbagliata: il contenuto è stato alterato o non è di chi dice
		_ = os.Remove(dest)
		return res, i18n.Errorf("BAD signature: the file was altered or is not from %s", res.Signer)
	}
	res.Output = dest
	// uno zip o un tar scritto da Core:File (senza nome registrato): si
	// estrae e il contenitore se ne va; uno zip cifrato da solo resta zip
	if k := ArchiveKind(filepath.Base(dest)); !named && (k == "zip" || k == "tar") {
		out, err := ExtractArchive(ctx, dest, ExtractSpec{Folder: folder, OwnFolder: true}, advance)
		if err != nil {
			return res, err
		}
		_ = os.Remove(dest)
		res.Output = out
	}
	return res, nil
}

// IsPgpFile: un file cifrato OpenPGP dal nome (.asc solo se è un messaggio cifrato).
func IsPgpFile(p string) bool {
	n := strings.ToLower(p)
	if strings.HasSuffix(n, ".gpg") || strings.HasSuffix(n, ".pgp") {
		return true
	}
	if strings.HasSuffix(n, ".asc") {
		f, err := os.Open(p)
		if err != nil {
			return false
		}
		defer f.Close()
		b := make([]byte, 64)
		k, _ := io.ReadFull(bufio.NewReader(f), b)
		return strings.Contains(string(b[:k]), "BEGIN PGP MESSAGE")
	}
	return false
}

// IsPgpKeyFile: una chiave da importare (.asc con BEGIN PGP PUBLIC/PRIVATE KEY, .key, .pub).
func IsPgpKeyFile(p string) bool {
	n := strings.ToLower(p)
	if !strings.HasSuffix(n, ".asc") && !strings.HasSuffix(n, ".key") && !strings.HasSuffix(n, ".pub") && !strings.HasSuffix(n, ".gpg") {
		return false
	}
	f, err := os.Open(p)
	if err != nil {
		return false
	}
	defer f.Close()
	b := make([]byte, 100)
	k, _ := io.ReadFull(bufio.NewReader(f), b)
	return strings.Contains(string(b[:k]), "BEGIN PGP PUBLIC KEY BLOCK")
}

// PgpImport importa le chiavi di un file; restituisce quante.
func PgpImport(p string) (int, error) {
	g := gpgPath()
	if g == "" {
		return 0, gpgMissing()
	}
	c := exec.Command(g, "--batch", "--no-tty", "--status-fd", "1", "--import", "--", p)
	out, err := c.CombinedOutput()
	n := 0
	for _, r := range strings.Split(string(out), "\n") {
		if w := strings.Fields(strings.TrimPrefix(r, "[GNUPG:] ")); len(w) > 1 && w[0] == "IMPORT_RES" {
			n, _ = strconv.Atoi(w[1])
		}
	}
	if err != nil && n == 0 {
		return 0, gpgError(string(out), err)
	}
	return n, nil
}

// PgpExport scrive la chiave pubblica fpr in folder come Nome.asc.
func PgpExport(fpr, folder string) (string, error) {
	g := gpgPath()
	if g == "" {
		return "", gpgMissing()
	}
	if !fingerprint.MatchString(fpr) {
		return "", i18n.Errorf("invalid key: %s", fpr)
	}
	out, err := exec.Command(g, "--batch", "--armor", "--export", fpr).Output()
	if err != nil || len(out) == 0 {
		return "", i18n.Errorf("invalid key: %s", fpr)
	}
	name := fpr[len(fpr)-16:]
	if l, _ := PgpKeys(); l != nil {
		for _, k := range l {
			if k.Fingerprint == fpr && len(k.UIDs) > 0 {
				name = safeFileName(k.UIDs[0])
			}
		}
	}
	dest := filepath.Join(folder, FreeName(Local{}, folder, name+".asc"))
	return dest, os.WriteFile(dest, out, 0o644)
}

func safeFileName(s string) string {
	s = strings.Map(func(r rune) rune {
		if r == '/' || r == '\\' || r == ':' || r == '<' || r == '>' || r == '"' || r == '|' || r == '?' || r == '*' || r < 32 {
			return -1
		}
		return r
	}, s)
	s = strings.TrimSpace(s)
	if s == "" || s == "." || s == ".." {
		return "chiave"
	}
	return s
}

// PgpGenerate crea una coppia di chiavi ed25519/cv25519 che scade fra due
// anni; la passphrase la chiede pinentry.
func PgpGenerate(name, email string) (string, error) {
	g := gpgPath()
	if g == "" {
		return "", gpgMissing()
	}
	name, email = strings.TrimSpace(name), strings.TrimSpace(email)
	if name == "" || strings.ContainsAny(name, "<>\n\r:") || !regexp.MustCompile(`^[^@\s<>]+@[^@\s<>]+\.[^@\s<>]+$`).MatchString(email) {
		return "", i18n.Errorf("a name and a valid email address are required")
	}
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Minute)
	defer cancel()
	uid := fmt.Sprintf("%s <%s>", name, email)
	out, err := exec.CommandContext(ctx, g, "--batch", "--no-tty", "--status-fd", "1", "--quick-generate-key", uid, "future-default", "default", "2y").CombinedOutput()
	if err != nil {
		return "", gpgError(string(out), err)
	}
	for _, r := range strings.Split(string(out), "\n") {
		if w := strings.Fields(strings.TrimPrefix(r, "[GNUPG:] ")); len(w) > 2 && w[0] == "KEY_CREATED" {
			return w[2], nil
		}
	}
	return "", nil
}

// GpgPath e GpgError per gli altri pacchetti (Impostazioni → Portachiavi).
func GpgPath() string { return gpgPath() }

// GpgError: un messaggio leggibile dall'uscita di gpg.
func GpgError(stderr string, err error) error { return gpgError(stderr, err) }

// FingerprintValido: un'impronta (o un id lungo) in esadecimale maiuscolo.
func FingerprintValido(s string) bool { return fingerprint.MatchString(s) }
