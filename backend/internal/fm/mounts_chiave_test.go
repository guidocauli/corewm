package fm

import (
	"fmt"
	"net"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

// TestMain: nei montaggi con chiave protetta ssh avvia come SSH_ASKPASS
// l'eseguibile stesso (qui il binario dei test): come corewmctl, con
// AskpassVar=1 stampa la passphrase e termina.
func TestMain(m *testing.M) {
	if os.Getenv(AskpassVar) == "1" {
		domanda := ""
		if len(os.Args) > 1 {
			domanda = os.Args[1]
		}
		fmt.Println(RispostaAskpass(domanda))
		os.Exit(0)
	}
	os.Exit(m.Run())
}

func nuovaChiave(t *testing.T, dir, nome, passphrase string) string {
	t.Helper()
	p := filepath.Join(dir, nome)
	if out, err := exec.Command("ssh-keygen", "-q", "-t", "ed25519", "-N", passphrase, "-C", nome, "-f", p).CombinedOutput(); err != nil {
		t.Skipf("ssh-keygen: %v %s", err, out)
	}
	return p
}

func TestChiaveSpecificaValidazione(t *testing.T) {
	if _, err := exec.LookPath("ssh-keygen"); err != nil {
		t.Skip("ssh-keygen assente")
	}
	casa := t.TempDir()
	t.Setenv("HOME", casa)
	os.MkdirAll(filepath.Join(casa, ".ssh"), 0o700)
	k := nuovaChiave(t, filepath.Join(casa, ".ssh"), "id_lavoro", "")
	m := NetMount{Name: "srv", Type: "sftp", Address: "srv.example", IdentityFile: "~/.ssh/id_lavoro"}
	if err := m.Validate(); err != nil {
		t.Fatalf("chiave valida rifiutata: %v", err)
	}
	for _, sbagliata := range []string{"~/.ssh/nessuna", "~/.ssh/id_lavoro.pub", "relativo/id", "~/.ssh"} {
		x := NetMount{Name: "srv", Type: "sftp", Address: "srv.example", IdentityFile: sbagliata}
		if x.Validate() == nil {
			t.Errorf("%s accettata", sbagliata)
		}
	}
	// fuori da sftp la chiave non resta
	x := NetMount{Name: "s", Type: "smb", Address: "nas", Path: "dati", IdentityFile: k}
	if err := x.Validate(); err != nil || x.IdentityFile != "" {
		t.Errorf("smb con chiave: %v %+v", err, x)
	}
	// argomenti: solo quella chiave, virgole protette
	m.IdentityFile = k
	a, env, in := m.argomentiSSHFS("srv.example:/", "/punto", "")
	j := strings.Join(a, " ")
	if !strings.Contains(j, "IdentityFile="+k) || !strings.Contains(j, "IdentitiesOnly=yes") || !strings.Contains(j, "BatchMode=yes") || env != nil || in != "" {
		t.Errorf("senza password: %v", a)
	}
	// chiave senza passphrase + password: è la password del server
	a, env, in = m.argomentiSSHFS("srv.example:/", "/punto", "segreta")
	if !strings.Contains(strings.Join(a, " "), "password_stdin") || env != nil || in != "segreta\n" {
		t.Errorf("password: %v %q", a, in)
	}
	// chiave protetta + password: è la passphrase, via askpass
	kp := nuovaChiave(t, filepath.Join(casa, ".ssh"), "id,protetta", "frase lunga")
	m.IdentityFile = kp
	a, env, in = m.argomentiSSHFS("srv.example:/", "/punto", "frase lunga")
	j = strings.Join(a, " ")
	if strings.Contains(j, "password_stdin") || in != "" || !strings.Contains(j, `id\,protetta`) {
		t.Errorf("passphrase: %v", a)
	}
	trovato := false
	for _, e := range env {
		trovato = trovato || e == AskpassSegreto+"=frase lunga"
	}
	if !trovato {
		t.Error("la passphrase non arriva all'askpass")
	}
}

// montaggio vero: sshd locale, chiave protetta da passphrase, sshfs
func TestMontaggioConChiaveProtetta(t *testing.T) {
	for _, p := range []string{"sshd", "sshfs", "ssh-keygen", "fusermount3"} {
		if _, err := exec.LookPath(p); err != nil {
			if _, err := os.Stat("/usr/sbin/" + p); err != nil {
				t.Skipf("%s assente", p)
			}
		}
	}
	if _, err := os.Stat("/dev/fuse"); err != nil {
		t.Skip("FUSE assente")
	}
	dir := t.TempDir()
	t.Setenv("XDG_RUNTIME_DIR", dir)
	nuovaChiave(t, dir, "host", "")
	chiave := nuovaChiave(t, dir, "id_cnr", "passphrase del test")
	altra := nuovaChiave(t, dir, "id_altra", "")
	pub, _ := os.ReadFile(chiave + ".pub")
	os.WriteFile(filepath.Join(dir, "authorized_keys"), pub, 0o600)
	dati := filepath.Join(dir, "dati")
	os.MkdirAll(dati, 0o755)
	os.WriteFile(filepath.Join(dati, "prova.txt"), []byte("ciao dal server\n"), 0o644)
	l, _ := net.Listen("tcp", "127.0.0.1:0")
	porta := l.Addr().(*net.TCPAddr).Port
	l.Close()
	cfg := filepath.Join(dir, "sshd_config")
	os.WriteFile(cfg, []byte(fmt.Sprintf("Port %d\nListenAddress 127.0.0.1\nHostKey %s/host\nAuthorizedKeysFile %s/authorized_keys\nPasswordAuthentication no\nKbdInteractiveAuthentication no\nPermitRootLogin yes\nStrictModes no\nPidFile %s/sshd.pid\nSubsystem sftp internal-sftp\nUsePAM no\n", porta, dir, dir, dir)), 0o600)
	sshd := exec.Command("/usr/sbin/sshd", "-D", "-e", "-f", cfg)
	if err := sshd.Start(); err != nil {
		t.Skipf("sshd: %v", err)
	}
	defer sshd.Process.Kill()
	time.Sleep(700 * time.Millisecond)
	utenteNoto := func(noto bool) {
		// known_hosts provvisorio: vuoto (host sconosciuto) o con la chiave del server
		kh := filepath.Join(dir, "known_hosts")
		os.Remove(kh)
		if noto {
			hp, _ := os.ReadFile(filepath.Join(dir, "host.pub"))
			os.WriteFile(kh, []byte(fmt.Sprintf("[127.0.0.1]:%d %s", porta, hp)), 0o600)
		}
		opzioniSSHTest = []string{"-o", "UserKnownHostsFile=" + kh, "-o", "GlobalKnownHostsFile=/dev/null"}
	}
	defer func() { opzioniSSHTest = nil }()
	utente := os.Getenv("USER")
	if utente == "" {
		utente = "root"
	}
	m := NetMount{Name: "cnr", Type: "sftp", Address: "127.0.0.1", Port: porta, User: utente, Path: dati, IdentityFile: chiave, AskPassword: true}
	if err := m.Validate(); err != nil {
		t.Fatal(err)
	}
	// host sconosciuto: l'askpass dice "no" alla domanda (non la passphrase):
	// errore chiaro e subito, senza giri infiniti
	utenteNoto(false)
	inizio := time.Now()
	if _, err := m.DoMount("passphrase del test"); err == nil || !strings.Contains(err.Error(), "unknown host key") || time.Since(inizio) > 20*time.Second {
		m.DoUnmount()
		t.Fatalf("host sconosciuto: %v (%s)", err, time.Since(inizio))
	}
	utenteNoto(true)
	// passphrase sbagliata: errore che lo dice, niente montaggio
	if _, err := m.DoMount("sbagliata"); err == nil || !strings.Contains(err.Error(), "wrong passphrase") {
		m.DoUnmount()
		t.Fatalf("passphrase sbagliata: %v", err)
	}
	// una chiave diversa (non autorizzata): IdentitiesOnly, nessun'altra prova
	x := m
	x.IdentityFile = altra
	if _, err := x.DoMount(""); err == nil {
		x.DoUnmount()
		t.Fatal("montato con una chiave non autorizzata")
	}
	inizio = time.Now()
	p, err := m.DoMount("passphrase del test")
	if time.Since(inizio) > 20*time.Second {
		t.Errorf("montaggio lento: %s", time.Since(inizio))
	}
	if err != nil {
		if strings.Contains(err.Error(), "fuse") || strings.Contains(err.Error(), "permission") {
			t.Skipf("FUSE non utilizzabile qui: %v", err)
		}
		t.Fatalf("montaggio: %v", err)
	}
	defer m.DoUnmount()
	b, err := os.ReadFile(filepath.Join(p, "prova.txt"))
	if err != nil || string(b) != "ciao dal server\n" {
		t.Fatalf("lettura dal montaggio: %v %q", err, b)
	}
	if err := m.DoUnmount(); err != nil {
		t.Fatalf("smontaggio: %v", err)
	}
}
