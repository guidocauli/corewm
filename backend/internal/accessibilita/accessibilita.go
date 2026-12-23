// Package accessibilita — Core:WM — Guido Cauli <guido.cauli@gmail.com>
//
// Impostazioni → Accessibilità, la parte fuori da ION: le impostazioni
// delle app (GTK/GNOME con gsettings, Qt e X11 con le variabili d'ambiente)
// per cursore, testo, contrasto e animazioni, e il lettore dello schermo
// (Orca con AT-SPI). La lente, i filtri colore, i tasti permanenti, lenti e
// antirimbalzo e l'avviso visivo li fa ION da [accessibility].
package accessibilita

import (
	"errors"
	"fmt"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strconv"
	"strings"
	"syscall"
	"time"

	"corewm/internal/comp"
	"corewm/internal/config"
	"corewm/internal/i18n"
	"corewm/internal/themes"
)

// Stato per la pagina: cosa c'è sul sistema.
type Stato struct {
	Orca         bool    `json:"orca"`         // orca installato
	OrcaAttivo   bool    `json:"orca_running"` // in esecuzione
	Gsettings    bool    `json:"gsettings"`    // le app GTK/GNOME si possono impostare
	AtSpi        bool    `json:"at_spi"`       // at-spi2-core (bus dell'accessibilità)
	Zoom         float64 `json:"zoom"`         // lente in questo momento
	FiltroAcceso bool    `json:"filter_on"`
}

// Variabili: l'ambiente per le app, dalla configurazione.
func Variabili(g config.General) map[string]string {
	a := g.Accessibility
	v := map[string]string{}
	if c := a["cursor_size"]; c != "" {
		if n, err := strconv.ParseFloat(c, 64); err == nil {
			v["XCURSOR_SIZE"] = strconv.Itoa(int(n + 0.5))
		}
	}
	if t := a["text_scale"]; t != "" {
		if f, err := strconv.ParseFloat(t, 64); err == nil && f != 1 {
			// Qt: i caratteri in punti seguono i DPI
			v["QT_FONT_DPI"] = strconv.Itoa(int(96*f + 0.5))
		}
	}
	if a["screen_reader"] == "true" {
		v["QT_LINUX_ACCESSIBILITY_ALWAYS_ON"] = "1"
		v["QT_ACCESSIBILITY"] = "1"
	}
	return v
}

// TutteLeChiavi: le variabili che Core:WM gestisce (per toglierle).
var TutteLeChiavi = []string{"XCURSOR_SIZE", "QT_FONT_DPI", "QT_LINUX_ACCESSIBILITY_ALWAYS_ON", "QT_ACCESSIBILITY"}

func cartella() string {
	if d := os.Getenv("XDG_CONFIG_HOME"); d != "" {
		return d
	}
	home, _ := os.UserHomeDir()
	return filepath.Join(home, ".config")
}

// FileAmbiente: le variabili per le sessioni nuove (systemd environment.d).
func FileAmbiente() string { return filepath.Join(cartella(), "environment.d", "90-corewm-a11y.conf") }

// Ambiente aggiunge le variabili dell'accessibilità a env (app avviate da corewmctl).
func Ambiente(env []string) []string {
	g, err := config.Load()
	if err != nil {
		return env
	}
	v := Variabili(g)
	out := make([]string, 0, len(env)+len(v))
	for _, e := range env {
		k, _, _ := strings.Cut(e, "=")
		if _, nostra := v[k]; !nostra {
			out = append(out, e)
		}
	}
	for k, x := range v {
		out = append(out, k+"="+x)
	}
	return out
}

