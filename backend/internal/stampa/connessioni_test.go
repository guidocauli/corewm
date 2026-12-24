// Test di connessioni e driver — Core:WM — Guido Cauli <guido.cauli@gmail.com>
package stampa

import (
	"bytes"
	"compress/gzip"
	"context"
	"encoding/binary"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"net/url"
	"strconv"
	"strings"
	"testing"
)

// una risposta di Get-Printer-Attributes
func rispostaIPP(attr [][2]string) []byte {
	var b bytes.Buffer
	b.Write([]byte{2, 0, 0, 0, 0, 0, 0, 1, 4})
	prima := ""
	for _, a := range attr {
		n := a[0]
		if n == prima {
			n = ""
		}
		prima = a[0]
		b.WriteByte(0x41)
		_ = binary.Write(&b, binary.BigEndian, uint16(len(n)))
		b.WriteString(n)
		_ = binary.Write(&b, binary.BigEndian, uint16(len(a[1])))
		b.WriteString(a[1])
	}
	b.WriteByte(3)
	return b.Bytes()
}

func TestIPP(t *testing.T) {
	m, err := leggiIPP(rispostaIPP([][2]string{{"printer-info", "Ufficio"}, {"document-format-supported", "image/urf"}, {"document-format-supported", "application/pdf"}}))
	if err != nil || m["printer-info"][0] != "Ufficio" || len(m["document-format-supported"]) != 2 {
		t.Fatal(m, err)
	}
	// risposte tronche o di errore: mai un panico
	b := rispostaIPP([][2]string{{"printer-info", "Ufficio"}})
	for i := range b {
		if _, err := leggiIPP(b[:i]); err == nil {
			t.Fatalf("accettata una risposta di %d byte su %d", i, len(b))
		}
	}
	b[2] = 4
	if _, err := leggiIPP(b); err == nil {
		t.Fatal("client-error accettato")
	}
}

func TestIndirizzi(t *testing.T) {
	for u, v := range map[string]string{
		"lpd://192.0.2.7/lp": "192.0.2.7", "socket://stampa.lan:9100": "stampa.lan", "ipp://[2001:db8::1]/ipp/print": "2001:db8::1",
		"hp:/net/LaserJet_4250?ip=192.0.2.9": "192.0.2.9", "usb://HP/LaserJet?serial=1": "", "dnssd://X._ipp._tcp.local/": "",
	} {
		if h := hostDi(u); h != v {
			t.Errorf("%s: %q", u, h)
		}
	}
	n, s := servizioDi("dnssd://Brother%20HL-L2350DW%20%5BUfficio%5D._pdl-datastream._tcp.local/?uuid=1")
	if n != "Brother HL-L2350DW [Ufficio]" || s != "_pdl-datastream" {
		t.Fatal(n, s)
	}
	if ammetteSenzaDriver("lpd://h/lp") || ammetteSenzaDriver("dnssd://X._printer._tcp.local/") || !ammetteSenzaDriver("dnssd://X._ipps._tcp.local/") {
		t.Fatal("IPP Everywhere sulla connessione sbagliata")
	}
	l := lingueDi("MFG:Brother;CMD:PJL,PCL,PCLXL,URF;MDL:HL-L2350DW series;", []string{"application/octet-stream"})
	if strings.Join(l, " ") != "PCL RASTER" {
		t.Fatal(l)
	}
}

