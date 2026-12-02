// tabelle.go — Guido Cauli <guido.cauli@gmail.com>
//
// Tabelle di corewm.toml con chiavi libere: [input], [spazi], [scorciatoie],
// [ssh] e [notifiche]. Si cambiano con config-set SEZIONE.CHIAVE VALORE;
// senza valore la chiave torna a quella di corewm.toml (o sparisce).

package config

import (
	"fmt"
	"regexp"
	"strconv"
	"strings"

	"corewm/internal/tasti"
	"corewm/internal/tunnel"
)

// Tabelle sono i nomi delle sezioni a chiavi libere.
var Tabelle = []string{"input", "spazi", "scorciatoie", "ssh", "notifiche", "file", "sfondi", "istanze", "colori_notifiche", "colori_tema", "regole", "servizi", "alimentazione", "tunnel", "snippet"}

// LivelliNotifiche sono i livelli (come le priorità di syslog) a cui si può
// dare un colore del titolo.
var LivelliNotifiche = []string{"emerg", "alert", "crit", "err", "warning", "notice", "info", "debug"}

// ChiaviFile: opzioni di Core:File (il file manager) con i valori ammessi.
var ChiaviFile = map[string][]string{
	"vista":            {"lista", "icone", "compatta"},
	"icone":            {"16", "24", "32", "48", "64", "96", "128"},
	"nascosti":         {"true", "false"},
	"ordine":           {"nome", "dimensione", "data", "tipo"},
	"decrescente":      {"true", "false"},
	"cartelle_prima":   {"true", "false"},
	"doppio":           {"true", "false"},
	"anteprima":        {"true", "false"},
	"miniature":        {"true", "false"},
	"clic":             {"doppio", "singolo"},
	"conferma":         {"true", "false"},
	"cestino":          {"true", "false"},
	"data":             {"relativa", "completa", "iso"},
	"dimensioni":       {"leggibili", "byte"},
	"col_dimensione":   {"true", "false"},
	"col_data":         {"true", "false"},
	"col_permessi":     {"true", "false"},
	"col_proprietario": {"true", "false"},
	"col_tipo":         {"true", "false"},
	"barra_laterale":   {"true", "false"},
}

// ChiaviInput sono le voci di [input] con il loro tipo.
var ChiaviInput = map[string]string{
	"tastiera_layout":      "testo",    // it, us, "it,us"
	"tastiera_variante":    "testo",    // nodeadkeys…
	"tastiera_opzioni":     "testo",    // caps:escape,grp:alt_shift_toggle
	"tastiera_modello":     "testo",    // pc105
	"tastiera_ritardo":     "100-1000", // ms prima della ripetizione
	"tastiera_velocita":    "5-100",    // ripetizioni al secondo
	"bloc_num":             "bool",     // tastierino numerico acceso all'avvio
	"mouse_velocita":       "velocita", // -1…1
	"mouse_profilo":        "profilo",  // adattivo | piatto
	"mouse_mancino":        "bool",
	"mouse_naturale":       "bool",
	"touchpad_velocita":    "velocita",
	"touchpad_profilo":     "profilo",
	"touchpad_tocco":       "bool",
	"touchpad_naturale":    "bool",
	"touchpad_dwt":         "bool", // disattivo mentre si scrive
	"touchpad_clic":        "clic", // aree | dita
	"touchpad_trascina":    "bool", // tocca e trascina
	"touchpad_gesti":       "bool", // gesture a tre e quattro dita
	"touchpad_mancino":     "bool",
	"touchpad_scorrimento": "scorrimento", // dita | bordo
}

// AzioniScorciatoie: le azioni di ION a cui si può legare una combinazione
// (valore "azione:NOME"); "-" toglie una scorciatoia di serie.
var AzioniScorciatoie = []string{
	"terminale", "chiudi", "fluttua", "schermo-intero", "massimizza", "esci", "anello", "lanciatore",
	"esposizione", "nido", "scratch", "riavvia-shell", "ricarica", "rilascia", "gruppo", "svuota-gruppo",
	"larghezza", "colonna-piena", "centra", "impila", "estrai", "disposizione", "minimizza",
	"fuoco-sinistra", "fuoco-destra", "fuoco-su", "fuoco-giu",
	"sposta-sinistra", "sposta-destra", "sposta-su", "sposta-giu",
	"allarga", "stringi", "piu-alta", "piu-bassa",
	"spazio-1", "spazio-2", "spazio-3", "spazio-4", "spazio-5", "spazio-6", "spazio-7",
	"manda-1", "manda-2", "manda-3", "manda-4", "manda-5", "manda-6", "manda-7",
	"notifiche", "appunti", "host", "note",
}

