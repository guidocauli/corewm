// La scelta del driver — Core:WM — Guido Cauli <guido.cauli@gmail.com>
//
// Dai driver che CUPS conosce (lpinfo -m) quelli per un modello, in ordine:
// senza driver (solo se la connessione è IPP), il modello esatto, i modelli
// della stessa serie, i generici del linguaggio della stampante. I PPD del
// database OpenPrinting (foomatic) arrivano dai pacchetti della distribuzione.
package stampa

import (
	"bufio"
	"context"
	"os/exec"
	"regexp"
	"slices"
	"sort"
	"strings"
)

// Richiesta: la stampante per cui si cerca il driver.
type Richiesta struct {
	URI         string
	Marca       string
	Modello     string
	Lingue      []string
	SenzaDriver bool // la stampante ha detto di accettare IPP Everywhere
}

var parolaRe = regexp.MustCompile(`[a-z0-9]+`)

// parole che non distinguono un modello
var paroleVuote = map[string]bool{"series": true, "printer": true, "serie": true, "all": true, "in": true, "one": true}

func parole(s string) []string {
	s = strings.ToLower(s)
	s = strings.NewReplacer("hewlett-packard", "hp", "hewlett packard", "hp", "kyocera mita", "kyocera", "konica minolta", "konicaminolta", "fuji xerox", "fujixerox", "oki data", "oki", "okidata", "oki", "tm-", "tm").Replace(s)
	return parolaRe.FindAllString(s, -1)
}

// marcaDa: la marca all'inizio di un modello ("Brother HL-L2350DW").
func marcaDa(modello string) string {
	p := parole(modello)
	if len(p) == 0 {
		return ""
	}
	for _, m := range []string{"hp", "brother", "canon", "epson", "samsung", "xerox", "kyocera", "ricoh", "lexmark", "konicaminolta", "oki", "dell", "sharp", "toshiba", "panasonic", "kodak", "fujixerox", "minolta", "dymo", "zebra", "infotec", "lanier", "gestetner", "nrg", "savin", "utax", "ta", "olivetti", "pantum", "star", "citizen"} {
		if p[0] == m {
			return strings.Fields(modello)[0]
		}
	}
	return ""
}

func paroleModello(marca, modello string) []string {
	m := parole(marca)
	var r []string
	for i, p := range parole(modello) {
		if paroleVuote[p] || (i < 2 && slices.Contains(m, p)) {
			continue
		}
		r = append(r, p)
	}
	return r
}

// chiaveModello: marca e modello senza spazi, trattini e parole vuote.
func chiaveModello(marca, modello string) string {
	if marca == "" {
		marca = marcaDa(modello)
	}
	return strings.Join(parole(marca), "") + " " + strings.Join(paroleModello(marca, modello), "")
}

// sigla: la parola che identifica il modello (l'ultima con almeno due cifre,
// o l'ultima con una cifra) e la sua radice senza le lettere finali: "m402dn" → "m402".
func sigla(p []string) (string, string) {
	s := ""
	for _, minimo := range []int{2, 1} {
		for _, x := range p {
			n := 0
			for _, c := range x {
				if c >= '0' && c <= '9' {
					n++
				}
			}
			if n >= minimo {
				s = x
			}
		}
		if s != "" {
			break
		}
	}
	return s, strings.TrimRight(s, "abcdefghijklmnopqrstuvwxyz")
}

// linguaDriver: il linguaggio che il driver manda alla stampante, se si capisce.
func linguaDriver(d string) string {
	l := " " + strings.Join(parole(d), " ") + " "
	switch {
	case strings.Contains(l, " postscript ") || strings.Contains(l, " ps ") || strings.Contains(l, " kpdl "):
		return "PS"
	case strings.Contains(l, " pdf "):
		return "PDF"
	case regexp.MustCompile(` (pcl[0-9a-z]*|pxl[a-z0-9]*|ljet[0-9a-z]*|cljet[0-9a-z]*|hpijs|pxlmono|pxlcolor) `).MatchString(l):
		return "PCL"
	}
	return ""
}

