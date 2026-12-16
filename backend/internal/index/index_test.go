// index_test.go — Core:Index — Guido Cauli <guido.cauli@gmail.com>

package index

import (
	"archive/zip"
	"context"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func scrivi(t *testing.T, p, testo string) {
	t.Helper()
	os.MkdirAll(filepath.Dir(p), 0o755)
	if err := os.WriteFile(p, []byte(testo), 0o644); err != nil {
		t.Fatal(err)
	}
}

func scriviZip(t *testing.T, p string, voci map[string]string) {
	t.Helper()
	os.MkdirAll(filepath.Dir(p), 0o755)
	f, err := os.Create(p)
	if err != nil {
		t.Fatal(err)
	}
	z := zip.NewWriter(f)
	for n, c := range voci {
		w, _ := z.Create(n)
		w.Write([]byte(c))
	}
	z.Close()
	f.Close()
}

const fattura = `Fattura elettronica n. 42 del 2026.
La fattura elettronica è emessa dal CNR di Bari per la manutenzione dello storage Isilon.
Le fatture elettroniche vanno inviate al Sistema di Interscambio. Manutenzione annuale dello storage,
fattura elettronica con IVA. Il pagamento della fattura avviene entro 30 giorni.`

func TestAnalizza(t *testing.T) {
	a := Analizza(Contenuto{Testo: fattura, Titolo: "Fattura manutenzione storage", Formato: "text"}, "fattura-42.txt")
	if a.Lingua != "it" {
		t.Fatalf("lingua: %q", a.Lingua)
	}
	if a.Parole[0].Forma != "fattura" {
		t.Fatalf("prima parola: %+v", a.Parole[:3])
	}
	tag := ScegliTag(a.Parole, 1, func(string) int { return 1 }, 5)
	if !contiene(tag, "fattura") || !contiene(tag, "storage") {
		t.Fatalf("tag: %v", tag)
	}
	if !contiene(a.Argomenti, "fattura elettronica") {
		t.Fatalf("argomenti: %v", a.Argomenti)
	}
	// singolare e plurale insieme
	for _, p := range a.Parole {
		if p.Forma == "fatture" {
			t.Fatalf("plurale separato: %+v", p)
		}
	}
	// sorgenti: il linguaggio è un argomento, niente frasi
	c := Analizza(Contenuto{Testo: "func main() { fmt.Println(\"ciao\") }", Formato: "code"}, "main.go")
	if !contiene(c.Argomenti, "go") || len(c.Argomenti) != 1 {
		t.Fatalf("codice: %v", c.Argomenti)
	}
}

func contiene(l []string, s string) bool {
	for _, x := range l {
		if x == s {
			return true
		}
	}
	return false
}

func TestEstrai(t *testing.T) {
	dir := t.TempDir()
	ctx := context.Background()
	casi := []struct {
		nome, mime, titolo, parola string
		prepara                    func(p string)
	}{
		{"a.html", "text/html", "Pagina di prova", "contenuto", func(p string) {
			scrivi(t, p, `<html><head><title>Pagina di prova</title><style>.x{}</style></head><body><h1>Intestazione</h1><p>Il contenuto &egrave; qui</p><script>var nascosto=1</script></body></html>`)
		}},
		{"b.md", "text/markdown", "Note del progetto", "cluster", func(p string) {
			scrivi(t, p, "# Note del progetto\n\n## Cluster\nIl cluster Proxmox.\n")
		}},
		{"c.odt", "application/vnd.oasis.opendocument.text", "Relazione ODT", "relazione", func(p string) {
			scriviZip(t, p, map[string]string{
				"content.xml": `<?xml version="1.0"?><office:document-content xmlns:office="o" xmlns:text="t"><office:body><office:text><text:h>Introduzione</text:h><text:p>Questa relazione descrive il sistema.</text:p></office:text></office:body></office:document-content>`,
				"meta.xml":    `<?xml version="1.0"?><office:document-meta xmlns:office="o" xmlns:dc="d" xmlns:meta="m"><office:meta><dc:title>Relazione ODT</dc:title><meta:keyword>bioinformatica</meta:keyword></office:meta></office:document-meta>`,
			})
		}},
		{"d.docx", "application/vnd.openxmlformats-officedocument.wordprocessingml.document", "Contratto", "fornitore", func(p string) {
			scriviZip(t, p, map[string]string{
				"word/document.xml": `<?xml version="1.0"?><w:document xmlns:w="w"><w:body><w:p><w:r><w:t>Il fornitore</w:t></w:r><w:r><w:t xml:space="preserve"> consegna i server.</w:t></w:r></w:p></w:body></w:document>`,
				"docProps/core.xml": `<?xml version="1.0"?><cp:coreProperties xmlns:cp="c" xmlns:dc="d"><dc:title>Contratto</dc:title><cp:keywords>acquisti, server</cp:keywords></cp:coreProperties>`,
			})
		}},
		{"e.epub", "application/epub+zip", "Il libro", "capitolo", func(p string) {
			scriviZip(t, p, map[string]string{
				"OEBPS/content.opf": `<?xml version="1.0"?><package><metadata xmlns:dc="d"><dc:title>Il libro</dc:title></metadata></package>`,
				"OEBPS/cap2.xhtml":  `<html><body><h1>Secondo</h1><p>Altro capitolo</p></body></html>`,
				"OEBPS/cap10.xhtml": `<html><body><p>Ultimo</p></body></html>`,
			})
		}},
		{"f.txt", "text/plain", "", "città", func(p string) {
			os.WriteFile(p, []byte("Citt\xe0 di Bari, latin-1"), 0o644) // Latin-1
		}},
	}
	for _, c := range casi {
		p := filepath.Join(dir, c.nome)
		c.prepara(p)
		x, err := Estrai(ctx, p, c.mime)
		if err != nil {
			t.Fatalf("%s: %v", c.nome, err)
		}
		if x.Titolo != c.titolo || !strings.Contains(strings.ToLower(x.Testo), c.parola) {
			t.Fatalf("%s: titolo %q testo %q", c.nome, x.Titolo, x.Testo)
		}
		if c.nome == "a.html" && strings.Contains(x.Testo, "nascosto") {
			t.Fatal("html: script nel testo")
		}
		if c.nome == "c.odt" && (len(x.Chiavi) != 1 || len(x.Titoli) != 1 || x.Titoli[0] != "Introduzione") {
			t.Fatalf("odt: chiavi %v titoli %v", x.Chiavi, x.Titoli)
		}
		if c.nome == "d.docx" && strings.Join(x.Chiavi, ",") != "acquisti,server" {
			t.Fatalf("docx: chiavi %v", x.Chiavi)
		}
		if c.nome == "e.epub" && strings.Index(x.Testo, "capitolo") > strings.Index(x.Testo, "Ultimo") {
			t.Fatalf("epub: ordine %q", x.Testo)
		}
	}
	// PDF (se c'è poppler)
	if _, err := exec.LookPath("pdftotext"); err == nil {
		p := filepath.Join(dir, "g.pdf")
		scrivi(t, p, pdfMinimo("Verbale della riunione del laboratorio"))
		x, err := Estrai(ctx, p, "application/pdf")
		if err != nil || !strings.Contains(x.Testo, "Verbale") {
			t.Fatalf("pdf: %q %v", x.Testo, err)
		}
	}
}

// un PDF piccolo ma valido con una riga di testo
func pdfMinimo(testo string) string {
	stream := "BT /F1 12 Tf 72 720 Td (" + testo + ") Tj ET"
	ogg := []string{
		"<< /Type /Catalog /Pages 2 0 R >>",
		"<< /Type /Pages /Kids [3 0 R] /Count 1 >>",
		"<< /Type /Page /Parent 2 0 R /MediaBox [0 0 612 792] /Contents 4 0 R /Resources << /Font << /F1 5 0 R >> >> >>",
		"<< /Length " + itoa(len(stream)) + " >>\nstream\n" + stream + "\nendstream",
		"<< /Type /Font /Subtype /Type1 /BaseFont /Helvetica >>",
	}
	var b strings.Builder
	b.WriteString("%PDF-1.4\n")
	var pos []int
	for i, o := range ogg {
		pos = append(pos, b.Len())
		b.WriteString(itoa(i+1) + " 0 obj\n" + o + "\nendobj\n")
	}
	x := b.Len()
	b.WriteString("xref\n0 " + itoa(len(ogg)+1) + "\n0000000000 65535 f \n")
	for _, p := range pos {
		s := itoa(p)
		b.WriteString(strings.Repeat("0", 10-len(s)) + s + " 00000 n \n")
	}
	b.WriteString("trailer\n<< /Size " + itoa(len(ogg)+1) + " /Root 1 0 R >>\nstartxref\n" + itoa(x) + "\n%%EOF\n")
	return b.String()
}

func itoa(n int) string {
	if n == 0 {
		return "0"
	}
	s := ""
	for n > 0 {
		s = string(rune('0'+n%10)) + s
		n /= 10
	}
	return s
}

func ambienteIndice(t *testing.T) (dir string, imp Impostazioni, db *DB) {
	dir = t.TempDir()
	t.Setenv("HOME", dir)
	t.Setenv("XDG_CONFIG_HOME", filepath.Join(dir, ".config"))
	t.Setenv("XDG_DATA_HOME", filepath.Join(dir, ".local/share"))
	docs := filepath.Join(dir, "Documenti")
	scrivi(t, filepath.Join(docs, "amministrazione", "fattura-42.txt"), fattura)
	scrivi(t, filepath.Join(docs, "amministrazione", "fattura-43.txt"), strings.ReplaceAll(fattura, "42", "43"))
	scrivi(t, filepath.Join(docs, "progetti", "cluster.md"), "# Cluster Proxmox\n\nIl cluster Proxmox ha 14 nodi. Ceph e storage condiviso per il cluster.\n")
	scrivi(t, filepath.Join(docs, "progetti", "notes.txt"), "The HTCondor pool schedules jobs. HTCondor jobs run on the compute nodes of the pool.")
	scrivi(t, filepath.Join(docs, "progetti", "node_modules", "x.txt"), "fattura nascosta")
	scrivi(t, filepath.Join(docs, ".nascosta", "y.txt"), "fattura nascosta")
	scrivi(t, filepath.Join(docs, "foto.jpg"), "\xff\xd8\xff\xe0 non un vero jpeg")
	if err := Salva(Impostazioni{Cartelle: []string{docs}}); err != nil {
		t.Fatal(err)
	}
	imp = Carica()
	var err error
	db, err = Apri(filepath.Join(dir, "index.db"))
	if err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { db.Chiudi() })
	return
}