var nomeLibero = regexp.MustCompile(`^[A-Za-z0-9][A-Za-z0-9_.-]{0,40}$`)
var coloreHex = regexp.MustCompile(`^#[0-9A-Fa-f]{6}$`)

func vero(v string) (string, error) {
	switch strings.ToLower(v) {
	case "1", "true", "si", "sì", "on", "yes", "vero":
		return "true", nil
	case "0", "false", "no", "off", "falso":
		return "false", nil
	}
	return "", fmt.Errorf("serve sì o no (true/false), non %q", v)
}

func intervallo(v string, min, max int) (string, error) {
	n, err := strconv.Atoi(strings.TrimSpace(v))
	if err != nil || n < min || n > max {
		return "", fmt.Errorf("serve un numero da %d a %d, non %q", min, max, v)
	}
	return strconv.Itoa(n), nil
}

// ValidaTabella controlla (e normalizza) una voce di una tabella.
func ValidaTabella(tabella, chiave, valore string) (string, string, error) {
	switch tabella {
	case "input":
		tipo, ok := ChiaviInput[chiave]
		if !ok {
			return "", "", fmt.Errorf("input: chiave sconosciuta %q", chiave)
		}
		switch tipo {
		case "bool":
			v, err := vero(valore)
			return chiave, v, err
		case "velocita":
			f, err := strconv.ParseFloat(valore, 64)
			if err != nil || f < -1 || f > 1 {
				return "", "", fmt.Errorf("%s: un numero da -1 a 1, non %q", chiave, valore)
			}
			return chiave, strconv.FormatFloat(f, 'f', -1, 64), nil
		case "profilo":
			if valore != "adattivo" && valore != "piatto" {
				return "", "", fmt.Errorf("%s: adattivo o piatto", chiave)
			}
		case "clic":
			if valore != "aree" && valore != "dita" {
				return "", "", fmt.Errorf("%s: aree o dita", chiave)
			}
		case "scorrimento":
			if valore != "dita" && valore != "bordo" {
				return "", "", fmt.Errorf("%s: dita o bordo", chiave)
			}
		case "testo":
			if strings.ContainsAny(valore, "\n\"'`$;") {
				return "", "", fmt.Errorf("%s: valore non valido", chiave)
			}
		default:
			var a, b int
			fmt.Sscanf(tipo, "%d-%d", &a, &b)
			v, err := intervallo(valore, a, b)
			return chiave, v, err
		}
		return chiave, valore, nil
	case "spazi":
		if chiave == "monitor" {
			if valore != "righe" && valore != "separati" {
				return "", "", fmt.Errorf("spazi.monitor: righe o separati")
			}
			return chiave, valore, nil
		}
		if chiave == "tasto_centrale" {
			switch valore {
			case "sempre", "sfondo", "super", "spento":
				return chiave, valore, nil
			}
			return "", "", fmt.Errorf("spazi.tasto_centrale: sempre, sfondo, super o spento")
		}
		n, campo, ok := strings.Cut(chiave, ".")
		if !ok || len(n) != 1 || n < "1" || n > "7" {
			return "", "", fmt.Errorf("spazi: chiavi N.nome, N.disposizione, N.monitor (N da 1 a 7), monitor o tasto_centrale")
		}
		switch campo {
		case "nome":
			if len([]rune(valore)) > 24 || strings.ContainsAny(valore, "\n\"") {
				return "", "", fmt.Errorf("spazi.%s: un nome breve (24 caratteri)", chiave)
			}
		case "disposizione":
			if valore != "colonne" && valore != "pila" {
				return "", "", fmt.Errorf("spazi.%s: colonne o pila", chiave)
			}
		case "monitor":
			if strings.ContainsAny(valore, " \n\"") {
				return "", "", fmt.Errorf("spazi.%s: il nome di un monitor (DP-1, HDMI-A-1…)", chiave)
			}
		default:
			return "", "", fmt.Errorf("spazi: campo sconosciuto %q", campo)
		}
		return chiave, valore, nil
	case "scorciatoie":
		c, err := tasti.Analizza(chiave)
		if err != nil {
			return "", "", err
		}
		if c.Tasto == "" {
			return "", "", fmt.Errorf("scorciatoie: serve un tasto oltre ai modificatori (%s)", chiave)
		}
		if strings.HasPrefix(valore, "azione:") {
			a := strings.TrimPrefix(valore, "azione:")
			ok := false
			for _, x := range AzioniScorciatoie {
				ok = ok || x == a
			}
			if !ok {
				return "", "", fmt.Errorf("scorciatoie: azione sconosciuta %q", a)
			}
		}
		return c.String(), valore, nil
	case "ssh":
		switch chiave {
		case "utente", "chiave", "salto", "opzioni":
			if strings.ContainsAny(valore, "\n\"") {
				return "", "", fmt.Errorf("ssh.%s: valore non valido", chiave)
			}
		case "porta":
			v, err := intervallo(valore, 1, 65535)
			return chiave, v, err
		case "keepalive":
			v, err := intervallo(valore, 0, 3600)
			return chiave, v, err
		case "inoltro_agente", "agente", "multiplex":
			v, err := vero(valore)
			return chiave, v, err
		default:
			return "", "", fmt.Errorf("ssh: chiavi utente, porta, chiave, salto, keepalive, inoltro_agente, agente, multiplex, opzioni")
		}
		return chiave, valore, nil
	case "file":
		ammessi, ok := ChiaviFile[chiave]
		if !ok {
			return "", "", fmt.Errorf("file: chiave sconosciuta %q", chiave)
		}
		if len(ammessi) == 2 && ammessi[0] == "true" {
			v, err := vero(valore)
			return chiave, v, err
		}
		for _, a := range ammessi {
			if a == valore {
				return chiave, valore, nil
			}
		}
		return "", "", fmt.Errorf("file.%s: %s", chiave, strings.Join(ammessi, ", "))
	case "istanze":
		if !nomeLibero.MatchString(chiave) {
			return "", "", fmt.Errorf("istanze: l'id dell'app (firefox, org.mozilla.firefox…)")
		}
		switch valore {
		case "chiudi", "separato", "chiedi":
			return chiave, valore, nil
		}
		return "", "", fmt.Errorf("istanze.%s: chiudi, separato o chiedi", chiave)
	case "snippet":
		if !nomeLibero.MatchString(chiave) {
			return "", "", fmt.Errorf("snippet: nome con lettere, cifre, . _ -")
		}
		if strings.TrimSpace(valore) == "" || strings.ContainsAny(valore, "\n\r") {
			return "", "", fmt.Errorf("snippet.%s: un comando su una riga", chiave)
		}
		return chiave, valore, nil
	case "tunnel":
		if err := ValidaTunnel(chiave, valore); err != nil {
			return "", "", fmt.Errorf("tunnel.%s: %v", chiave, err)
		}
		return chiave, valore, nil
	case "servizi":
		if err := ValidaServizio(chiave, valore); err != nil {
			return "", "", err
		}
		return chiave, valore, nil
	case "alimentazione":
		if err := ValidaAlimentazione(chiave, valore); err != nil {
			return "", "", err
		}
		return chiave, valore, nil
	case "regole":
		if chiave == "" || strings.ContainsAny(chiave, " \n\"=") {
			return "", "", fmt.Errorf("regole: l'id dell'app o il titolo (con * e ?)")
		}
		if err := ValidaRegola(valore); err != nil {
			return "", "", fmt.Errorf("regole.%s: %v", chiave, err)
		}
		return chiave, valore, nil
	case "colori_tema":
		// un colore della tavolozza del tema, sopra il tema scelto
		ok := false
		for _, c := range ColoriTavolozza {
			ok = ok || c == chiave
		}
		if !ok {
			return "", "", fmt.Errorf("colori_tema: un colore della tavolozza (%s)", strings.Join(ColoriTavolozza, ", "))
		}
		v := strings.ToLower(valore)
		if !coloreHex.MatchString(v) {
			return "", "", fmt.Errorf("colori_tema.%s: #rrggbb", chiave)
		}
		return chiave, v, nil
	case "colori_notifiche":
		ok := false
		for _, l := range LivelliNotifiche {
			ok = ok || l == chiave
		}
		if !ok {
			return "", "", fmt.Errorf("colori_notifiche: un livello (%s)", strings.Join(LivelliNotifiche, ", "))
		}
		if valore != "nessuno" && !coloreHex.MatchString(valore) {
			return "", "", fmt.Errorf("colori_notifiche.%s: #rrggbb o nessuno", chiave)
		}
		return chiave, valore, nil
	case "sfondi":
		if chiave != "tutti" && (strings.ContainsAny(chiave, " \n\"") || chiave == "") {
			return "", "", fmt.Errorf("sfondi: tutti o il nome di un monitor (DP-1, HDMI-A-1…)")
		}
		if err := ValidaSfondo(valore); err != nil {
			return "", "", err
		}
		return chiave, valore, nil
	case "notifiche":
		if !nomeLibero.MatchString(chiave) {
			return "", "", fmt.Errorf("notifiche: il nome della fonte (lettere, cifre, - _ .)")
		}
		if err := ValidaFonte(valore); err != nil {
			return "", "", err
		}
		return chiave, valore, nil
	}
	return "", "", ErrChiave
}

