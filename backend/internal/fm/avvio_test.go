package fm

import (
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func provaSistema(t *testing.T) (string, *[]string) {
	t.Helper()
	d := t.TempDir()
	var fatte []string
	u, c, s := dirUnita, dirCredenziali, systemctl
	dirUnita, dirCredenziali = d, filepath.Join(d, "cred")
	systemctl = func(a ...string) (string, error) { fatte = append(fatte, strings.Join(a, " ")); return "", nil }
	t.Cleanup(func() { dirUnita, dirCredenziali, systemctl = u, c, s })
	return d, &fatte
}

func TestScappaPercorso(t *testing.T) {
	for _, p := range []string{"/mnt/nas", "/mnt/nas dati", "/srv/a-b/c_d.e", "/mnt/.x", "/mnt/caffè", "/", "/mnt/a:b"} {
		mio := ScappaPercorso(p)
		out, err := exec.Command("systemd-escape", "--path", p).Output()
		if err != nil {
			t.Skip("systemd-escape non c'è")
		}
		if v := strings.TrimSpace(string(out)); v != mio {
			t.Errorf("%q: %q, systemd dice %q", p, mio, v)
		}
	}
}

// le unità passano il controllo di systemd e non aspettano la rete all'avvio
func TestUnita(t *testing.T) {
	d := t.TempDir()
	for _, m := range []NetMount{
		{Name: "NAS dati @1", Type: "smb", Address: "nas.lan", Path: "dati 100%/x", User: "guido", Auto: "boot", Options: "vers=3.1.1,seal"},
		{Name: "export", Type: "nfs", Address: "fe80::1", Path: "/export/a b", Auto: "boot", ReadOnly: true, Point: "/srv/export"},
		{Name: "san", Type: "iscsi", Address: "10.0.0.5", Target: "iqn.2003-01.org.linux-iscsi.nas:disco1", Volume: "0a1b-22", Auto: "boot"},
	} {
		if err := m.Validate(); err != nil {
			t.Fatal(m.Name, err)
		}
		u, err := m.Unita(1000, 1000, "/usr/sbin/iscsiadm")
		if err != nil {
			t.Fatal(m.Name, err)
		}
		var file []string
		for n, x := range u {
			f := filepath.Join(d, n)
			os.WriteFile(f, []byte(x), 0o644)
			file = append(file, f)
			if strings.Contains(x, "network-online") || strings.Contains(x, "remote-fs") {
				t.Errorf("%s: aspetta la rete:\n%s", n, x)
			}
			if strings.HasSuffix(n, ".mount") && strings.Contains(x, "[Install]") {
				t.Errorf("%s: montato all'avvio", n)
			}
		}
		if out, err := exec.Command("systemd-analyze", append([]string{"--man=no", "verify"}, file...)...).CombinedOutput(); err != nil || strings.Contains(string(out), d) {
			if _, e := exec.LookPath("systemd-analyze"); e == nil {
				t.Errorf("%s: %v\n%s", m.Name, err, out)
			}
		}
	}
	if a, b := (NetMount{Name: "a b"}).Sigla(), (NetMount{Name: "a@b"}).Sigla(); a == b {
		t.Error("due nomi, stessa sigla", a)
	}
}

func TestValidaSistema(t *testing.T) {
	ok := NetMount{Name: "x", Type: "nfs", Address: "h", Path: "/e", Auto: "boot"}
	for _, c := range []func(*NetMount){
		func(m *NetMount) { m.Point = "/etc/x" }, func(m *NetMount) { m.Point = "/home" }, func(m *NetMount) { m.Point = "/mnt/../etc" },
		func(m *NetMount) { m.Point = "mnt/x" }, func(m *NetMount) { m.Point = "/mnt/x\nExec=" },
		func(m *NetMount) { m.Options = "ro\n[Service]" }, func(m *NetMount) { m.Options = "vers=3,password=x" },
		func(m *NetMount) { m.Address = "-oProxyCommand=x" }, func(m *NetMount) { m.Type = "ftp" }, func(m *NetMount) { m.Auto = "sempre" },
		func(m *NetMount) { m.Type = "iscsi"; m.Target = "iqn.x" }, func(m *NetMount) { m.Type = "iscsi"; m.Target = "../x"; m.Volume = "abcd" },
		func(m *NetMount) { m.Type = "iscsi"; m.Target = "iqn.2003-01.a:b"; m.Volume = "../../sda" },
		func(m *NetMount) { m.Type = "smb"; m.Path = "x"; m.Auto = "login"; m.AskPassword = true },
	} {
		m := ok
		c(&m)
		if err := m.Validate(); err == nil {
			t.Errorf("accettato: %+v", m)
		}
	}
	if err := ok.Validate(); err != nil {
		t.Error(err)
	}
}

func TestApplicaSistema(t *testing.T) {
	d, fatte := provaSistema(t)
	base := t.TempDir()
	// le cartelle temporanee stanno in /tmp, vietata: nella prova si passa da /srv
	p := "/srv/corewm-prova-" + filepath.Base(base)
	defer os.Remove(p)
	defer os.Remove(p + "-2")
	bin := t.TempDir()
	for _, b := range []string{"mount.cifs", "mount.nfs"} {
		os.WriteFile(filepath.Join(bin, b), []byte("#!/bin/sh\n"), 0o755)
	}
	t.Setenv("PATH", bin+":"+os.Getenv("PATH"))
	if err := os.MkdirAll(p, 0o755); err != nil {
		t.Skip("serve root")
	}
	m := NetMount{Name: "nas", Type: "smb", Address: "h", Path: "s", User: "u", Domain: "D", Auto: "boot", Point: p}
	// cartella con dentro qualcosa: non si copre
	os.WriteFile(p+"/x", nil, 0o644)
	if err := ApplicaSistema(m, nil, "pw", 1000, 1000); err == nil {
		t.Error("montato sopra dei file")
	}
	os.Remove(p + "/x")
	if err := ApplicaSistema(m, nil, "p%w=1", 1000, 1000); err != nil {
		t.Fatal(err)
	}
	cred := filepath.Join(d, "cred", "nas.cred")
	b, _ := os.ReadFile(cred)
	if string(b) != "username=u\npassword=p%w=1\ndomain=D\n" {
		t.Errorf("credenziali: %q", b)
	}
	if st, _ := os.Stat(cred); st.Mode().Perm() != 0o600 {
		t.Error("credenziali leggibili", st.Mode())
	}
	un := filepath.Join(d, ScappaPercorso(p)+".mount")
	if b, _ = os.ReadFile(un); strings.Contains(string(b), "p%") || !strings.Contains(string(b), "What=//h/s\n") {
		t.Errorf("unità:\n%s", b)
	}
	if !strings.Contains(strings.Join(*fatte, ";"), "enable --now "+ScappaPercorso(p)+".automount") {
		t.Error("automount non attivato", *fatte)
	}
	// modifica senza riscrivere la password, con un'altra cartella
	n := m
	n.Point, n.User = p+"-2", "v"
	if err := ApplicaSistema(n, &m, "", 1000, 1000); err != nil {
		t.Fatal(err)
	}
	if b, _ = os.ReadFile(cred); !strings.Contains(string(b), "username=v\npassword=p%w=1\n") {
		t.Errorf("password persa nella modifica: %q", b)
	}
	if _, err := os.Stat(un); err == nil {
		t.Error("resta la vecchia unità")
	}
	if _, err := os.Stat(p); err == nil {
		t.Error("resta la vecchia cartella vuota")
	}
	// un'unità scritta da altri non si tocca
	altra := NetMount{Name: "altra", Type: "nfs", Address: "h", Path: "/e", Auto: "boot", Point: p}
	os.WriteFile(un, []byte("[Unit]\nDescription=mia\n"), 0o644)
	if err := ApplicaSistema(altra, nil, "", 0, 0); err == nil {
		t.Error("sovrascritta un'unità di altri")
	}
	if err := TogliSistema(altra, true, true); err != nil {
		t.Error(err)
	}
	if _, err := os.Stat(un); err != nil {
		t.Error("tolta un'unità di altri")
	}
	if err := TogliSistema(n, true, true); err != nil {
		t.Error(err)
	}
	l, _ := filepath.Glob(filepath.Join(d, "srv*2d2.*"))
	if _, err := os.Stat(cred); err == nil || len(l) > 0 {
		t.Error("restano file dopo la rimozione", l)
	}
}

// il registro di open-iscsi scritto dal vero iscsiadm
func TestRegistroISCSI(t *testing.T) {
	adm, err := cercaSbin("iscsiadm")
	if err != nil || os.Geteuid() != 0 {
		t.Skip("servono iscsiadm e root")
	}
	m := NetMount{Name: "x", Type: "iscsi", Address: "192.0.2.7", Target: "iqn.2099-01.lan.prova:corewm", Volume: "abcd", User: "chap"}
	defer exec.Command(adm, "-m", "node", "-T", m.Target, "-o", "delete").Run()
	for giro := 0; giro < 2; giro++ {
		if err := registraNodo(adm, m, "segreta=1"); err != nil {
			t.Fatal(err)
		}
	}
	out, err := exec.Command(adm, "-m", "node", "-T", m.Target, "-p", m.portale(), "-S").CombinedOutput()
	if err != nil {
		t.Fatalf("%v %s", err, out)
	}
	for _, r := range []string{"node.startup = manual", "node.session.auth.authmethod = CHAP", "node.session.auth.username = chap", "node.session.auth.password = segreta=1",
		"node.session.timeo.replacement_timeout = 20", "node.session.initial_login_retry_max = 1"} {
		if strings.Count(string(out), r+"\n") != 1 {
			t.Errorf("manca %q:\n%s", r, out)
		}
	}
	if l := leggiTarget("10.0.0.5:3260,1 iqn.2003-01.org.x:a\n[fe80::1]:3260,1 iqn.2003-01.org.x:a\nrumore\n"); len(l) != 1 || l[0].Portale != "10.0.0.5:3260" {
		t.Error(l)
	}
}

// chi non risponde si riprova dopo gli altri, senza bloccarli; un accesso
// negato non si riprova
func TestRicollega(t *testing.T) {
	d := t.TempDir()
	f := filepath.Join(d, "mounts.toml")
	segno := filepath.Join(d, "segno")
	t.Setenv("XDG_RUNTIME_DIR", d)
	err := SaveMounts(f, []NetMount{
		{Name: "a muto", Type: "smb", Address: "192.0.2.1", Path: "x", Auto: "login"},
		{Name: "b fuse", Type: "fuse", Command: "echo {point} >> " + segno + "; echo permission denied; false", Auto: "login"},
		{Name: "c mano", Type: "fuse", Command: "echo NO{point} >> " + segno + "; false"},
		{Name: "d passato", Type: "fuse", Command: "x {point}", Temporary: true},
	})
	if err != nil {
		t.Fatal(err)
	}
	vecchio := passoRicollega
	passoRicollega = 50 * time.Millisecond
	defer func() { passoRicollega = vecchio }()
	giri, avvisi := 0, []string{}
	t0 := time.Now()
	if err := Ricollega(f, func() bool { giri++; return giri < 60 }, func(m NetMount, err error) { avvisi = append(avvisi, m.Name) }, func(d time.Duration) { giri++; time.Sleep(min(d, 30*time.Millisecond)) }); err != nil {
		t.Fatal(err)
	}
	if time.Since(t0) > 20*time.Second {
		t.Error("troppo lento", time.Since(t0))
	}
	if len(avvisi) != 1 || avvisi[0] != "b fuse" {
		t.Error("avvisi:", avvisi)
	}
	b, _ := os.ReadFile(segno)
	if strings.Contains(string(b), "NO") || !strings.Contains(string(b), "b fuse") {
		t.Errorf("comandi eseguiti: %q", b)
	}
	if l, _ := LoadMounts(f); len(l) != 3 {
		t.Error("il montaggio di una sessione passata è rimasto", l)
	}
}

func TestChiLoUsa(t *testing.T) {
	d := t.TempDir()
	c := exec.Command("sleep", "5")
	c.Dir = d
	if err := c.Start(); err != nil {
		t.Fatal(err)
	}
	defer c.Process.Kill()
	time.Sleep(50 * time.Millisecond)
	if l := ChiLoUsa(d); len(l) != 1 || l[0].Nome != "sleep" {
		t.Error(l)
	}
	if l := ChiLoUsa(d + "x"); len(l) != 0 {
		t.Error(l)
	}
}
