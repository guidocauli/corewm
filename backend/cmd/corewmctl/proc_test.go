package main

import (
	"os"
	"os/exec"
	"testing"
)

func TestProcInfos(t *testing.T) {
	c := exec.Command("sleep", "20")
	if err := c.Start(); err != nil {
		t.Skip(err)
	}
	defer func() { _ = c.Process.Kill(); _ = c.Wait() }()
	// quello che non esiste si salta, l'ordine resta
	l := procInfos([]int{c.Process.Pid, 1 << 30, os.Getpid()})
	if len(l) != 2 || l[0].PID != c.Process.Pid || l[1].PID != os.Getpid() {
		t.Fatalf("processi: %+v", l)
	}
	if l[0].Name != "sleep" || l[0].Children != 0 || l[0].RSS <= 0 {
		t.Errorf("sleep: %+v", l[0])
	}
	if l[1].Children < 1 {
		t.Errorf("il processo della prova ha un figlio: %+v", l[1])
	}
	if l := procInfos([]int{1 << 30}); len(l) != 0 {
		t.Errorf("inesistente: %+v", l)
	}
}
