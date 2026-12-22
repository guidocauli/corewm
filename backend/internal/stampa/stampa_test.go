// Test di stampa — Core:WM — Guido Cauli <guido.cauli@gmail.com>
package stampa

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

const lpstatLP = `printer PDF now printing PDF-1.  enabled since Tue Dec 22 17:16:37 2026
	cfFilterChain: universal (PID 22831) exited with no errors.
	Form mounted:
	Description: Stampante PDF
	Alerts: none
	Location: Ufficio 2
	Connection: direct
printer Ufficio disabled since Tue Dec 22 17:16:37 2026 -
	toner esaurito
	Form mounted:
	Description: Ufficio
	Location:
printer Nuova is idle.  enabled since Tue Dec 22 17:16:37 2026
	Form mounted:
	Description: Nuova
`

func TestStampanti(t *testing.T) {
	s := leggiStampanti(lpstatLP)
	if len(s) != 3 {
		t.Fatalf("%+v", s)
	}
	if s[0].Stato != "printing" || s[0].Descrizione != "Stampante PDF" || s[0].Luogo != "Ufficio 2" || s[0].Motivo != "" {
		t.Fatalf("%+v", s[0])
	}
	if s[1].Stato != "disabled" || s[1].Motivo != "toner esaurito" || s[1].Luogo != "" {
		t.Fatalf("%+v", s[1])
	}
	if s[2].Stato != "idle" || s[2].Motivo != "" {
		t.Fatalf("%+v", s[2])
	}
	if u := leggiURI("device for PDF: cups-pdf:/\ndevice for Ufficio: ipp://192.0.2.10/ipp/print\n"); u["Ufficio"] != "ipp://192.0.2.10/ipp/print" {
		t.Fatal(u)
	}
	if a := leggiAccetta("PDF accepting requests since x\nUfficio not accepting requests since x -\n"); !a["PDF"] || a["Ufficio"] {
		t.Fatal(a)
	}
	if d := leggiDefault("system default destination: PDF\n"); d != "PDF" {
		t.Fatal(d)
	}
	if d := leggiDefault("no system default destination\n"); d != "" {
		t.Fatal(d)
	}
}

func TestLavori(t *testing.T) {
	o := "PDF-1                   root              1024   Tue Dec 22 17:16:37 2026\nUff-ic-io-12  anna  2048   Tue Dec 22 17:16:37 2026\n"
	q := "Rank    Owner   Job     File(s)                         Total Size\nactive  root    1       Relazione Q4                    1024 bytes\n1st     anna    12      doc con spazi                   2048 bytes\n"
	l := leggiLavori(o, q)
	if len(l) != 2 || l[0].Titolo != "Relazione Q4" || !l[0].Attivo || l[1].Stampante != "Uff-ic-io" || l[1].Titolo != "doc con spazi" || l[1].Byte != 2048 || l[1].Attivo {
		t.Fatalf("%+v", l)
	}
}

func TestOpzioni(t *testing.T) {
	o := leggiOpzioni("PageSize/Page Size: Custom.WIDTHxHEIGHT Letter *A4 A5\nDuplex/2-Sided Printing: *None DuplexNoTumble\nColorModel: Gray *RGB\n")
	if len(o) != 3 || o[0].Valore != "A4" || len(o[0].Scelte) != 3 || o[1].Etichetta != "2-Sided Printing" || o[2].Etichetta != "ColorModel" || o[2].Valore != "RGB" {
		t.Fatalf("%+v", o)
	}
}

func TestDispositivi(t *testing.T) {
	out := `Device: uri = cups-pdf:/
        class = file
        info = CUPS-PDF
        make-and-model = Virtual PDF Printer
        location =
Device: uri = serial:/dev/ttyS0?baud=115200
        class = serial
        info = Serial Port #1
        make-and-model = Unknown
Device: uri = socket
        class = network
Device: uri = ipp://HP%20LaserJet._ipp._tcp.local/
        class = network
        info = HP LaserJet
        make-and-model = HP LaserJet Pro M404
        device-id = MFG:HP;MDL:LaserJet Pro M404;CMD:PCL;
        location = Corridoio
`
	d := leggiDispositivi(out)
	if len(d) != 2 || d[0].Classe != "network" || d[0].Luogo != "Corridoio" || d[0].Marca != "HP" || d[0].ModelloID != "LaserJet Pro M404" || d[1].URI != "cups-pdf:/" {
		t.Fatalf("%+v", d)
	}
}

