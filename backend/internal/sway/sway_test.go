package sway

import (
	"strings"
	"testing"
)

func TestHostDaTitolo(t *testing.T) {
	casi := map[string]string{
		"root@pve-01: ~":                      "pve-01",
		"ssh guido@ldap01.elixirservices.lan": "ldap01.elixirservices.lan",
		"[root@ldap01 ~]#":                    "ldap01",
		"guido@arch:~/progetti":               "arch",
		"Firefox":                             "",
		"mail@":                               "",
	}
	for in, atteso := range casi {
		if got := HostDaTitolo(in); got != atteso {
			t.Errorf("%q: atteso %q, ottenuto %q", in, atteso, got)
		}
	}
}

func TestEtichettaEscape(t *testing.T) {
	got := Etichetta("#ff2bd6", "#06080e", "prod<x>")
	want := `<span background='#ff2bd6' foreground='#06080e' weight='bold'> PROD&lt;X&gt; </span> %title`
	if got != want {
		t.Fatalf("got %s", got)
	}
	if strings.Contains(Etichetta("#000000", "#ffffff", `a"b`), `"`) {
		t.Fatal("virgolette doppie nel formato")
	}
}
