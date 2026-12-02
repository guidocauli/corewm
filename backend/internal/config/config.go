// Package config: percorsi e impostazioni generali di Core:WM.
//
// Core:WM — Guido Cauli <guido.cauli@gmail.com>
// Licenza GPL-3.0
package config

import (
	"errors"
	"fmt"
	"io/fs"
	"os"
	"path/filepath"
	"strconv"
	"strings"

	"corewm/internal/tasti"

	"github.com/BurntSushi/toml"
)

// Dir restituisce la cartella di configurazione di Core:WM.
// Ordine: $COREWM_CONFIG, $XDG_CONFIG_HOME/corewm, ~/.config/corewm.
func Dir() string {
	if d := os.Getenv("COREWM_CONFIG"); d != "" {
		return d
	}
	if x := os.Getenv("XDG_CONFIG_HOME"); x != "" {
		return filepath.Join(x, "corewm")
	}
	home, _ := os.UserHomeDir()
	return filepath.Join(home, ".config", "corewm")
}

// Path unisce un nome di file alla cartella di configurazione.
func Path(name string) string { return filepath.Join(Dir(), name) }

// Generale è il contenuto di corewm.toml.
type Generale struct {
	Terminale   string `toml:"terminale" json:"terminale"`
	Monitor     string `toml:"monitor" json:"monitor"`
	FileManager string `toml:"file_manager" json:"file_manager"`
	Blocco      string `toml:"blocco" json:"blocco"`
	Tema        string `toml:"tema" json:"tema"`
	// Lingua: codice (it, en…); vuoto = dalla variabile LANG.
	Lingua string `toml:"lingua" json:"lingua"`
	// Preferiti: id delle app (nome del file .desktop senza estensione).
	Preferiti []string `toml:"preferiti" json:"preferiti"`
	// TastoAnello apre e chiude l'anello: "Super" (da solo), "Super+Space", "Menu"…
	TastoAnello string `toml:"tasto_anello" json:"tasto_anello"`
	// BloccoDopo: minuti di inattività prima del blocco (0 = mai). Lo usa ION.
	BloccoDopo int `toml:"blocco_dopo" json:"blocco_dopo"`
	// Fluttuanti: finestre che ION apre sempre fluttuanti, per app_id o
	// titolo, con * e ? (es. "soffice*", "*splash*"). Vedi corewmctl finestre.
	Fluttuanti []string `toml:"fluttuanti" json:"fluttuanti"`
	// Disposizione predefinita degli spazi: "colonne" (come Niri) o "pila"
	// (principale + pila). Mod+T la cambia per lo spazio attivo.
	Disposizione string `toml:"disposizione" json:"disposizione"`
	// Decorazioni: "auto" (le app con la barra propria, come quelle
	// libadwaita, la tengono e ION non aggiunge la barra Next) o "next"
	// (barra Next sempre).
	Decorazioni string `toml:"decorazioni" json:"decorazioni"`
	// Adwaita: i colori del tema passano alle app GTK3/GTK4 (libadwaita).
	Adwaita bool `toml:"adwaita" json:"adwaita"`
	// Scala dei monitor: "auto" (dai DPI dichiarati dal monitor o dalla
	// risoluzione) o un numero (1, 1.25, 1.5, 2…). monitor.toml vince.
	Scala string `toml:"-" json:"scala"`
	// LarghezzaColonne: larghezza delle colonne nuove: "piena" (tutto lo
	// schermo), "auto" (piena da sola, metà con altre) o una frazione/percentuale.
	LarghezzaColonne string `toml:"-" json:"larghezza_colonne"`
	// RaggruppaTask: finestre della stessa app in un tassello della barra:
	// "auto" (quando non stanno), "sempre" o "mai".
	RaggruppaTask string `toml:"raggruppa_task" json:"raggruppa_task"`
	// Icone: tema di icone per la shell e per le app (gsettings, GTK3);
	// vuoto = si lascia quello del sistema.
	Icone string `toml:"icone" json:"icone"`
	// ColorePrimario e ColoreSecondario ("#rrggbb"): i colori principali del
	// tema, qualunque tema sia scelto; il resto della tavolozza si ricava da
	// loro. Vuoti = quelli del tema.
	ColorePrimario   string `toml:"colore_primario" json:"colore_primario"`
	ColoreSecondario string `toml:"colore_secondario" json:"colore_secondario"`
	// Animazioni delle finestre: "spente", "veloci", "normali", "lente" o ms.
	Animazioni string `toml:"-" json:"animazioni"`
	// Barra: componenti della barra in basso, nelle tre zone, e lanciatori.
	Barra Barra `toml:"barra" json:"barra"`
	// Gradiente: intensità del gradiente chiaro-scuro di decorazioni,
	// etichette e pulsanti, in percentuale (0 = spento, 100 = di serie, 200).
	Gradiente int `toml:"-" json:"gradiente"`
	// GradientePulsanti e GradienteFinestre: lo stesso per i pulsanti (shell
	// e finestre) e per le barre del titolo; -1 = come Gradiente.
	GradientePulsanti int `toml:"-" json:"gradiente_pulsanti"`
	GradienteFinestre int `toml:"-" json:"gradiente_finestre"`
	// Fessura: distanza tra le finestre in tessera, "tema" o pixel (0…64).
	Fessura string `toml:"-" json:"fessura"`
	// Margine: distanza delle tessere dai bordi dello schermo, pixel (0…200).
	Margine int `toml:"-" json:"margine"`
	// NoteDir: cartella delle note (vuota = Documenti/Note).
	NoteDir string `toml:"note_dir" json:"note_dir"`
	// Tabelle a chiavi libere (vedi tabelle.go).
	Input       map[string]string `toml:"input" json:"input"`
	Spazi       map[string]string `toml:"spazi" json:"spazi"`
	Scorciatoie map[string]string `toml:"scorciatoie" json:"scorciatoie"`
	SSH         map[string]string `toml:"ssh" json:"ssh"`
	Notifiche   map[string]string `toml:"notifiche" json:"notifiche"`
	File        map[string]string `toml:"file" json:"file"`
	Sfondi      map[string]string `toml:"sfondi" json:"sfondi"`
	// Istanze: app aperta in un'altra sessione (console): chiudi | separato | chiedi
	Istanze map[string]string `toml:"istanze" json:"istanze"`
	// ColoriNotifiche: colore del titolo delle notifiche per livello
	// (emerg, alert, crit, err, warning, notice, info, debug): "#rrggbb" o
	// "nessuno"; senza voce valgono quelli di serie (errori rossi, avvisi gialli).
	ColoriNotifiche map[string]string `toml:"colori_notifiche" json:"colori_notifiche"`
	// ColoriTema: colori della tavolozza scelti uno per uno ("accento" =
	// "#39ff88"…): vincono sul tema e sui colori primario e secondario.
	ColoriTema map[string]string `toml:"colori_tema" json:"colori_tema"`
	// Regole: app_id (o titolo, con * e ?) → "spazio=3, monitor=DP-1,
	// fluttuante|tessera, larghezza=0.5, massimizzata"
	Regole map[string]string `toml:"regole" json:"regole"`
	// Servizi: controllo degli host, non disturbare, livello minimo delle
	// notifiche, cartella delle registrazioni (vedi ValidaServizio).
	Servizi map[string]string `toml:"servizi" json:"servizi"`
	// Alimentazione: inattività (attenua, spegni_schermo, sospendi in
	// minuti, anche _batteria), batteria e coperchio (vedi ValidaAlimentazione).
	// Le usa ION; i default sono in compositor/src/alimentazione.rs.
	Alimentazione map[string]string `toml:"alimentazione" json:"alimentazione"`
	// Tunnel: NOME = "HOST|L|8006:localhost:8006" (L, R o D|1080)
	Tunnel map[string]string `toml:"tunnel" json:"tunnel"`
	// Snippet: NOME = "comando ricorrente" (dalla ricerca: copia o esegui,
	// anche sull'host della finestra attiva)
	Snippet map[string]string `toml:"snippet" json:"snippet"`
}