// Applica porta la configurazione alle app: environment.d, ambiente dei
// servizi utente, delle attivazioni D-Bus e di ION, gsettings. Restituisce
// gli avvisi (niente gsettings, …).
func Applica(g config.General) []string {
	var avvisi []string
	v := Variabili(g)
	// ciò che avevamo impostato noi: solo quello si riporta al valore di prima
	prima, _ := os.ReadFile(FileAmbiente())
	if len(v) == 0 {
		if err := os.Remove(FileAmbiente()); err != nil && !errors.Is(err, os.ErrNotExist) {
			avvisi = append(avvisi, err.Error())
		}
	} else {
		chiavi := make([]string, 0, len(v))
		for k := range v {
			chiavi = append(chiavi, k)
		}
		sort.Strings(chiavi)
		var sb strings.Builder
		sb.WriteString("# Core:WM — accessibilità (Impostazioni → Accessibilità). Generato: non modificare.\n")
		for _, k := range chiavi {
			sb.WriteString(k + "=" + v[k] + "\n")
		}
		_ = os.MkdirAll(filepath.Dir(FileAmbiente()), 0o755)
		if err := os.WriteFile(FileAmbiente(), []byte(sb.String()), 0o644); err != nil {
			avvisi = append(avvisi, err.Error())
		}
	}
	if _, err := exec.LookPath("systemctl"); err == nil {
		_ = exec.Command("systemctl", append([]string{"--user", "unset-environment"}, TutteLeChiavi...)...).Run()
		if len(v) > 0 {
			a := []string{"--user", "set-environment"}
			for k, x := range v {
				a = append(a, k+"="+x)
			}
			_ = exec.Command("systemctl", a...).Run()
		}
	}
	if _, err := exec.LookPath("dbus-update-activation-environment"); err == nil {
		a := []string{}
		for _, k := range TutteLeChiavi {
			a = append(a, k+"="+v[k])
		}
		_ = exec.Command("dbus-update-activation-environment", a...).Run()
	}
	// le app avviate da ION
	if comp.Active() {
		vars := map[string]any{}
		for _, k := range TutteLeChiavi {
			vars[k] = v[k]
		}
		_ = comp.Command("setenv", map[string]any{"vars": vars})
	}
	if err := gsettings(g, strings.Contains(string(prima), "XCURSOR_SIZE="), strings.Contains(string(prima), "QT_FONT_DPI=")); err != nil {
		avvisi = append(avvisi, err.Error())
	}
	return avvisi
}

// impostazioni GTK/GNOME (Firefox, Chromium, le app GTK le leggono)
// cursore, testo: vero se la misura l'aveva impostata Core:WM (e quindi, tolta
// dalla configurazione, torna al default); altrimenti è una scelta fatta altrove.
func gsettings(g config.General, cursore, testo bool) error {
	if _, err := exec.LookPath("gsettings"); err != nil {
		return nil
	}
	a := g.Accessibility
	imposta := func(schema, chiave, valore string) {
		_ = exec.Command("gsettings", "set", schema, chiave, valore).Run()
	}
	reimposta := func(schema, chiave string) {
		_ = exec.Command("gsettings", "reset", schema, chiave).Run()
	}
	if c := a["cursor_size"]; c != "" {
		if n, err := strconv.ParseFloat(c, 64); err == nil {
			imposta("org.gnome.desktop.interface", "cursor-size", strconv.Itoa(int(n+0.5)))
		}
	} else if cursore {
		reimposta("org.gnome.desktop.interface", "cursor-size")
	}
	if t := a["text_scale"]; t != "" {
		imposta("org.gnome.desktop.interface", "text-scaling-factor", t)
	} else if testo {
		reimposta("org.gnome.desktop.interface", "text-scaling-factor")
	}
	imposta("org.gnome.desktop.a11y.interface", "high-contrast", strconv.FormatBool(themes.Active(config.Dir(), g.Theme) == "contrast"))
	imposta("org.gnome.desktop.interface", "enable-animations", strconv.FormatBool(g.Animations != "off" && g.Animations != "0"))
	lettore := a["screen_reader"] == "true"
	imposta("org.gnome.desktop.a11y.applications", "screen-reader-enabled", strconv.FormatBool(lettore))
	if lettore {
		// le app GTK espongono l'albero dell'accessibilità ad AT-SPI
		imposta("org.gnome.desktop.interface", "toolkit-accessibility", "true")
	}
	return nil
}

