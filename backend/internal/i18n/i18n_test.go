package i18n

import (
	"io/fs"
	"strings"
	"testing"
)

// Tutte le lingue di serie devono avere esattamente le stesse chiavi.
func TestChiaviAllineate(t *testing.T) {
	voci, _ := fs.ReadDir(diSerie, "lang")
	rif := catalogo(Riserva)
	if len(rif) == 0 {
		t.Fatal("catalogo di riserva vuoto")
	}
	for _, v := range voci {
		c := strings.TrimSuffix(v.Name(), ".toml")
		cat := catalogo(c)
		for k := range rif {
			if _, ok := cat[k]; !ok {
				t.Errorf("%s: manca la chiave %s", c, k)
			}
		}
		for k := range cat {
			if _, ok := rif[k]; !ok {
				t.Errorf("%s: chiave %s assente in %s", c, k, Riserva)
			}
		}
	}
}

func TestRiservaEChiave(t *testing.T) {
	Imposta("xx", "")
	if Attiva() != Riserva {
		t.Fatal("lingua inesistente non ricade sulla riserva")
	}
	Imposta("it", "")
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
