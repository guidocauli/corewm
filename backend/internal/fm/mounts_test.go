// mounts_test.go — Guido Cauli <guido.cauli@gmail.com>

package fm

import (
	"io"
	"path/filepath"
	"testing"
)

func TestMountValidate(t *testing.T) {
	ok := []NetMount{
		{Name: "nas", Type: "smb", Address: "nas.lan", Path: "media", User: "guido"},
		{Name: "export", Type: "nfs", Address: "10.0.0.5", Path: "/export/dati", User: "x"},
		{Name: "cloud", Type: "fuse", Command: "rclone mount gd: {point}", Address: "ignorato"},
		{Name: "web", Type: "webdavs", Address: "dav.lan", Port: 8443},
	}
	for i := range ok {
		if err := ok[i].Validate(); err != nil {
			t.Errorf("%s: %v", ok[i].Name, err)
		}
	}
	if ok[1].User != "" || ok[2].Address != "" {
		t.Errorf("campi non pertinenti non azzerati: %+v %+v", ok[1], ok[2])
	}
	bad := []NetMount{
		{Name: "", Type: "smb", Address: "a", Path: "s"},
		{Name: "a/b", Type: "smb", Address: "a", Path: "s"},
		{Name: "x", Type: "http", Address: "a"},
		{Name: "x", Type: "smb", Address: "a"},
		{Name: "x", Type: "nfs", Address: "a", Path: "rel"},
		{Name: "x", Type: "ftp", Address: "u@a"},
		{Name: "x", Type: "fuse", Command: "rclone mount gd: /tmp/x"},
		{Name: "x", Type: "ftp", Address: "a", Port: 70000},
	}
	for _, m := range bad {
		if err := m.Validate(); err == nil {
			t.Errorf("accettato: %+v", m)
		}
	}
}

func TestMountURI(t *testing.T) {
	cases := map[string]NetMount{
		"smb://guido@nas.lan/media/foto": {Type: "smb", Address: "nas.lan", Path: "media/foto", User: "guido"},
		"nfs://10.0.0.5:2050/export":     {Type: "nfs", Address: "10.0.0.5", Port: 2050, Path: "/export"},
		"davs://dav.lan/":                {Type: "webdavs", Address: "dav.lan"},
	}
	for want, m := range cases {
		if got := m.URI(); got != want {
			t.Errorf("URI = %q, atteso %q", got, want)
		}
	}
	if !underRoot("smb://guido@NAS.lan/media/foto", "smb://nas.lan/media/") {
		t.Error("underRoot: la condivisione non contiene la sottocartella")
	}
	if underRoot("smb://nas.lan/mediateca", "smb://nas.lan/media/") {
		t.Error("underRoot: prefisso senza separatore")
	}
}

func TestMountSaveRemove(t *testing.T) {
	f := filepath.Join(t.TempDir(), "mounts.toml")
	s := NewServer(Environment{MountsFile: f}, io.Discard)
	m := &NetMount{Name: "nas", Type: "smb", Address: "nas.lan", Path: "media"}
	if _, err := s.saveMount("", m, ""); err != nil {
		t.Fatal(err)
	}
	if _, err := s.saveMount("", &NetMount{Name: "nas", Type: "nfs", Address: "a", Path: "/e"}, ""); err == nil {
		t.Error("nome doppio accettato")
	}
	// modifica con cambio di nome
	if _, err := s.saveMount("nas", &NetMount{Name: "nas2", Type: "smb", Address: "nas.lan", Path: "media", AskPassword: true}, ""); err != nil {
		t.Fatal(err)
	}
	l, err := LoadMounts(f)
	if err != nil || len(l) != 1 || l[0].Name != "nas2" || !l[0].AskPassword {
		t.Fatalf("dopo la modifica: %+v %v", l, err)
	}
	if _, err := s.removeMount("nas2", false); err != nil {
		t.Fatal(err)
	}
	if l, _ := LoadMounts(f); len(l) != 0 {
		t.Errorf("non rimosso: %+v", l)
	}
	if _, err := s.removeMount("nessuno", false); err == nil {
		t.Error("rimosso un montaggio inesistente")
	}
}

func TestNetworkFS(t *testing.T) {
	for _, x := range []string{"nfs4", "cifs", "fuse.sshfs", "fuse.rclone"} {
		if !networkFS(x) {
			t.Errorf("%s non riconosciuto", x)
		}
	}
	for _, x := range []string{"ext4", "fuse.portal", "fuse.gvfsd-fuse", "tmpfs"} {
		if networkFS(x) {
			t.Errorf("%s preso per rete", x)
		}
	}
}