func TestRaggruppa(t *testing.T) {
	d := leggiDispositivi(`Device: uri = lpd://192.0.2.7/BINARY_P1
        class = network
        info = Brother HL-L2350DW series
        make-and-model = Brother HL-L2350DW series
        device-id = MFG:Brother;MDL:HL-L2350DW series;CMD:PJL,PCL,PCLXL;
        location = Corridoio
Device: uri = dnssd://Brother%20HL-L2350DW%20series._ipp._tcp.local/?uuid=1
        class = network
        info = Brother HL-L2350DW series
        make-and-model = Brother HL-L2350DW series
        device-id = MFG:Brother;MDL:HL-L2350DW series;CMD:PJL,PCL,PCLXL,URF;
        location =
Device: uri = socket://stampa.lan
        class = network
        info = HP LaserJet 4250
        make-and-model = HP LaserJet 4250
        device-id =
        location =
Device: uri = usb://HP/LaserJet?serial=AB1
        class = direct
        info = HP LaserJet
        make-and-model = HP LaserJet
        device-id =
        location =
Device: uri = hp:/usb/LaserJet?serial=AB1
        class = direct
        info = HP LaserJet HPLIP
        make-and-model = HP LaserJet
        device-id =
        location =
`)
	ip := func(h string) string {
		if h == "stampa.lan" {
			return "192.0.2.8"
		}
		return h
	}
	a := raggruppa(d, ip, nil)
	if len(a) != 3 {
		t.Fatalf("%d apparecchi: %+v", len(a), a)
	}
	if a[0].Host != "192.0.2.7" || len(a[0].Connessioni) != 2 || a[0].Luogo != "Corridoio" {
		t.Fatalf("%+v", a[0])
	}
	if a[1].Host != "192.0.2.8" || len(a[2].Connessioni) != 2 {
		t.Fatalf("%+v", a[1:])
	}
	// due stampanti dello stesso modello: non si indovina di chi è il nome
	d = append(d, Dispositivo{URI: "lpd://192.0.2.99/lp", Marca: "Brother", Modello: "Brother HL-L2350DW series"})
	if a = raggruppa(d, ip, nil); len(a) != 5 {
		t.Fatalf("%d apparecchi: %+v", len(a), a)
	}
	// con l'host del nome sì
	if a = raggruppa(d, ip, map[string]string{"Brother HL-L2350DW series": "192.0.2.99"}); len(a) != 4 {
		t.Fatalf("%d apparecchi: %+v", len(a), a)
	}
}

func porta(t *testing.T, indirizzo string) int {
	t.Helper()
	_, p, err := net.SplitHostPort(indirizzo)
	if err != nil {
		t.Fatal(err)
	}
	n, _ := strconv.Atoi(p)
	return n
}

// una stampante finta con IPP, JetDirect e LPD
func TestSonda(t *testing.T) {
	formati := []string{"application/pdf", "image/urf", "application/postscript"}
	srv := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		b, _ := io.ReadAll(r.Body)
		if r.URL.Path != "/ipp/printer" || !bytes.Contains(b, []byte("printer-device-id")) {
			http.NotFound(w, r)
			return
		}
		a := [][2]string{{"printer-make-and-model", "Kyocera ECOSYS M2040dn"}, {"printer-info", "Segreteria"}}
		for _, f := range formati {
			a = append(a, [2]string{"document-format-supported", f})
		}
		w.Header().Set("Content-Type", "application/ipp")
		_, _ = w.Write(rispostaIPP(a))
	}))
	defer srv.Close()
	ascolta := func() net.Listener {
		l, err := net.Listen("tcp", "127.0.0.1:0")
		if err != nil {
			t.Fatal(err)
		}
		return l
	}
	s, l := ascolta(), ascolta()
	defer s.Close()
	defer l.Close()
	cb := cartelleBackend
	cartelleBackend = nil
	defer func() { portaIPP, portaSocket, portaLPD, cartelleBackend = 631, 9100, 515, cb }()
	u, _ := url.Parse(srv.URL)
	portaIPP, portaSocket, portaLPD = porta(t, u.Host), porta(t, s.Addr().String()), porta(t, l.Addr().String())

	a, err := ApparecchioDa(context.Background(), "127.0.0.1")
	if err != nil {
		t.Fatal(err)
	}
	if a.Nome != "Segreteria" || a.Modello != "Kyocera ECOSYS M2040dn" || a.Marca != "Kyocera" || strings.Join(a.Lingue, " ") != "PDF RASTER PS" {
		t.Fatalf("%+v", a)
	}
	if len(a.Connessioni) != 3 || a.Connessioni[0].Tipo != "ipp" || !a.Connessioni[0].SenzaDriver || !a.Connessioni[0].Consigliata ||
		!strings.HasSuffix(a.Connessioni[0].URI, "/ipp/printer") || a.Connessioni[1].Tipo != "socket" || a.Connessioni[2].Tipo != "lpd" {
		t.Fatalf("%+v", a.Connessioni)
	}
	// una coda LPD già configurata: il suo indirizzo resta fra le scelte, una volta sola
	portaLPD = 1
	a, err = ApparecchioDa(context.Background(), "lpd://127.0.0.1/BINARY_P1")
	if err != nil || len(a.Connessioni) != 3 || a.Connessioni[2].URI != "lpd://127.0.0.1/BINARY_P1" {
		t.Fatalf("%v %+v", err, a.Connessioni)
	}
	// IPP vecchio, senza raster né PDF: serve un driver, JetDirect viene prima
	formati = []string{"application/vnd.hp-PCL"}
	a, _ = ApparecchioDa(context.Background(), "127.0.0.1")
	if a.Connessioni[0].Tipo != "socket" || a.Connessioni[1].Tipo != "ipp" || a.Connessioni[1].SenzaDriver {
		t.Fatalf("%+v", a.Connessioni)
	}
	portaIPP, portaSocket = 1, 1
	if _, err = ApparecchioDa(context.Background(), "127.0.0.1"); err == nil {
		t.Fatal("nessuna porta aperta e nessun errore")
	}
	for _, x := range []string{"", "-x", "a b", "http:/ /x", "a;b"} {
		if _, err := ApparecchioDa(context.Background(), x); err == nil {
			t.Errorf("accettato %q", x)
		}
	}
}

