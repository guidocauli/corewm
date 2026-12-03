// Core:WM — Guido Cauli <guido.cauli@gmail.com>
package hosts

import "testing"

func TestFromTitle(t *testing.T) {
	cases := map[string]string{
		"root@pve-01: ~":                      "pve-01",
		"ssh guido@ldap01.elixirservices.lan": "ldap01.elixirservices.lan",
		"[root@ldap01 ~]#":                    "ldap01",
		"guido@arch:~/progetti":               "arch",
		"Firefox":                             "",
		"mail@":                               "",
	}
	for in, expected := range cases {
		if got := FromTitle(in); got != expected {
			t.Errorf("%q: atteso %q, ottenuto %q", in, expected, got)
		}
	}
}