func cerca(t *testing.T, db *DB, q string) []Risultato {
	t.Helper()
	r, err := db.Cerca(Interpreta(q, 20))
	if err != nil {
		t.Fatalf("%s: %v", q, err)
	}
	return r
}

func nomi(r []Risultato) string {
	var l []string
	for _, x := range r {
		l = append(l, x.Name)
	}
	return strings.Join(l, ",")
}

func TestScansioneRicerca(t *testing.T) {
	dir, imp, db := ambienteIndice(t)
	ctx := context.Background()
	e, err := db.Scansiona(ctx, imp, nil)
	if err != nil {
		t.Fatal(err)
	}
	if e.Nuovi != 5 || e.Visti != 5 {
		t.Fatalf("esito: %+v", e)
	}
	// seconda volta: niente da fare
	if e2, _ := db.Scansiona(ctx, imp, nil); e2.Nuovi != 0 || e2.Tolti != 0 {
		t.Fatalf("seconda: %+v", e2)
	}
	if r := cerca(t, db, "fattur"); nomi(r) != "fattura-42.txt,fattura-43.txt" && nomi(r) != "fattura-43.txt,fattura-42.txt" {
		t.Fatalf("prefisso: %s", nomi(r))
	}
	r := cerca(t, db, "interscambio")
	if len(r) != 2 || !strings.Contains(r[0].Estratto, "\x02Interscambio\x03") {
		t.Fatalf("estratto: %+v", r)
	}
	if r := cerca(t, db, "citta"); len(r) != 0 {
		t.Fatalf("citta: %s", nomi(r))
	}
	if r := cerca(t, db, "proxmox in:~/Documenti/progetti"); nomi(r) != "cluster.md" {
		t.Fatalf("in: %s", nomi(r))
	}
	if r := cerca(t, db, "type:image"); nomi(r) != "foto.jpg" {
		t.Fatalf("type: %s", nomi(r))
	}
	if r := cerca(t, db, "amministrazione"); len(r) != 2 {
		t.Fatalf("cartella come parola: %s", nomi(r))
	}
	if r := cerca(t, db, "tag:htcondor"); nomi(r) != "notes.txt" {
		t.Fatalf("tag automatico: %s", nomi(r))
	}
	if r := cerca(t, db, `"((("`); len(r) != 0 {
		t.Fatalf("richiesta strana: %v", r)
	}
	// tag dell'utente, e un tag automatico tolto
	p := filepath.Join(dir, "Documenti", "progetti", "cluster.md")
	if err := db.CambiaTag(p, []string{"Elixir", "infrastruttura"}, []string{"proxmox"}); err != nil {
		t.Fatal(err)
	}
	if r := cerca(t, db, "#elixir"); nomi(r) != "cluster.md" {
		t.Fatalf("tag utente: %s", nomi(r))
	}
	if r := cerca(t, db, "tag:proxmox"); len(r) != 0 {
		t.Fatalf("tag tolto: %s", nomi(r))
	}
	info, _ := db.Info(p)
	tolto := false
	for _, x := range info.Tag {
		if x.Tag == "proxmox" && x.Tolto {
			tolto = true
		}
	}
	if !tolto || info.Tag[0].Tag != "elixir" || info.Tag[0].Kind != "user" || len(info.Parole) == 0 {
		t.Fatalf("info: %+v", info)
	}
	// il file cambia: i tag dell'utente restano
	time.Sleep(1100 * time.Millisecond)
	scrivi(t, p, "# Cluster Proxmox\n\nIl cluster Proxmox ha 16 nodi adesso.\n")
	if e, _ := db.Scansiona(ctx, imp, nil); e.Nuovi != 1 {
		t.Fatalf("modificato: %+v", e)
	}
	if r := cerca(t, db, "#elixir 16"); nomi(r) != "cluster.md" {
		t.Fatalf("dopo la modifica: %s", nomi(r))
	}
	// spostato: tag e indice seguono il file
	nuovo := filepath.Join(dir, "Documenti", "cluster.md")
	os.Rename(p, nuovo)
	if e, _ := db.Scansiona(ctx, imp, nil); e.Spostati != 1 || e.Nuovi != 0 {
		t.Fatalf("spostato: %+v", e)
	}
	if r := cerca(t, db, "#elixir"); len(r) != 1 || r[0].Path != nuovo {
		t.Fatalf("dopo lo spostamento: %+v", r)
	}
	// cancellato
	os.Remove(filepath.Join(dir, "Documenti", "amministrazione", "fattura-43.txt"))
	if e, _ := db.Scansiona(ctx, imp, nil); e.Tolti != 1 {
		t.Fatalf("cancellato: %+v", e)
	}
	// tag dell'indice
	tags, _ := db.Tags("", 0)
	if len(tags) == 0 || tags[0].N < 1 {
		t.Fatalf("tags: %v", tags)
	}
	st, _ := db.Stato()
	if st.Documenti != 4 || st.TagUtente != 2 {
		t.Fatalf("stato: %+v", st)
	}
	// cartella tolta dalle impostazioni: i suoi file escono dall'indice
	imp.Cartelle = []string{filepath.Join(dir, "Documenti", "progetti")}
	if e, _ := db.Scansiona(ctx, imp, nil); e.Tolti != 3 {
		t.Fatalf("cartella tolta: %+v", e)
	}
}

