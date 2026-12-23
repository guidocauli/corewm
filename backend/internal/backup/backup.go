// Package backup — Core:WM — Guido Cauli <guido.cauli@gmail.com>
//
// Backup con restic per Impostazioni → Backup: profili (repository, password,
// cartelle, esclusioni, conservazione, pianificazione), esecuzione con
// avanzamento, istantanee, contenuto, ripristino in una cartella nuova,
// verifica e sblocco. La pianificazione usa i timer utente di systemd
// (corewm-backup@NOME.timer). La password del repository sta in un file
// 0600 di Core:WM o in una voce di pass.
package backup

import (
	"bufio"
	"bytes"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path/filepath"
	"regexp"
	"sort"
	"strconv"
	"strings"
	"time"

	"corewm/internal/config"
	"corewm/internal/i18n"
	"corewm/internal/portachiavi"
	"corewm/internal/ssh"
)

// Tieni: quante istantanee conservare (restic forget --keep-…).
type Tieni struct {
	Giornaliere int `json:"daily"`
	Settimanali int `json:"weekly"`
	Mensili     int `json:"monthly"`
	Annuali     int `json:"yearly"`
}

// Profilo: un backup.
type Profilo struct {
	Nome       string   `json:"name"`
	Repository string   `json:"repository"`
	Password   string   `json:"password"` // "file" o "pass:VOCE"
	Sorgenti   []string `json:"sources"`
	Esclusi    []string `json:"excludes"`
	Pianifica  string   `json:"schedule"` // off, daily, weekly
	Tieni      Tieni    `json:"keep"`
}

// Esito: com'è andata l'ultima esecuzione.
type Esito struct {
	Quando     time.Time `json:"time"`
	OK         bool      `json:"ok"`
	Errore     string    `json:"error,omitempty"`
	Avviso     string    `json:"warning,omitempty"` // riuscito, ma non del tutto
	Istantanea string    `json:"snapshot,omitempty"`
	Nuovi      int64     `json:"files_new"`
	Cambiati   int64     `json:"files_changed"`
	Aggiunti   int64     `json:"data_added"`
	Durata     float64   `json:"duration"`
}

// Stato di un profilo per la pagina.
type Stato struct {
	Profilo
	Chiave   bool   `json:"has_password"` // la password c'è (file presente o voce di pass)
	Ultimo   *Esito `json:"last,omitempty"`
	Prossimo string `json:"next,omitempty"` // prossima esecuzione pianificata
}

var nomeValido = regexp.MustCompile(`^[A-Za-z0-9][A-Za-z0-9_-]{0,39}$`)

// TieniDefault: 7 giornaliere, 4 settimanali, 6 mensili, 2 annuali.
var TieniDefault = Tieni{7, 4, 6, 2}

// EsclusiDefault: cache e cestino.
var EsclusiDefault = []string{"~/.cache", "~/.local/share/Trash", "node_modules", ".venv", "*.tmp"}

func fileProfili() string { return config.Path("backup.json") }

func cartellaChiavi() string { return config.Path("backup") }

func cartellaStato() string {
	d := os.Getenv("XDG_STATE_HOME")
	if d == "" {
		home, _ := os.UserHomeDir()
		d = filepath.Join(home, ".local", "state")
	}
	return filepath.Join(d, "corewm", "backup")
}

// Profili letti da backup.json.
func Profili() ([]Profilo, error) {
	b, err := os.ReadFile(fileProfili())
	if errors.Is(err, os.ErrNotExist) {
		return []Profilo{}, nil
	}
	if err != nil {
		return nil, err
	}
	var l []Profilo
	if err := json.Unmarshal(b, &l); err != nil {
		return nil, i18n.Errorf("backup.json: %v", err)
	}
	return l, nil
}

func scriviProfili(l []Profilo) error {
	b, _ := json.MarshalIndent(l, "", "  ")
	if err := os.MkdirAll(filepath.Dir(fileProfili()), 0o755); err != nil {
		return err
	}
	tmp := fileProfili() + ".tmp"
	if err := os.WriteFile(tmp, append(b, '\n'), 0o600); err != nil {
		return err
	}
	return os.Rename(tmp, fileProfili())
}

