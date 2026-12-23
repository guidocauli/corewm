// record_test.go — corewmctl, Guido Cauli <guido.cauli@gmail.com>

package main

import (
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
)

// Registrazione con un wf-recorder finto: argomenti (area con lati pari,
// fotogrammi), stato e stop.
func TestRecordArea(t *testing.T) {
	bin, run, home := t.TempDir(), t.TempDir(), t.TempDir()
	argvFile := filepath.Join(run, "argv")
	finto := "#!/bin/sh\ntrap 'exit 0' INT TERM\necho \"$@\" > " + argvFile + "\ntouch \"$2\"\nwhile :; do sleep 0.1; done\n"
	os.WriteFile(filepath.Join(bin, "wf-recorder"), []byte(finto), 0o755)
	t.Setenv("PATH", bin+":/usr/bin:/bin")
	t.Setenv("XDG_RUNTIME_DIR", run)
	t.Setenv("HOME", home)
	t.Setenv("XDG_CONFIG_HOME", filepath.Join(home, ".config"))

	if err := cmdRecord([]string{"start", "--format", "avi"}); err == nil {
		t.Fatal("formato avi accettato")
	}
	if err := cmdRecord([]string{"start", "--fps", "0"}); err == nil {
		t.Fatal("--fps 0 accettato")
	}
	if err := cmdRecord([]string{"start", "--geometry", "10,10 1x1"}); err == nil {
		t.Fatal("area di 1 px accettata")
	}
	if err := cmdRecord([]string{"start", "--audio=-x"}); err == nil {
		t.Fatal("dispositivo audio che inizia con - accettato")
	}
	if err := cmdRecord([]string{"start", "--geometry", "10,20 401x301", "--format", "mkv", "--fps", "30"}); err != nil {
		t.Fatal(err)
	}
	s := readRecording()
	if !s.Activate || s.Format != "mkv" || !strings.HasSuffix(s.File, ".mkv") {
		t.Fatalf("stato: %+v", s)
	}
	b, _ := os.ReadFile(argvFile)
	if a := string(b); !strings.Contains(a, "-g 10,20 400x300") || !strings.Contains(a, "-r 30") {
		t.Fatalf("argomenti: %q", a)
	}
	if err := cmdRecord([]string{"stop"}); err != nil {
		t.Fatal(err)
	}
	if readRecording().Activate {
		t.Fatal("ancora attiva dopo lo stop")
	}
	if _, err := os.Stat(recordingStateFile()); err == nil {
		t.Fatal("file di stato rimasto")
	}
}

// Un pid riusato da un altro programma non riceve segnali, e una
// registrazione finita da sola si può ancora chiudere.
func TestRecordFinitaDaSola(t *testing.T) {
	run, home := t.TempDir(), t.TempDir()
	t.Setenv("XDG_RUNTIME_DIR", run)
	t.Setenv("HOME", home)
	video := filepath.Join(home, "v.mkv")
	os.WriteFile(video, []byte("x"), 0o644)
	os.MkdirAll(filepath.Dir(recordingStateFile()), 0o700)
	// il pid è quello di questa prova: con il segnale morirebbe
	os.WriteFile(recordingStateFile(), []byte(`{"active":true,"format":"mkv","file":"`+video+`","pid":`+strconv.Itoa(os.Getpid())+`}`), 0o600)
	if s := readRecording(); s.Activate || !s.Ended {
		t.Fatalf("stato: %+v", s)
	}
	f, err := chiudiRegistrazione()
	if err != nil || f.File != video {
		t.Fatalf("%+v %v", f, err)
	}
	if f, err := chiudiRegistrazione(); err != nil || f.File != "" {
		t.Fatalf("seconda volta: %+v %v", f, err)
	}
}