// Fonte è una fonte di notifiche oltre al servizio D-Bus. Il valore in
// [notifiche] è "tipo|parametro|parametro…":
//
//	journal|err[|unità]             righe del journal fino a quella priorità
//	comando|SECONDI|comando         ogni riga nuova dell'uscita è una notifica
//	file|PERCORSO[|espressione]     righe nuove del file (che corrispondono)
//	ntfy|URL                        argomento ntfy (https://ntfy.sh/argomento)
type Fonte struct {
	Nome      string
	Tipo      string
	Parametri []string
}

// ValidaFonte controlla la descrizione di una fonte.
func ValidaFonte(v string) error {
	p := strings.Split(v, "|")
	switch p[0] {
	case "journal":
		if len(p) < 2 || len(p) > 3 {
			return fmt.Errorf("journal|PRIORITÀ[|UNITÀ] (priorità: emerg, alert, crit, err, warning, notice, info)")
		}
		switch p[1] {
		case "emerg", "alert", "crit", "err", "warning", "notice", "info", "0", "1", "2", "3", "4", "5", "6":
		default:
			return fmt.Errorf("journal: priorità sconosciuta %q", p[1])
		}
	case "comando":
		if len(p) < 3 {
			return fmt.Errorf("comando|SECONDI|COMANDO")
		}
		if _, err := intervallo(p[1], 5, 86400); err != nil {
			return fmt.Errorf("comando: secondi da 5 a 86400")
		}
		if strings.TrimSpace(strings.Join(p[2:], "|")) == "" {
			return fmt.Errorf("comando: manca il comando")
		}
	case "file":
		if len(p) < 2 || !strings.HasPrefix(p[1], "/") && !strings.HasPrefix(p[1], "~/") {
			return fmt.Errorf("file|PERCORSO[|ESPRESSIONE]: un percorso assoluto")
		}
		if len(p) > 2 && p[2] != "" {
			if _, err := regexp.Compile(strings.Join(p[2:], "|")); err != nil {
				return fmt.Errorf("file: espressione non valida: %v", err)
			}
		}
	case "ntfy":
		if len(p) != 2 || !(strings.HasPrefix(p[1], "https://") || strings.HasPrefix(p[1], "http://")) {
			return fmt.Errorf("ntfy|URL (https://ntfy.sh/argomento)")
		}
	case "webhook":
		if len(p) < 2 || len(p) > 3 {
			return fmt.Errorf("webhook|PORTA[|TOKEN] (o INDIRIZZO:PORTA)")
		}
		porta := p[1]
		if i := strings.LastIndex(porta, ":"); i >= 0 {
			if !strings.Contains(porta[:i], ".") && porta[:i] != "" && !strings.Contains(porta[:i], "[") && porta[:i] != "localhost" {
				return fmt.Errorf("webhook: INDIRIZZO:PORTA (127.0.0.1:9099)")
			}
			porta = porta[i+1:]
		}
		if _, err := intervallo(porta, 1024, 65535); err != nil {
			return fmt.Errorf("webhook: porta da 1024 a 65535")
		}
		if len(p) == 3 && strings.ContainsAny(p[2], " \"'") {
			return fmt.Errorf("webhook: token senza spazi né virgolette")
		}
		if strings.Contains(p[1], ":") && !strings.HasPrefix(p[1], "127.") && !strings.HasPrefix(p[1], "localhost") && (len(p) < 3 || len(p[2]) < 12) {
			return fmt.Errorf("webhook: su un indirizzo non locale serve un token di almeno 12 caratteri")
		}
	case "imap":
		if len(p) < 4 || p[1] == "" || p[2] == "" || strings.TrimSpace(p[3]) == "" {
			return fmt.Errorf("imap|SERVER[:PORTA]|UTENTE|COMANDO_PASSWORD[|CARTELLA[|FILTRO]]")
		}
		if len(p) > 5 && p[5] != "" {
			if _, err := regexp.Compile(strings.Join(p[5:], "|")); err != nil {
				return fmt.Errorf("imap: filtro non valido: %v", err)
			}
		}
	default:
		return fmt.Errorf("notifiche: tipi journal, comando, file, ntfy, webhook, imap")
	}
	return nil
}

