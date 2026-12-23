// Test di backup — Core:WM — Guido Cauli <guido.cauli@gmail.com>
package backup

import (
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
)

func TestValida(t *testing.T) {
	p := Profilo{Nome: "casa", Repository: "sftp:nas:/backup", Sorgenti: []string{"~", " "}, Esclusi: []string{"~/.cache", ""}}
	if err := p.Valida(); err != nil {
		t.Fatal(err)
	}
	if p.Password != "file" || p.Pianifica != "off" || p.Tieni != TieniDefault || len(p.Sorgenti) != 1 || len(p.Esclusi) != 1 {
		t.Fatalf("%+v", p)
	}
	for _, c := range []Profilo{
		{Nome: "-x", Repository: "/r", Sorgenti: []string{"~"}},
		{Nome: "a b", Repository: "/r", Sorgenti: []string{"~"}},
		{Nome: "ok", Repository: "relativo", Sorgenti: []string{"~"}},
		{Nome: "ok", Repository: "/r", Sorgenti: []string{"rel"}},
		{Nome: "ok", Repository: "/r", Sorgenti: nil},
		{Nome: "ok", Repository: "/r", Sorgenti: []string{"~"}, Password: "pass:con spazio"},
		{Nome: "ok", Repository: "/r", Sorgenti: []string{"~"}, Password: "pass:../x"},
		{Nome: "ok", Repository: "/r", Sorgenti: []string{"~"}, Password: "altro"},
		{Nome: "ok", Repository: "/r", Sorgenti: []string{"~"}, Pianifica: "hourly"},
		{Nome: "ok", Repository: "/r", Sorgenti: []string{"~"}, Tieni: Tieni{-1, 0, 0, 0}},
	} {
		if c.Valida() == nil {
			t.Errorf("accettato: %+v", c)
		}
	}
	q := Profilo{Nome: "nas", Repository: "rclone:isilon:backup", Sorgenti: []string{"/srv"}, Password: "pass:backup/nas", Pianifica: "weekly"}
	if err := q.Valida(); err != nil {
		t.Fatal(err)
	}
	if a := ambiente(q); !contiene(a, "RESTIC_PASSWORD_COMMAND=pass show backup/nas") || !contiene(a, "RESTIC_REPOSITORY=rclone:isilon:backup") {
		t.Fatal(a)
	}
}

func contiene(l []string, s string) bool {
	for _, x := range l {
		if x == s {
			return true
		}
	}
	return false
}

func TestUnita(t *testing.T) {
	s, tm := Unita(Profilo{Nome: "casa", Pianifica: "weekly"}, "/usr/bin/corewmctl")
	if !strings.Contains(s, "ExecStart=/usr/bin/corewmctl backup run %i --notify") || !strings.Contains(s, "RestartForceExitStatus=75") {
		t.Fatal(s)
	}
	if !strings.Contains(tm, "OnCalendar=weekly") || !strings.Contains(tm, "Unit=corewm-backup@casa.service") || !strings.Contains(tm, "Persistent=true") {
		t.Fatal(tm)
	}
}

func TestTieni(t *testing.T) {
	if a := argTieni(Tieni{7, 0, 6, 0}); !reflect.DeepEqual(a, []string{"--keep-daily", "7", "--keep-monthly", "6"}) {
		t.Fatal(a)
	}
}

func TestMessaggi(t *testing.T) {
	out := `{"message_type":"status","percent_done":0.5,"total_files":10,"files_done":5,"total_bytes":100,"bytes_done":50}
non json
{"message_type":"summary","files_new":3,"files_changed":1,"data_added":2048,"snapshot_id":"0123456789abcdef"}
`
	var e Esito
	var n int
	leggiMessaggi(strings.NewReader(out), &e, func(a Avanzamento) {
		n++
		if a.Percento != 0.5 || a.File != 5 {
			t.Fatalf("%+v", a)
		}
	})
	if n != 1 || e.Istantanea != "01234567" || e.Nuovi != 3 || e.Aggiunti != 2048 {
		t.Fatalf("%d %+v", n, e)
	}
}

func TestLs(t *testing.T) {
	out := []byte(`{"time":"x","tree":"y","paths":["/h"],"id":"z","short_id":"z","struct_type":"snapshot"}
{"name":"h","type":"dir","path":"/h","size":0,"struct_type":"node"}
{"name":"b.txt","type":"file","path":"/h/b.txt","size":5,"struct_type":"node"}
{"name":"Sub","type":"dir","path":"/h/Sub","struct_type":"node"}
{"name":"deep","type":"file","path":"/h/Sub/deep","struct_type":"node"}
{"name":"A.txt","type":"file","path":"/h/A.txt","size":1,"struct_type":"node"}
`)
	l := leggiLs(out, "/h/")
	if len(l) != 3 || l[0].Nome != "Sub" || l[1].Nome != "A.txt" || l[2].Nome != "b.txt" {
		t.Fatalf("%+v", l)
	}
	if !idIstantanea.MatchString("latest") || !idIstantanea.MatchString("3492ba06") || idIstantanea.MatchString("--help") {
		t.Fatal("id")
	}
}

func TestSenzaJolly(t *testing.T) {
	if r := senzaCaratteriJolly(`/home/g/foto [2020] *?\x`); r != `/home/g/foto \[2020] \*\?\\x` {
		t.Fatal(r)
	}
}

func TestABatteria(t *testing.T) {
	alimentazione = t.TempDir()
	defer func() { alimentazione = "/sys/class/power_supply" }()
	metti := func(nome, tipo, online string) {
		d := filepath.Join(alimentazione, nome)
		os.MkdirAll(d, 0o755)
		os.WriteFile(filepath.Join(d, "type"), []byte(tipo+"\n"), 0o644)
		if online != "" {
			os.WriteFile(filepath.Join(d, "online"), []byte(online+"\n"), 0o644)
		}
	}
	if ABatteria() {
		t.Fatal("fisso senza alimentatori: non è a batteria")
	}
	metti("BAT0", "Battery", "")
	metti("AC", "Mains", "0")
	metti("ucsi", "USB", "0")
	if !ABatteria() {
		t.Fatal("alimentatore staccato")
	}
	metti("ucsi", "USB", "1")
	if ABatteria() {
		t.Fatal("alimentato da USB-C")
	}
}
