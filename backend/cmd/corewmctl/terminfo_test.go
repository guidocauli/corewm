package main

import (
	"fmt"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestDestinazioneSSH(t *testing.T) {
	for in, vuole := range map[string]string{
		"ssh pve-01":                          "@pve-01",
		"ssh root@pve-01":                     "root@pve-01",
		"ssh -p 22 -i /k -l adm web uptime":   "adm@web",
		"ssh -tp 2222 -oBatchMode=yes u@h -v": "u@h",
		"ssh -p22 -J salto h":                 "@h",
		"ssh ssh://u@h:2222":                  "u@h",
		"ssh -V":                              "@",
	} {
		u, h := destinazioneSSH(strings.Fields(in))
		if u+"@"+h != vuole {
			t.Errorf("%s: %s@%s", in, u, h)
		}
	}
}

func TestComandoBreve(t *testing.T) {
	for in, vuole := range map[string]string{
		"/usr/bin/vim /etc/nginx/nginx.conf": "vim /etc/nginx/nginx.conf",
		"tail -f /var/log/syslog":            "tail /var/log/syslog",
		"mysql -psegreta -u root dbx":        "mysql dbx",
		"mysql --password segreta":           "mysql",
		"sshpass -p segreta ssh h":           "sshpass ssh h",
		"git clone https://x:segreta@h/p":    "git clone h/p",
		"env TOKEN=segreta make":             "env make",
		"systemctl restart nginx":            "systemctl restart nginx",
		"-bash":                              "bash",
	} {
		c := comandoBreve(strings.Fields(in))
		if c != vuole {
			t.Errorf("%s: %q", in, c)
		}
		if strings.Contains(c, "segreta") {
			t.Errorf("password in vista: %s", in)
		}
	}
}

func TestInfoTerminale(t *testing.T) {
	d := t.TempDir()
	p := func(pid, ppid, pgrp, tty, tpgid int, nome, argv string) {
		c := filepath.Join(d, fmt.Sprint(pid))
		os.MkdirAll(c, 0o755)
		os.WriteFile(filepath.Join(c, "stat"), []byte(fmt.Sprintf("%d (%s) S %d %d %d %d %d 0 0", pid, nome, ppid, pgrp, pgrp, tty, tpgid)), 0o644)
		os.WriteFile(filepath.Join(c, "cmdline"), []byte(strings.ReplaceAll(argv, " ", "\x00")+"\x00"), 0o644)
	}
	p(10, 1, 10, 0, -1, "foot", "foot")
	p(11, 10, 11, 100, 12, "bash", "bash")
	p(12, 11, 12, 100, 12, "ssh", "ssh root@pve-01")
	p(20, 1, 20, 0, -1, "foot", "foot")
	p(21, 20, 21, 101, 21, "htop (strano)", "htop")
	p(30, 1, 30, 0, -1, "kitty", "kitty")
	p(31, 30, 31, 102, 31, "bash", "bash")
	p(32, 30, 32, 103, 32, "bash", "bash")
	p(40, 1, 40, 0, -1, "foot", "foot")
	p(41, 40, 41, 104, 41, "bash", "bash")
	os.Symlink("/etc", filepath.Join(d, "41", "cwd"))
	p(50, 1, 50, 0, -1, "firefox", "firefox")
	m := leggiProcessi(d)
	figli := map[int][]int{}
	for _, x := range m {
		figli[x.ppid] = append(figli[x.ppid], x.pid)
	}
	i := func(pid int) *TermInfo { return infoTerminale(d, m, figli, pid) }
	if x := i(10); x == nil || x.User != "root" || x.Host != "pve-01" || x.Command != "ssh root@pve-01" {
		t.Errorf("ssh: %+v", x)
	}
	if x := i(20); x == nil || x.Command != "htop" {
		t.Errorf("comando al posto della shell: %+v", x)
	}
	if x := i(30); x != nil {
		t.Errorf("due terminali: %+v", x)
	}
	if x := i(40); x == nil || x.Command != "" || x.Dir != "/etc" {
		t.Errorf("shell ferma: %+v", x)
	}
	if i(50) != nil || i(99) != nil {
		t.Error("non sono terminali")
	}
}
