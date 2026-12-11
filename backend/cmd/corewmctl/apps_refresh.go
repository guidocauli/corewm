// corewmctl — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
//	corewmctl apps-refresh [--auto] [--no-restart]
//
// Rimette in pari i menu con le app installate e i loro percorsi attuali:
//   - l'ambiente della sessione è quello del login: un pacchetto che dopo
//     aggiunge cartelle (Flatpak, Snap, /etc/profile.d) resta invisibile fino al
//     logout. Si rilegge l'ambiente di login (la shell dell'utente con -l) e si
//     aggiungono a PATH, XDG_DATA_DIRS e XDG_CONFIG_DIRS le cartelle nuove, in
//     ION (le app avviate da qui in poi), D-Bus e systemd; la shell si riavvia
//     per leggere le app delle cartelle nuove (solo se l'ambiente è cambiato);
//   - preferiti e lanciatori della barra con un id .desktop sparito (l'app ha
//     cambiato nome del file, es. firefox → org.mozilla.firefox) passano al
//     nuovo id quando lo si trova senza ambiguità; gli altri si segnalano;
//   - la cache delle icone delle app perde i file che non esistono più e si
//     rifà l'elenco delle icone proprie dei programmi (app-icons);
//   - update-desktop-database per ~/.local/share/applications (tipi MIME).
//
// --auto: lanciato dalla shell dopo un aggiornamento dei pacchetti (hook di
// pacman, apt, dnf che toccano /var/lib/corewm/apps-changed).
package main

import (
	"bytes"
	"context"
	"encoding/json"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strings"
	"time"

	"corewm/internal/comp"
	"corewm/internal/config"
	"corewm/internal/desktop"
	"corewm/internal/i18n"
)

// variabili a elenco di cartelle che si aggiornano
var pathLists = []string{"PATH", "XDG_DATA_DIRS", "XDG_CONFIG_DIRS"}

// valori di partenza della specifica XDG quando la variabile manca
var pathDefaults = map[string]string{
	"XDG_DATA_DIRS":   "/usr/local/share:/usr/share",
	"XDG_CONFIG_DIRS": "/etc/xdg",
}

type idFix struct {
	Where string `json:"where"` // favorites, bar.launchers
	From  string `json:"from"`
	To    string `json:"to"`
}

type refreshResult struct {
	Changed      []string            `json:"changed"`       // variabili cambiate
	Added        map[string][]string `json:"added"`         // cartelle aggiunte per variabile
	Apps         int                 `json:"apps"`          // app da mostrare
	Fixed        []idFix             `json:"fixed"`         // id corretti
	Missing      []string            `json:"missing"`       // id senza app
	IconsDropped int                 `json:"icons_dropped"` // voci tolte dalla cache delle icone
	ShellRestart bool                `json:"shell_restart"`
	LoginEnv     string              `json:"login_env,omitempty"` // errore nel leggere l'ambiente di login
	Time         int64               `json:"time"`
}

// ambienteLogin: l'ambiente che avrebbe un nuovo login (profilo di sistema e
// dell'utente), letto con la shell dell'utente in modo login, partendo da un
// ambiente minimo
func loginEnv() (map[string]string, error) {
	sh := os.Getenv("SHELL")
	switch filepath.Base(sh) {
	case "bash", "zsh", "sh", "dash", "ksh", "mksh":
	default:
		sh = "/bin/sh" // fish, nushell…: il profilo POSIX di sistema
	}
	ctx, cancel := context.WithTimeout(context.Background(), 8*time.Second)
	defer cancel()
	// il segnaposto separa l'ambiente da quello che il profilo stampasse
	c := exec.CommandContext(ctx, sh, "-l", "-c", `printf '\0COREWM-ENV\0'; env -0`)
	base := []string{"PATH=/usr/local/sbin:/usr/local/bin:/usr/bin:/bin"}
	for _, k := range []string{"HOME", "USER", "LOGNAME", "SHELL", "LANG", "LC_ALL", "XDG_RUNTIME_DIR", "XDG_CONFIG_HOME", "XDG_DATA_HOME", "XDG_CACHE_HOME", "XDG_STATE_HOME"} {
		if v, ok := os.LookupEnv(k); ok {
			base = append(base, k+"="+v)
		}
	}
	c.Env = base
	c.Stdin = nil
	out, err := c.Output()
	if err != nil {
		return nil, fmt.Errorf("%s -l: %v", sh, err)
	}
	i := bytes.Index(out, []byte("\x00COREWM-ENV\x00"))
	if i < 0 {
		return nil, fmt.Errorf("%s -l: no environment", sh)
	}
	m := map[string]string{}
	for _, kv := range bytes.Split(out[i+len("\x00COREWM-ENV\x00"):], []byte{0}) {
		if k, v, ok := strings.Cut(string(kv), "="); ok && k != "" {
			m[k] = v
		}
	}
	return m, nil
}