// Trova un profilo per nome.
func Trova(nome string) (Profilo, error) {
	l, err := Profili()
	if err != nil {
		return Profilo{}, err
	}
	for _, p := range l {
		if p.Nome == nome {
			return p, nil
		}
	}
	return Profilo{}, i18n.Errorf("no backup named %s", nome)
}

var repoValido = regexp.MustCompile(`^(/|~/|sftp:|rest:|rclone:|s3:|b2:|azure:|gs:|swift:)[^\n\x00]*$`)

// Valida un profilo (e lo completa con i valori di default).
func (p *Profilo) Valida() error {
	if !nomeValido.MatchString(p.Nome) {
		return i18n.Errorf("invalid backup name: %s (letters, digits, _ and -)", p.Nome)
	}
	p.Repository = strings.TrimSpace(p.Repository)
	if !repoValido.MatchString(p.Repository) || strings.HasPrefix(p.Repository, "-") {
		return i18n.Errorf("invalid repository: %s (a folder, sftp:, rest:, rclone:, s3:…)", p.Repository)
	}
	switch {
	case p.Password == "", p.Password == "file":
		p.Password = "file"
	case strings.HasPrefix(p.Password, "pass:"):
		v := strings.TrimPrefix(p.Password, "pass:")
		// restic divide il comando agli spazi: niente spazi nella voce
		if !portachiavi.VoceValida(v) || strings.Contains(v, " ") {
			return i18n.Errorf("invalid pass entry: %s", v)
		}
	default:
		return i18n.Errorf("password: file or pass:ENTRY")
	}
	var s []string
	for _, x := range p.Sorgenti {
		if x = strings.TrimSpace(x); x == "" {
			continue
		}
		if !strings.HasPrefix(x, "/") && !strings.HasPrefix(x, "~/") && x != "~" {
			return i18n.Errorf("invalid folder: %s (absolute or ~/…)", x)
		}
		s = append(s, x)
	}
	if len(s) == 0 {
		return i18n.Errorf("at least one folder to back up")
	}
	p.Sorgenti = s
	var e []string
	for _, x := range p.Esclusi {
		if x = strings.TrimSpace(x); x != "" && !strings.ContainsAny(x, "\n\x00") {
			e = append(e, x)
		}
	}
	p.Esclusi = e
	switch p.Pianifica {
	case "", "off":
		p.Pianifica = "off"
	case "daily", "weekly":
	default:
		return i18n.Errorf("schedule: off, daily or weekly")
	}
	if p.Tieni == (Tieni{}) {
		p.Tieni = TieniDefault
	}
	for _, n := range []int{p.Tieni.Giornaliere, p.Tieni.Settimanali, p.Tieni.Mensili, p.Tieni.Annuali} {
		if n < 0 || n > 1000 {
			return i18n.Errorf("keep: from 0 to 1000")
		}
	}
	return nil
}

// Salva un profilo (nuovo o cambiato) e ne aggiorna la pianificazione.
func Salva(p Profilo) error {
	if err := p.Valida(); err != nil {
		return err
	}
	l, err := Profili()
	if err != nil {
		return err
	}
	trovato := false
	for i := range l {
		if l[i].Nome == p.Nome {
			l[i] = p
			trovato = true
		}
	}
	if !trovato {
		l = append(l, p)
	}
	sort.Slice(l, func(i, j int) bool { return l[i].Nome < l[j].Nome })
	if err := scriviProfili(l); err != nil {
		return err
	}
	return Pianifica(p)
}

// Togli un profilo e il suo timer. Il repository e la password restano:
// senza la password le istantanee non si leggono più.
func Togli(nome string) error {
	l, err := Profili()
	if err != nil {
		return err
	}
	n := l[:0]
	var tolto *Profilo
	for _, p := range l {
		if p.Nome == nome {
			p := p
			tolto = &p
			continue
		}
		n = append(n, p)
	}
	if tolto == nil {
		return i18n.Errorf("no backup named %s", nome)
	}
	tolto.Pianifica = "off"
	_ = Pianifica(*tolto)
	return scriviProfili(n)
}

// --- password -----------------------------------------------------------------------

func fileChiave(nome string) string { return filepath.Join(cartellaChiavi(), nome+".key") }