// Fonti restituisce le fonti di notifiche valide della configurazione.
func (g Generale) Fonti() []Fonte {
	var l []Fonte
	for nome, v := range g.Notifiche {
		if ValidaFonte(v) != nil {
			continue
		}
		p := strings.Split(v, "|")
		f := Fonte{Nome: nome, Tipo: p[0], Parametri: p[1:]}
		// comando e espressione possono contenere "|"
		if (f.Tipo == "comando" || f.Tipo == "file") && len(p) > 3 {
			f.Parametri = []string{p[1], strings.Join(p[2:], "|")}
		}
		if f.Tipo == "imap" && len(p) > 6 {
			f.Parametri = append(append([]string{}, p[1:5]...), strings.Join(p[5:], "|"))
		}
		l = append(l, f)
	}
	return l
}

// tabella dà la mappa di una sezione della configurazione.
func (g *Generale) tabella(nome string) *map[string]string {
	switch nome {
	case "input":
		return &g.Input
	case "spazi":
		return &g.Spazi
	case "scorciatoie":
		return &g.Scorciatoie
	case "ssh":
		return &g.SSH
	case "notifiche":
		return &g.Notifiche
	case "file":
		return &g.File
	case "sfondi":
		return &g.Sfondi
	case "istanze":
		return &g.Istanze
	case "colori_notifiche":
		return &g.ColoriNotifiche
	case "colori_tema":
		return &g.ColoriTema
	case "regole":
		return &g.Regole
	case "servizi":
		return &g.Servizi
	case "alimentazione":
		return &g.Alimentazione
	case "tunnel":
		return &g.Tunnel
	case "snippet":
		return &g.Snippet
	}
	return nil
}

