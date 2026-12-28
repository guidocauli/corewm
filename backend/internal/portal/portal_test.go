// Core:WM — Guido Cauli <guido.cauli@gmail.com>
package portal

import (
	"context"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"

	"github.com/godbus/dbus/v5"
)

// finto qs: scrive nel file d'uscita ciò che dice FINTO_SCELTA (vuoto:
// annulla) e annota le richieste in FINTO_LOG
func preparaFinto(t *testing.T, scelta string) string {
	t.Helper()
	d := t.TempDir()
	os.WriteFile(filepath.Join(d, "shell.qml"), []byte("// finto\n"), 0o644)
	bin := filepath.Join(d, "bin")
	os.Mkdir(bin, 0o755)
	log := filepath.Join(d, "log")
	script := `#!/bin/sh
env | grep '^COREWM_SCEGLI_' > "` + log + `"
[ -n "$FINTO_ATTESA" ] && sleep "$FINTO_ATTESA"
[ -n "$FINTO_SCELTA" ] && printf '%s\n' "$FINTO_SCELTA" > "$COREWM_SCEGLI_USCITA"
exit 0
`
	os.WriteFile(filepath.Join(bin, "qs"), []byte(script), 0o755)
	t.Setenv("PATH", bin+":"+os.Getenv("PATH"))
	t.Setenv("COREWM_SCEGLI_QML", d)
	t.Setenv("XDG_RUNTIME_DIR", d)
	t.Setenv("FINTO_SCELTA", scelta)
	return log
}

func TestChoose(t *testing.T) {
	log := preparaFinto(t, `["/tmp/a b.txt","relativo","/tmp/c/"]`)
	p, err := Choose(context.Background(), Request{Mode: ModeOpen, Multiple: true, Title: "T",
		Filters: []Filter{{"Testo", []string{"*.txt"}}, {"Immagini", []string{"*.png"}}}, Filter: 1})
	if err != nil {
		t.Fatal(err)
	}
	if len(p) != 2 || p[0] != "/tmp/a b.txt" || p[1] != "/tmp/c" {
		t.Fatalf("scelti: %q", p)
	}
	b, _ := os.ReadFile(log)
	s := string(b)
	for _, w := range []string{"COREWM_SCEGLI_MODO=file", "COREWM_SCEGLI_MULTIPLI=1", "COREWM_SCEGLI_TITOLO=T",
		`COREWM_SCEGLI_TIPI=[{"nome":"Immagini","modelli":["*.png"]},{"nome":"Testo","modelli":["*.txt"]}]`} {
		if !strings.Contains(s, w) {
			t.Errorf("manca %s in\n%s", w, s)
		}
	}
	// annullata: niente file d'uscita
	t.Setenv("FINTO_SCELTA", "")
	if _, err := Choose(context.Background(), Request{}); err != ErrCancelled {
		t.Fatalf("annullata: %v", err)
	}
	// il contesto chiude il selettore
	t.Setenv("FINTO_ATTESA", "5")
	ctx, stop := context.WithTimeout(context.Background(), 200*time.Millisecond)
	defer stop()
	t0 := time.Now()
	if _, err := Choose(ctx, Request{}); err != ErrCancelled || time.Since(t0) > 3*time.Second {
		t.Fatalf("chiusura: %v dopo %v", err, time.Since(t0))
	}
}