func TestImpostazioni(t *testing.T) {
	dir := t.TempDir()
	t.Setenv("HOME", dir)
	t.Setenv("XDG_CONFIG_HOME", filepath.Join(dir, ".config"))
	os.MkdirAll(filepath.Join(dir, "Documenti"), 0o755)
	if c := Carica().Cartelle; len(c) != 1 || c[0] != filepath.Join(dir, "Documenti") {
		t.Fatalf("default: %v", c)
	}
	os.MkdirAll(filepath.Join(dir, "Lavoro"), 0o755)
	if err := AggiungiCartella("~/Lavoro"); err != nil {
		t.Fatal(err)
	}
	b, _ := os.ReadFile(FileImpostazioni())
	if !strings.Contains(string(b), `"~/Lavoro"`) {
		t.Fatalf("index.toml:\n%s", b)
	}
	if AggiungiCartella("~/nessuna") == nil {
		t.Fatal("cartella inesistente accettata")
	}
	if err := TogliCartella(filepath.Join(dir, "Lavoro")); err != nil {
		t.Fatal(err)
	}
	imp := Impostazioni{Cartelle: []string{filepath.Join(dir, "Documenti")}, Escludi: []string{"*.bak"}}
	for p, atteso := range map[string]bool{
		filepath.Join(dir, "Documenti/a.txt"):              true,
		filepath.Join(dir, "Documenti/node_modules/a.txt"): false,
		filepath.Join(dir, "Documenti/.git/config"):        false,
		filepath.Join(dir, "Documenti/x.bak"):              false,
		filepath.Join(dir, "Altro/a.txt"):                  false,
	} {
		if imp.Contiene(p) != atteso {
			t.Fatalf("Contiene(%s) != %v", p, atteso)
		}
	}
}
