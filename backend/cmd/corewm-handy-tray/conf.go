// corewm-handy-tray — configurazione e stato di Core:handy
// Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// La configurazione è ~/.config/corewm/handy.toml, la stessa che scrive
// l'interfaccia grafica e che il motore rilegge da solo quando cambia. Qui
// si cambiano solo interruttori (true/false), riga per riga: il resto del
// file, commenti compresi, resta com'è.

package main

import (
	"encoding/json"
	"errors"
	"os"
	"path/filepath"
	"regexp"
	"strconv"
	"strings"

	"github.com/BurntSushi/toml"
)

var (
	errNoItem = errors.New("no such menu item")
	errNoProp = errors.New("no such property")
)

// i gesti nell'ordine dell'interfaccia (Core.qml), con la chiave del testo;
// "" separa i gruppi
var gesti = []struct{ id, chiave string }{
	{"Thumb_Up", "ui.hd_g_pollice_su"}, {"Thumb_Down", "ui.hd_g_pollice_giu"},
	{"Victory", "ui.hd_g_vittoria"}, {"Closed_Fist", "ui.hd_g_pugno"}, {"ILoveYou", "ui.hd_g_corna"},
	{"", ""},
	{"point_left", "ui.hd_g_punta_sinistra"}, {"point_right", "ui.hd_g_punta_destra"},
	{"point_up", "ui.hd_g_punta_su"}, {"point_down", "ui.hd_g_punta_giu"},
	{"", ""},
	{"swipe_left", "ui.hd_g_sinistra"}, {"swipe_right", "ui.hd_g_destra"},
	{"swipe_up", "ui.hd_g_su"}, {"swipe_down", "ui.hd_g_giu"},
	{"", ""},
	{"victory_left", "ui.hd_g_due_sinistra"}, {"victory_right", "ui.hd_g_due_destra"},
	{"victory_up", "ui.hd_g_due_su"}, {"victory_down", "ui.hd_g_due_giu"},
	{"", ""},
	{"palm_near", "ui.hd_g_avvicina"}, {"palm_far", "ui.hd_g_allontana"},
}

// gli interruttori di [gesti] nel menu, con il loro valore di serie (lo
// stesso del motore: PREDEFINITI in handy.py, controllato dai test)
var regolazioni = []struct {
	chiave, testo string
	serie         bool
}{
	{"sempre_in_ascolto", "ui.hd_reg_sempre", false},
	{"movimenti_liberi", "ui.hd_reg_liberi", true},
	{"mano_vicina", "ui.hd_reg_mano_vicina", true},
	{"accendi_webcam", "ui.hd_tray_webcam", true},
	{"avvisi", "ui.hd_reg_avvisi_testo", true},
}

func configHome() string {
	if d := os.Getenv("XDG_CONFIG_HOME"); d != "" {
		return d
	}
	h, _ := os.UserHomeDir()
	return filepath.Join(h, ".config")
}

func fileConfig() string {
	if f := os.Getenv("COREWM_HANDY_CONFIG"); f != "" {
		return f
	}
	return filepath.Join(configHome(), "corewm", "handy.toml")
}

func runtimeDir() string {
	if d := os.Getenv("XDG_RUNTIME_DIR"); d != "" {
		return d
	}
	return "/tmp"
}

func datiHandy() string {
	d := os.Getenv("XDG_DATA_HOME")
	if d == "" {
		h, _ := os.UserHomeDir()
		d = filepath.Join(h, ".local", "share")
	}
	return filepath.Join(d, "corewm-handy")
}

// leggiConfig: le sezioni del file; file assente o rotto: vuoto (valgono i
// valori di serie)
func leggiConfig(file string) map[string]map[string]any {
	r := map[string]map[string]any{}
	b, err := os.ReadFile(file)
	if err != nil {
		return r
	}
	var m map[string]any
	if _, err := toml.Decode(string(b), &m); err != nil {
		return r
	}
	for k, v := range m {
		if t, ok := v.(map[string]any); ok {
			r[k] = t
		}
	}
	return r
}

func valoreBool(c map[string]map[string]any, sez, chiave string, serie bool) bool {
	if s, ok := c[sez]; ok {
		if b, ok := s[chiave].(bool); ok {
			return b
		}
	}
	return serie
}

var reSezione = regexp.MustCompile(`^\s*\[([A-Za-z0-9_]+)\]\s*(#.*)?$`)