// punti di un driver per il modello: 0 se non c'entra; esatto se è proprio lui.
func punti(marca, voluto []string, descr string, lingue []string) (int, bool) {
	// il modello finisce dove comincia il nome del driver, che ha numeri suoi
	// ("HP LaserJet 4 - CUPS+Gutenprint v5.3.4", "…, using brlaser v6")
	mod := descr
	for _, f := range []string{" - CUPS+Gutenprint", " Foomatic/", ", hpcups", ", using ", ", "} {
		mod, _, _ = strings.Cut(mod, f)
	}
	d := parole(mod)
	if len(marca) > 0 {
		// la marca sta all'inizio della descrizione
		if len(d) == 0 || !slices.Contains(d[:min(3, len(d))], marca[0]) {
			return 0, false
		}
	}
	chiave := strings.Join(voluto, "")
	sig, radice := sigla(voluto)
	p, esatto := 0, false
	for i := range d {
		s := ""
		for j := i; j < len(d) && len(s) < len(chiave); j++ {
			s += d[j]
		}
		if s == chiave {
			p, esatto = 100, true
			break
		}
	}
	if !esatto && sig != "" {
		for _, x := range d {
			switch {
			case x == sig:
				p = max(p, 60)
			case len(radice) >= 3 && strings.TrimRight(x, "abcdefghijklmnopqrstuvwxyz") == radice:
				p = max(p, 40)
			}
		}
	}
	if p == 0 {
		return 0, false
	}
	// la stessa sigla e tutte le altre parole, magari in un altro ordine; se
	// una manca ("Aficio MP C2500", "IM C2500") è un altro modello
	if p == 60 && !slices.ContainsFunc(voluto, func(x string) bool { return !slices.Contains(d, x) }) {
		p, esatto = 80, true
	}
	// parole in comune: distingue "Color LaserJet 4250" da "LaserJet 4250"
	for _, x := range voluto {
		if slices.Contains(d, x) {
			p += 2
		}
	}
	basso := strings.ToLower(descr)
	if strings.Contains(basso, "(recommended)") {
		p += 5
	}
	if strings.Contains(basso, "plugin") {
		p -= 8 // serve un componente proprietario di HP
	}
	if strings.Contains(basso, "color") != slices.Contains(voluto, "color") {
		p -= 3
	}
	if l := linguaDriver(descr); l != "" && len(lingue) > 0 {
		noti := slices.DeleteFunc(slices.Clone(lingue), func(x string) bool { return x == "RASTER" })
		switch {
		case len(noti) == 0:
		case slices.Contains(noti, l):
			p += 4
		default:
			p -= 30 // la stampante non capisce quel linguaggio
		}
	}
	return max(p, 1), esatto
}

// i generici da offrire, per linguaggio, dal preferito
var generici = []struct {
	lingua string
	re     *regexp.Regexp
}{
	{"PS", regexp.MustCompile(`^Generic PostScript Printer$`)},
	{"PS", regexp.MustCompile(`^Generic PostScript Printer Foomatic/Postscript \(recommended\)`)},
	{"PDF", regexp.MustCompile(`^Generic PDF Printer`)},
	{"PCL", regexp.MustCompile(`^Generic PCL 6/PCL XL Printer Foomatic/.*\(recommended\)`)},
	{"PCL", regexp.MustCompile(`^Generic PCL 6/PCL XL Printer Foomatic/pxlmono$`)},
	{"PCL", regexp.MustCompile(`^Generic PCL 5e Printer Foomatic/.*\(recommended\)`)},
	{"PCL", regexp.MustCompile(`^Generic PCL Laser Printer`)},
	{"PCL", regexp.MustCompile(`^Generic PCL 5c Printer Foomatic/.*\(recommended\)`)},
}