// Barra descrive la barra in basso: quali componenti, in che zona e in che
// ordine; i lanciatori sono id di app (.desktop senza estensione).
type Barra struct {
	Sinistra   []string `toml:"sinistra" json:"sinistra"`
	Centro     []string `toml:"centro" json:"centro"`
	Destra     []string `toml:"destra" json:"destra"`
	Lanciatori []string `toml:"lanciatori" json:"lanciatori"`
}

// ComponentiBarra sono i pezzi che si possono mettere nella barra.
var ComponentiBarra = []string{"anello", "spazi", "lanciatori", "tray", "task", "allarme", "risorse", "rete", "ora"}

// BarraPredefinita: la disposizione di serie.
func BarraPredefinita() Barra {
	return Barra{
		Sinistra:   []string{"anello", "lanciatori"},
		Centro:     []string{"task"},
		Destra:     []string{"tray", "allarme", "risorse", "rete", "ora"},
		Lanciatori: []string{"foot", "firefox", "corewm-file"},
	}
}

// Normalizza toglie i componenti sconosciuti e i doppioni (vince la prima
// zona, nell'ordine sinistra, centro, destra).
func (b Barra) Normalizza() Barra {
	visti := map[string]bool{}
	pulisci := func(l []string) []string {
		out := []string{}
		for _, c := range l {
			c = strings.ToLower(strings.TrimSpace(c))
			valido := false
			for _, k := range ComponentiBarra {
				valido = valido || k == c
			}
			if valido && !visti[c] {
				visti[c] = true
				out = append(out, c)
			}
		}
		return out
	}
	lanciatori := []string{}
	for _, l := range b.Lanciatori {
		if l = strings.TrimSpace(l); l != "" {
			lanciatori = append(lanciatori, l)
		}
	}
	return Barra{Sinistra: pulisci(b.Sinistra), Centro: pulisci(b.Centro), Destra: pulisci(b.Destra), Lanciatori: lanciatori}
}