// impostaBool cambia (o aggiunge) "chiave = true|false" nella sezione, senza
// toccare il resto del file
func impostaBool(file, sez, chiave string, valore bool) error {
	b, err := os.ReadFile(file)
	if err != nil && !os.IsNotExist(err) {
		return err
	}
	testo := string(b)
	if testo == "" {
		testo = "# Core:handy — Guido Cauli <guido.cauli@gmail.com>\n# scritto da Core:handy; si può modificare anche a mano\n"
	}
	righe := strings.Split(testo, "\n")
	reChiave := regexp.MustCompile(`^(\s*)"?` + regexp.QuoteMeta(chiave) + `"?\s*=\s*([^#]*?)\s*(#.*)?$`)
	nuova := chiave + " = " + strconv.FormatBool(valore)
	dentro, inizio, ultima := false, -1, -1
	for i, r := range righe {
		if m := reSezione.FindStringSubmatch(r); m != nil {
			if dentro {
				break
			}
			dentro = m[1] == sez
			if dentro {
				inizio, ultima = i, i
			}
			continue
		}
		if !dentro {
			continue
		}
		if m := reChiave.FindStringSubmatch(r); m != nil {
			commento := ""
			if m[3] != "" {
				commento = "   " + m[3]
			}
			righe[i] = m[1] + nuova + commento
			return scrivi(file, strings.Join(righe, "\n"))
		}
		if strings.TrimSpace(r) != "" {
			ultima = i
		}
	}
	if inizio < 0 {
		if !strings.HasSuffix(testo, "\n") {
			testo += "\n"
		}
		return scrivi(file, testo+"\n["+sez+"]\n"+nuova+"\n")
	}
	righe = append(righe[:ultima+1], append([]string{nuova}, righe[ultima+1:]...)...)
	return scrivi(file, strings.Join(righe, "\n"))
}

// scrivi sul posto (non rinomina): l'interfaccia guarda il file e si
// accorge della modifica
func scrivi(file, testo string) error {
	if err := os.MkdirAll(filepath.Dir(file), 0o755); err != nil {
		return err
	}
	return os.WriteFile(file, []byte(testo), 0o644)
}

// --- stato del motore -------------------------------------------------------

type stato struct {
	acceso  bool   // il motore gira
	pronto  bool   // ambiente Python e modello presenti
	ascolto bool   // in ascolto: i gesti fanno le azioni
	errore  bool   // l'ultima azione non è riuscita
	fallita string // l'azione non riuscita
	ultimo  string // l'ultimo gesto che ha fatto un'azione
	conf    map[string]map[string]any
	avvio   bool // l'icona parte con la sessione
}

func pidVivo(file string) bool {
	b, err := os.ReadFile(file)
	if err != nil {
		return false
	}
	pid, err := strconv.Atoi(strings.TrimSpace(string(b)))
	if err != nil || pid <= 0 {
		return false
	}
	cmd, err := os.ReadFile("/proc/" + strconv.Itoa(pid) + "/cmdline")
	return err == nil && strings.Contains(string(cmd), "handy")
}

func leggiStato() stato {
	s := stato{conf: leggiConfig(fileConfig()), avvio: avvioAttivo()}
	s.acceso = pidVivo(filepath.Join(runtimeDir(), "corewm-handy.pid"))
	d := datiHandy()
	_, e1 := os.Stat(filepath.Join(d, "venv", "bin", "python"))
	_, e2 := os.Stat(filepath.Join(d, "gesture_recognizer.task"))
	s.pronto = e1 == nil && e2 == nil
	if !s.acceso {
		return s
	}
	var j struct {
		Listening    bool    `json:"listening"`
		LastAction   string  `json:"last_action"`
		ActionError  bool    `json:"action_error"`
		ActionFailed string  `json:"action_failed"`
		Time         float64 `json:"time"`
	}
	if b, err := os.ReadFile(filepath.Join(runtimeDir(), "corewm-handy.json")); err == nil && json.Unmarshal(b, &j) == nil {
		s.ascolto, s.ultimo, s.errore, s.fallita = j.Listening, j.LastAction, j.ActionError, j.ActionFailed
	}
	return s
}

// --- avvio con la sessione (XDG autostart) ----------------------------------

func fileAvvio() string { return filepath.Join(configHome(), "autostart", "corewm-handy-tray.desktop") }

func avvioAttivo() bool {
	b, err := os.ReadFile(fileAvvio())
	if err != nil {
		return false
	}
	return !regexp.MustCompile(`(?m)^Hidden\s*=\s*true`).Match(b)
}

func impostaAvvio(si bool, eseguibile string) error {
	if !si {
		err := os.Remove(fileAvvio())
		if os.IsNotExist(err) {
			return nil
		}
		return err
	}
	testo := "[Desktop Entry]\nType=Application\nName=Core:handy\n" +
		"Comment=Core:handy in the notification area\nComment[it]=Core:handy nell'area di notifica\n" +
		"Exec=" + eseguibile + "\nIcon=corewm-handy\nTerminal=false\nNoDisplay=true\nX-GNOME-Autostart-enabled=true\n"
	return scrivi(fileAvvio(), testo)
}
