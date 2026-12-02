package tunnel

import (
	"strings"
	"testing"

	"corewm/internal/hosts"
)

func TestLeggi(t *testing.T) {
	buoni := map[string]string{
		"pve-web": "pve-01|L|8006:localhost:8006",
		"socks":   "bastion|D|1080",
		"rev":     "web-test|R|9000:localhost:9000",
		"bind":    "pve-01|L|127.0.0.1:5432:db.lan:5432",
	}
	for n, v := range buoni {
		if err := Valida(n, v); err != nil {
			t.Errorf("%s=%q: %v", n, v, err)
		}
	}
	cattivi := map[string]string{
		"a":   "pve-01|X|80",
		"b":   "pve-01|L|80",
		"c":   "|L|80:x:80",
		"d":   "pve-01|D|porta",
		"e f": "pve-01|D|1080",
		"g":   "pve-01|L",
	}
	for n, v := range cattivi {
		if err := Valida(n, v); err == nil {
			t.Errorf("%s=%q accettato", n, v)
		}
	}
	tt, _ := Leggi("pve-web", "pve-01|l|8006:localhost:8006")
	a := strings.Join(Argomenti(tt, hosts.Host{Nome: "pve-01", Indirizzo: "10.0.0.1", Utente: "root"}, nil), " ")
	if !strings.Contains(a, "-N") || !strings.HasSuffix(a, "-L 8006:localhost:8006 root@10.0.0.1") {
		t.Errorf("argomenti: %s", a)
	}
}