// ImpostaPassword scrive la password del repository nel file 0600 del profilo.
func ImpostaPassword(nome, pw string) error {
	if !nomeValido.MatchString(nome) {
		return i18n.Errorf("invalid backup name: %s (letters, digits, _ and -)", nome)
	}
	pw = strings.TrimRight(pw, "\r\n")
	if len(pw) < 8 || strings.ContainsAny(pw, "\n\x00") {
		return i18n.Errorf("the repository password needs at least 8 characters")
	}
	if err := os.MkdirAll(cartellaChiavi(), 0o700); err != nil {
		return err
	}
	tmp := fileChiave(nome) + ".tmp"
	if err := os.WriteFile(tmp, []byte(pw+"\n"), 0o600); err != nil {
		return err
	}
	return os.Rename(tmp, fileChiave(nome))
}

func haPassword(p Profilo) bool {
	if p.Password == "file" {
		_, err := os.Stat(fileChiave(p.Nome))
		return err == nil
	}
	v := strings.TrimPrefix(p.Password, "pass:")
	_, err := os.Stat(filepath.Join(portachiavi.CartellaPass(), v+".gpg"))
	return err == nil
}

// --- restic ---------------------------------------------------------------------------

// Presente: restic installato
func Presente() bool { _, err := exec.LookPath("restic"); return err == nil }

func espandi(p string) string {
	home, _ := os.UserHomeDir()
	if p == "~" {
		return home
	}
	if strings.HasPrefix(p, "~/") {
		return filepath.Join(home, p[2:])
	}
	return p
}

// ambiente per restic: repository, password, agente SSH per sftp
func ambiente(p Profilo) []string {
	env := append(os.Environ(), "RESTIC_REPOSITORY="+espandi(p.Repository), "LC_ALL=C", "RESTIC_PROGRESS_FPS=2")
	if p.Password == "file" {
		env = append(env, "RESTIC_PASSWORD_FILE="+fileChiave(p.Nome))
	} else {
		env = append(env, "RESTIC_PASSWORD_COMMAND=pass show "+strings.TrimPrefix(p.Password, "pass:"))
	}
	if strings.HasPrefix(p.Repository, "sftp:") {
		if s, err := ssh.EnsureAgent(); err == nil {
			env = append(env, "SSH_AUTH_SOCK="+s)
		}
	}
	return env
}

// comando restic che, annullato, riceve SIGINT: toglie il suo lock dal
// repository (ucciso, lo lascerebbe) e poi esce.
func comando(ctx context.Context, p Profilo, arg ...string) *exec.Cmd {
	c := exec.CommandContext(ctx, "restic", arg...)
	c.Env = ambiente(p)
	c.Cancel = func() error { return c.Process.Signal(os.Interrupt) }
	c.WaitDelay = 20 * time.Second
	return c
}

func restic(ctx context.Context, p Profilo, arg ...string) ([]byte, error) {
	if !Presente() {
		return nil, i18n.Errorf("%s is not installed", "restic")
	}
	if !haPassword(p) {
		return nil, i18n.Errorf("the repository password is not set")
	}
	c := comando(ctx, p, arg...)
	var out, errb bytes.Buffer
	c.Stdout, c.Stderr = &out, &errb
	if err := c.Run(); err != nil {
		if ctx.Err() != nil {
			return out.Bytes(), erroreAnnullato(ctx)
		}
		return out.Bytes(), erroreRestic(errb.String(), err)
	}
	return out.Bytes(), nil
}

func erroreAnnullato(ctx context.Context) error {
	if errors.Is(ctx.Err(), context.DeadlineExceeded) {
		return i18n.Errorf("restic did not answer in time")
	}
	return i18n.Errorf("canceled")
}

// erroreRestic: l'ultima riga utile, con i casi più comuni tradotti
func erroreRestic(stderr string, err error) error {
	switch {
	case strings.Contains(stderr, "wrong password"):
		return i18n.Errorf("wrong repository password")
	case strings.Contains(stderr, "repository does not exist"), strings.Contains(stderr, "Is there a repository at the following location"):
		return i18n.Errorf("the repository does not exist: initialize it")
	case strings.Contains(stderr, "repository is already locked"):
		return i18n.Errorf("the repository is locked by another operation (Unlock if none is running)")
	}
	righe := strings.Split(strings.TrimSpace(stderr), "\n")
	for i := len(righe) - 1; i >= 0; i-- {
		if r := strings.TrimSpace(righe[i]); r != "" && !strings.HasPrefix(r, "{") {
			return errors.New(strings.TrimPrefix(r, "Fatal: "))
		}
	}
	return err
}

