package hosts

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

const principale = `
[[rule]]
match = "pve-*"
ambiente = "produzione"
tipo = "hypervisor"
gruppo = "cluster-pve"

[[rule]]
match = "*-test*"
ambiente = "test"

[host.ldap01]
indirizzo = "10.8.0.21"
utente = "root"
ambiente = "produzione"
tipo = "LDAP"
scopo = "FreeIPA primario"

[host.pve-01]
indirizzo = "10.10.1.1"

[host.galaxy-test]
indirizzo = "10.9.4.40"
`

func prepara(t *testing.T) string {
	d := t.TempDir()
	if err := os.WriteFile(filepath.Join(d, "hosts.toml"), []byte(principale), 0o644); err != nil {
		t.Fatal(err)
	}
	return d
}

func TestRisolviRegoleEVoci(t *testing.T) {
	inv, err := Carica(prepara(t))
	if err != nil {
		t.Fatal(err)
	}
	h := inv.Risolvi("pve-01")
	if h.Ambiente != "produzione" || h.Tipo != "hypervisor" || h.Indirizzo != "10.10.1.1" || !h.Noto {
		t.Fatalf("pve-01 risolto male: %+v", h)
	}
	// host non elencato: solo regole
	h = inv.Risolvi("pve-14")
	if h.Ambiente != "produzione" || h.Noto || h.Indirizzo != "pve-14" {
		t.Fatalf("pve-14 risolto male: %+v", h)
	}
	// nome completo con dominio
	h = inv.Risolvi("ldap01.elixirservices.lan")
	if h.Tipo != "LDAP" || !h.Noto {
		t.Fatalf("nome completo non riconosciuto: %+v", h)
	}
	h = inv.Risolvi("galaxy-test")
	if h.Ambiente != "test" {
		t.Fatalf("regola test non applicata: %+v", h)
	}
	if n := len(inv.Elenco()); n != 3 {
		t.Fatalf("attesi 3 host, trovati %d", n)
	}
}

func TestImpostaScriveFileLocale(t *testing.T) {
	d := prepara(t)
	inv, _ := Carica(d)
	if err := inv.Imposta("pve-01", "manutenzione", "on"); err != nil {
		t.Fatal(err)
	}
	if err := inv.Imposta("pve-01", "scopo", "nodo di calcolo"); err != nil {
		t.Fatal(err)
	}
	if err := inv.Imposta("pve-01", "colore", "rosso"); err == nil {
		t.Fatal("colore non valido accettato")
	}
	if err := inv.Imposta("pve-01", "boh", "x"); err == nil {
		t.Fatal("campo sconosciuto accettato")
	}
	// il file principale non deve cambiare
	b, _ := os.ReadFile(filepath.Join(d, "hosts.toml"))
	if string(b) != principale {
		t.Fatal("hosts.toml modificato")
	}
	inv2, err := Carica(d)
	if err != nil {
		t.Fatal(err)
	}
	h := inv2.Risolvi("pve-01")
	if !h.Manutenzione || h.Stato != "manutenzione" || h.Scopo != "nodo di calcolo" || h.Ambiente != "produzione" {
		t.Fatalf("override locale non applicato: %+v", h)
	}
	// togliere i campi svuota la voce locale
	inv2.Imposta("pve-01", "manutenzione", "")
	inv2.Imposta("pve-01", "scopo", "")
	b, _ = os.ReadFile(filepath.Join(d, "hosts.local.toml"))
	if strings.Contains(string(b), "pve-01") {
		t.Fatalf("voce locale vuota non rimossa:\n%s", b)
	}
}

func TestHostSoloLocale(t *testing.T) {
	d := prepara(t)
	inv, _ := Carica(d)
	if err := inv.Imposta("nuovo", "ambiente", "test"); err != nil {
		t.Fatal(err)
	}
	inv2, _ := Carica(d)
	if n := len(inv2.Elenco()); n != 4 {
		t.Fatalf("host solo locale non elencato: %d", n)
	}
}

