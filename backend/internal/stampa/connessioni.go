// Le connessioni di una stampante — Core:WM — Guido Cauli <guido.cauli@gmail.com>
//
// lpinfo elenca una riga per indirizzo: la stessa stampante può comparire
// come dnssd://, socket://, lpd:// e usb://. Qui le righe si raggruppano per
// apparecchio, e a ogni apparecchio di rete si chiede che cosa accetta (IPP,
// JetDirect, LPD): le connessioni possibili escono in ordine di preferenza.
package stampa

import (
	"context"
	"net"
	"net/url"
	"os"
	"os/exec"
	"regexp"
	"slices"
	"sort"
	"strconv"
	"strings"
	"sync"
	"time"

	"corewm/internal/i18n"
)

// Connessione: un modo di raggiungere la stampante.
type Connessione struct {
	URI  string `json:"uri"`
	Tipo string `json:"kind"` // ipp, ipps, socket, lpd, usb, hp, other
	// PerNome: indirizzo dnssd, che segue la stampante se cambia IP
	PerNome bool `json:"by_name"`
	// SenzaDriver: la stampante accetta IPP Everywhere
	SenzaDriver bool `json:"driverless"`
	Consigliata bool `json:"recommended"`
	peso        int
}

// Apparecchio: una stampante con le sue connessioni.
type Apparecchio struct {
	Nome        string        `json:"name"`
	Marca       string        `json:"make"`
	Modello     string        `json:"model"`
	Luogo       string        `json:"location"`
	Host        string        `json:"host"`
	DeviceID    string        `json:"device_id"`
	Lingue      []string      `json:"languages"` // PS, PCL, PDF, RASTER
	Connessioni []Connessione `json:"connections"`
	servizio    string        // nome dnssd
	nomeHost    string        // nome.local
}

// --- lettura degli indirizzi -----------------------------------------------------

// hostDi: l'host di un indirizzo di rete, "" per gli altri (usb, dnssd…).
func hostDi(uri string) string {
	u, err := url.Parse(uri)
	if err != nil {
		return ""
	}
	switch u.Scheme {
	case "ipp", "ipps", "http", "https", "socket", "lpd":
		return u.Hostname()
	case "hp", "hpfax":
		return u.Query().Get("ip") // hp:/net/MODELLO?ip=…
	}
	return ""
}

// servizioDi: nome e tipo di un indirizzo dnssd://NOME._ipp._tcp.local/…
func servizioDi(uri string) (nome, tipo string) {
	r, ok := strings.CutPrefix(uri, "dnssd://")
	if !ok {
		return "", ""
	}
	r, _, _ = strings.Cut(r, "/")
	if d, err := url.PathUnescape(r); err == nil {
		r = d
	}
	i := strings.LastIndex(r, "._tcp")
	if i < 0 {
		return "", ""
	}
	j := strings.LastIndex(r[:i], "._")
	if j < 0 {
		return "", ""
	}
	return r[:j], r[j+1 : i]
}

func connessioneDi(uri string) Connessione {
	c := Connessione{URI: uri, Tipo: "other"}
	schema, _, _ := strings.Cut(uri, ":")
	switch schema {
	case "ipp", "ipps", "socket", "lpd", "usb":
		c.Tipo = schema
	case "http":
		c.Tipo = "ipp"
	case "https":
		c.Tipo = "ipps"
	case "hp":
		c.Tipo = "hp"
	case "dnssd":
		c.PerNome = true
		switch _, t := servizioDi(uri); t {
		case "_ipp":
			c.Tipo = "ipp"
		case "_ipps":
			c.Tipo = "ipps"
		case "_pdl-datastream":
			c.Tipo = "socket"
		case "_printer":
			c.Tipo = "lpd"
		}
	}
	return c
}

// ammetteSenzaDriver: IPP Everywhere parla IPP; con socket, LPD e USB serve
// un driver.
func ammetteSenzaDriver(uri string) bool {
	c := connessioneDi(uri)
	return c.Tipo == "ipp" || c.Tipo == "ipps"
}