// Inizializza il repository, o verifica che esista già e che la password sia giusta.
func Inizializza(p Profilo) (bool, error) {
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
	defer cancel()
	if _, err := restic(ctx, p, "cat", "config"); err == nil {
		return false, nil
	} else if strings.Contains(err.Error(), "password") {
		return false, err
	}
	_, err := restic(ctx, p, "init")
	return err == nil, err
}

// Avanzamento di un backup (dai messaggi JSON di restic).
type Avanzamento struct {
	Percento  float64 `json:"percent"`
	File      int64   `json:"files_done"`
	FileTot   int64   `json:"total_files"`
	Byte      int64   `json:"bytes_done"`
	ByteTot   int64   `json:"total_bytes"`
	Rimanenti int64   `json:"seconds_remaining"`
}

// Esegui il backup e poi la pulizia secondo la conservazione; scrive
// l'esito. avanza riceve l'avanzamento (al più due volte al secondo).
func Esegui(ctx context.Context, p Profilo, avanza func(Avanzamento)) (Esito, error) {
	e := Esito{Quando: time.Now()}
	err := esegui(ctx, p, &e, avanza)
	if err != nil {
		e.Errore = err.Error()
	} else {
		e.OK = true
	}
	e.Durata = time.Since(e.Quando).Seconds()
	salvaEsito(p.Nome, e)
	return e, err
}

func esegui(ctx context.Context, p Profilo, e *Esito, avanza func(Avanzamento)) error {
	if !Presente() {
		return i18n.Errorf("%s is not installed", "restic")
	}
	if !haPassword(p) {
		return i18n.Errorf("the repository password is not set")
	}
	a := []string{"backup", "--json", "--exclude-caches", "--tag", "corewm"}
	for _, x := range p.Esclusi {
		a = append(a, "--exclude", espandi(x))
	}
	a = append(a, "--")
	for _, s := range p.Sorgenti {
		a = append(a, espandi(s))
	}
	c := comando(ctx, p, a...)
	var errb bytes.Buffer
	c.Stderr = &errb
	out, err := c.StdoutPipe()
	if err != nil {
		return err
	}
	if err := c.Start(); err != nil {
		return err
	}
	leggiMessaggi(out, e, avanza)
	werr := c.Wait()
	// 3: alcuni file non si leggevano, ma l'istantanea c'è
	if ctx.Err() != nil {
		return erroreAnnullato(ctx)
	}
	if werr != nil {
		var ee *exec.ExitError
		if !(errors.As(werr, &ee) && ee.ExitCode() == 3 && e.Istantanea != "") {
			return erroreRestic(errb.String(), werr)
		}
		e.Avviso = i18n.Sprintf("some files could not be read and are not in the snapshot")
	}
	if t := argTieni(p.Tieni); len(t) > 0 {
		if _, err := restic(ctx, p, append([]string{"forget", "--prune", "--tag", "corewm", "--group-by", "host,paths"}, t...)...); err != nil {
			return i18n.Errorf("backup done, cleanup failed: %v", err)
		}
	}
	return nil
}

func leggiMessaggi(r io.Reader, e *Esito, avanza func(Avanzamento)) {
	sc := bufio.NewScanner(r)
	sc.Buffer(make([]byte, 64*1024), 4*1024*1024)
	for sc.Scan() {
		var m struct {
			Tipo        string  `json:"message_type"`
			Percento    float64 `json:"percent_done"`
			FileTot     int64   `json:"total_files"`
			File        int64   `json:"files_done"`
			ByteTot     int64   `json:"total_bytes"`
			Byte        int64   `json:"bytes_done"`
			Rimanenti   int64   `json:"seconds_remaining"`
			Nuovi       int64   `json:"files_new"`
			Cambiati    int64   `json:"files_changed"`
			Aggiunti    int64   `json:"data_added"`
			Istantanea  string  `json:"snapshot_id"`
			Descrizione string  `json:"error"`
		}
		if json.Unmarshal(sc.Bytes(), &m) != nil {
			continue
		}
		switch m.Tipo {
		case "status":
			if avanza != nil {
				avanza(Avanzamento{m.Percento, m.File, m.FileTot, m.Byte, m.ByteTot, m.Rimanenti})
			}
		case "summary":
			e.Nuovi, e.Cambiati, e.Aggiunti = m.Nuovi, m.Cambiati, m.Aggiunti
			if len(m.Istantanea) > 8 {
				e.Istantanea = m.Istantanea[:8]
			} else {
				e.Istantanea = m.Istantanea
			}
		}
	}
}

