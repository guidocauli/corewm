package tunnel

import (
	"strings"
	"testing"

	"corewm/internal/hosts"
)

func TestRead(t *testing.T) {
	good := map[string]string{
		"pve-web": "pve-01|L|8006:localhost:8006",
		"socks":   "bastion|D|1080",
		"rev":     "web-test|R|9000:localhost:9000",
		"bind":    "pve-01|L|127.0.0.1:5432:db.lan:5432",
	}
	for n, v := range good {
		if err := Validate(n, v); err != nil {
			t.Errorf("%s=%q: %v", n, v, err)
		}
	}
	bad := map[string]string{
		"a":   "pve-01|X|80",
		"b":   "pve-01|L|80",
		"c":   "|L|80:x:80",
		"d":   "pve-01|D|porta",
		"e f": "pve-01|D|1080",
		"g":   "pve-01|L",
	}
	for n, v := range bad {
		if err := Validate(n, v); err == nil {
			t.Errorf("%s=%q accettato", n, v)
		}
	}
	tt, _ := Read("pve-web", "pve-01|l|8006:localhost:8006")
	a := strings.Join(Args(tt, hosts.Host{Name: "pve-01", Address: "10.0.0.1", User: "root"}, nil), " ")
	if !strings.Contains(a, "-N") || !strings.HasSuffix(a, "-L 8006:localhost:8006 root@10.0.0.1") {
		t.Errorf("argomenti: %s", a)
	}
}