// lingueDi: i linguaggi di pagina da CMD: dell'IEEE 1284 e dai tipi MIME.
func lingueDi(deviceID string, formati []string) []string {
	var r []string
	metti := func(l string) {
		if !slices.Contains(r, l) {
			r = append(r, l)
		}
	}
	for _, c := range strings.Split(deviceID, ";") {
		k, v, _ := strings.Cut(c, ":")
		switch strings.ToUpper(strings.TrimSpace(k)) {
		case "CMD", "COMMAND SET":
			for _, l := range strings.Split(strings.ToUpper(v), ",") {
				l = strings.TrimSpace(l)
				switch {
				case strings.HasPrefix(l, "POSTSCRIPT") || l == "PS" || strings.HasPrefix(l, "PS3") || strings.HasPrefix(l, "PS2") || l == "BR-SCRIPT" || l == "KPDL":
					metti("PS")
				case strings.HasPrefix(l, "PCL") && l != "PCLM":
					metti("PCL")
				case strings.HasPrefix(l, "PDF"):
					metti("PDF")
				case strings.HasPrefix(l, "URF") || strings.HasPrefix(l, "PWG"):
					metti("RASTER")
				}
			}
		}
	}
	for _, f := range formati {
		switch strings.ToLower(f) {
		case "application/postscript":
			metti("PS")
		case "application/vnd.hp-pcl", "application/vnd.hp-pclxl":
			metti("PCL")
		case "application/pdf":
			metti("PDF")
		case "image/urf", "image/pwg-raster":
			metti("RASTER")
		}
	}
	return r
}

func campoID(deviceID string, chiavi ...string) string {
	for _, c := range strings.Split(deviceID, ";") {
		k, v, ok := strings.Cut(c, ":")
		if ok && slices.Contains(chiavi, strings.ToUpper(strings.TrimSpace(k))) {
			return strings.TrimSpace(v)
		}
	}
	return ""
}

// --- raggruppamento ----------------------------------------------------------------

// raggruppa le righe di lpinfo per apparecchio: stesso host, stesso nome
// dnssd, o (quando l'host di un nome non si sa) stesso modello se di quel
// modello in rete ce n'è uno solo. ip e hostDelServizio traducono i nomi.
func raggruppa(d []Dispositivo, ip func(string) string, hostServizio map[string]string) []Apparecchio {
	var r []*Apparecchio
	perChiave := map[string]*Apparecchio{}
	metti := func(a *Apparecchio, x Dispositivo) {
		a.Connessioni = append(a.Connessioni, connessioneDi(x.URI))
		pieno := func(v *string, n string) {
			if *v == "" {
				*v = n
			}
		}
		pieno(&a.DeviceID, x.DeviceID)
		pieno(&a.Marca, x.Marca)
		pieno(&a.Modello, x.Modello)
		pieno(&a.Luogo, x.Luogo)
		pieno(&a.Nome, x.Info)
	}
	for _, x := range d {
		if strings.HasPrefix(x.URI, "hpfax:") {
			continue
		}
		serv, _ := servizioDi(x.URI)
		host := hostDi(x.URI)
		if host == "" && serv != "" {
			host = hostServizio[serv]
		}
		nomeHost := host
		if host != "" {
			host = ip(host)
		}
		var chiavi []string
		if host != "" {
			chiavi = append(chiavi, "host "+host)
		}
		if serv != "" {
			chiavi = append(chiavi, "serv "+serv)
		}
		if len(chiavi) == 0 {
			// usb://…?serial=X, hp:/usb/…?serial=X: lo stesso apparecchio
			chiavi = []string{"uri " + x.URI}
			if u, err := url.Parse(x.URI); err == nil && u.Query().Get("serial") != "" {
				chiavi = []string{"serial " + u.Query().Get("serial")}
			}
		}
		var a *Apparecchio
		for _, k := range chiavi {
			if perChiave[k] != nil {
				a = perChiave[k]
				break
			}
		}
		if a == nil {
			a = &Apparecchio{}
			r = append(r, a)
		}
		for _, k := range chiavi {
			perChiave[k] = a
		}
		if a.Host == "" {
			a.Host = host
		}
		if serv != "" {
			a.servizio = serv
			if a.nomeHost == "" {
				a.nomeHost = nomeHost
			}
		}
		metti(a, x)
	}
	// i nomi senza host: al solo apparecchio in rete con quel modello
	var s []Apparecchio
	for _, a := range r {
		if a.Host == "" && a.servizio != "" && a.Modello != "" {
			var trovati []*Apparecchio
			stessi := 0
			for _, b := range r {
				if b.servizio != "" && b.Host == "" && chiaveModello(b.Marca, b.Modello) == chiaveModello(a.Marca, a.Modello) {
					stessi++
				}
				if b.Host != "" && b.servizio == "" && chiaveModello(b.Marca, b.Modello) == chiaveModello(a.Marca, a.Modello) {
					trovati = append(trovati, b)
				}
			}
			if len(trovati) == 1 && stessi == 1 {
				b := trovati[0]
				b.Connessioni = append(b.Connessioni, a.Connessioni...)
				b.servizio = a.servizio
				if a.Nome != "" {
					b.Nome = a.Nome
				}
				if b.DeviceID == "" {
					b.DeviceID = a.DeviceID
				}
				if b.Luogo == "" {
					b.Luogo = a.Luogo
				}
				a.Connessioni = nil
			}
		}
	}
	for _, a := range r {
		if len(a.Connessioni) > 0 {
			s = append(s, *a)
		}
	}
	return s
}

