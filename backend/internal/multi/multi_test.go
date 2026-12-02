package multi

import (
	"os"
	"path/filepath"
	"reflect"
	"testing"

	"corewm/internal/hosts"
)

func TestBersagli(t *testing.T) {
	dir := t.TempDir()
	os.WriteFile(filepath.Join(dir, "hosts.toml"), []byte(`
[host.pve-01]
indirizzo = "10.0.0.1"
gruppo = "cluster-pve"
ambiente = "produzione"
[host.pve-02]
indirizzo = "10.0.0.2"
gruppo = "cluster-pve"
ambiente = "produzione"
[host.web-test]
indirizzo = "10.0.9.40"
gruppo = "servizi"
ambiente = "test"
`), 0o644)
	inv, err := hosts.Carica(dir)
	if err != nil {
		t.Fatal(err)
	}
	casi := map[string][]string{
		"gruppo:cluster-pve": {"pve-01", "pve-02"},
		"cluster-pve":        {"pve-01", "pve-02"},
		"pve-*":              {"pve-01", "pve-02"},
		"ambiente:test":      {"web-test"},
		"web-test, pve-01":   {"web-test", "pve-01"},
		"pve-01,pve-01":      {"pve-01"},
		"nuovo.example.org":  {"nuovo.example.org"},
	}
	for scelta, attesi := range casi {
		got := []string{}
		for _, h := range Bersagli(inv, scelta) {
			got = append(got, h.Nome)
		}
		if !reflect.DeepEqual(got, attesi) {
			t.Errorf("%q: %v, attesi %v", scelta, got, attesi)
		}
	}
	if n := len(Bersagli(inv, "tutti")); n != 3 {
		t.Errorf("tutti: %d host", n)
	}
	a := Argomenti(hosts.Host{Nome: "x", Indirizzo: "10.0.0.9", Utente: "root"}, nil, "uptime")
	if a[len(a)-1] != "uptime" || a[len(a)-2] != "--" || a[len(a)-3] != "root@10.0.0.9" {
		t.Errorf("argomenti: %v", a)
	}
}
