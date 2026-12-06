// corewmctl — Guido Cauli — Licenza GPL-3.0
package main

import (
	"testing"
	"time"
)

func TestUntilTime(t *testing.T) {
	now := time.Date(2026, 12, 6, 16, 30, 0, 0, time.Local)
	if x, _ := untilTime(now, "18:00"); !x.Equal(time.Date(2026, 12, 6, 18, 0, 0, 0, time.Local)) {
		t.Fatal(x)
	}
	if x, _ := untilTime(now, "08:00"); !x.Equal(time.Date(2026, 12, 7, 8, 0, 0, 0, time.Local)) {
		t.Fatal(x)
	}
	if _, err := untilTime(now, "25:00"); err == nil {
		t.Fatal("ora non valida accettata")
	}
}