// --- sonda -----------------------------------------------------------------------

// porte delle prove (nei test cambiano)
var portaIPP, portaSocket, portaLPD = 631, 9100, 515

func aperta(ctx context.Context, host string, porta int) bool {
	d := net.Dialer{Timeout: 2 * time.Second}
	c, err := d.DialContext(ctx, "tcp", net.JoinHostPort(host, strconv.Itoa(porta)))
	if err != nil {
		return false
	}
	c.Close()
	return true
}

// uriHost: host[:porta] per un indirizzo; la porta di partenza si omette.
func uriHost(host string, porta, solita int) string {
	if porta != solita {
		return net.JoinHostPort(host, strconv.Itoa(porta))
	}
	if strings.Contains(host, ":") {
		return "[" + host + "]"
	}
	return host
}

// i percorsi IPP più usati, dal più comune
var percorsiIPP = []string{"/ipp/print", "/ipp/printer", "/ipp", "/ipp/port1", "/"}

// sonda chiede all'host quali connessioni accetta e completa a. Il percorso
// di un indirizzo IPP già noto si prova per primo.
func sonda(ctx context.Context, a *Apparecchio) {
	if a.Host == "" {
		return
	}
	var wg sync.WaitGroup
	var ipp, sock, lpd bool
	var attr map[string][]string
	var percorso string
	wg.Add(3)
	go func() {
		defer wg.Done()
		if ipp = aperta(ctx, a.Host, portaIPP); !ipp {
			return
		}
		prove := percorsiIPP
		for _, c := range a.Connessioni {
			if u, err := url.Parse(c.URI); err == nil && (c.Tipo == "ipp" || c.Tipo == "ipps") && !c.PerNome && len(u.Path) > 1 {
				prove = append([]string{u.EscapedPath()}, prove...)
			}
		}
		for _, p := range prove {
			hp := net.JoinHostPort(a.Host, strconv.Itoa(portaIPP))
			m, err := interrogaIPP(ctx, "http://"+hp+p, "ipp://"+hp+p)
			if err == nil && len(m) > 0 {
				attr, percorso = m, p
				return
			}
			if ctx.Err() != nil {
				return
			}
		}
	}()
	go func() { defer wg.Done(); sock = aperta(ctx, a.Host, portaSocket) }()
	go func() { defer wg.Done(); lpd = aperta(ctx, a.Host, portaLPD) }()
	wg.Wait()

	primo := func(k string) string {
		if len(attr[k]) > 0 {
			return strings.TrimSpace(attr[k][0])
		}
		return ""
	}
	pieno := func(v *string, n string) {
		if *v == "" {
			*v = n
		}
	}
	pieno(&a.DeviceID, primo("printer-device-id"))
	if m := primo("printer-make-and-model"); !strings.EqualFold(m, "unknown") {
		pieno(&a.Modello, m)
	}
	pieno(&a.Nome, primo("printer-info"))
	pieno(&a.Luogo, primo("printer-location"))
	formati := attr["document-format-supported"]
	a.Lingue = lingueDi(a.DeviceID, formati)
	senzaDriver := false
	for _, f := range formati {
		switch strings.ToLower(f) {
		case "image/urf", "image/pwg-raster", "application/pdf":
			senzaDriver = true
		}
	}
	ha := func(tipo string) bool {
		return slices.ContainsFunc(a.Connessioni, func(c Connessione) bool { return c.Tipo == tipo && !c.PerNome })
	}
	metti := func(uri string) { a.Connessioni = append(a.Connessioni, connessioneDi(uri)) }
	if attr != nil {
		if !ha("ipp") {
			metti("ipp://" + uriHost(a.Host, portaIPP, 631) + percorso)
		}
		// la variante cifrata, se la stampante la dichiara e risponde
		if !ha("ipps") {
			for _, s := range attr["printer-uri-supported"] {
				u, err := url.Parse(s)
				if err != nil || u.Scheme != "ipps" {
					continue
				}
				p, _ := strconv.Atoi(u.Port())
				if p == 0 {
					p = 631
				}
				if aperta(ctx, a.Host, p) {
					metti("ipps://" + uriHost(a.Host, p, 631) + u.EscapedPath())
				}
				break
			}
		}
	}
	if sock && !ha("socket") {
		metti("socket://" + net.JoinHostPort(a.Host, strconv.Itoa(portaSocket)))
	}
	if lpd && !ha("lpd") {
		metti("lpd://" + uriHost(a.Host, portaLPD, 515) + "/lp")
	}
	for i := range a.Connessioni {
		c := &a.Connessioni[i]
		if c.Tipo == "ipp" || c.Tipo == "ipps" {
			c.SenzaDriver = senzaDriver
		}
	}
}