// Predefiniti restituisce i valori usati quando corewm.toml manca o è incompleto.
func Predefiniti() Generale {
	return Generale{
		Terminale:         "foot",
		Monitor:           "btop",
		FileManager:       "corewm-file",
		Blocco:            "swaylock",
		Tema:              "next",
		Preferiti:         []string{"foot", "firefox", "corewm-file", "org.gnome.TextEditor"},
		TastoAnello:       tasti.Predefinito,
		BloccoDopo:        10,
		Fluttuanti:        []string{},
		Disposizione:      "colonne",
		Decorazioni:       "auto",
		Adwaita:           true,
		Scala:             "auto",
		LarghezzaColonne:  "piena",
		RaggruppaTask:     "auto",
		Barra:             BarraPredefinita(),
		Icone:             "CoreHack-Neon",
		Animazioni:        "normali",
		Fessura:           "tema",
		Gradiente:         100,
		GradientePulsanti: -1,
		GradienteFinestre: -1,
	}
}

// locale è corewm.local.toml: le scelte fatte dalla finestra Impostazioni.
// I puntatori distinguono "non impostato" da "vuoto".
type locale struct {
	Terminale         *string           `toml:"terminale,omitempty"`
	Monitor           *string           `toml:"monitor,omitempty"`
	FileManager       *string           `toml:"file_manager,omitempty"`
	Blocco            *string           `toml:"blocco,omitempty"`
	Preferiti         *[]string         `toml:"preferiti,omitempty"`
	TastoAnello       *string           `toml:"tasto_anello,omitempty"`
	BloccoDopo        *int              `toml:"blocco_dopo,omitempty"`
	Disposizione      *string           `toml:"disposizione,omitempty"`
	Decorazioni       *string           `toml:"decorazioni,omitempty"`
	Adwaita           *bool             `toml:"adwaita,omitempty"`
	Scala             *string           `toml:"scala,omitempty"`
	LarghezzaColonne  *string           `toml:"larghezza_colonne,omitempty"`
	RaggruppaTask     *string           `toml:"raggruppa_task,omitempty"`
	Barra             *Barra            `toml:"barra,omitempty"`
	Icone             *string           `toml:"icone,omitempty"`
	ColorePrimario    *string           `toml:"colore_primario,omitempty"`
	ColoreSecondario  *string           `toml:"colore_secondario,omitempty"`
	Animazioni        *string           `toml:"animazioni,omitempty"`
	Fessura           *string           `toml:"fessura,omitempty"`
	Gradiente         *string           `toml:"gradiente,omitempty"`
	GradientePulsanti *string           `toml:"gradiente_pulsanti,omitempty"`
	GradienteFinestre *string           `toml:"gradiente_finestre,omitempty"`
	Margine           *string           `toml:"margine,omitempty"`
	NoteDir           *string           `toml:"note_dir,omitempty"`
	Input             map[string]string `toml:"input,omitempty"`
	Spazi             map[string]string `toml:"spazi,omitempty"`
	Scorciatoie       map[string]string `toml:"scorciatoie,omitempty"`
	SSH               map[string]string `toml:"ssh,omitempty"`
	Notifiche         map[string]string `toml:"notifiche,omitempty"`
	File              map[string]string `toml:"file,omitempty"`
	Sfondi            map[string]string `toml:"sfondi,omitempty"`
	Istanze           map[string]string `toml:"istanze,omitempty"`
	ColoriNotifiche   map[string]string `toml:"colori_notifiche,omitempty"`
	ColoriTema        map[string]string `toml:"colori_tema,omitempty"`
	Regole            map[string]string `toml:"regole,omitempty"`
	Servizi           map[string]string `toml:"servizi,omitempty"`
	Alimentazione     map[string]string `toml:"alimentazione,omitempty"`
	Tunnel            map[string]string `toml:"tunnel,omitempty"`
	Snippet           map[string]string `toml:"snippet,omitempty"`
}

