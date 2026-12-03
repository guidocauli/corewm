package i18n

import (
	"io/fs"
	"strings"
	"testing"
)

// Tutte le lingue di serie devono avere esattamente le stesse chiavi.
func TestKeysAligned(t *testing.T) {
	entries, _ := fs.ReadDir(builtin, "lang")
	ref := catalog(Fallback)
	if len(ref) == 0 {
		t.Fatal("catalogo di riserva vuoto")
	}
	for _, v := range entries {
		c := strings.TrimSuffix(v.Name(), ".toml")
		cat := catalog(c)
		for k := range ref {
			if _, ok := cat[k]; !ok {
				t.Errorf("%s: manca la chiave %s", c, k)
			}
		}
		for k := range cat {
			// [msg]: il testo inglese è la chiave, l'inglese non ha voci
			if strings.HasPrefix(k, "msg.") {
				continue
			}
			if _, ok := ref[k]; !ok {
				t.Errorf("%s: chiave %s assente in %s", c, k, Fallback)
			}
		}
	}
}

func TestFallbackAndKey(t *testing.T) {
	Set("xx", "")
	if Activate() != Fallback {
		t.Fatal("lingua inesistente non ricade sulla riserva")
	}
	Set("it", "")
	if T("ui.salva") != "SALVA" {
		t.Fatal("testo italiano errato")
	}
	if T("non.exists") != "non.exists" {
		t.Fatal("chiave mancante non restituita")
	}
	if T("cli.unknown", "x") != "comando sconosciuto: x" {
		t.Fatal("segnaposto non riempito")
	}
}

func TestMsg(t *testing.T) {
	Set("it", "")
	defer Set(Fallback, "")
	if e := Errorf("invalid scale: %s", "x"); e.Error() != "scala non valida: x" {
		t.Fatalf("it: %v", e)
	}
	if Msg("testo senza traduzione") != "testo senza traduzione" {
		t.Fatal("senza traduzione")
	}
	// ogni voce di [msg] ha gli stessi segnaposto dell'inglese
	for k, v := range catalog("it") {
		if en, ok := strings.CutPrefix(k, "msg."); ok && strings.Count(en, "%") != strings.Count(v, "%") {
			t.Errorf("segnaposto diversi: %q / %q", en, v)
		}
	}
	Set("en", "")
	if e := Errorf("invalid scale: %s", "x"); e.Error() != "invalid scale: x" {
		t.Fatalf("en: %v", e)
	}
}
