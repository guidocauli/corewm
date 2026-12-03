package multi

import (
	"os"
	"path/filepath"
	"reflect"
	"testing"

	"corewm/internal/hosts"
)

func TestTargets(t *testing.T) {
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
	inv, err := hosts.Load(dir)
	if err != nil {
		t.Fatal(err)
	}
	cases := map[string][]string{
		"gruppo:cluster-pve": {"pve-01", "pve-02"},
		"cluster-pve":        {"pve-01", "pve-02"},
		"pve-*":              {"pve-01", "pve-02"},
		"ambiente:test":      {"web-test"},
		"web-test, pve-01":   {"web-test", "pve-01"},
		"pve-01,pve-01":      {"pve-01"},
		"nuovo.example.org":  {"nuovo.example.org"},
	}
	for choice, expectedItems := range cases {
		got := []string{}
		for _, h := range Targets(inv, choice) {
			got = append(got, h.Name)
		}
		if !reflect.DeepEqual(got, expectedItems) {
			t.Errorf("%q: %v, attesi %v", choice, got, expectedItems)
		}
	}
	if n := len(Targets(inv, "tutti")); n != 3 {
		t.Errorf("tutti: %d host", n)
	}
	a := Args(hosts.Host{Name: "x", Address: "10.0.0.9", User: "root"}, nil, "uptime")
	if a[len(a)-1] != "uptime" || a[len(a)-2] != "--" || a[len(a)-3] != "root@10.0.0.9" {
		t.Errorf("argomenti: %v", a)
	}
}