// ChiaviModificabili sono le voci che Imposta accetta.
var ChiaviModificabili = []string{"terminale", "monitor", "file_manager", "blocco", "preferiti", "tasto_anello", "blocco_dopo", "disposizione", "decorazioni", "adwaita", "scala", "larghezza_colonne", "raggruppa_task", "colore_primario", "colore_secondario", "gradiente", "gradiente_pulsanti", "gradiente_finestre", "barra", "barra.sinistra", "barra.centro", "barra.destra", "barra.lanciatori", "icone", "animazioni", "fessura", "margine", "note_dir", "input.CHIAVE", "spazi.CHIAVE", "scorciatoie.COMBINAZIONE", "ssh.CHIAVE", "notifiche.NOME", "file.CHIAVE", "sfondi.MONITOR", "istanze.APP", "colori_notifiche.LIVELLO", "colori_tema.COLORE", "regole.APP", "servizi.CHIAVE", "alimentazione.CHIAVE", "tunnel.NOME", "snippet.NOME"}

// Carica legge corewm.toml e poi corewm.local.toml, che vince; i campi
// assenti prendono i valori predefiniti.
func Carica() (Generale, error) {
	g := Predefiniti()
	var letto Generale
	if _, err := toml.DecodeFile(Path("corewm.toml"), &letto); err != nil && !errors.Is(err, fs.ErrNotExist) {
		return g, err
	}
	// i booleani: assente è diverso da false
	var interruttori struct {
		Adwaita           *bool `toml:"adwaita"`
		Scala             any   `toml:"scala"`
		LarghezzaColonne  any   `toml:"larghezza_colonne"`
		Animazioni        any   `toml:"animazioni"`
		Fessura           any   `toml:"fessura"`
		Gradiente         any   `toml:"gradiente"`
		GradientePulsanti any   `toml:"gradiente_pulsanti"`
		GradienteFinestre any   `toml:"gradiente_finestre"`
		Margine           any   `toml:"margine"`
	}
	if _, err := toml.DecodeFile(Path("corewm.toml"), &interruttori); err == nil {
		if interruttori.Adwaita != nil {
			g.Adwaita = *interruttori.Adwaita
		}
		// numeri o testo: scala = 1.5 e scala = "1.5" valgono uguale
		if v := testoDi(interruttori.Scala); v != "" {
			g.Scala = v
		}
		if v := testoDi(interruttori.LarghezzaColonne); v != "" {
			g.LarghezzaColonne = v
		}
		if v := testoDi(interruttori.Animazioni); v != "" {
			g.Animazioni = v
		}
		if v := testoDi(interruttori.Gradiente); v != "" {
			if n, err := GradienteValido(v); err == nil {
				g.Gradiente = n
			}
		}
		if v := testoDi(interruttori.GradientePulsanti); v != "" {
			if n, err := GradienteValido(v); err == nil {
				g.GradientePulsanti = n
			}
		}
		if v := testoDi(interruttori.GradienteFinestre); v != "" {
			if n, err := GradienteValido(v); err == nil {
				g.GradienteFinestre = n
			}
		}
		if v := testoDi(interruttori.Fessura); v != "" {
			g.Fessura = v
		}
		if v := testoDi(interruttori.Margine); v != "" {
			if n, err := MargineValido(v); err == nil {
				g.Margine = n
			}
		}
	}
	if letto.Barra.Sinistra != nil {
		g.Barra.Sinistra = letto.Barra.Sinistra
	}
	if letto.Barra.Centro != nil {
		g.Barra.Centro = letto.Barra.Centro
	}
	if letto.Barra.Destra != nil {
		g.Barra.Destra = letto.Barra.Destra
	}
	if letto.Barra.Lanciatori != nil {
		g.Barra.Lanciatori = letto.Barra.Lanciatori
	}
	if letto.Icone != "" {
		g.Icone = letto.Icone
	}
	if letto.ColorePrimario != "" {
		g.ColorePrimario = letto.ColorePrimario
	}
	if letto.ColoreSecondario != "" {
		g.ColoreSecondario = letto.ColoreSecondario
	}
	if letto.RaggruppaTask != "" {
		g.RaggruppaTask = letto.RaggruppaTask
	}
	if letto.Decorazioni != "" {
		g.Decorazioni = letto.Decorazioni
	}
	if letto.Terminale != "" {
		g.Terminale = letto.Terminale
	}
	if letto.Monitor != "" {
		g.Monitor = letto.Monitor
	}
	if letto.FileManager != "" {
		g.FileManager = letto.FileManager
	}
	if letto.Blocco != "" {
		g.Blocco = letto.Blocco
	}
	if letto.Tema != "" {
		g.Tema = letto.Tema
	}
	g.Lingua = letto.Lingua
	if letto.Preferiti != nil {
		g.Preferiti = letto.Preferiti
	}
	if letto.TastoAnello != "" {
		g.TastoAnello = letto.TastoAnello
	}
	if letto.BloccoDopo != 0 {
		g.BloccoDopo = letto.BloccoDopo
	}
	if letto.Disposizione != "" {
		g.Disposizione = letto.Disposizione
	}
	loc, err := leggiLocale()
	if err != nil {
		return g, err
	}
	unisciTabelle(&g, letto, loc)
	if letto.NoteDir != "" {
		g.NoteDir = letto.NoteDir
	}
	if loc.NoteDir != nil {
		g.NoteDir = *loc.NoteDir
	}
	if loc.Terminale != nil {
		g.Terminale = *loc.Terminale
	}
	if loc.Monitor != nil {
		g.Monitor = *loc.Monitor
	}
	if loc.FileManager != nil {
		g.FileManager = *loc.FileManager
	}
	if loc.Blocco != nil {
		g.Blocco = *loc.Blocco
	}
	if loc.Preferiti != nil {
		g.Preferiti = *loc.Preferiti
	}
	if loc.TastoAnello != nil {
		g.TastoAnello = *loc.TastoAnello
	}
	if loc.BloccoDopo != nil {
		g.BloccoDopo = *loc.BloccoDopo
	}
	if loc.Disposizione != nil {
		g.Disposizione = *loc.Disposizione
	}
	if loc.Decorazioni != nil {
		g.Decorazioni = *loc.Decorazioni
	}
	if loc.Barra != nil {
		if loc.Barra.Sinistra != nil {
			g.Barra.Sinistra = loc.Barra.Sinistra
		}
		if loc.Barra.Centro != nil {
			g.Barra.Centro = loc.Barra.Centro
		}
		if loc.Barra.Destra != nil {
			g.Barra.Destra = loc.Barra.Destra
		}
		if loc.Barra.Lanciatori != nil {
			g.Barra.Lanciatori = loc.Barra.Lanciatori
		}
	}
	g.Barra = g.Barra.Normalizza()
	if loc.RaggruppaTask != nil {
		g.RaggruppaTask = *loc.RaggruppaTask
	}
	if loc.Icone != nil {
		g.Icone = *loc.Icone
	}
	if loc.ColorePrimario != nil {
		g.ColorePrimario = *loc.ColorePrimario
	}
	if loc.ColoreSecondario != nil {
		g.ColoreSecondario = *loc.ColoreSecondario
	}
	if loc.Animazioni != nil {
		g.Animazioni = *loc.Animazioni
	}
	if _, err := AnimazioniValide(g.Animazioni); err != nil {
		g.Animazioni = "normali"
	}
	if loc.Gradiente != nil {
		if n, err := GradienteValido(*loc.Gradiente); err == nil {
			g.Gradiente = n
		}
	}
	if loc.GradientePulsanti != nil {
		if n, err := GradienteValido(*loc.GradientePulsanti); err == nil {
			g.GradientePulsanti = n
		}
	}
	if loc.GradienteFinestre != nil {
		if n, err := GradienteValido(*loc.GradienteFinestre); err == nil {
			g.GradienteFinestre = n
		}
	}
	if loc.Fessura != nil {
		g.Fessura = *loc.Fessura
	}
	if v, err := FessuraValida(g.Fessura); err == nil {
		g.Fessura = v
	} else {
		g.Fessura = "tema"
	}
	if loc.Margine != nil {
		if n, err := MargineValido(*loc.Margine); err == nil {
			g.Margine = n
		}
	}
	if g.RaggruppaTask != "auto" && g.RaggruppaTask != "sempre" && g.RaggruppaTask != "mai" {
		g.RaggruppaTask = "auto"
	}
	if loc.Scala != nil {
		g.Scala = *loc.Scala
	}
	if loc.LarghezzaColonne != nil {
		g.LarghezzaColonne = *loc.LarghezzaColonne
	}
	if _, err := ScalaValida(g.Scala); err != nil {
		g.Scala = "auto"
	}
	if _, err := LarghezzaValida(g.LarghezzaColonne); err != nil {
		g.LarghezzaColonne = "piena"
	}
	if loc.Adwaita != nil {
		g.Adwaita = *loc.Adwaita
	}
	if g.Decorazioni != "auto" && g.Decorazioni != "next" {
		g.Decorazioni = "auto"
	}
	if g.Disposizione != "colonne" && g.Disposizione != "pila" {
		g.Disposizione = "colonne"
	}
	if g.BloccoDopo < 0 {
		g.BloccoDopo = 0
	}
	// una combinazione sbagliata scritta a mano non deve lasciare senza anello
	if c, err := tasti.Analizza(g.TastoAnello); err == nil {
		g.TastoAnello = c.String()
	} else {
		g.TastoAnello = tasti.Predefinito
	}
	if b, err := os.ReadFile(Path("lingua")); err == nil {
		if c := strings.TrimSpace(string(b)); c != "" {
			g.Lingua = c
		}
	}
	return g, nil
}