func TestEliminaEOrigine(t *testing.T) {
	d := prepara(t)
	inv, _ := Carica(d)
	inv.Imposta("nuovo", "indirizzo", "10.0.0.9")
	inv.Imposta("ldap01", "note", "x")
	inv, _ = Carica(d)
	if o := inv.Risolvi("nuovo").Origine; o != "locale" {
		t.Fatalf("origine nuovo: %q", o)
	}
	if o := inv.Risolvi("ldap01").Origine; o != "entrambi" {
		t.Fatalf("origine ldap01: %q", o)
	}
	if o := inv.Risolvi("pve-01").Origine; o != "principale" {
		t.Fatalf("origine pve-01: %q", o)
	}
	if err := inv.Elimina("pve-01", false); err != ErrPrincipale {
		t.Fatal("eliminato un host di hosts.toml")
	}
	if err := inv.Elimina("ldap01", true); err != nil {
		t.Fatal(err)
	}
	if err := inv.Elimina("nuovo", false); err != nil {
		t.Fatal(err)
	}
	inv, _ = Carica(d)
	if inv.Risolvi("nuovo").Noto || inv.Risolvi("ldap01").Note != "" {
		t.Fatal("eliminazione non salvata")
	}
}

func TestProtocolli(t *testing.T) {
	d := prepara(t)
	inv, err := Carica(d)
	if err != nil {
		t.Fatal(err)
	}
	if h := inv.Risolvi("ldap01"); h.Protocollo != "ssh" || h.URL != "" {
		t.Fatalf("ssh di serie: %+v", h)
	}
	if err := inv.Imposta("wiki", "indirizzo", "https://wiki.lan:8443/pagina"); err != nil {
		t.Fatal(err)
	}
	h := inv.Risolvi("wiki")
	if h.Protocollo != "https" || h.URL != "https://wiki.lan:8443/pagina" {
		t.Fatalf("URL nell'indirizzo: %+v", h)
	}
	if dest, p := h.Destinazione(); dest != "wiki.lan" || p != 8443 {
		t.Fatalf("destinazione: %s %d", dest, p)
	}
	if err := inv.Imposta("ftp1", "indirizzo", "10.0.0.5"); err != nil {
		t.Fatal(err)
	}
	if err := inv.Imposta("ftp1", "protocollo", "FTP"); err != nil {
		t.Fatal(err)
	}
	_ = inv.Imposta("ftp1", "utente", "anna")
	h = inv.Risolvi("ftp1")
	if h.URL != "ftp://anna@10.0.0.5/" {
		t.Fatalf("ftp: %+v", h)
	}
	if _, p := h.Destinazione(); p != 21 {
		t.Fatalf("porta ftp: %d", p)
	}
	_ = inv.Imposta("ftp1", "porta", "2121")
	if h = inv.Risolvi("ftp1"); h.URL != "ftp://anna@10.0.0.5:2121/" {
		t.Fatalf("porta nell'URL: %s", h.URL)
	}
	if err := inv.Imposta("ftp1", "protocollo", "gopher"); err == nil {
		t.Fatal("protocollo non valido accettato")
	}
	// rilettura dal file locale
	inv2, _ := Carica(d)
	if inv2.Risolvi("ftp1").Protocollo != "ftp" {
		t.Fatal("protocollo non salvato")
	}
}

func TestProtocolliCasiLimite(t *testing.T) {
	inv, _ := Carica(t.TempDir())
	_ = inv.Imposta("graf", "indirizzo", "grafana.lan:3000")
	_ = inv.Imposta("graf", "protocollo", "http")
	if h := inv.Risolvi("graf"); h.URL != "http://grafana.lan:3000/" {
		t.Fatalf("nome:porta: %s", h.URL)
	}
	_ = inv.Imposta("v6", "indirizzo", "fe80::1")
	_ = inv.Imposta("v6", "protocollo", "https")
	if h := inv.Risolvi("v6"); h.URL != "https://[fe80::1]/" {
		t.Fatalf("IPv6: %s", h.URL)
	}
	_ = inv.Imposta("rdp", "indirizzo", "rdp://win.lan")
	if h := inv.Risolvi("rdp"); h.Protocollo != "ssh" || h.URL != "" {
		t.Fatalf("schema non gestito: %+v", h)
	}
	_ = inv.Imposta("file", "indirizzo", "10.0.0.9")
	_ = inv.Imposta("file", "protocollo", "sftp")
	if _, p := inv.Risolvi("file").Destinazione(); p != 0 {
		t.Fatalf("sftp: porta di serie di SSH, non %d", p)
	}
}