// ordina le connessioni e segna la consigliata. nomeOk: il nome.local della
// stampante si risolve su questo computer (senza, dnssd:// non stampa).
func ordina(a *Apparecchio, nomeOk bool) {
	visti := map[string]bool{}
	var l []Connessione
	for _, c := range a.Connessioni {
		if visti[c.URI] {
			continue
		}
		visti[c.URI] = true
		switch {
		case c.SenzaDriver && c.PerNome && nomeOk && c.Tipo == "ipp":
			c.peso = 0
		case c.SenzaDriver && !c.PerNome && c.Tipo == "ipp":
			c.peso = 1
		case c.SenzaDriver && !c.PerNome:
			c.peso = 2
		case c.SenzaDriver && nomeOk:
			c.peso = 3
		case c.Tipo == "usb":
			c.peso = 4
		case c.Tipo == "socket" && !c.PerNome:
			c.peso = 5
		case c.Tipo == "hp":
			c.peso = 6
		case c.Tipo == "ipp" && !c.PerNome:
			c.peso = 7
		case c.Tipo == "ipps" && !c.PerNome:
			c.peso = 8
		case c.Tipo == "lpd" && !c.PerNome:
			c.peso = 9
		default:
			c.peso = 10
		}
		l = append(l, c)
	}
	sort.SliceStable(l, func(i, j int) bool { return l[i].peso < l[j].peso })
	if len(l) > 0 {
		l[0].Consigliata = true
	}
	a.Connessioni = l
}