func leggiLocale() (locale, error) {
	var l locale
	_, err := toml.DecodeFile(Path("corewm.local.toml"), &l)
	if err != nil && !errors.Is(err, fs.ErrNotExist) {
		return l, err
	}
	return l, nil
}

// ErrChiave è restituito per una chiave non modificabile.
var ErrChiave = errors.New("chiave")

// Imposta salva una voce in corewm.local.toml. valore vuoto = torna al valore
// di corewm.toml o al predefinito. preferiti è un elenco separato da virgole.
func Imposta(chiave, valore string, intestazione ...string) error {
	l, err := leggiLocale()
	if err != nil {
		return err
	}
	valore = strings.TrimSpace(valore)
	var s *string
	if valore != "" {
		s = &valore
	}
	if gestita, err := impostaTabella(&l, chiave, valore); gestita {
		if err != nil {
			return err
		}
		return scriviLocale(l, intestazione...)
	}
	switch chiave {
	case "note_dir":
		if s != nil && !strings.HasPrefix(*s, "/") && !strings.HasPrefix(*s, "~/") {
			return fmt.Errorf("note_dir: un percorso assoluto o che inizia con ~/")
		}
		l.NoteDir = s
	case "terminale":
		l.Terminale = s
	case "monitor":
		l.Monitor = s
	case "file_manager":
		l.FileManager = s
	case "blocco":
		l.Blocco = s
	case "blocco_dopo":
		if s == nil {
			l.BloccoDopo = nil
			break
		}
		n, err := strconv.Atoi(*s)
		if err != nil || n < 0 || n > 1440 {
			return fmt.Errorf("blocco_dopo: minuti da 0 (mai) a 1440, non %q", *s)
		}
		l.BloccoDopo = &n
	case "disposizione":
		if s != nil && *s != "colonne" && *s != "pila" {
			return fmt.Errorf("disposizione: colonne o pila, non %q", *s)
		}
		l.Disposizione = s
	case "fessura":
		if s != nil {
			v, err := FessuraValida(*s)
			if err != nil {
				return err
			}
			s = &v
		}
		l.Fessura = s
	case "margine":
		if s != nil {
			n, err := MargineValido(*s)
			if err != nil {
				return err
			}
			v := strconv.Itoa(n)
			s = &v
		}
		l.Margine = s
	case "animazioni":
		if s != nil {
			v, err := AnimazioniValide(*s)
			if err != nil {
				return err
			}
			s = &v
		}
		l.Animazioni = s
	case "icone":
		// "sistema" = non toccare il tema di icone del sistema
		if s != nil && strings.ContainsAny(*s, "/\\") {
			return fmt.Errorf("icone: il nome di un tema di icone, non un percorso")
		}
		if s != nil && *s == "sistema" {
			vuoto := ""
			s = &vuoto
		}
		l.Icone = s
	case "colore_primario", "colore_secondario":
		if s != nil {
			v := strings.ToLower(*s)
			if !coloreEsadecimale(v) {
				return fmt.Errorf("%s: un colore #rrggbb, non %q", chiave, *s)
			}
			s = &v
		}
		if chiave == "colore_primario" {
			l.ColorePrimario = s
		} else {
			l.ColoreSecondario = s
		}
	case "gradiente", "gradiente_pulsanti", "gradiente_finestre":
		if s != nil {
			n, err := GradienteValido(*s)
			if err != nil {
				return err
			}
			v := strconv.Itoa(n)
			s = &v
		}
		switch chiave {
		case "gradiente":
			l.Gradiente = s
		case "gradiente_pulsanti":
			l.GradientePulsanti = s
		default:
			l.GradienteFinestre = s
		}
	case "raggruppa_task":
		if s != nil && *s != "auto" && *s != "sempre" && *s != "mai" {
			return fmt.Errorf("raggruppa_task: auto, sempre o mai, non %q", *s)
		}
		l.RaggruppaTask = s
	case "scala":
		if s != nil {
			v, err := ScalaValida(*s)
			if err != nil {
				return err
			}
			s = &v
		}
		l.Scala = s
	case "larghezza_colonne":
		if s != nil {
			v, err := LarghezzaValida(*s)
			if err != nil {
				return err
			}
			s = &v
		}
		l.LarghezzaColonne = s
	case "decorazioni":
		if s != nil && *s != "auto" && *s != "next" {
			return fmt.Errorf("decorazioni: auto o next, non %q", *s)
		}
		l.Decorazioni = s
	case "adwaita":
		if s == nil {
			l.Adwaita = nil
			break
		}
		b, err := strconv.ParseBool(*s)
		if err != nil {
			switch strings.ToLower(*s) {
			case "si", "sì", "on", "yes":
				b, err = true, nil
			case "no", "off":
				b, err = false, nil
			}
		}
		if err != nil {
			return fmt.Errorf("adwaita: true o false, non %q", *s)
		}
		l.Adwaita = &b
	case "tasto_anello":
		if s != nil {
			c, err := tasti.Analizza(*s)
			if err != nil {
				return err
			}
			v := c.String()
			s = &v
		}
		l.TastoAnello = s
	case "barra":
		// valore vuoto: la barra torna quella di corewm.toml o di serie
		if valore != "" {
			return fmt.Errorf("barra: solo senza valore (ripristina); per le zone usa barra.sinistra, barra.centro, barra.destra, barra.lanciatori")
		}
		l.Barra = nil
	case "barra.sinistra", "barra.centro", "barra.destra", "barra.lanciatori":
		if l.Barra == nil {
			attuale, _ := Carica()
			b := attuale.Barra
			l.Barra = &b
		}
		elenco := []string{}
		for _, p := range strings.Split(valore, ",") {
			if p = strings.TrimSpace(p); p != "" {
				elenco = append(elenco, p)
			}
		}
		switch chiave {
		case "barra.sinistra":
			l.Barra.Sinistra = elenco
		case "barra.centro":
			l.Barra.Centro = elenco
		case "barra.destra":
			l.Barra.Destra = elenco
		default:
			l.Barra.Lanciatori = elenco
		}
		if chiave != "barra.lanciatori" {
			// un componente sta in una zona sola: lo si toglie dalle altre
			for _, c := range elenco {
				for _, z := range []*[]string{&l.Barra.Sinistra, &l.Barra.Centro, &l.Barra.Destra} {
					if z == zonaDi(l.Barra, chiave) {
						continue
					}
					*z = togli(*z, c)
				}
			}
		}
		n := l.Barra.Normalizza()
		l.Barra = &n
	case "preferiti":
		if valore == "" {
			l.Preferiti = nil
			break
		}
		elenco := []string{}
		for _, p := range strings.Split(valore, ",") {
			if p = strings.TrimSpace(p); p != "" {
				elenco = append(elenco, p)
			}
		}
		l.Preferiti = &elenco
	default:
		return ErrChiave
	}
	return scriviLocale(l, intestazione...)
}

