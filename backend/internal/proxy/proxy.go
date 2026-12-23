// Package proxy — Core:WM — Guido Cauli <guido.cauli@gmail.com>
//
// Il proxy di sistema: nessuno, manuale (HTTP, HTTPS, FTP, SOCKS e le
// eccezioni) o automatico (un file PAC). La scelta sta in
// ~/.config/corewm/proxy.json e si porta:
//   - alle app avviate da Core:WM (le variabili http_proxy & c.);
//   - alle sessioni nuove e ai servizi utente (~/.config/environment.d,
//     systemctl --user set-environment, dbus-update-activation-environment);
//   - alle app GNOME/GTK, Firefox e Chromium (gsettings
//     org.gnome.system.proxy, che vale anche per il PAC).
package proxy

import (
	"encoding/json"
	"errors"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strconv"
	"strings"

	"corewm/internal/i18n"
)

// Proxy: la configurazione.
type Proxy struct {
	Modo    string `json:"mode"` // none, manual, auto
	HTTP    string `json:"http,omitempty"`
	HTTPS   string `json:"https,omitempty"`
	FTP     string `json:"ftp,omitempty"`
	SOCKS   string `json:"socks,omitempty"`
	Esclusi string `json:"no_proxy,omitempty"` // host separati da virgole
	PAC     string `json:"pac,omitempty"`
}

func cartella() string {
	d := os.Getenv("XDG_CONFIG_HOME")
	if d == "" {
		h, _ := os.UserHomeDir()
		d = filepath.Join(h, ".config")
	}
	return d
}

func fileJSON() string { return filepath.Join(cartella(), "corewm", "proxy.json") }

// FileAmbiente: le variabili per le sessioni nuove (systemd environment.d).
func FileAmbiente() string { return filepath.Join(cartella(), "environment.d", "90-corewm-proxy.conf") }

// Leggi la configurazione (nessun proxy se non c'è).
func Leggi() Proxy {
	p := Proxy{Modo: "none"}
	b, err := os.ReadFile(fileJSON())
	if err == nil {
		json.Unmarshal(b, &p)
	}
	if p.Modo == "" {
		p.Modo = "none"
	}
	return p
}

// normalizza «host:porta» in un URL (con lo schema adatto)
func normalizza(v, schema string) (string, error) {
	v = strings.TrimSpace(v)
	if v == "" {
		return "", nil
	}
	if !strings.Contains(v, "://") {
		v = schema + "://" + v
	}
	u, err := url.Parse(v)
	if err != nil || u.Hostname() == "" {
		return "", i18n.Errorf("invalid proxy address: %s", v)
	}
	if p := u.Port(); p != "" {
		if n, err := strconv.Atoi(p); err != nil || n < 1 || n > 65535 {
			return "", i18n.Errorf("invalid proxy address: %s", v)
		}
	}
	if strings.ContainsAny(v, " \n\"'") {
		return "", i18n.Errorf("invalid proxy address: %s", v)
	}
	return strings.TrimRight(v, "/"), nil
}

// Valida e normalizza.
func (p *Proxy) Valida() error {
	switch p.Modo {
	case "none":
		*p = Proxy{Modo: "none", Esclusi: p.Esclusi}
	case "manual":
		var err error
		if p.HTTP, err = normalizza(p.HTTP, "http"); err != nil {
			return err
		}
		if p.HTTPS, err = normalizza(p.HTTPS, "http"); err != nil {
			return err
		}
		if p.FTP, err = normalizza(p.FTP, "http"); err != nil {
			return err
		}
		if p.SOCKS, err = normalizza(p.SOCKS, "socks5"); err != nil {
			return err
		}
		if p.HTTP == "" && p.HTTPS == "" && p.FTP == "" && p.SOCKS == "" {
			return i18n.Errorf("no proxy address")
		}
		p.PAC = ""
	case "auto":
		p.PAC = strings.TrimSpace(p.PAC)
		u, err := url.Parse(p.PAC)
		if err != nil || (u.Scheme != "http" && u.Scheme != "https" && u.Scheme != "file") || strings.ContainsAny(p.PAC, " \n\"'") {
			return i18n.Errorf("invalid PAC address: %s", p.PAC)
		}
		p.HTTP, p.HTTPS, p.FTP, p.SOCKS = "", "", "", ""
	default:
		return i18n.Errorf("proxy mode: none, manual or auto")
	}
	var es []string
	for _, h := range strings.FieldsFunc(p.Esclusi, func(r rune) bool { return r == ',' || r == ' ' || r == '\n' }) {
		if strings.ContainsAny(h, "\"'") {
			return i18n.Errorf("invalid proxy exception: %s", h)
		}
		es = append(es, h)
	}
	p.Esclusi = strings.Join(es, ",")
	return nil
}

// Variabili: le variabili d'ambiente (minuscole e maiuscole); vuote se
// non c'è un proxy manuale.
func (p Proxy) Variabili() map[string]string {
	v := map[string]string{}
	if p.Modo != "manual" {
		return v
	}
	metti := func(k, x string) {
		if x != "" {
			v[k] = x
			v[strings.ToUpper(k)] = x
		}
	}
	metti("http_proxy", p.HTTP)
	metti("https_proxy", p.HTTPS)
	metti("ftp_proxy", p.FTP)
	if p.SOCKS != "" {
		metti("all_proxy", p.SOCKS)
	}
	es := p.Esclusi
	if es == "" {
		es = "localhost,127.0.0.1,::1"
	}
	metti("no_proxy", es)
	return v
}