func argTieni(t Tieni) []string {
	var a []string
	for _, x := range []struct {
		f string
		n int
	}{{"--keep-daily", t.Giornaliere}, {"--keep-weekly", t.Settimanali}, {"--keep-monthly", t.Mensili}, {"--keep-yearly", t.Annuali}} {
		if x.n > 0 {
			a = append(a, x.f, strconv.Itoa(x.n))
		}
	}
	return a
}

func fileEsito(nome string) string { return filepath.Join(cartellaStato(), nome+".json") }

func salvaEsito(nome string, e Esito) {
	_ = os.MkdirAll(cartellaStato(), 0o700)
	b, _ := json.Marshal(e)
	_ = os.WriteFile(fileEsito(nome), b, 0o600)
}

func leggiEsito(nome string) *Esito {
	b, err := os.ReadFile(fileEsito(nome))
	if err != nil {
		return nil
	}
	var e Esito
	if json.Unmarshal(b, &e) != nil {
		return nil
	}
	return &e
}

// Stati: i profili con password, ultimo esito e prossima esecuzione.
func Stati() ([]Stato, error) {
	l, err := Profili()
	if err != nil {
		return nil, err
	}
	r := make([]Stato, 0, len(l))
	aggiornaServizio(l)
	for _, p := range l {
		s := Stato{Profilo: p, Chiave: haPassword(p), Ultimo: leggiEsito(p.Nome)}
		if p.Pianifica != "off" {
			s.Prossimo = prossimo(p.Nome)
		}
		r = append(r, s)
	}
	return r, nil
}

// Istantanea: una istantanea del repository.
type Istantanea struct {
	ID       string    `json:"id"`
	Quando   time.Time `json:"time"`
	Host     string    `json:"hostname"`
	Percorsi []string  `json:"paths"`
	Tag      []string  `json:"tags"`
}

// Istantanee del repository, dalla più recente.
func Istantanee(p Profilo) ([]Istantanea, error) {
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
	defer cancel()
	out, err := restic(ctx, p, "snapshots", "--json")
	if err != nil {
		return nil, err
	}
	var l []struct {
		ID       string    `json:"short_id"`
		Quando   time.Time `json:"time"`
		Host     string    `json:"hostname"`
		Percorsi []string  `json:"paths"`
		Tag      []string  `json:"tags"`
	}
	if err := json.Unmarshal(out, &l); err != nil {
		return nil, err
	}
	r := make([]Istantanea, 0, len(l))
	for _, s := range l {
		r = append(r, Istantanea{s.ID, s.Quando, s.Host, s.Percorsi, s.Tag})
	}
	sort.Slice(r, func(i, j int) bool { return r[i].Quando.After(r[j].Quando) })
	return r, nil
}

var idIstantanea = regexp.MustCompile(`^([0-9a-f]{8,64}|latest)$`)

// Voce: un file o una cartella di un'istantanea.
type Voce struct {
	Nome     string `json:"name"`
	Percorso string `json:"path"`
	Tipo     string `json:"type"` // dir, file, symlink
	Byte     int64  `json:"size"`
}

// Contenuto di una cartella di un'istantanea (non ricorsivo).
func Contenuto(p Profilo, id, cartella string) ([]Voce, error) {
	if !idIstantanea.MatchString(id) {
		return nil, i18n.Errorf("invalid snapshot: %s", id)
	}
	if cartella == "" {
		cartella = "/"
	}
	if !strings.HasPrefix(cartella, "/") || strings.Contains(cartella, "\n") {
		return nil, i18n.Errorf("invalid folder: %s (absolute or ~/…)", cartella)
	}
	ctx, cancel := context.WithTimeout(context.Background(), 2*time.Minute)
	defer cancel()
	out, err := restic(ctx, p, "ls", "--json", id, "--", cartella)
	if err != nil {
		return nil, err
	}
	return leggiLs(out, cartella), nil
}