// completa: sonda, marca e modello, nome da mostrare, ordine.
func completa(ctx context.Context, a *Apparecchio) {
	sonda(ctx, a)
	if a.Lingue == nil {
		a.Lingue = lingueDi(a.DeviceID, nil)
	}
	if a.Lingue == nil {
		a.Lingue = []string{}
	}
	if m := campoID(a.DeviceID, "MFG", "MANUFACTURER"); a.Marca == "" {
		a.Marca = m
	}
	if m := campoID(a.DeviceID, "MDL", "MODEL"); a.Modello == "" && m != "" {
		a.Modello = strings.TrimSpace(a.Marca + " " + m)
	}
	if a.Modello == "" {
		// usb://HP/LaserJet%204250?serial=…: marca e modello nell'indirizzo
		for _, c := range a.Connessioni {
			if u, err := url.Parse(c.URI); err == nil && c.Tipo == "usb" && len(u.Path) > 1 {
				h, _ := url.PathUnescape(u.Host)
				a.Marca, a.Modello = h, strings.TrimSpace(h+" "+strings.Trim(u.Path, "/"))
				break
			}
		}
	}
	if a.Marca == "" {
		a.Marca = marcaDa(a.Modello)
	}
	if a.Nome == "" {
		a.Nome = a.Modello
	}
	if a.Nome == "" {
		a.Nome = a.Host
	}
	nomeOk := false
	if strings.HasSuffix(strings.TrimSuffix(a.nomeHost, "."), ".local") {
		nomeOk = risolve(ctx, strings.TrimSuffix(a.nomeHost, ".")) != ""
	}
	ordina(a, nomeOk)
}

// risolve un nome con getent, che passa da NSS (mDNS compreso) come CUPS;
// il risolutore di Go no.
func risolve(ctx context.Context, nome string) string {
	if nome == "" || strings.HasPrefix(nome, "-") {
		return ""
	}
	if net.ParseIP(nome) != nil {
		return nome
	}
	ctx, fine := context.WithTimeout(ctx, 3*time.Second)
	defer fine()
	out, err := exec.CommandContext(ctx, "getent", "ahostsv4", nome).Output()
	if err != nil || len(out) == 0 {
		out, _ = exec.CommandContext(ctx, "getent", "hosts", nome).Output()
	}
	if c := strings.Fields(string(out)); len(c) > 0 {
		return c[0]
	}
	return ""
}

// hostServizi: nome dnssd → host, da ippfind (CUPS; su Debian cups-ipp-utils).
func hostServizi(ctx context.Context) map[string]string {
	r := map[string]string{}
	if _, err := trova("ippfind"); err != nil {
		return r
	}
	ctx, fine := context.WithTimeout(ctx, 8*time.Second)
	defer fine()
	// ippfind esce con 1 se non trova nulla
	out, _ := esegui(ctx, "ippfind", "-T", "3", "_ipp._tcp", "_ipps._tcp", "_pdl-datastream._tcp", "_printer._tcp",
		"-x", "printf", `%s\t%s\n`, "{service_name}", "{service_hostname}", ";")
	for _, riga := range strings.Split(out, "\n") {
		n, h, ok := strings.Cut(riga, "\t")
		if ok && n != "" && h != "" {
			if s, _ := servizioDi("dnssd://" + url.PathEscape(n)); s != "" {
				n = s
			}
			r[n] = strings.TrimSuffix(h, ".")
		}
	}
	return r
}

// Apparecchi: le righe di lpinfo (Dispositivi, da root) raggruppate per
// stampante e completate chiedendo a ciascuna, da utente.
func Apparecchi(ctx context.Context, d []Dispositivo) []Apparecchio {
	ctx, fine := context.WithTimeout(ctx, 40*time.Second)
	defer fine()
	servizi := map[string]string{}
	if slices.ContainsFunc(d, func(x Dispositivo) bool { return strings.HasPrefix(x.URI, "dnssd:") }) {
		servizi = hostServizi(ctx)
	}
	noti := map[string]string{}
	ip := func(h string) string {
		if v, ok := noti[h]; ok {
			return v
		}
		v := risolve(ctx, h)
		if v == "" {
			v = h
		}
		noti[h] = v
		return v
	}
	l := raggruppa(d, ip, servizi)
	var wg sync.WaitGroup
	posti := make(chan struct{}, 16)
	for i := range l {
		wg.Add(1)
		go func(a *Apparecchio) {
			defer wg.Done()
			posti <- struct{}{}
			defer func() { <-posti }()
			completa(ctx, a)
		}(&l[i])
	}
	wg.Wait()
	if l == nil {
		l = []Apparecchio{}
	}
	return l
}