func TestDriver(t *testing.T) {
	out := "everywhere IPP Everywhere\nlsb/usr/cups-pdf/CUPS-PDF_opt.ppd Generic CUPS-PDF Printer (w/ options)\ndrv:///sample.drv/epson9.ppd Epson 9-Pin Series\ndrv:///hp/hpcups.drv/hp-laserjet_pro_m404.ppd HP LaserJet Pro M404, hpcups\n"
	d := filtraDriver(out, "hp laserjet", 50)
	if len(d) != 2 || d[0].Nome != "everywhere" || !strings.Contains(d[1].Nome, "m404") {
		t.Fatalf("%+v", d)
	}
	if d := filtraDriver(out, "", 2); len(d) != 2 {
		t.Fatalf("%+v", d)
	}
}

func TestNomi(t *testing.T) {
	for _, n := range []string{"PDF", "HP_LaserJet-M404", "ufficio.2"} {
		if !NomeValido(n) {
			t.Error(n)
		}
	}
	for _, n := range []string{"", "-x", "a b", "a/b", "a#b", "a'b"} {
		if NomeValido(n) {
			t.Errorf("%q", n)
		}
	}
	if !idLavoro.MatchString("PDF-12") || idLavoro.MatchString("-a") || idLavoro.MatchString("PDF") {
		t.Fatal("id")
	}
	for _, u := range []string{"ipp://192.0.2.10/ipp/print", "usb://HP/LaserJet?serial=1", "cups-pdf:/", "socket://10.0.0.5:9100"} {
		if !uriValido.MatchString(u) {
			t.Error(u)
		}
	}
	for _, u := range []string{"-x", "ipp://a b", "nienteschema"} {
		if uriValido.MatchString(u) {
			t.Error(u)
		}
	}
}

func TestScanner(t *testing.T) {
	s := leggiScanner("test:0\tNoname\tfrontend-tester\tvirtual device\nairscan:e0:HP\tHP\tOfficeJet\teSCL network scanner\n")
	if len(s) != 2 || s[1].Dispositivo != "airscan:e0:HP" || s[1].Tipo != "eSCL network scanner" {
		t.Fatalf("%+v", s)
	}
	o := leggiOpzioniScanner("  Scan mode:\n    --mode Gray|Color [Gray]\n    --resolution 1..1200dpi (in steps of 1) [50]\n    --source Flatbed|Automatic Document Feeder [Flatbed]\n")
	if len(o.Modi) != 2 || o.Modo != "Gray" || o.Risoluzione != 50 || o.Risoluzioni[0] != 50 || o.Risoluzioni[1] != 75 || o.Risoluzioni[len(o.Risoluzioni)-1] != 1200 || o.Sorgenti[1] != "Automatic Document Feeder" {
		t.Fatalf("%+v", o)
	}
	o = leggiOpzioniScanner("    --resolution 75|150|300dpi [150]\n")
	if len(o.Risoluzioni) != 3 || o.Risoluzione != 150 {
		t.Fatalf("%+v", o)
	}
	dir := t.TempDir()
	a, f, err := ArgScansione("test:0", "Color", 300, "Automatic Document Feeder", "pdf", filepath.Join(dir, "Scansioni"))
	if err != nil || !strings.HasSuffix(f, ".pdf") || a[len(a)-1] != "Automatic Document Feeder" {
		t.Fatalf("%v %s %v", a, f, err)
	}
	os.WriteFile(f, nil, 0o644)
	_, f2, _ := ArgScansione("test:0", "", 0, "", "pdf", filepath.Join(dir, "Scansioni"))
	if f2 == f {
		t.Fatal("file sovrascritto")
	}
	if _, _, err := ArgScansione("-x", "", 0, "", "pdf", dir); err == nil {
		t.Fatal("dispositivo con -")
	}
	if _, _, err := ArgScansione("test:0", "--help", 0, "", "pdf", dir); err == nil {
		t.Fatal("modo con -")
	}
	if _, _, err := ArgScansione("test:0", "", 0, "", "bmp", dir); err == nil {
		t.Fatal("formato")
	}
}