func leggiLs(out []byte, cartella string) []Voce {
	r := []Voce{}
	pulita := filepath.Clean(cartella)
	for _, riga := range bytes.Split(out, []byte("\n")) {
		var v struct {
			Tipo     string `json:"type"`
			Nome     string `json:"name"`
			Percorso string `json:"path"`
			Byte     int64  `json:"size"`
			Struct   string `json:"struct_type"`
		}
		if json.Unmarshal(riga, &v) != nil || v.Struct != "node" {
			continue
		}
		// solo il contenuto diretto della cartella
		if filepath.Clean(v.Percorso) == pulita || filepath.Dir(v.Percorso) != pulita {
			continue
		}
		r = append(r, Voce{v.Nome, v.Percorso, v.Tipo, v.Byte})
	}
	sort.SliceStable(r, func(i, j int) bool {
		if (r[i].Tipo == "dir") != (r[j].Tipo == "dir") {
			return r[i].Tipo == "dir"
		}
		return strings.ToLower(r[i].Nome) < strings.ToLower(r[j].Nome)
	})
	return r
}

// Ripristina un'istantanea (o solo un percorso) in una cartella nuova:
// mai sopra i file attuali. Restituisce la cartella.
func Ripristina(ctx context.Context, p Profilo, id, percorso, destinazione string) (string, error) {
	if !idIstantanea.MatchString(id) {
		return "", i18n.Errorf("invalid snapshot: %s", id)
	}
	if percorso != "" && (!strings.HasPrefix(percorso, "/") || strings.Contains(percorso, "\n")) {
		return "", i18n.Errorf("invalid folder: %s (absolute or ~/…)", percorso)
	}
	if destinazione == "" {
		home, _ := os.UserHomeDir()
		destinazione = filepath.Join(home, i18n.T("cli.restore_folder")+" "+p.Nome+" "+time.Now().Format("2006-01-02 15.04.05"))
	}
	destinazione = espandi(destinazione)
	if !filepath.IsAbs(destinazione) {
		return "", i18n.Errorf("invalid folder: %s (absolute or ~/…)", destinazione)
	}
	if voci, err := os.ReadDir(destinazione); err == nil && len(voci) > 0 {
		return "", i18n.Errorf("the folder %s is not empty", destinazione)
	}
	a := []string{"restore", id, "--target", destinazione}
	if percorso != "" && percorso != "/" {
		a = append(a, "--include", senzaCaratteriJolly(percorso))
	}
	if _, err := restic(ctx, p, a...); err != nil {
		return "", err
	}
	return destinazione, nil
}