var hostValido = regexp.MustCompile(`^[A-Za-z0-9]([A-Za-z0-9._-]{0,252})$`)

// ApparecchioDa: le connessioni di una stampante di cui si conosce l'host, l'IP
// o un indirizzo intero (anche quello di una coda già configurata).
func ApparecchioDa(ctx context.Context, testo string) (Apparecchio, error) {
	testo = strings.TrimSpace(testo)
	var d []Dispositivo
	a := Apparecchio{}
	if strings.Contains(testo, ":/") {
		if !uriValido.MatchString(testo) {
			return a, i18n.Errorf("invalid device address: %s", testo)
		}
		d = []Dispositivo{{URI: testo}}
		a.Host = hostDi(testo)
		if s, _ := servizioDi(testo); s != "" {
			h := hostServizi(ctx)[s]
			a.servizio, a.nomeHost, a.Nome = s, h, s
			a.Host = risolve(ctx, h)
		}
	} else {
		h := testo
		if x, _, err := net.SplitHostPort(testo); err == nil {
			h = x
		}
		h = strings.Trim(h, "[]")
		if net.ParseIP(h) == nil && !hostValido.MatchString(h) {
			return a, i18n.Errorf("invalid device address: %s", testo)
		}
		a.Host = h
	}
	if a.Host != "" {
		// il backend snmp di CUPS dice modello e linguaggi anche di chi non
		// parla IPP, e la coda LPD giusta
		d = append(d, snmp(ctx, a.Host)...)
	}
	for _, x := range d {
		a.Connessioni = append(a.Connessioni, connessioneDi(x.URI))
		if a.DeviceID == "" {
			a.DeviceID, a.Marca, a.Modello, a.Luogo = x.DeviceID, x.Marca, x.Modello, x.Luogo
		}
	}
	completa(ctx, &a)
	if len(a.Connessioni) == 0 {
		return a, i18n.Errorf("%s does not answer as a printer (IPP, port 9100, LPD)", testo)
	}
	return a, nil
}

var cartelleBackend = []string{"/usr/lib/cups/backend", "/usr/libexec/cups/backend"}

// snmp: "CLASSE URI "modello" "info" "device-id" "luogo"" dal backend di
// CUPS con l'host come argomento; nulla se manca o non si può eseguire.
func snmp(ctx context.Context, host string) []Dispositivo {
	for _, c := range cartelleBackend {
		p := c + "/snmp"
		if st, err := os.Stat(p); err != nil || st.Mode()&0o001 == 0 {
			continue
		}
		ctx, fine := context.WithTimeout(ctx, 12*time.Second)
		defer fine()
		cmd := exec.CommandContext(ctx, p, host)
		cmd.Env = append(os.Environ(), "LC_ALL=C")
		out, _ := cmd.Output()
		return leggiBackend(string(out))
	}
	return nil
}

func leggiBackend(out string) []Dispositivo {
	var r []Dispositivo
	for _, riga := range strings.Split(out, "\n") {
		c := strings.SplitN(riga, " ", 3)
		if len(c) < 3 || !uriValido.MatchString(c[1]) {
			continue
		}
		// i campi tra virgolette, con \" e \\ dentro
		var campi []string
		var b strings.Builder
		dentro := false
		for i := 0; i < len(c[2]); i++ {
			switch x := c[2][i]; {
			case x == '\\' && dentro && i+1 < len(c[2]):
				i++
				b.WriteByte(c[2][i])
			case x == '"':
				if dentro {
					campi = append(campi, b.String())
					b.Reset()
				}
				dentro = !dentro
			case dentro:
				b.WriteByte(x)
			}
		}
		for len(campi) < 4 {
			campi = append(campi, "")
		}
		if campi[0] == "Unknown" {
			campi[0] = ""
		}
		r = append(r, Dispositivo{Classe: c[0], URI: c[1], Modello: campi[0], Info: campi[1], DeviceID: campi[2], Luogo: campi[3],
			Marca: campoID(campi[2], "MFG", "MANUFACTURER"), ModelloID: campoID(campi[2], "MDL", "MODEL")})
	}
	return r
}
