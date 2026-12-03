// pdf_test.go — Core:File, Guido Cauli <guido.cauli@gmail.com>

package fm

import (
	"os"
	"os/exec"
	"testing"
)

func TestPDFPreview(t *testing.T) {
	if _, err := exec.LookPath("pdftoppm"); err != nil {
		t.Skip("pdftoppm assente")
	}
	pdf := os.Getenv("COREWM_PROVA_PDF")
	if pdf == "" {
		t.Skip("COREWM_PROVA_PDF non impostata")
	}
	t.Setenv("XDG_CACHE_HOME", t.TempDir())
	d, err := previewPDF(pdf, 2)
	if err != nil {
		t.Fatal(err)
	}
	if d["page"] != 2 || d["pages"] != 3 {
		t.Fatalf("pagina/pagine sbagliate: %v", d)
	}
	if st, err := os.Stat(d["local"].(string)); err != nil || st.Size() == 0 {
		t.Fatalf("png assente: %v", err)
	}
	// oltre l'ultima si resta sull'ultima
	if d, _ = previewPDF(pdf, 99); d["page"] != 3 {
		t.Fatalf("pagina oltre la fine: %v", d)
	}
}