// senzaCaratteriJolly: --include è un modello; un percorso con *, ? o [
// vale alla lettera (altrimenti non trova nulla, o troppo).
func senzaCaratteriJolly(p string) string {
	return strings.NewReplacer(`\`, `\\`, `*`, `\*`, `?`, `\?`, `[`, `\[`).Replace(p)
}

// Verifica l'integrità del repository (restic check); restituisce il riepilogo.
func Verifica(ctx context.Context, p Profilo) (string, error) {
	out, err := restic(ctx, p, "check")
	return strings.TrimSpace(string(out)), err
}

// Sblocca toglie i lock rimasti da operazioni interrotte.
func Sblocca(p Profilo) error {
	ctx, cancel := context.WithTimeout(context.Background(), time.Minute)
	defer cancel()
	_, err := restic(ctx, p, "unlock")
	return err
}

// --- pianificazione (timer utente di systemd) ------------------------------------------

func cartellaUnita() string {
	d := os.Getenv("XDG_CONFIG_HOME")
	if d == "" {
		home, _ := os.UserHomeDir()
		d = filepath.Join(home, ".config")
	}
	return filepath.Join(d, "systemd", "user")
}

// UscitaBatteria: il codice con cui un backup pianificato rinuncia perché il
// portatile è a batteria (EX_TEMPFAIL).
const UscitaBatteria = 75

var alimentazione = "/sys/class/power_supply"

// ABatteria: c'è un alimentatore e nessuno è collegato.
func ABatteria() bool {
	voci, _ := filepath.Glob(filepath.Join(alimentazione, "*", "online"))
	visti := false
	for _, f := range voci {
		tipo, _ := os.ReadFile(filepath.Join(filepath.Dir(f), "type"))
		if t := strings.TrimSpace(string(tipo)); t != "Mains" && t != "USB" {
			continue
		}
		b, err := os.ReadFile(f)
		if err != nil {
			continue
		}
		if strings.TrimSpace(string(b)) != "0" {
			return false
		}
		visti = true
	}
	return visti
}

// Unità: il servizio (modello) e il timer di un profilo.
func Unita(p Profilo, corewmctl string) (servizio, timer string) {
	servizio = fmt.Sprintf(`# Core:WM — Guido Cauli <guido.cauli@gmail.com>
# Backup con restic: un'esecuzione del profilo %%i (Impostazioni → Backup)
[Unit]
Description=Core:WM backup %%i
StartLimitIntervalSec=0

[Service]
Type=oneshot
ExecStart=%s backup run %%i --notify
# a batteria esce con %d e si riprova finché non torna la corrente (una
# Condition salterebbe il backup fino alla prossima volta)
RestartForceExitStatus=%d
RestartSec=10min
Nice=10
IOSchedulingClass=idle
`, corewmctl, UscitaBatteria, UscitaBatteria)
	quando := "daily"
	if p.Pianifica == "weekly" {
		quando = "weekly"
	}
	timer = fmt.Sprintf(`# Core:WM — Guido Cauli <guido.cauli@gmail.com>
[Unit]
Description=Core:WM backup %s (%s)

[Timer]
OnCalendar=%s
Persistent=true
RandomizedDelaySec=30min
Unit=corewm-backup@%s.service

[Install]
WantedBy=timers.target
`, p.Nome, quando, quando, p.Nome)
	return
}

func systemctl(arg ...string) error {
	out, err := exec.Command("systemctl", append([]string{"--user"}, arg...)...).CombinedOutput()
	if err != nil {
		return fmt.Errorf("systemctl %s: %s", strings.Join(arg, " "), strings.TrimSpace(string(out)))
	}
	return nil
}

// aggiornaServizio riscrive il servizio dei profili pianificati se non è
// quello di adesso (corewmctl spostato da ~/.local a /usr con i pacchetti,
// versione nuova): il timer lancerebbe un programma che non c'è più.
func aggiornaServizio(l []Profilo) {
	self, err := os.Executable()
	if err != nil {
		return
	}
	for _, p := range l {
		if p.Pianifica == "off" || p.Pianifica == "" {
			continue
		}
		f := filepath.Join(cartellaUnita(), "corewm-backup@.service")
		srv, _ := Unita(p, self)
		if b, err := os.ReadFile(f); err != nil || string(b) == srv {
			return
		}
		if os.WriteFile(f, []byte(srv), 0o644) == nil {
			_ = systemctl("daemon-reload")
		}
		return
	}
}

// Pianifica attiva, cambia o spegne il timer del profilo.
func Pianifica(p Profilo) error {
	timer := filepath.Join(cartellaUnita(), "corewm-backup@"+p.Nome+".timer")
	nomeTimer := "corewm-backup@" + p.Nome + ".timer"
	if p.Pianifica == "off" || p.Pianifica == "" {
		if _, err := os.Stat(timer); err != nil {
			return nil
		}
		_ = systemctl("disable", "--now", nomeTimer)
		os.Remove(timer)
		_ = systemctl("daemon-reload")
		return nil
	}
	if _, err := exec.LookPath("systemctl"); err != nil {
		return i18n.Errorf("scheduling needs systemd (systemctl --user)")
	}
	self, err := os.Executable()
	if err != nil {
		return err
	}
	srv, tim := Unita(p, self)
	if err := os.MkdirAll(cartellaUnita(), 0o755); err != nil {
		return err
	}
	if err := os.WriteFile(filepath.Join(cartellaUnita(), "corewm-backup@.service"), []byte(srv), 0o644); err != nil {
		return err
	}
	if err := os.WriteFile(timer, []byte(tim), 0o644); err != nil {
		return err
	}
	if err := systemctl("daemon-reload"); err != nil {
		return err
	}
	return systemctl("enable", "--now", nomeTimer)
}

// prossimo: la prossima esecuzione del timer ("" se non si sa)
func prossimo(nome string) string {
	out, err := exec.Command("systemctl", "--user", "show", "corewm-backup@"+nome+".timer", "-p", "NextElapseUSecRealtime", "--value").Output()
	if err != nil {
		return ""
	}
	v := strings.TrimSpace(string(out))
	if v == "" || v == "n/a" || v == "0" {
		return ""
	}
	return v
}