// il backend sul bus: OpenFile con filtri, SaveFile, Close
func TestPortale(t *testing.T) {
	if _, err := exec.LookPath("dbus-daemon"); err != nil {
		t.Skip("dbus-daemon assente")
	}
	log := preparaFinto(t, `["/tmp/x y.png"]`)
	d := t.TempDir()
	conf := filepath.Join(d, "bus.conf")
	sock := filepath.Join(d, "bus")
	os.WriteFile(conf, []byte(`<!DOCTYPE busconfig PUBLIC "-//freedesktop//DTD D-BUS Bus Configuration 1.0//EN" "http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd">
<busconfig><type>session</type><listen>unix:path=`+sock+`</listen><auth>EXTERNAL</auth>
<policy context="default"><allow send_destination="*" eavesdrop="true"/><allow eavesdrop="true"/><allow own="*"/></policy></busconfig>`), 0o644)
	daemon := exec.Command("dbus-daemon", "--config-file="+conf, "--nofork")
	if err := daemon.Start(); err != nil {
		t.Skip(err)
	}
	defer daemon.Process.Kill()
	for i := 0; i < 50; i++ {
		if _, err := os.Stat(sock); err == nil {
			break
		}
		time.Sleep(20 * time.Millisecond)
	}
	t.Setenv("DBUS_SESSION_BUS_ADDRESS", "unix:path="+sock)
	go Serve(0)
	c, err := dbus.Connect("unix:path=" + sock)
	if err != nil {
		t.Fatal(err)
	}
	defer c.Close()
	var o dbus.BusObject
	for i := 0; i < 100; i++ {
		var ok bool
		c.BusObject().Call("org.freedesktop.DBus.NameHasOwner", 0, BusName).Store(&ok)
		if ok {
			break
		}
		time.Sleep(20 * time.Millisecond)
	}
	o = c.Object(BusName, objectPath)
	v, err := o.GetProperty(ifaceChooser + ".version")
	if err != nil || v.Value().(uint32) != chooserVersion {
		t.Fatalf("version: %v %v", v, err)
	}
	type modello struct {
		T uint32
		M string
	}
	type filtro struct {
		N string
		L []modello
	}
	filtri := []filtro{
		{"Immagini", []modello{{0, "*.png"}, {0, "*.jpg"}}},
		{"Tutto", []modello{{0, "*"}}},
	}
	opt := map[string]dbus.Variant{
		"multiple":       dbus.MakeVariant(true),
		"filters":        dbus.MakeVariant(filtri),
		"current_filter": dbus.MakeVariant(filtro{"Tutto", []modello{{0, "*"}}}),
		"current_folder": dbus.MakeVariant([]byte("/tmp\x00")),
	}
	var resp uint32
	var ris map[string]dbus.Variant
	err = o.Call(ifaceChooser+".OpenFile", 0, dbus.ObjectPath("/org/freedesktop/portal/desktop/request/1_1/t1"), "app", "", "Apri", opt).Store(&resp, &ris)
	if err != nil || resp != 0 {
		t.Fatalf("OpenFile: %v %d", err, resp)
	}
	if u := ris["uris"].Value().([]string); len(u) != 1 || u[0] != "file:///tmp/x%20y.png" {
		t.Fatalf("uris: %v", u)
	}
	b, _ := os.ReadFile(log)
	if s := string(b); !strings.Contains(s, `COREWM_SCEGLI_TIPI=[{"nome":"Tutto","modelli":["*"]},{"nome":"Immagini","modelli":["*.png","*.jpg"]}]`) ||
		!strings.Contains(s, "COREWM_SCEGLI_CARTELLA=/tmp\n") || !strings.Contains(s, "COREWM_SCEGLI_MULTIPLI=1") {
		t.Fatalf("richiesta:\n%s", s)
	}
	// SaveFile con current_file
	opt = map[string]dbus.Variant{"current_file": dbus.MakeVariant([]byte("/home/u/doc.txt\x00"))}
	if err := o.Call(ifaceChooser+".SaveFile", 0, dbus.ObjectPath("/org/freedesktop/portal/desktop/request/1_1/t2"), "app", "", "", opt).Store(&resp, &ris); err != nil || resp != 0 {
		t.Fatalf("SaveFile: %v %d", err, resp)
	}
	b, _ = os.ReadFile(log)
	if s := string(b); !strings.Contains(s, "COREWM_SCEGLI_MODO=salva") || !strings.Contains(s, "COREWM_SCEGLI_NOME=doc.txt") || !strings.Contains(s, "COREWM_SCEGLI_CARTELLA=/home/u\n") {
		t.Fatalf("salva:\n%s", s)
	}
	// SaveFiles: cartella + nomi
	t.Setenv("FINTO_SCELTA", `["/srv/dest"]`)
	opt = map[string]dbus.Variant{"files": dbus.MakeVariant([][]byte{[]byte("a.txt\x00"), []byte("b.txt\x00")})}
	if err := o.Call(ifaceChooser+".SaveFiles", 0, dbus.ObjectPath("/org/freedesktop/portal/desktop/request/1_1/t3"), "app", "", "", opt).Store(&resp, &ris); err != nil || resp != 0 {
		t.Fatalf("SaveFiles: %v %d", err, resp)
	}
	if u := ris["uris"].Value().([]string); len(u) != 2 || u[1] != "file:///srv/dest/b.txt" {
		t.Fatalf("SaveFiles uris: %v", u)
	}
	// Close durante la scelta: risposta 1 (annullata)
	t.Setenv("FINTO_ATTESA", "5")
	h := dbus.ObjectPath("/org/freedesktop/portal/desktop/request/1_1/t4")
	ch := make(chan *dbus.Call, 1)
	o.Go(ifaceChooser+".OpenFile", 0, ch, h, "app", "", "", map[string]dbus.Variant{})
	time.Sleep(300 * time.Millisecond)
	if err := c.Object(BusName, h).Call(ifaceRequest+".Close", 0).Err; err != nil {
		t.Fatal(err)
	}
	select {
	case r := <-ch:
		if r.Err != nil || r.Body[0].(uint32) != 1 {
			t.Fatalf("Close: %v %v", r.Err, r.Body)
		}
	case <-time.After(3 * time.Second):
		t.Fatal("Close non ha chiuso il selettore")
	}
}