// scegliDriver: i driver di lpinfo -m per la stampante, in ordine.
func scegliDriver(out string, q Richiesta, massimo int) []Driver {
	r := []Driver{}
	ipp := ammetteSenzaDriver(q.URI)
	if ipp && q.SenzaDriver {
		r = append(r, Driver{Nome: "everywhere", Descrizione: "IPP Everywhere (driverless)", Tipo: "driverless"})
	}
	marca := q.Marca
	if marca == "" {
		marca = marcaDa(q.Modello)
	}
	m, voluto := parole(marca), paroleModello(marca, q.Modello)
	type voto struct {
		d Driver
		p int
	}
	var l []voto
	gen := make([][]Driver, len(generici))
	sc := bufio.NewScanner(strings.NewReader(out))
	sc.Buffer(make([]byte, 64*1024), 1024*1024)
	for sc.Scan() {
		n, d, ok := strings.Cut(sc.Text(), " ")
		if !ok || n == "everywhere" || n == "raw" || strings.HasPrefix(n, "driverless") {
			continue
		}
		if strings.HasPrefix(d, "Generic ") {
			for i, g := range generici {
				if g.re.MatchString(d) {
					gen[i] = append(gen[i], Driver{Nome: n, Descrizione: d, Tipo: "generic"})
				}
			}
			continue
		}
		if len(voluto) == 0 {
			continue
		}
		if p, esatto := punti(m, voluto, d, q.Lingue); p > 0 {
			t := "similar"
			if esatto {
				t = "model"
			}
			l = append(l, voto{Driver{Nome: n, Descrizione: d, Tipo: t}, p})
		}
	}
	sort.SliceStable(l, func(i, j int) bool { return l[i].p > l[j].p })
	for i, v := range l {
		if i >= massimo {
			break
		}
		r = append(r, v.d)
	}
	// i generici: prima quelli di un linguaggio che la stampante dichiara
	noti := slices.Contains(q.Lingue, "PS") || slices.Contains(q.Lingue, "PCL") || slices.Contains(q.Lingue, "PDF")
	for _, giro := range []bool{true, false} {
		for i, g := range generici {
			if slices.Contains(q.Lingue, g.lingua) == giro {
				r = append(r, gen[i]...)
			}
		}
	}
	// IPP Everywhere non confermato dalla stampante: possibile, non per primo
	if ipp && !q.SenzaDriver {
		r = append(r, Driver{Nome: "everywhere", Descrizione: "IPP Everywhere (driverless)", Tipo: "driverless"})
	}
	// consigliato: il primo, se è una scelta fondata
	if len(r) > 0 {
		switch r[0].Tipo {
		case "driverless":
			r[0].Consigliato = q.SenzaDriver
		case "model":
			r[0].Consigliato = true
		case "generic":
			r[0].Consigliato = noti
		}
	}
	return r
}

// DriverPer: i driver per una stampante su una connessione.
func DriverPer(ctx context.Context, q Richiesta) ([]Driver, error) {
	out, err := esegui(ctx, "lpinfo", "-m")
	if err != nil {
		return nil, err
	}
	return scegliDriver(out, q, 40), nil
}

// --- pacchetti con i driver -----------------------------------------------------------

// PacchettiDriver: i pacchetti della distribuzione con altri driver.
type PacchettiDriver struct {
	Mancanti []string `json:"missing"` // da installare
	Presenti []string `json:"installed"`
	AUR      []string `json:"aur"` // solo Arch: non si installano da qui
}

// il database OpenPrinting (foomatic) e Gutenprint, per gestore di pacchetti
var databaseDriver = map[string][]string{
	"pacman": {"foomatic-db-engine", "foomatic-db-ppds", "foomatic-db-nonfree-ppds", "gutenprint", "foomatic-db-gutenprint-ppds"},
	"apt":    {"foomatic-db-compressed-ppds", "openprinting-ppds", "printer-driver-gutenprint"},
	"dnf":    {"foomatic", "foomatic-db-ppds", "gutenprint-cups"},
}

