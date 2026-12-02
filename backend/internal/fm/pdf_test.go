// pdf_test.go — Core:File, Guido Cauli <guido.cauli@gmail.com>

package fm

import (
	"os"
	"os/exec"
	"testing"
)

func TestAnteprimaPDF(t *testing.T) {
	if _, err := exec.LookPath("pdftoppm"); err != nil {
		t.Skip("pdftoppm assente")
	}
	pdf := os.Getenv("COREWM_PROVA_PDF")
	if pdf == "" {
		t.Skip("COREWM_PROVA_PDF non impostata")
	}
	t.Setenv("XDG_CACHE_HOME", t.TempDir())
	d, err := anteprimaPDF(pdf, 2)
	if err != nil {
		t.Fatal(err)
	}
	if d["pagina"] != 2 || d["pagine"] != 3 {
		t.Fatalf("pagina/pagine sbagliate: %v", d)
	}
	if st, err := os.Stat(d["locale"].(string)); err != nil || st.Size() == 0 {
		t.Fatalf("png assente: %v", err)
	}
	// oltre l'ultima si resta sull'ultima
	if d, _ = anteprimaPDF(pdf, 99); d["pagina"] != 3 {
		t.Fatalf("pagina oltre la fine: %v", d)
	}
}