// TutteLeChiavi: le variabili che il proxy può impostare (per toglierle).
var TutteLeChiavi = []string{"http_proxy", "https_proxy", "ftp_proxy", "all_proxy", "no_proxy",
	"HTTP_PROXY", "HTTPS_PROXY", "FTP_PROXY", "ALL_PROXY", "NO_PROXY"}

// Ambiente: env con le variabili del proxy (quelle vecchie tolte), per le
// app avviate da Core:WM.
func Ambiente(env []string) []string {
	// mai configurato da qui: l'ambiente resta com'è
	if _, err := os.Stat(fileJSON()); err != nil {
		return env
	}
	p := Leggi()
	via := map[string]bool{}
	for _, k := range TutteLeChiavi {
		via[k] = true
	}
	out := env[:0:0]
	for _, e := range env {
		if i := strings.IndexByte(e, '='); i > 0 && via[e[:i]] {
			continue
		}
		out = append(out, e)
	}
	v := p.Variabili()
	chiavi := make([]string, 0, len(v))
	for k := range v {
		chiavi = append(chiavi, k)
	}
	sort.Strings(chiavi)
	for _, k := range chiavi {
		out = append(out, k+"="+v[k])
	}
	return out
}

// Salva e applica. Restituisce gli avvisi (gsettings o systemd che mancano).
func Salva(p Proxy) ([]string, error) {
	if err := p.Valida(); err != nil {
		return nil, err
	}
	if err := os.MkdirAll(filepath.Dir(fileJSON()), 0o755); err != nil {
		return nil, err
	}
	b, _ := json.MarshalIndent(p, "", "  ")
	if err := scrivi(fileJSON(), append(b, '\n')); err != nil {
		return nil, err
	}
	var avvisi []string
	// sessioni nuove
	v := p.Variabili()
	if len(v) == 0 {
		if err := os.Remove(FileAmbiente()); err != nil && !errors.Is(err, os.ErrNotExist) {
			return nil, err
		}
	} else {
		var sb strings.Builder
		sb.WriteString("# Core:WM — proxy di sistema (Impostazioni → Rete). Generato: non modificare.\n")
		chiavi := make([]string, 0, len(v))
		for k := range v {
			chiavi = append(chiavi, k)
		}
		sort.Strings(chiavi)
		for _, k := range chiavi {
			sb.WriteString(k + "=" + v[k] + "\n")
		}
		os.MkdirAll(filepath.Dir(FileAmbiente()), 0o755)
		if err := scrivi(FileAmbiente(), []byte(sb.String())); err != nil {
			return nil, err
		}
	}
	// servizi utente e attivazioni D-Bus di questa sessione
	if _, err := exec.LookPath("systemctl"); err == nil {
		exec.Command("systemctl", append([]string{"--user", "unset-environment"}, TutteLeChiavi...)...).Run()
		if len(v) > 0 {
			args := []string{"--user", "set-environment"}
			for k, x := range v {
				args = append(args, k+"="+x)
			}
			exec.Command("systemctl", args...).Run()
		}
	}
	if _, err := exec.LookPath("dbus-update-activation-environment"); err == nil {
		args := []string{}
		for _, k := range TutteLeChiavi {
			args = append(args, k+"="+v[k])
		}
		exec.Command("dbus-update-activation-environment", args...).Run()
	}
	// app GNOME/GTK, Firefox, Chromium
	if err := gsettings(p); err != nil {
		avvisi = append(avvisi, err.Error())
	}
	return avvisi, nil
}

func scrivi(p string, b []byte) error {
	tmp := p + ".tmp"
	// 0600: un indirizzo può avere utente e password
	os.Remove(tmp)
	if err := os.WriteFile(tmp, b, 0o600); err != nil {
		return err
	}
	return os.Rename(tmp, p)
}

// hostPorta da un URL (per gsettings)
func hostPorta(s string) (string, int) {
	if s == "" {
		return "", 0
	}
	u, err := url.Parse(s)
	if err != nil {
		return "", 0
	}
	n, _ := strconv.Atoi(u.Port())
	if n == 0 {
		n = map[string]int{"http": 80, "https": 443, "socks5": 1080, "socks5h": 1080, "socks": 1080, "socks4": 1080}[u.Scheme]
	}
	return u.Hostname(), n
}

func gsettings(p Proxy) error {
	if _, err := exec.LookPath("gsettings"); err != nil {
		return nil // niente GNOME: niente da fare
	}
	set := func(schema, k, v string) error {
		out, err := exec.Command("gsettings", "set", schema, k, v).CombinedOutput()
		if err != nil {
			return i18n.Errorf("gsettings: %s", strings.TrimSpace(string(out)))
		}
		return nil
	}
	base := "org.gnome.system.proxy"
	if err := set(base, "mode", "'"+p.Modo+"'"); err != nil {
		// lo schema manca (gsettings-desktop-schemas): solo un avviso
		return err
	}
	if p.Modo == "auto" {
		set(base, "autoconfig-url", "'"+p.PAC+"'")
	}
	if p.Modo == "manual" {
		for _, x := range [][2]string{{"http", p.HTTP}, {"https", p.HTTPS}, {"ftp", p.FTP}, {"socks", p.SOCKS}} {
			h, n := hostPorta(x[1])
			set(base+"."+x[0], "host", "'"+h+"'")
			set(base+"."+x[0], "port", strconv.Itoa(n))
		}
	}
	var es []string
	for _, h := range strings.Split(p.Esclusi, ",") {
		if h != "" {
			es = append(es, "'"+h+"'")
		}
	}
	if len(es) == 0 {
		es = []string{"'localhost'", "'127.0.0.0/8'", "'::1'"}
	}
	return set(base, "ignore-hosts", "["+strings.Join(es, ", ")+"]")
}
