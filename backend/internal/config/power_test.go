// corewmctl — Guido Cauli <guido.cauli@gmail.com>

package config

import "testing"

func TestValidatePower(t *testing.T) {
	good := [][2]string{
		{"attenua", "0"}, {"spegni_schermo", "15"}, {"sospendi", "1440"},
		{"spegni_schermo_batteria", "-1"}, {"sospendi_batteria", "30"},
		{"batteria_bassa", "10"}, {"batteria_critica", "0"},
		{"azione_inattivita", "iberna"}, {"azione_critica", "nessuna"},
		{"coperchio", "default"}, {"coperchio", "spegni_schermo"}, {"coperchio_alimentato", "eredita"},
	}
	for _, b := range good {
		if err := ValidatePower(b[0], b[1]); err != nil {
			t.Errorf("%s=%s: %v", b[0], b[1], err)
		}
	}
	bad := [][2]string{
		{"attenua", "-1"}, {"spegni_schermo", "abc"}, {"sospendi", "1441"},
		{"sospendi_batteria", "-2"}, {"batteria_bassa", "101"},
		{"azione_inattivita", "nessuna"}, {"azione_critica", "blocca"},
		{"coperchio", "eredita"}, {"coperchio", "esplodi"}, {"sconosciuta", "1"},
	}
	for _, c := range bad {
		if err := ValidatePower(c[0], c[1]); err == nil {
			t.Errorf("%s=%s accettato", c[0], c[1])
		}
	}
	// attraverso config-set: la tabella è modificabile
	if _, _, err := ValidateTable("alimentazione", "coperchio", "sospendi"); err != nil {
		t.Errorf("ValidaTabella: %v", err)
	}
}
