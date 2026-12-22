// Package sistema — Core:WM — Guido Cauli <guido.cauli@gmail.com>
//
// Data e ora, lingua e formati, utenti del sistema, per Impostazioni →
// Sistema. Data, ora e lingua passano da systemd (timedatectl, localectl:
// chiedono da sé l'autorizzazione con polkit). Gli utenti si leggono da
// /etc/passwd e /etc/group; aggiungerli, toglierli, cambiare password e
// diritti di amministratore si fa da root (corewmctl si rilancia con pkexec,
// una sola richiesta per operazione); le password passano da stdin.
package sistema

import (
	"bufio"
	"bytes"
	"context"
	"errors"
	"fmt"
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

func esegui(nome string, args ...string) (string, error) {
	ctx, stop := context.WithTimeout(context.Background(), 2*time.Minute)
	defer stop()
	c := exec.CommandContext(ctx, nome, args...)
	var out, er bytes.Buffer
	c.Stdout, c.Stderr = &out, &er
	if err := c.Run(); err != nil {
		msg := strings.TrimSpace(er.String())
		if i := strings.IndexByte(msg, '\n'); i > 0 {
			msg = msg[:i]
		}
		if msg == "" {
			msg = err.Error()
		}
		return out.String(), fmt.Errorf("%s: %s", nome, msg)
	}
	return out.String(), nil
}

// chiave=valore per riga (timedatectl show, localectl)
func coppie(s string) map[string]string {
	m := map[string]string{}
	for _, r := range strings.Split(s, "\n") {
		if i := strings.IndexByte(r, '='); i > 0 {
			m[strings.TrimSpace(r[:i])] = strings.TrimSpace(r[i+1:])
		}
	}
	return m
}

// --- data e ora ----------------------------------------------------------------

// Ora: lo stato di data e ora.
type Ora struct {
	Fuso         string `json:"timezone"`
	NTP          bool   `json:"ntp"`
	Sincro       bool   `json:"synced"`
	RTCLocale    bool   `json:"local_rtc"`
	Adesso       string `json:"now"`
	NTPPossibile bool   `json:"can_ntp"`
}

// LeggiOra: da timedatectl (o, senza systemd, dal sistema).
func LeggiOra() (Ora, error) {
	o := Ora{Adesso: time.Now().Format("2006-01-02 15:04:05")}
	out, err := esegui("timedatectl", "show")
	if err != nil {
		// senza systemd: il fuso da /etc/localtime
		if l, e := os.Readlink("/etc/localtime"); e == nil {
			if i := strings.Index(l, "zoneinfo/"); i >= 0 {
				o.Fuso = l[i+9:]
			}
		}
		return o, err
	}
	m := coppie(out)
	o.Fuso = m["Timezone"]
	o.NTP = m["NTP"] == "yes"
	o.Sincro = m["NTPSynchronized"] == "yes"
	o.RTCLocale = m["LocalRTC"] == "yes"
	o.NTPPossibile = m["CanNTP"] != "no"
	return o, nil
}

// Fusi: i fusi orari che si possono scegliere.
func Fusi() ([]string, error) {
	out, err := esegui("timedatectl", "list-timezones")
	if err == nil {
		return righe(out), nil
	}
	// senza systemd: da /usr/share/zoneinfo
	var l []string
	base := "/usr/share/zoneinfo"
	filepath.Walk(base, func(p string, i os.FileInfo, e error) error {
		if e != nil || i.IsDir() {
			return nil
		}
		r := strings.TrimPrefix(p, base+"/")
		if strings.Contains(r, "/") && !strings.HasPrefix(r, "posix/") && !strings.HasPrefix(r, "right/") && !strings.HasPrefix(r, "Etc/") && !strings.Contains(r, ".") {
			l = append(l, r)
		}
		return nil
	})
	sort.Strings(l)
	if len(l) == 0 {
		return nil, err
	}
	return append(l, "UTC"), nil
}

func righe(s string) []string {
	var l []string
	for _, r := range strings.Split(s, "\n") {
		if r = strings.TrimSpace(r); r != "" {
			l = append(l, r)
		}
	}
	return l
}

var reFuso = regexp.MustCompile(`^[A-Za-z0-9_+\-]+(/[A-Za-z0-9_+\-]+)*$`)

// ImpostaFuso, ImpostaNTP, ImpostaOra: timedatectl (polkit chiede la password).
func ImpostaFuso(f string) error {
	if !reFuso.MatchString(f) {
		return i18n.Errorf("invalid time zone: %s", f)
	}
	_, err := esegui("timedatectl", "set-timezone", f)
	return err
}

func ImpostaNTP(si bool) error {
	v := "false"
	if si {
		v = "true"
	}
	_, err := esegui("timedatectl", "set-ntp", v)
	return err
}

func ImpostaOra(s string) error {
	if _, err := time.Parse("2006-01-02 15:04:05", s); err != nil {
		if _, err := time.Parse("2006-01-02 15:04", s); err != nil {
			return i18n.Errorf("invalid date and time: %s (YYYY-MM-DD HH:MM)", s)
		}
	}
	_, err := esegui("timedatectl", "set-time", s)
	return err
}

// --- lingua e formati ------------------------------------------------------------

// Lingua del sistema.
type Lingua struct {
	Lang     string   `json:"lang"`
	Formati  string   `json:"formats"` // LC_TIME (e gli altri formati), "" = come la lingua
	Tastiera string   `json:"keymap"`  // console
	X11      string   `json:"x11_layout"`
	Locali   []string `json:"locales"`
}

// LeggiLingua: localectl status e list-locales.
func LeggiLingua() (Lingua, error) {
	var l Lingua
	out, err := esegui("localectl", "status")
	if err != nil {
		l.Lang = os.Getenv("LANG")
		l.Locali = localiSistema()
		return l, err
	}
	for _, r := range strings.Split(out, "\n") {
		r = strings.TrimSpace(r)
		switch {
		case strings.HasPrefix(r, "System Locale:"):
			r = strings.TrimSpace(strings.TrimPrefix(r, "System Locale:"))
			fallthrough
		case strings.HasPrefix(r, "LANG=") || strings.HasPrefix(r, "LC_"):
			if i := strings.IndexByte(r, '='); i > 0 {
				k, v := r[:i], r[i+1:]
				if k == "LANG" {
					l.Lang = v
				} else if k == "LC_TIME" {
					l.Formati = v
				}
			}
		case strings.HasPrefix(r, "VC Keymap:"):
			l.Tastiera = strings.TrimSpace(strings.TrimPrefix(r, "VC Keymap:"))
		case strings.HasPrefix(r, "X11 Layout:"):
			l.X11 = strings.TrimSpace(strings.TrimPrefix(r, "X11 Layout:"))
		}
	}
	if o, err := esegui("localectl", "list-locales"); err == nil {
		l.Locali = righe(o)
	} else {
		l.Locali = localiSistema()
	}
	return l, nil
}

// le locali generate (senza systemd: locale -a)
func localiSistema() []string {
	out, err := esegui("locale", "-a")
	if err != nil {
		return nil
	}
	var l []string
	for _, r := range righe(out) {
		if strings.Contains(strings.ToLower(r), "utf") {
			l = append(l, r)
		}
	}
	return l
}

var reLocale = regexp.MustCompile(`^[A-Za-z_]+(\.[A-Za-z0-9-]+)?(@[A-Za-z]+)?$`)

// ImpostaLingua: la lingua e, se diversa, i formati (data, numeri, valuta,
// misure, carta).
func ImpostaLingua(lang, formati string) error {
	if !reLocale.MatchString(lang) || (formati != "" && !reLocale.MatchString(formati)) {
		return i18n.Errorf("invalid locale: %s", lang+" "+formati)
	}
	args := []string{"set-locale", "LANG=" + lang}
	if formati != "" && formati != lang {
		for _, k := range []string{"LC_TIME", "LC_NUMERIC", "LC_MONETARY", "LC_MEASUREMENT", "LC_PAPER"} {
			args = append(args, k+"="+formati)
		}
	}
	_, err := esegui("localectl", args...)
	return err
}

var reMappa = regexp.MustCompile(`^[A-Za-z0-9_\-]+$`)

// ImpostaTastiera: la tastiera della console e del login (X11).
func ImpostaTastiera(layout string) error {
	if !reMappa.MatchString(layout) {
		return i18n.Errorf("invalid keyboard layout: %s", layout)
	}
	_, err := esegui("localectl", "set-x11-keymap", layout)
	return err
}

// --- utenti ------------------------------------------------------------------------

// Utente del sistema.
type Utente struct {
	Nome  string `json:"name"`
	Nome2 string `json:"full_name"`
	UID   int    `json:"uid"`
	Home  string `json:"home"`
	Shell string `json:"shell"`
	Admin bool   `json:"admin"`
	Io    bool   `json:"me"`
	Icona string `json:"icon,omitempty"`
}

// i gruppi degli amministratori (Arch, Fedora: wheel; Debian: sudo)
var gruppiAdmin = []string{"wheel", "sudo", "admin"}

// GruppoAdmin: quello che c'è sul sistema.
func GruppoAdmin(gruppo string) string {
	g := leggiGruppi(gruppo)
	for _, n := range gruppiAdmin {
		if _, ok := g[n]; ok {
			return n
		}
	}
	return "wheel"
}

func leggiGruppi(file string) map[string][]string {
	m := map[string][]string{}
	f, err := os.Open(file)
	if err != nil {
		return m
	}
	defer f.Close()
	s := bufio.NewScanner(f)
	for s.Scan() {
		c := strings.Split(s.Text(), ":")
		if len(c) < 4 {
			continue
		}
		var membri []string
		for _, x := range strings.Split(c[3], ",") {
			if x != "" {
				membri = append(membri, x)
			}
		}
		m[c[0]] = membri
	}
	return m
}

// Utenti: gli utenti «persone» (UID da 1000, con una shell vera).
func Utenti(passwd, group string) ([]Utente, error) {
	f, err := os.Open(passwd)
	if err != nil {
		return nil, err
	}
	defer f.Close()
	gr := leggiGruppi(group)
	admin := map[string]bool{}
	for _, n := range gruppiAdmin {
		for _, m := range gr[n] {
			admin[m] = true
		}
	}
	io := os.Getenv("USER")
	var out []Utente
	s := bufio.NewScanner(f)
	for s.Scan() {
		c := strings.Split(s.Text(), ":")
		if len(c) < 7 {
			continue
		}
		uid, _ := strconv.Atoi(c[2])
		if uid < 1000 || uid >= 60000 || strings.HasSuffix(c[6], "nologin") || strings.HasSuffix(c[6], "false") {
			if uid != 0 || c[0] != io {
				continue
			}
		}
		u := Utente{Nome: c[0], Nome2: strings.Split(c[4], ",")[0], UID: uid, Home: c[5], Shell: c[6], Admin: admin[c[0]] || uid == 0, Io: c[0] == io}
		for _, p := range []string{"/var/lib/AccountsService/icons/" + c[0], filepath.Join(c[5], ".face")} {
			if st, err := os.Stat(p); err == nil && !st.IsDir() {
				u.Icona = p
				break
			}
		}
		out = append(out, u)
	}
	return out, nil
}

var reNome = regexp.MustCompile(`^[a-z_][a-z0-9_-]{0,31}$`)

// ErrRoot: l'operazione va fatta da root.
var ErrRoot = errors.New("root required")

func serveRoot() error {
	if os.Geteuid() != 0 {
		return ErrRoot
	}
	return nil
}

func validaNome(n string) error {
	if !reNome.MatchString(n) {
		return i18n.Errorf("invalid user name: %s (lowercase letters, digits, _ and -)", n)
	}
	return nil
}

func validaCompleto(s string) error {
	if strings.ContainsAny(s, ":,\n") {
		return i18n.Errorf("the full name cannot contain : , or line breaks")
	}
	return nil
}

func validaPassword(p string) error {
	if p == "" || strings.ContainsAny(p, "\n:") {
		return i18n.Errorf("invalid password (empty, or with : or line breaks)")
	}
	return nil
}

// AggiungiUtente (da root): useradd con la home, password, amministratore.
func AggiungiUtente(nome, completo, password string, admin bool) error {
	if err := serveRoot(); err != nil {
		return err
	}
	if err := validaNome(nome); err != nil {
		return err
	}
	if err := validaCompleto(completo); err != nil {
		return err
	}
	if err := validaPassword(password); err != nil {
		return err
	}
	args := []string{"-m", "-s", "/bin/bash"}
	if completo != "" {
		args = append(args, "-c", completo)
	}
	if admin {
		args = append(args, "-G", GruppoAdmin("/etc/group"))
	}
	if _, err := esegui("useradd", append(args, "--", nome)...); err != nil {
		return err
	}
	if err := impostaPassword(nome, password); err != nil {
		// l'utente senza password non resta a metà
		esegui("userdel", "-r", nome)
		return err
	}
	return nil
}

func impostaPassword(nome, password string) error {
	c := exec.Command("chpasswd")
	c.Stdin = strings.NewReader(nome + ":" + password + "\n")
	var er bytes.Buffer
	c.Stderr = &er
	if err := c.Run(); err != nil {
		return fmt.Errorf("chpasswd: %s", strings.TrimSpace(er.String()))
	}
	return nil
}

// Password (da root).
func Password(nome, password string) error {
	if err := serveRoot(); err != nil {
		return err
	}
	if err := validaNome(nome); err != nil {
		return err
	}
	if err := validaPassword(password); err != nil {
		return err
	}
	return impostaPassword(nome, password)
}

// TogliUtente (da root); con home anche la cartella. Non sé stessi.
func TogliUtente(nome, chi string, home bool) error {
	if err := serveRoot(); err != nil {
		return err
	}
	if err := validaNome(nome); err != nil {
		return err
	}
	if nome == chi || nome == "root" {
		return i18n.Errorf("you cannot remove this user")
	}
	args := []string{}
	if home {
		args = append(args, "-r")
	}
	_, err := esegui("userdel", append(args, "--", nome)...)
	return err
}

// Amministratore (da root): nel gruppo degli amministratori o fuori.
func Amministratore(nome, chi string, si bool) error {
	if err := serveRoot(); err != nil {
		return err
	}
	if err := validaNome(nome); err != nil {
		return err
	}
	if !si && nome == chi {
		return i18n.Errorf("you cannot remove your own administrator rights")
	}
	g := GruppoAdmin("/etc/group")
	op := "-a"
	if !si {
		op = "-d"
	}
	_, err := esegui("gpasswd", op, nome, g)
	return err
}

// NomeCompleto (da root).
func NomeCompleto(nome, completo string) error {
	if err := serveRoot(); err != nil {
		return err
	}
	if err := validaNome(nome); err != nil {
		return err
	}
	if err := validaCompleto(completo); err != nil {
		return err
	}
	_, err := esegui("usermod", "-c", completo, "--", nome)
	return err
}
