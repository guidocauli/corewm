package hosts

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

const mainOne = `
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

func prepare(t *testing.T) string {
	d := t.TempDir()
	if err := os.WriteFile(filepath.Join(d, "hosts.toml"), []byte(mainOne), 0o644); err != nil {
		t.Fatal(err)
	}
	return d
}

func TestResolveRulesAndEntries(t *testing.T) {
	inv, err := Load(prepare(t))
	if err != nil {
		t.Fatal(err)
	}
	h := inv.Resolve("pve-01")
	if h.Environment != "production" || h.Kind != "hypervisor" || h.Address != "10.10.1.1" || !h.Known {
		t.Fatalf("pve-01 risolto male: %+v", h)
	}
	// host non elencato: solo regole
	h = inv.Resolve("pve-14")
	if h.Environment != "production" || h.Known || h.Address != "pve-14" {
		t.Fatalf("pve-14 risolto male: %+v", h)
	}
	// nome completo con dominio
	h = inv.Resolve("ldap01.elixirservices.lan")
	if h.Kind != "LDAP" || !h.Known {
		t.Fatalf("nome completo non riconosciuto: %+v", h)
	}
	h = inv.Resolve("galaxy-test")
	if h.Environment != "test" {
		t.Fatalf("regola test non applicata: %+v", h)
	}
	if n := len(inv.List()); n != 3 {
		t.Fatalf("attesi 3 host, trovati %d", n)
	}
}

func TestSetWritesLocalFile(t *testing.T) {
	d := prepare(t)
	inv, _ := Load(d)
	if err := inv.Set("pve-01", "maintenance", "on"); err != nil {
		t.Fatal(err)
	}
	if err := inv.Set("pve-01", "purpose", "nodo di calcolo"); err != nil {
		t.Fatal(err)
	}
	if err := inv.Set("pve-01", "color", "rosso"); err == nil {
		t.Fatal("colore non valido accettato")
	}
	if err := inv.Set("pve-01", "boh", "x"); err == nil {
		t.Fatal("campo sconosciuto accettato")
	}
	// il file principale non deve cambiare
	b, _ := os.ReadFile(filepath.Join(d, "hosts.toml"))
	if string(b) != mainOne {
		t.Fatal("hosts.toml modificato")
	}
	inv2, err := Load(d)
	if err != nil {
		t.Fatal(err)
	}
	h := inv2.Resolve("pve-01")
	if !h.Maintenance || h.State != "maintenance" || h.Purpose != "nodo di calcolo" || h.Environment != "production" {
		t.Fatalf("override locale non applicato: %+v", h)
	}
	// togliere i campi svuota la voce locale
	inv2.Set("pve-01", "maintenance", "")
	inv2.Set("pve-01", "purpose", "")
	b, _ = os.ReadFile(filepath.Join(d, "hosts.local.toml"))
	if strings.Contains(string(b), "pve-01") {
		t.Fatalf("voce locale vuota non rimossa:\n%s", b)
	}
}

func TestHostLocalOnly(t *testing.T) {
	d := prepare(t)
	inv, _ := Load(d)
	if err := inv.Set("nuovo", "environment", "test"); err != nil {
		t.Fatal(err)
	}
	inv2, _ := Load(d)
	if n := len(inv2.List()); n != 4 {
		t.Fatalf("host solo locale non elencato: %d", n)
	}
}

func TestDeleteAndOrigin(t *testing.T) {
	d := prepare(t)
	inv, _ := Load(d)
	inv.Set("nuovo", "address", "10.0.0.9")
	inv.Set("ldap01", "notes", "x")
	inv, _ = Load(d)
	if o := inv.Resolve("nuovo").Origin; o != "local" {
		t.Fatalf("origine nuovo: %q", o)
	}
	if o := inv.Resolve("ldap01").Origin; o != "both" {
		t.Fatalf("origine ldap01: %q", o)
	}
	if o := inv.Resolve("pve-01").Origin; o != "primary" {
		t.Fatalf("origine pve-01: %q", o)
	}
	if err := inv.Delete("pve-01", false); err != ErrMain {
		t.Fatal("eliminato un host di hosts.toml")
	}
	if err := inv.Delete("ldap01", true); err != nil {
		t.Fatal(err)
	}
	if err := inv.Delete("nuovo", false); err != nil {
		t.Fatal(err)
	}
	inv, _ = Load(d)
	if inv.Resolve("nuovo").Known || inv.Resolve("ldap01").Notes != "" {
		t.Fatal("eliminazione non salvata")
	}
}

func TestProtocols(t *testing.T) {
	d := prepare(t)
	inv, err := Load(d)
	if err != nil {
		t.Fatal(err)
	}
	if h := inv.Resolve("ldap01"); h.Protocol != "ssh" || h.URL != "" {
		t.Fatalf("ssh di serie: %+v", h)
	}
	if err := inv.Set("wiki", "address", "https://wiki.lan:8443/pagina"); err != nil {
		t.Fatal(err)
	}
	h := inv.Resolve("wiki")
	if h.Protocol != "https" || h.URL != "https://wiki.lan:8443/pagina" {
		t.Fatalf("URL nell'indirizzo: %+v", h)
	}
	if dest, p := h.Destination(); dest != "wiki.lan" || p != 8443 {
		t.Fatalf("destinazione: %s %d", dest, p)
	}
	if err := inv.Set("ftp1", "address", "10.0.0.5"); err != nil {
		t.Fatal(err)
	}
	if err := inv.Set("ftp1", "protocol", "FTP"); err != nil {
		t.Fatal(err)
	}
	_ = inv.Set("ftp1", "user", "anna")
	h = inv.Resolve("ftp1")
	if h.URL != "ftp://anna@10.0.0.5/" {
		t.Fatalf("ftp: %+v", h)
	}
	if _, p := h.Destination(); p != 21 {
		t.Fatalf("porta ftp: %d", p)
	}
	_ = inv.Set("ftp1", "port", "2121")
	if h = inv.Resolve("ftp1"); h.URL != "ftp://anna@10.0.0.5:2121/" {
		t.Fatalf("porta nell'URL: %s", h.URL)
	}
	if err := inv.Set("ftp1", "protocol", "gopher"); err == nil {
		t.Fatal("protocollo non valido accettato")
	}
	// rilettura dal file locale
	inv2, _ := Load(d)
	if inv2.Resolve("ftp1").Protocol != "ftp" {
		t.Fatal("protocollo non salvato")
	}
}

func TestProtocolsEdgeCases(t *testing.T) {
	inv, _ := Load(t.TempDir())
	_ = inv.Set("graf", "address", "grafana.lan:3000")
	_ = inv.Set("graf", "protocol", "http")
	if h := inv.Resolve("graf"); h.URL != "http://grafana.lan:3000/" {
		t.Fatalf("nome:porta: %s", h.URL)
	}
	_ = inv.Set("v6", "address", "fe80::1")
	_ = inv.Set("v6", "protocol", "https")
	if h := inv.Resolve("v6"); h.URL != "https://[fe80::1]/" {
		t.Fatalf("IPv6: %s", h.URL)
	}
	_ = inv.Set("rdp", "address", "rdp://win.lan")
	if h := inv.Resolve("rdp"); h.Protocol != "ssh" || h.URL != "" {
		t.Fatalf("schema non gestito: %+v", h)
	}
	_ = inv.Set("file", "address", "10.0.0.9")
	_ = inv.Set("file", "protocol", "sftp")
	if _, p := inv.Resolve("file").Destination(); p != 0 {
		t.Fatalf("sftp: porta di serie di SSH, non %d", p)
	}
}