// scriviLocale riscrive corewm.local.toml in modo atomico.
func scriviLocale(l locale, intestazione ...string) error {
	if err := os.MkdirAll(Dir(), 0o755); err != nil {
		return err
	}
	tmp, err := os.CreateTemp(Dir(), ".corewm.local.*.toml")
	if err != nil {
		return err
	}
	defer os.Remove(tmp.Name())
	for _, riga := range intestazione {
		fmt.Fprintln(tmp, "# "+riga)
	}
	if len(intestazione) > 0 {
		fmt.Fprintln(tmp)
	}
	if err := toml.NewEncoder(tmp).Encode(l); err != nil {
		tmp.Close()
		return err
	}
	if err := tmp.Close(); err != nil {
		return err
	}
	return os.Rename(tmp.Name(), Path("corewm.local.toml"))
}

// AppIDCon costruisce la riga di comando per aprire il terminale con un
// app_id (classe Wayland) dato, usato per il terminale rapido.
func AppIDCon(term, appID string, argv ...string) []string {
	var out []string
	switch filepath.Base(term) {
	case "foot":
		out = []string{term, "--app-id", appID}
	case "alacritty", "kitty":
		out = []string{term, "--class", appID}
	case "wezterm":
		out = []string{term, "start", "--class", appID}
	default:
		out = []string{term}
	}
	if len(argv) > 0 {
		out = append(out, "-e")
		out = append(out, argv...)
	}
	return out
}