func (l *locale) tabella(nome string) *map[string]string {
	switch nome {
	case "input":
		return &l.Input
	case "spazi":
		return &l.Spazi
	case "scorciatoie":
		return &l.Scorciatoie
	case "ssh":
		return &l.SSH
	case "notifiche":
		return &l.Notifiche
	case "file":
		return &l.File
	case "sfondi":
		return &l.Sfondi
	case "istanze":
		return &l.Istanze
	case "colori_notifiche":
		return &l.ColoriNotifiche
	case "colori_tema":
		return &l.ColoriTema
	case "regole":
		return &l.Regole
	case "servizi":
		return &l.Servizi
	case "alimentazione":
		return &l.Alimentazione
	case "tunnel":
		return &l.Tunnel
	case "snippet":
		return &l.Snippet
	}
	return nil
}

// unisciTabelle porta in g le tabelle di corewm.toml e poi di corewm.local.toml.
func unisciTabelle(g *Generale, letto Generale, loc locale) {
	for _, t := range Tabelle {
		dst := g.tabella(t)
		if *dst == nil {
			*dst = map[string]string{}
		}
		for k, v := range *letto.tabella(t) {
			(*dst)[k] = v
		}
		for k, v := range *loc.tabella(t) {
			if v == "" {
				delete(*dst, k)
				continue
			}
			(*dst)[k] = v
		}
	}
}

// impostaTabella gestisce config-set SEZIONE.CHIAVE [VALORE].
func impostaTabella(l *locale, chiave, valore string) (bool, error) {
	sez, k, ok := strings.Cut(chiave, ".")
	if !ok {
		return false, nil
	}
	m := l.tabella(sez)
	if m == nil {
		return false, nil
	}
	if *m == nil {
		*m = map[string]string{}
	}
	if valore == "" {
		// via dal locale; per le fonti e le scorciatoie scritte a mano in
		// corewm.toml si può spegnere con "-"
		if sez == "scorciatoie" {
			if c, err := tasti.Analizza(k); err == nil {
				k = c.String()
			}
		}
		delete(*m, k)
		return true, nil
	}
	k2, v2, err := ValidaTabella(sez, k, valore)
	if err != nil {
		return true, err
	}
	(*m)[k2] = v2
	return true, nil
}