// i driver di singole marche
var driverMarca = map[string]map[string][]string{
	"pacman": {"hp": {"hplip"}},
	"apt": {
		"hp":            {"printer-driver-hpcups", "printer-driver-postscript-hp", "printer-driver-foo2zjs"},
		"brother":       {"printer-driver-brlaser", "printer-driver-ptouch"},
		"samsung":       {"printer-driver-splix"},
		"xerox":         {"printer-driver-splix", "printer-driver-foo2zjs"},
		"dell":          {"printer-driver-splix", "printer-driver-foo2zjs"},
		"epson":         {"printer-driver-escpr"},
		"konicaminolta": {"printer-driver-min12xxw", "printer-driver-foo2zjs"},
		"ricoh":         {"printer-driver-sag-gdi"},
		"oki":           {"printer-driver-oki"},
		"fujixerox":     {"printer-driver-fujixerox"},
		"dymo":          {"printer-driver-dymo"},
	},
	"dnf": {
		"hp":            {"hplip", "foo2zjs"},
		"brother":       {"printer-driver-brlaser", "ptouch-driver"},
		"samsung":       {"splix"},
		"xerox":         {"splix", "foo2zjs"},
		"dell":          {"splix", "foo2zjs"},
		"konicaminolta": {"foo2zjs"},
	},
}

var driverAUR = map[string][]string{
	"brother": {"brlaser"}, "samsung": {"splix"}, "xerox": {"splix"}, "dell": {"splix"},
	"epson": {"epson-inkjet-printer-escpr", "epson-inkjet-printer-escpr2"}, "canon": {"cnijfilter2"},
}

// comando e lettura dell'installato e del disponibile, per gestore
func pacchettiInstallati(ctx context.Context, gestore string, nomi []string) []string {
	var r []string
	for _, n := range nomi {
		var c *exec.Cmd
		switch gestore {
		case "pacman":
			c = exec.CommandContext(ctx, "pacman", "-Qq", "--", n)
		case "apt":
			c = exec.CommandContext(ctx, "dpkg-query", "-W", "-f", "${Status}", "--", n)
		default:
			c = exec.CommandContext(ctx, "rpm", "-q", "--", n)
		}
		out, err := c.Output()
		if err == nil && (gestore != "apt" || strings.HasSuffix(string(out), " installed")) {
			r = append(r, n)
		}
	}
	return r
}

// disponibile: il pacchetto è negli indici già scaricati (un nome che manca
// fermerebbe tutta l'installazione). Se la cache di dnf non c'è si lascia
// decidere all'installazione.
func disponibile(ctx context.Context, gestore, n string) bool {
	switch gestore {
	case "pacman":
		return exec.CommandContext(ctx, "pacman", "-Si", "--", n).Run() == nil
	case "apt":
		out, err := exec.CommandContext(ctx, "apt-cache", "show", "--no-all-versions", "--", n).Output()
		return err == nil && len(out) > 0
	}
	out, err := exec.CommandContext(ctx, "dnf", "-q", "-C", "repoquery", "--", n).Output()
	return err != nil || strings.TrimSpace(string(out)) != ""
}

// PacchettiPer: i pacchetti con altri driver per la marca. gestore: pacman, apt, dnf.
func PacchettiPer(ctx context.Context, gestore, marca string) PacchettiDriver {
	r := PacchettiDriver{Mancanti: []string{}, Presenti: []string{}, AUR: []string{}}
	tutti := slices.Clone(databaseDriver[gestore])
	if len(tutti) == 0 {
		return r
	}
	k := strings.Join(parole(marca), "")
	tutti = append(tutti, driverMarca[gestore][k]...)
	if gestore == "pacman" {
		for _, n := range driverAUR[k] {
			if len(pacchettiInstallati(ctx, gestore, []string{n})) == 0 {
				r.AUR = append(r.AUR, n)
			}
		}
	}
	presenti := pacchettiInstallati(ctx, gestore, tutti)
	for _, n := range tutti {
		switch {
		case slices.Contains(presenti, n):
			r.Presenti = append(r.Presenti, n)
		case disponibile(ctx, gestore, n):
			r.Mancanti = append(r.Mancanti, n)
		}
	}
	return r
}
