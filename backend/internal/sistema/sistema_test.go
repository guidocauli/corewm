// Core:WM — Guido Cauli <guido.cauli@gmail.com>

package sistema

import (
	"os"
	"path/filepath"
	"testing"
)

func TestUtenti(t *testing.T) {
	d := t.TempDir()
	pw := filepath.Join(d, "passwd")
	gr := filepath.Join(d, "group")
	os.WriteFile(pw, []byte("root:x:0:0:root:/root:/bin/bash\nbin:x:1:1::/:/usr/bin/nologin\n"+
		"guido:x:1000:1000:Guido Cauli,,,:/home/guido:/bin/zsh\nanna:x:1001:1001::/home/anna:/bin/bash\n"+
		"svc:x:1002:1002::/var/svc:/usr/sbin/nologin\nnobody:x:65534:65534::/:/usr/bin/nologin\n"), 0o644)
	os.WriteFile(gr, []byte("root:x:0:\nwheel:x:998:guido\nusers:x:100:anna,guido\n"), 0o644)
	t.Setenv("USER", "guido")
	u, err := Utenti(pw, gr)
	if err != nil || len(u) != 2 {
		t.Fatalf("%v %+v", err, u)
	}
	if u[0].Nome != "guido" || u[0].Nome2 != "Guido Cauli" || !u[0].Admin || !u[0].Io || u[1].Admin || u[1].Io {
		t.Fatalf("%+v", u)
	}
	if GruppoAdmin(gr) != "wheel" {
		t.Fatal("gruppo")
	}
}

func TestValidazioni(t *testing.T) {
	for _, n := range []string{"Guido", "-x", "a b", "", "a;rm", "toolongname_toolongname_toolongnam"} {
		if validaNome(n) == nil {
			t.Fatal("nome accettato:", n)
		}
	}
	if validaNome("guido-2") != nil || validaPassword("a:b") == nil || validaPassword("ok pw") != nil || validaCompleto("a,b") == nil {
		t.Fatal("validazioni")
	}
	if ImpostaFuso("Europe/Rome; rm") == nil || ImpostaOra("domani") == nil || ImpostaLingua("it_IT.UTF-8 x", "") == nil || ImpostaTastiera("it;") == nil {
		t.Fatal("argomenti non validi accettati")
	}
	if os.Geteuid() != 0 {
		if AggiungiUtente("x", "", "p", false) != ErrRoot {
			t.Fatal("serve root")
		}
	}
	if TogliUtente("root", "guido", false) == nil && os.Geteuid() == 0 {
		t.Fatal("root non si toglie")
	}
}