// unisciElenco: le cartelle attuali nell'ordine attuale, più quelle del login
// che mancano (in coda: non si scavalca ciò che la sessione ha messo davanti).
// Non toglie niente. Restituisce il valore nuovo e le cartelle aggiunte.
func mergePathList(current, login string) (string, []string) {
	have := map[string]bool{}
	var out, added []string
	for _, d := range strings.Split(current, ":") {
		if d != "" && !have[d] {
			have[d] = true
			out = append(out, d)
		}
	}
	for _, d := range strings.Split(login, ":") {
		d = strings.TrimRight(d, "/")
		if d == "" || have[d] || have[d+"/"] {
			continue
		}
		have[d] = true
		out = append(out, d)
		added = append(added, d)
	}
	return strings.Join(out, ":"), added
}

// nuovoID: per un id senza .desktop, l'unica app che gli corrisponde: stesso
// ultimo pezzo dell'id (firefox → org.mozilla.firefox), StartupWMClass o nome
// del programma. "" se nessuna o più d'una.
func newDesktopID(id string, all []*desktop.Entry) string {
	q := strings.ToLower(strings.TrimSuffix(id, ".desktop"))
	found := map[string]bool{}
	for _, v := range all {
		if v.NoDisplay {
			continue
		}
		vid := strings.TrimSuffix(v.ID, ".desktop")
		low := strings.ToLower(vid)
		last := low
		if i := strings.LastIndexAny(low, ".-"); i >= 0 {
			last = low[i+1:]
		}
		prog := ""
		if f, err := desktop.Split(v.Exec); err == nil && len(f) > 0 {
			prog = strings.ToLower(filepath.Base(f[0]))
		}
		if last == q || strings.ToLower(v.Key("StartupWMClass")) == q || (prog == q && prog != "env" && prog != "flatpak" && prog != "sh") {
			found[vid] = true
		}
	}
	if len(found) != 1 {
		return ""
	}
	for k := range found {
		return k
	}
	return ""
}

// correggiID: gli id senza app di un elenco; quelli ritrovati si sostituiscono
func fixIDs(where string, ids []string, all []*desktop.Entry, res *refreshResult) ([]string, bool) {
	out := make([]string, 0, len(ids))
	seen := map[string]bool{}
	changed := false
	add := func(id string) {
		if !seen[id] {
			seen[id] = true
			out = append(out, id)
		}
	}
	for _, id := range ids {
		if id == "" {
			continue
		}
		if v, err := desktop.Find(id); err == nil && v.Installed() {
			add(id)
			continue
		}
		if n := newDesktopID(id, all); n != "" {
			add(n) // se c'era già il nuovo id, il vecchio sparisce
			res.Fixed = append(res.Fixed, idFix{Where: where, From: id, To: n})
			changed = true
			continue
		}
		add(id)
		res.Missing = append(res.Missing, id)
	}
	return out, changed
}

// la cache delle icone delle app (~/.cache/corewm/icone-app.json): via i file spariti
func pruneIconCache() int {
	d := os.Getenv("XDG_CACHE_HOME")
	if d == "" {
		h, _ := os.UserHomeDir()
		d = filepath.Join(h, ".cache")
	}
	p := filepath.Join(d, "corewm", "icone-app.json")
	b, err := os.ReadFile(p)
	if err != nil {
		return 0
	}
	m := map[string]string{}
	if json.Unmarshal(b, &m) != nil {
		return 0
	}
	n := 0
	for k, v := range m {
		f := strings.TrimPrefix(v, "file://")
		if strings.HasPrefix(f, "/") {
			if _, err := os.Stat(f); err != nil {
				delete(m, k)
				n++
			}
		}
	}
	if n > 0 {
		if j, err := json.Marshal(m); err == nil {
			_ = os.WriteFile(p, j, 0o644)
		}
	}
	return n
}