// TerminaleCon costruisce la riga di comando per aprire un terminale con un
// titolo dato che esegue argv. Il titolo serve al compositore per riconoscere
// l'host (formato utente@host).
func TerminaleCon(term, titolo string, argv ...string) []string {
	switch filepath.Base(term) {
	case "xdg-terminal-exec":
		// terminale predefinito secondo la proposta XDG (xdg-terminal-exec)
		return append([]string{term}, argv...)
	case "foot", "alacritty", "xterm", "st":
		return append([]string{term, "-T", titolo, "-e"}, argv...)
	case "kitty":
		return append([]string{term, "--title", titolo}, argv...)
	case "wezterm":
		return append([]string{term, "start", "--"}, argv...)
	case "gnome-terminal", "kgx":
		return append([]string{term, "--title", titolo, "--"}, argv...)
	case "konsole":
		return append([]string{term, "-p", "tabtitle=" + titolo, "-e"}, argv...)
	default:
		return append([]string{term, "-e"}, argv...)
	}
}

// testoDi rende testo un valore TOML (numero o stringa).
func testoDi(v any) string {
	switch x := v.(type) {
	case string:
		return strings.TrimSpace(x)
	case int64:
		return strconv.FormatInt(x, 10)
	case float64:
		return strconv.FormatFloat(x, 'f', -1, 64)
	}
	return ""
}

