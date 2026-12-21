// Core:WM — Guido Cauli <guido.cauli@gmail.com>
package hosts

import (
	"os"
	"path/filepath"
	"strings"
	"testing"
)

const fileConCommenti = `# inventario del laboratorio
[[rule]]
match = "pve-*"
group = "cluster"

# il primo nodo
[host.pve-01]
address = "10.0.0.1"
notes = "nodo 1"

[host.pve-01.extra]

# nodo di prova
# (da dismettere)
[host."pve-02"] # in linea
address = "10.0.0.2"

[host]
ldap01 = { address = "10.0.0.3" }
web.address = "10.0.0.4"
web.group = "web"
dns = { address = "10.0.0.5" }

# in fondo
[host.ultimo]
address = "10.0.0.9"
`

func TestRemoveHostText(t *testing.T) {
	for _, c := range []struct{ key, gone, kept string }{
		{"pve-01", "10.0.0.1", "# nodo di prova"},
		{"pve-02", "10.0.0.2", "# il primo nodo"},
		{"ldap01", "10.0.0.3", "dns = {"},
		{"web", "10.0.0.4", "ldap01 = {"},
		{"ultimo", "10.0.0.9", "dns = {"},
	} {
		out, ok := removeHostText(fileConCommenti, c.key)
		if !ok || strings.Contains(out, c.gone) || !strings.Contains(out, c.kept) {
			t.Errorf("%s:\n%s", c.key, out)
		}
	}
	out, _ := removeHostText(fileConCommenti, "pve-02")
	if strings.Contains(out, "da dismettere") || !strings.Contains(out, "match = \"pve-*\"") {
		t.Errorf("commenti attaccati:\n%s", out)
	}
	out, _ = removeHostText(fileConCommenti, "pve-01")
	if strings.Contains(out, "il primo nodo") || strings.Contains(out, "extra") {
		t.Errorf("sottotabelle e commenti:\n%s", out)
	}
	if _, ok := removeHostText(fileConCommenti, "nessuno"); ok {
		t.Error("trovato un host che non c'è")
	}
}

func TestDeleteEverywhere(t *testing.T) {
	d := t.TempDir()
	os.WriteFile(filepath.Join(d, "hosts.toml"), []byte(fileConCommenti), 0o640)
	inv, err := Load(d)
	if err != nil {
		t.Fatal(err)
	}
	inv.Set("pve-02", "notes", "locale")
	inv, _ = Load(d)
	if err := inv.DeleteEverywhere("PVE-02"); err != nil {
		t.Fatal(err)
	}
	inv, _ = Load(d)
	for _, h := range inv.List() {
		if h.Name == "pve-02" {
			t.Fatal("pve-02 ancora nell'inventario")
		}
	}
	if len(inv.List()) != 5 {
		t.Fatalf("host: %d", len(inv.List()))
	}
	if b, _ := os.ReadFile(filepath.Join(d, "hosts.toml.bak")); string(b) != fileConCommenti {
		t.Fatal("copia di sicurezza")
	}
	if st, _ := os.Stat(filepath.Join(d, "hosts.toml")); st.Mode().Perm() != 0o640 {
		t.Fatalf("permessi: %v", st.Mode())
	}
	// solo locale
	inv.Set("nuovo", "address", "1.2.3.4")
	inv, _ = Load(d)
	if err := inv.DeleteEverywhere("nuovo"); err != nil {
		t.Fatal(err)
	}
	inv, _ = Load(d)
	if inv.Resolve("nuovo").Known {
		t.Fatal("nuovo")
	}
}