func TestPlaces(t *testing.T) {
	h := t.TempDir()
	t.Setenv("HOME", h)
	t.Setenv("XDG_CONFIG_HOME", filepath.Join(h, ".config"))
	for _, d := range []string{"Documenti", "Modelli", ".config/gtk-3.0", "lavoro", "dati"} {
		os.MkdirAll(filepath.Join(h, d), 0o755)
	}
	os.WriteFile(filepath.Join(h, ".config/user-dirs.dirs"), []byte("# x\nXDG_DOCUMENTS_DIR=\"$HOME/Documenti\"\nXDG_TEMPLATES_DIR=\"$HOME/Modelli\"\nXDG_MUSIC_DIR=\"$HOME/Musica\"\n"), 0o644)
	os.WriteFile(filepath.Join(h, ".config/gtk-3.0/bookmarks"), []byte("file://"+h+"/lavoro Lavoro\nsftp://host/x\nfile://"+h+"/Documenti\n"), 0o644)
	mi := "22 1 0:21 / /proc rw - proc proc rw\n" +
		"30 1 8:1 / / rw - ext4 /dev/sda1 rw\n" +
		"31 30 8:2 / /boot rw - vfat /dev/sda2 rw\n" +
		"32 30 8:17 / " + h + "/dati rw - ext4 /dev/sdb1 rw\n" +
		"33 30 8:33 / /run/media/u/CHIAVE rw - vfat /dev/sdc1 rw\n" +
		"34 30 0:50 / /mnt/nas rw - nfs4 nas:/x rw\n"
	p := Places(mi)
	var nomi []string
	for _, x := range p {
		nomi = append(nomi, x.Name+"|"+x.Group)
	}
	got := strings.Join(nomi, ",")
	// le cartelle che non ci sono (Musica, /run/media/u/CHIAVE, /mnt/nas) restano fuori
	if got != "Home|,Documenti|,Lavoro|bookmarks,dati|drives,/|system" {
		t.Fatalf("luoghi: %s", got)
	}
}

func TestManicoWayland(t *testing.T) {
	for in, vuole := range map[string]string{"wayland:abc": "abc", "x11:1a": "", "": "", "wayland:": ""} {
		if h := manicoWayland(in); h != vuole {
			t.Errorf("%q: %q, non %q", in, h, vuole)
		}
	}
}