// ModiSfondo: come l'immagine riempie lo schermo.
var ModiSfondo = []string{"riempi", "adatta", "estendi", "centra", "affianca"}

// ValidaSfondo controlla uno sfondo di [sfondi]: "#rrggbb" (tinta unita) o
// "PERCORSO[|modo]" con un percorso assoluto (o ~/…) a un'immagine, o
// "tema" (solo il colore di fondo del tema, senza lo sfondo di serie).
func ValidaSfondo(v string) error {
	if v == "tema" {
		return nil
	}
	if strings.HasPrefix(v, "#") {
		if !regexp.MustCompile(`^#[0-9A-Fa-f]{6}$`).MatchString(v) {
			return fmt.Errorf("sfondi: colore #rrggbb, non %q", v)
		}
		return nil
	}
	percorso, modo, con := strings.Cut(v, "|")
	if !strings.HasPrefix(percorso, "/") && !strings.HasPrefix(percorso, "~/") {
		return fmt.Errorf("sfondi: un percorso assoluto a un'immagine (o ~/…), oppure #rrggbb")
	}
	if strings.ContainsAny(percorso, "\n\"") {
		return fmt.Errorf("sfondi: percorso non valido")
	}
	if con {
		for _, m := range ModiSfondo {
			if m == modo {
				return nil
			}
		}
		return fmt.Errorf("sfondi: modo %s", strings.Join(ModiSfondo, ", "))
	}
	return nil
}

// ValidaRegola controlla una regola di [regole]: voci separate da virgole,
// spazio=1…99, monitor=NOME, fluttuante, tessera, larghezza=0.1…1 (o 10%…100%),
// massimizzata.
func ValidaRegola(v string) error {
	voci := 0
	for _, p := range strings.Split(v, ",") {
		p = strings.TrimSpace(p)
		if p == "" {
			continue
		}
		voci++
		k, val, _ := strings.Cut(p, "=")
		k, val = strings.TrimSpace(k), strings.TrimSpace(val)
		switch k {
		case "spazio":
			n, err := strconv.Atoi(val)
			if err != nil || n < 1 || n > 99 {
				return fmt.Errorf("spazio da 1 a 99")
			}
		case "monitor":
			if val == "" || strings.ContainsAny(val, " \n\"") {
				return fmt.Errorf("monitor=NOME (DP-1, HDMI-A-1…)")
			}
		case "fluttuante", "tessera", "massimizzata":
			if val != "" && val != "true" && val != "false" {
				return fmt.Errorf("%s senza valore (o true/false)", k)
			}
		case "larghezza":
			f, err := strconv.ParseFloat(strings.TrimSuffix(val, "%"), 64)
			if strings.HasSuffix(val, "%") || f > 1 {
				f /= 100
			}
			if err != nil || f < 0.1 || f > 1 {
				return fmt.Errorf("larghezza da 0.1 a 1 (o da 10%% a 100%%)")
			}
		default:
			return fmt.Errorf("voce sconosciuta %q (spazio, monitor, fluttuante, tessera, larghezza, massimizzata)", k)
		}
	}
	if voci == 0 {
		return fmt.Errorf("almeno una voce: spazio, monitor, fluttuante, tessera, larghezza, massimizzata")
	}
	return nil
}

var orario = regexp.MustCompile(`^([01]?\d|2[0-3]):[0-5]\d$`)