func TestBackend(t *testing.T) {
	d := leggiBackend(`network socket://192.0.2.5 "HP LaserJet 4250" "HP \"Sala\" 4250" "MFG:HP;MDL:LaserJet 4250;CMD:PCL,POSTSCRIPT;" "Piano 1"` + "\nDEBUG: x\n")
	if len(d) != 1 || d[0].Info != `HP "Sala" 4250` || d[0].Luogo != "Piano 1" || d[0].ModelloID != "LaserJet 4250" {
		t.Fatalf("%+v", d)
	}
}

// righe vere di lpinfo -m
const lpinfoM = `everywhere IPP Everywhere
raw Raw Queue
drv:///sample.drv/generic.ppd Generic PostScript Printer
drv:///sample.drv/generpcl.ppd Generic PCL Laser Printer
lsb/usr/cupsfilters/Generic-PDF_Printer-PDF.ppd Generic PDF Printer
f/Generic-PCL_6-pxlcolor.ppd Generic PCL 6/PCL XL Printer Foomatic/pxlcolor (recommended)
g://hp-lj_4250/expert HP LaserJet 4250 - CUPS+Gutenprint v5.3.4
f/HP-LaserJet_4250-Postscript.ppd HP LaserJet 4250 Foomatic/Postscript (recommended)
drv:///hpcups.drv/hp-laserjet_4250-pcl3.ppd HP LaserJet 4250 pcl3, hpcups 3.23.12
g://hp-lj_4/expert HP LaserJet 4 - CUPS+Gutenprint v5.3.4
g://hp-lj_42/expert HP LaserJet 4200 - CUPS+Gutenprint v5.3.4
f/HP-Color_LaserJet_4250x.ppd Lexmark 4250
drv:///brlaser.drv/brl2300d.ppd Brother HL-L2300D series, using brlaser v6
drv:///brlaser.drv/brl2350d.ppd Brother HL-L2350DW series, using brlaser v6
drv:///splix-samsung.drv/scx4200.ppd Samsung SCX-4200, 2.0.0
o/Ricoh-Aficio_MP_C2500_PXL.ppd Ricoh Aficio MP C2500 PXL
o/Ricoh-Aficio_MP_C2500_PS.ppd Ricoh Aficio MP C2500 PS
h/hp-m402.ppd HP LaserJet Pro M402-M403 n-dne PCL 6, hpcups
`