// il risultato, per la shell riavviata ($XDG_RUNTIME_DIR/corewm/apps-refresh.json)
func saveRefreshResult(r refreshResult) {
	if j, err := json.Marshal(r); err == nil {
		_ = os.WriteFile(runtimeFile("apps-refresh.json"), j, 0o600)
	}
}

func cmdAppsRefresh(args []string) error {
	noRestart := false
	for _, a := range args {
		switch a {
		case "--auto":
		case "--no-restart":
			noRestart = true
		default:
			return fmt.Errorf("apps-refresh [--auto] [--no-restart]")
		}
	}
	res := refreshResult{Changed: []string{}, Added: map[string][]string{}, Fixed: []idFix{}, Missing: []string{}, Time: time.Now().Unix()}

	// 1. ambiente
	vars := map[string]any{}
	if login, err := loginEnv(); err != nil {
		res.LoginEnv = err.Error()
	} else {
		for _, k := range pathLists {
			cur, ok := os.LookupEnv(k)
			if !ok {
				cur = pathDefaults[k]
			}
			v, added := mergePathList(cur, login[k])
			if len(added) > 0 {
				res.Added[k] = added
				vars[k] = v
				os.Setenv(k, v) // le app delle cartelle nuove si cercano già qui
			}
		}
	}
	if len(vars) > 0 && comp.Active() {
		var r struct {
			OK      bool     `json:"ok"`
			Changed []string `json:"changed"`
			Error   string   `json:"error"`
		}
		if err := comp.Ask(map[string]any{"cmd": "setenv", "vars": vars}, &r); err != nil {
			return err
		}
		if !r.OK {
			return fmt.Errorf("setenv: %s", r.Error)
		}
		res.Changed = r.Changed
	} else if len(vars) > 0 {
		for k := range vars {
			res.Changed = append(res.Changed, k)
		}
		sort.Strings(res.Changed)
	}

	// 2. id dei preferiti e dei lanciatori
	all := desktop.All()
	for _, v := range all {
		if !v.NoDisplay && v.Visible() && v.Installed() {
			res.Apps++
		}
	}
	g, err := config.Load()
	if err == nil {
		if l, ch := fixIDs("favorites", g.Favorites, all, &res); ch {
			if err := config.Set("favorites", strings.Join(l, ",")); err != nil {
				return err
			}
		}
		if l, ch := fixIDs("bar.launchers", g.Bar.Launchers, all, &res); ch {
			if err := config.Set("bar.launchers", strings.Join(l, ",")); err != nil {
				return err
			}
		}
	}

	// 3. cache delle icone e database dei tipi MIME
	res.IconsDropped = pruneIconCache()
	// le icone che le app installano da sé (app_icons = "original")
	_, _ = writeOriginalIcons()
	if u, err := exec.LookPath("update-desktop-database"); err == nil {
		_ = exec.Command(u, "-q", filepath.Join(desktop.DataHome(), "applications")).Run()
	}

	// 4. la shell: riavviata se l'ambiente è cambiato (rilegge le cartelle
	// delle app e lancia con i percorsi nuovi), altrimenti avvisata
	res.ShellRestart = len(res.Changed) > 0 && !noRestart && comp.Active()
	saveRefreshResult(res)
	if jsonOut {
		_ = printJSON(res)
	} else {
		printRefresh(res)
	}
	if res.ShellRestart {
		return comp.Command("action", map[string]any{"name": "restart-shell"})
	}
	if len(res.Fixed) > 0 {
		notifyShell("config", "reload")
	}
	notifyShell("apps", "reload")
	return nil
}

func printRefresh(r refreshResult) {
	if r.LoginEnv != "" {
		fmt.Println(i18n.Msg("login environment not read") + ": " + r.LoginEnv)
	}
	keys := make([]string, 0, len(r.Added))
	for k := range r.Added {
		keys = append(keys, k)
	}
	sort.Strings(keys)
	for _, k := range keys {
		for _, d := range r.Added[k] {
			fmt.Printf("+ %s %s\n", k, d)
		}
	}
	for _, f := range r.Fixed {
		fmt.Printf("%s: %s → %s\n", f.Where, f.From, f.To)
	}
	for _, m := range r.Missing {
		fmt.Printf("%s: %s\n", i18n.Msg("no application"), m)
	}
	fmt.Printf("%s: %d\n", i18n.Msg("applications"), r.Apps)
	if r.ShellRestart {
		fmt.Println(i18n.Msg("the shell restarts to read the new folders"))
	}
}
