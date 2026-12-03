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
	if T("non.esiste") != "non.esiste" {
		t.Fatal("chiave mancante non restituita")
	}
	if T("cli.sconosciuto", "x") != "comando sconosciuto: x" {
		t.Fatal("segnaposto non riempito")
	}
}