func TestScegliDriver(t *testing.T) {
	primo := func(q Richiesta) Driver {
		t.Helper()
		r := scegliDriver(lpinfoM, q, 40)
		if len(r) == 0 {
			t.Fatalf("%+v: nessun driver", q)
		}
		return r[0]
	}
	lpd := "lpd://192.0.2.7/lp"
	for _, c := range []struct {
		q      Richiesta
		vuole  string
		tipo   string
		consig bool
	}{
		{Richiesta{URI: lpd, Marca: "Brother", Modello: "Brother HL-L2350DW series"}, "brl2350d", "model", true},
		{Richiesta{URI: lpd, Marca: "Samsung", Modello: "SCX-4200 Series"}, "scx4200", "model", true},
		{Richiesta{URI: lpd, Marca: "Hewlett-Packard", Modello: "HP LaserJet 4250", Lingue: []string{"PCL", "PS"}}, "4250-Postscript", "model", true},
		{Richiesta{URI: lpd, Modello: "Ricoh Aficio MP C2500", Lingue: []string{"PCL"}}, "C2500_PXL", "model", true},
		{Richiesta{URI: lpd, Marca: "HP", Modello: "HP LaserJet Pro M402dn"}, "hp-m402", "similar", false},
		// modello sconosciuto: il generico del linguaggio dichiarato
		{Richiesta{URI: lpd, Marca: "Pantum", Modello: "Pantum P3300DW", Lingue: []string{"PCL"}}, "pxlcolor", "generic", true},
		{Richiesta{URI: lpd}, "generic.ppd", "generic", false},
		{Richiesta{URI: "ipp://192.0.2.7/ipp/print", SenzaDriver: true, Marca: "HP", Modello: "HP LaserJet 4250"}, "everywhere", "driverless", true},
	} {
		if d := primo(c.q); !strings.Contains(d.Nome, c.vuole) || d.Tipo != c.tipo || d.Consigliato != c.consig {
			t.Errorf("%+v: %+v", c.q, d)
		}
	}
	// con LPD, socket e USB niente IPP Everywhere; con un IPP non confermato in fondo
	for _, u := range []string{lpd, "socket://h:9100", "usb://HP/X"} {
		for _, d := range scegliDriver(lpinfoM, Richiesta{URI: u, SenzaDriver: true}, 40) {
			if d.Nome == "everywhere" || d.Nome == "raw" {
				t.Errorf("%s: %+v", u, d)
			}
		}
	}
	r := scegliDriver(lpinfoM, Richiesta{URI: "ipp://h/ipp"}, 40)
	if r[len(r)-1].Nome != "everywhere" || r[0].Nome == "everywhere" {
		t.Fatalf("%+v", r)
	}
	// "LaserJet 4" non è il 4250 né il 4200
	r = scegliDriver(lpinfoM, Richiesta{URI: lpd, Marca: "HP", Modello: "HP LaserJet 4"}, 40)
	if r[0].Nome != "g://hp-lj_4/expert" || r[1].Tipo != "generic" {
		t.Fatalf("%+v", r)
	}
}

func TestCoda(t *testing.T) {
	q := Coda{Nome: "x", URI: "lpd://h/lp", Driver: "everywhere"}
	if q.controlla() == nil {
		t.Fatal("IPP Everywhere accettato con LPD")
	}
	q = Coda{Nome: "x", URI: "lpd://h/lp"}
	if q.controlla() == nil {
		t.Fatal("LPD senza driver accettato")
	}
	q = Coda{Nome: "x", URI: "ipp://h/ipp"}
	if q.controlla() != nil || q.Driver != "everywhere" {
		t.Fatal(q)
	}
	ppd := "*PPD-Adobe: \"4.3\"\n"
	var z bytes.Buffer
	w := gzip.NewWriter(&z)
	_, _ = w.Write([]byte(ppd))
	w.Close()
	for _, s := range []string{ppd, z.String()} {
		if b, err := LeggiPPD(strings.NewReader(s)); err != nil || string(b) != ppd {
			t.Fatal(err)
		}
	}
	if _, err := LeggiPPD(strings.NewReader("root:x:0:0")); err == nil {
		t.Fatal("accettato un file che non è un PPD")
	}
}

func TestNomiScanner(t *testing.T) {
	for _, d := range []string{"airscan:e0:Brother DCP-L2550DN series", "airscan:w1:HP OfficeJet (Ufficio \"2\") l'unica", "epson2:libusb:001:004", "airscan:e2:Canon è"} {
		if !DispositivoValido(d) {
			t.Errorf("rifiutato %q", d)
		}
	}
	for _, d := range []string{"", "-A", " x", "a\nb", "a\x00", "a\xff"} {
		if DispositivoValido(d) {
			t.Errorf("accettato %q", d)
		}
	}
}
