// Core:WM — Guido Cauli <guido.cauli@gmail.com>

package proxy

import (
	"os"
	"strings"
	"testing"
)

func TestValidaEVariabili(t *testing.T) {
	p := Proxy{Modo: "manual", HTTP: "proxy.lan:3128", HTTPS: "http://proxy.lan:3128/", SOCKS: "s.lan:1080", Esclusi: "localhost, .lan\n10.0.0.0/8"}
	if err := p.Valida(); err != nil {
		t.Fatal(err)
	}
	if p.HTTP != "http://proxy.lan:3128" || p.HTTPS != "http://proxy.lan:3128" || p.SOCKS != "socks5://s.lan:1080" || p.Esclusi != "localhost,.lan,10.0.0.0/8" {
		t.Fatalf("%+v", p)
	}
	v := p.Variabili()
	if v["http_proxy"] != p.HTTP || v["HTTPS_PROXY"] != p.HTTPS || v["all_proxy"] != p.SOCKS || v["NO_PROXY"] != p.Esclusi || v["ftp_proxy"] != "" {
		t.Fatalf("%v", v)
	}
	if h, n := hostPorta(p.SOCKS); h != "s.lan" || n != 1080 {
		t.Fatal(h, n)
	}
	for _, x := range []Proxy{{Modo: "manual"}, {Modo: "manual", HTTP: "a b:1"}, {Modo: "manual", HTTP: "h:99999"}, {Modo: "auto", PAC: "ftp://x"}, {Modo: "boh"}} {
		if err := x.Valida(); err == nil {
			t.Fatalf("doveva rifiutare %+v", x)
		}
	}
	a := Proxy{Modo: "auto", PAC: " http://wpad/wpad.dat ", HTTP: "x:1"}
	if err := a.Valida(); err != nil || a.HTTP != "" || a.PAC != "http://wpad/wpad.dat" || len(a.Variabili()) != 0 {
		t.Fatalf("%+v %v", a, err)
	}
}

func TestSalvaEAmbiente(t *testing.T) {
	d := t.TempDir()
	t.Setenv("XDG_CONFIG_HOME", d)
	t.Setenv("PATH", d) // niente systemctl, dbus, gsettings
	env := []string{"A=1", "http_proxy=http://vecchio:1"}
	if got := Ambiente(env); len(got) != 2 {
		t.Fatal("mai configurato: invariato", got)
	}
	if _, err := Salva(Proxy{Modo: "manual", HTTP: "p:8080"}); err != nil {
		t.Fatal(err)
	}
	b, err := os.ReadFile(FileAmbiente())
	if err != nil || !strings.Contains(string(b), "http_proxy=http://p:8080\n") || !strings.Contains(string(b), "NO_PROXY=localhost") {
		t.Fatalf("%s %v", b, err)
	}
	got := strings.Join(Ambiente(env), " ")
	if !strings.Contains(got, "A=1") || strings.Contains(got, "vecchio") || !strings.Contains(got, "HTTP_PROXY=http://p:8080") {
		t.Fatal(got)
	}
	if _, err := Salva(Proxy{Modo: "none"}); err != nil {
		t.Fatal(err)
	}
	if _, err := os.Stat(FileAmbiente()); err == nil {
		t.Fatal("file ambiente rimasto")
	}
	if got := Ambiente(env); len(got) != 1 || got[0] != "A=1" {
		t.Fatal("nessun proxy: tolte le variabili", got)
	}
	if Leggi().Modo != "none" {
		t.Fatal("modo")
	}
}