func numero(v string) (float64, bool) {
	v = strings.ReplaceAll(strings.TrimSpace(v), ",", ".")
	per := strings.HasSuffix(v, "%")
	n, err := strconv.ParseFloat(strings.TrimSpace(strings.TrimSuffix(v, "%")), 64)
	if err != nil {
		return 0, false
	}
	if per {
		n /= 100
	}
	return n, true
}

// ScalaValida normalizza la scala: "auto" o un numero da 0.5 a 4.
func ScalaValida(v string) (string, error) {
	v = strings.ToLower(strings.TrimSpace(v))
	if v == "" || v == "auto" {
		return "auto", nil
	}
	n, ok := numero(v)
	if ok && n > 10 {
		n /= 100 // 125 = 125%
	}
	if !ok || n < 0.5 || n > 4 {
		return "", fmt.Errorf("scala: auto o un numero da 0.5 a 4 (1.25, 150%%), non %q", v)
	}
	return strconv.FormatFloat(n, 'f', -1, 64), nil
}

// LarghezzaValida normalizza larghezza_colonne: piena, auto o una frazione.
func LarghezzaValida(v string) (string, error) {
	v = strings.ToLower(strings.TrimSpace(v))
	switch v {
	case "", "piena", "full":
		return "piena", nil
	case "auto", "automatica":
		return "auto", nil
	}
	n, ok := numero(v)
	if !ok || n < 0.1 || n > 1 {
		return "", fmt.Errorf("larghezza_colonne: piena, auto o una frazione da 0.1 a 1 (0.5, 50%%), non %q", v)
	}
	return strconv.FormatFloat(n, 'f', -1, 64), nil
}

func zonaDi(b *Barra, chiave string) *[]string {
	switch chiave {
	case "barra.sinistra":
		return &b.Sinistra
	case "barra.centro":
		return &b.Centro
	case "barra.destra":
		return &b.Destra
	}
	return nil
}

func togli(l []string, x string) []string {
	out := []string{}
	for _, v := range l {
		if v != x {
			out = append(out, v)
		}
	}
	return out
}

// AnimazioniValide: spente, veloci, normali, lente o una durata in ms (0…2000).
func AnimazioniValide(v string) (string, error) {
	v = strings.ToLower(strings.TrimSpace(v))
	switch v {
	case "", "normali":
		return "normali", nil
	case "spente", "veloci", "lente":
		return v, nil
	}
	n, err := strconv.Atoi(strings.TrimSuffix(v, "ms"))
	if err != nil || n < 0 || n > 2000 {
		return "", fmt.Errorf("animazioni: spente, veloci, normali, lente o millisecondi (0…2000), non %q", v)
	}
	return strconv.Itoa(n), nil
}

// GradienteValido: percentuale da 0 (spento) a 200; "spento"/"no" = 0.
func GradienteValido(v string) (int, error) {
	t := strings.ToLower(strings.TrimSpace(strings.TrimSuffix(strings.TrimSpace(v), "%")))
	switch t {
	case "spento", "off", "no", "false":
		return 0, nil
	case "", "si", "sì", "on", "true":
		return 100, nil
	}
	n, err := strconv.Atoi(t)
	if err != nil || n < 0 || n > 200 {
		return 0, fmt.Errorf("gradiente: percentuale da 0 (spento) a 200, non %q", v)
	}
	return n, nil
}

// FessuraValida: "tema" (quella del tema) o pixel da 0 a 64.
func FessuraValida(v string) (string, error) {
	v = strings.ToLower(strings.TrimSpace(strings.TrimSuffix(strings.TrimSpace(v), "px")))
	if v == "" || v == "tema" || v == "theme" {
		return "tema", nil
	}
	n, err := strconv.Atoi(v)
	if err != nil || n < 0 || n > 64 {
		return "", fmt.Errorf("fessura: tema o pixel da 0 a 64, non %q", v)
	}
	return strconv.Itoa(n), nil
}

// MargineValido: pixel da 0 a 200 tra le tessere e i bordi dello schermo.
func MargineValido(v string) (int, error) {
	t := strings.TrimSpace(strings.TrimSuffix(strings.TrimSpace(v), "px"))
	if t == "" {
		return 0, nil
	}
	n, err := strconv.Atoi(t)
	if err != nil || n < 0 || n > 200 {
		return 0, fmt.Errorf("margine: pixel da 0 a 200, non %q", v)
	}
	return n, nil
}

// coloreEsadecimale: "#rrggbb".
func coloreEsadecimale(s string) bool {
	if len(s) != 7 || s[0] != '#' {
		return false
	}
	for _, r := range s[1:] {
		if !strings.ContainsRune("0123456789abcdef", r) {
			return false
		}
	}
	return true
}
