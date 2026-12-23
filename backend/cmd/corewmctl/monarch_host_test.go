package main

import (
	"strings"
	"testing"
)

// --host dovunque sia, mai ignorato: un comando per un host non deve finire
// su questa macchina
func TestHostMonarch(t *testing.T) {
	d := t.TempDir()
	for _, a := range []string{"--host pve 12 KILL", "12 --host pve KILL", "12 KILL --host pve", "12 KILL --host=pve"} {
		h, _, r, err := hostMonarch(d, strings.Fields(a))
		if err != nil || !h.Remoto() || h.Nome != "pve" || strings.Join(r, " ") != "12 KILL" {
			t.Errorf("%q: %+v %v %v", a, h, r, err)
		}
	}
	for _, a := range [][]string{{"12", "KILL", "--host"}, {"12", "--host", ""}, {"--host="}, {"--host", "--user"}} {
		if h, _, _, err := hostMonarch(d, a); err == nil {
			t.Errorf("%q accettato: %+v", a, h)
		}
	}
	if h, _, r, err := hostMonarch(d, []string{"12", "KILL"}); err != nil || h.Remoto() || len(r) != 2 {
		t.Errorf("locale: %+v %v %v", h, r, err)
	}
}
