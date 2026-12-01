// Core:WM — Guido Cauli <guido.cauli@gmail.com>
package hosts

import "testing"

func TestDaTitolo(t *testing.T) {
	casi := map[string]string{
		"root@pve-01: ~":                      "pve-01",
		"ssh guido@ldap01.elixirservices.lan": "ldap01.elixirservices.lan",
		"[root@ldap01 ~]#":                    "ldap01",
		"guido@arch:~/progetti":               "arch",
		"Firefox":                             "",
		"mail@":                               "",
	}
	for in, atteso := range casi {
		if got := DaTitolo(in); got != atteso {
			t.Errorf("%q: atteso %q, ottenuto %q", in, atteso, got)
		}
	}
}