// ValidaServizio controlla una voce di [servizi]:
//   - host_controllo: secondi tra due controlli degli host (0 = spento, 15…3600)
//   - non_disturbare: "22:00-07:00" (fascia di ogni giorno) o "" / "spento"
//   - livello_minimo: livello sotto cui le notifiche delle fonti non si mostrano
//   - registrazioni: cartella delle registrazioni dello schermo
//   - sessione: "ripristina" o "spento" (riapertura delle finestre al login)
func ValidaServizio(chiave, valore string) error {
	switch chiave {
	case "host_controllo":
		n, err := strconv.Atoi(valore)
		if err != nil || (n != 0 && (n < 15 || n > 3600)) {
			return fmt.Errorf("servizi.host_controllo: secondi da 15 a 3600, o 0 per spento")
		}
	case "non_disturbare":
		if valore == "spento" || valore == "sempre" {
			return nil
		}
		da, a, ok := strings.Cut(valore, "-")
		if !ok || !orario.MatchString(strings.TrimSpace(da)) || !orario.MatchString(strings.TrimSpace(a)) {
			return fmt.Errorf("servizi.non_disturbare: HH:MM-HH:MM (es. 22:00-07:00), sempre o spento")
		}
	case "livello_minimo":
		for _, l := range LivelliNotifiche {
			if l == valore {
				return nil
			}
		}
		return fmt.Errorf("servizi.livello_minimo: %s", strings.Join(LivelliNotifiche, ", "))
	case "registrazioni":
		if !strings.HasPrefix(valore, "/") && !strings.HasPrefix(valore, "~/") {
			return fmt.Errorf("servizi.registrazioni: un percorso assoluto (o ~/…)")
		}
	case "sessione":
		if valore != "ripristina" && valore != "spento" {
			return fmt.Errorf("servizi.sessione: ripristina o spento")
		}
	default:
		return fmt.Errorf("servizi: host_controllo, non_disturbare, livello_minimo, registrazioni o sessione")
	}
	return nil
}

// AzioniInattivita, AzioniCritiche, AzioniCoperchio: valori delle azioni di [alimentazione].
var (
	AzioniInattivita = []string{"sospendi", "iberna", "ibrida", "spegni"}
	AzioniCritiche   = []string{"nessuna", "sospendi", "iberna", "ibrida", "spegni"}
	AzioniCoperchio  = []string{"default", "nessuna", "blocca", "spegni_schermo", "sospendi", "iberna", "ibrida", "spegni"}
)

// ValidaAlimentazione controlla una voce di [alimentazione]:
//   - attenua, spegni_schermo, sospendi: minuti di inattività (0 = mai, fino a 1440);
//     con _batteria i minuti a batteria (-1 = come con l'alimentatore)
//   - azione_inattivita: sospendi, iberna, ibrida, spegni
//   - batteria_bassa, batteria_critica: percentuali (0 = spento); azione_critica
//   - coperchio, coperchio_alimentato: default (logind) o un'azione; per
//     coperchio_alimentato anche eredita (come a batteria)
func ValidaAlimentazione(chiave, valore string) error {
	valore = strings.TrimSpace(valore)
	tra := func(min, max int) error {
		n, err := strconv.Atoi(valore)
		if err != nil || n < min || n > max {
			return fmt.Errorf("alimentazione.%s: un numero da %d a %d", chiave, min, max)
		}
		return nil
	}
	in := func(validi ...string) error {
		for _, v := range validi {
			if v == valore {
				return nil
			}
		}
		return fmt.Errorf("alimentazione.%s: %s", chiave, strings.Join(validi, ", "))
	}
	switch chiave {
	case "attenua", "spegni_schermo", "sospendi":
		return tra(0, 1440)
	case "attenua_batteria", "spegni_schermo_batteria", "sospendi_batteria":
		return tra(-1, 1440)
	case "batteria_bassa", "batteria_critica":
		return tra(0, 100)
	case "azione_inattivita":
		return in(AzioniInattivita...)
	case "azione_critica":
		return in(AzioniCritiche...)
	case "coperchio":
		return in(AzioniCoperchio...)
	case "coperchio_alimentato":
		return in(append([]string{"eredita"}, AzioniCoperchio...)...)
	}
	return fmt.Errorf("alimentazione: attenua, spegni_schermo, sospendi (anche _batteria), azione_inattivita, batteria_bassa, batteria_critica, azione_critica, coperchio o coperchio_alimentato")
}

// ValidaTunnel controlla una voce di [tunnel]: "HOST|L|8006:localhost:8006".
func ValidaTunnel(nome, valore string) error { return tunnel.Valida(nome, valore) }

// ColoriTavolozza: i colori di un tema modificabili uno per uno (colori_tema).
var ColoriTavolozza = []string{"fondo", "superficie", "pannello", "linea_inattiva", "testo", "testo_tenue",
	"accento", "critico", "manutenzione", "produzione", "test"}
