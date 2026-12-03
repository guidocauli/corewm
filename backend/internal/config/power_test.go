// corewmctl — Guido Cauli <guido.cauli@gmail.com>

package config

import (
	"os"
	"path/filepath"
	"testing"
)

func TestValidatePower(t *testing.T) {
	good := [][2]string{
		{"dim", "0"}, {"screen_off", "15"}, {"suspend", "1440"},
		{"screen_off_battery", "-1"}, {"suspend_battery", "30"},
		{"battery_low", "10"}, {"battery_critical", "0"},
		{"idle_action", "hibernate"}, {"critical_action", "none"},
		{"lid", "default"}, {"lid", "screen_off"}, {"lid_ac", "inherit"},
	}
	for _, b := range good {
		if err := ValidatePower(b[0], b[1]); err != nil {
			t.Errorf("%s=%s: %v", b[0], b[1], err)
		}
	}
	bad := [][2]string{
		{"dim", "-1"}, {"screen_off", "abc"}, {"suspend", "1441"},
		{"suspend_battery", "-2"}, {"battery_low", "101"},
		{"idle_action", "none"}, {"critical_action", "lock"},
		{"lid", "inherit"}, {"lid", "esplodi"}, {"sconosciuta", "1"},
	}
	for _, c := range bad {
		if err := ValidatePower(c[0], c[1]); err == nil {
			t.Errorf("%s=%s accettato", c[0], c[1])
		}
	}
	// attraverso config-set: la tabella è modificabile
	if _, _, err := ValidateTable("power", "lid", "suspend"); err != nil {
		t.Errorf("ValidaTabella: %v", err)
	}
}

func TestMigrate(t *testing.T) {
	d := t.TempDir()
	t.Setenv("COREWM_CONFIG", d)
	for _, f := range []string{"tema", "lingua", "scenari.toml"} {
		if err := os.WriteFile(filepath.Join(d, f), []byte("x"), 0o644); err != nil {
			t.Fatal(err)
		}
	}
	os.MkdirAll(filepath.Join(d, "temi"), 0o755)
	// già presente: il vecchio resta dov'è
	os.WriteFile(filepath.Join(d, "scenarios.toml"), []byte("nuovo"), 0o644)
	Migrate()
	for _, f := range []string{"theme", "language", "themes", "scenari.toml"} {
		if _, err := os.Stat(filepath.Join(d, f)); err != nil {
			t.Errorf("%s: %v", f, err)
		}
	}
	if b, _ := os.ReadFile(filepath.Join(d, "scenarios.toml")); string(b) != "nuovo" {
		t.Error("scenarios.toml sovrascritto")
	}
}