// --- lettore dello schermo -----------------------------------------------------------

// pidOrca: il processo di Orca dell'utente, se c'è.
func pidOrca() int {
	voci, _ := os.ReadDir("/proc")
	io := os.Getuid()
	for _, v := range voci {
		pid, err := strconv.Atoi(v.Name())
		if err != nil {
			continue
		}
		var st syscall.Stat_t
		if syscall.Stat("/proc/"+v.Name(), &st) != nil || int(st.Uid) != io {
			continue
		}
		b, err := os.ReadFile("/proc/" + v.Name() + "/cmdline")
		if err != nil {
			continue
		}
		arg := strings.Split(string(b), "\x00")
		for _, x := range arg[:min(3, len(arg))] {
			if filepath.Base(x) == "orca" {
				return pid
			}
		}
	}
	return 0
}

// Leggi lo stato.
func Leggi() Stato {
	_, e1 := exec.LookPath("orca")
	_, e2 := exec.LookPath("gsettings")
	s := Stato{Orca: e1 == nil, Gsettings: e2 == nil, OrcaAttivo: pidOrca() > 0, Zoom: 1}
	for _, p := range []string{"/usr/libexec/at-spi-bus-launcher", "/usr/lib/at-spi-bus-launcher", "/usr/lib/at-spi2-core/at-spi-bus-launcher", "/usr/libexec/at-spi2-core/at-spi-bus-launcher"} {
		if _, err := os.Stat(p); err == nil {
			s.AtSpi = true
		}
	}
	if comp.Active() {
		var z struct {
			Zoom float64 `json:"zoom"`
		}
		if comp.Ask(map[string]any{"cmd": "zoom"}, &z) == nil && z.Zoom > 0 {
			s.Zoom = z.Zoom
		}
		var f struct {
			On bool `json:"on"`
		}
		if comp.Ask(map[string]any{"cmd": "color-filter"}, &f) == nil {
			s.FiltroAcceso = f.On
		}
	}
	return s
}

// Lettore avvia o ferma Orca (acceso: vero per avviarlo).
func Lettore(acceso bool) error {
	pid := pidOrca()
	if !acceso {
		if pid > 0 {
			_ = syscall.Kill(pid, syscall.SIGTERM)
		}
		return nil
	}
	if pid > 0 {
		return nil
	}
	if _, err := exec.LookPath("orca"); err != nil {
		return i18n.Errorf("%s is not installed", "orca")
	}
	// l'uscita di Orca in un registro: se si chiude subito si sa perché
	cache, _ := os.UserCacheDir()
	registro := filepath.Join(cache, "corewm", "orca.log")
	_ = os.MkdirAll(filepath.Dir(registro), 0o755)
	f, err := os.Create(registro)
	if err != nil {
		return err
	}
	defer f.Close()
	c := exec.Command("orca", "--replace")
	c.Env = Ambiente(os.Environ())
	c.Stdout, c.Stderr = f, f
	c.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	if err := c.Start(); err != nil {
		return fmt.Errorf("orca: %w", err)
	}
	finito := make(chan error, 1)
	go func() { finito <- c.Wait() }()
	select {
	case err := <-finito:
		// chiuso subito: senza bus dell'accessibilità o senza sintesi vocale
		b, _ := os.ReadFile(registro)
		righe := strings.Split(strings.TrimSpace(string(b)), "\n")
		ultima := righe[len(righe)-1]
		if ultima == "" && err != nil {
			ultima = err.Error()
		}
		return i18n.Errorf("orca exited right away: %s (log: %s)", ultima, registro)
	case <-time.After(2 * time.Second):
		return nil
	}
}
