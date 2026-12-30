// Core:Zettel — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Test del motore delle note.

package zk

import (
	"bufio"
	"encoding/json"
	"io"
	"os"
	"path/filepath"
	"reflect"
	"strings"
	"testing"
	"time"
)

func scrivi(t *testing.T, dir, rel, testo string) {
	t.Helper()
	p := filepath.Join(dir, filepath.FromSlash(rel))
	if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(p, []byte(testo), 0o644); err != nil {
		t.Fatal(err)
	}
}

func leggi(t *testing.T, dir, rel string) string {
	t.Helper()
	b, err := os.ReadFile(filepath.Join(dir, filepath.FromSlash(rel)))
	if err != nil {
		t.Fatal(err)
	}
	return string(b)
}

func TestAnalizza(t *testing.T) {
	testo := "---\ntitle: \"Titolo: vero\"\ntags: [uno, Due]\naliases:\n  - Alias A\n  - 'Alias B'\n---\n" +
		"# Titolo finto\n\nTesto #tre e #a/b, non#tag, #123 no, (#quattro).\n" +
		"`#codice [[NoLink]]` e\n```\n#bloccato [[NoLink2]]\n```\n" +
		"Vedi [[Altra nota|qui]], [[Terza#Sezione]], ![[img.png]] e [md](sotto/nota%20x.md#s).\n" +
		"[web](https://x.org/a.md) [[ spazi ]]\n"
	n, _ := Analizza("cartella/nota", testo)
	if n.Titolo != "Titolo: vero" {
		t.Errorf("titolo %q", n.Titolo)
	}
	if want := []string{"uno", "due", "tre", "a/b", "quattro"}; !reflect.DeepEqual(n.Tag, want) {
		t.Errorf("tag %v", n.Tag)
	}
	if want := []string{"Alias A", "Alias B"}; !reflect.DeepEqual(n.Alias, want) {
		t.Errorf("alias %v", n.Alias)
	}
	var b []string
	for _, c := range n.Link {
		b = append(b, c.Bersaglio+"|"+c.Sezione+"|"+c.Testo)
		if testo[c.DaT:c.AT] != strings.TrimSpace(testo[c.DaT:c.AT]) || (!c.Markdown && testo[c.DaT:c.AT] != c.Bersaglio) {
			t.Errorf("posizioni del bersaglio %q: %q", c.Bersaglio, testo[c.DaT:c.AT])
		}
	}
	want := []string{"Altra nota||qui", "Terza|Sezione|", "img.png||", "sotto/nota x.md|s|md", "spazi||"}
	if !reflect.DeepEqual(b, want) {
		t.Errorf("collegamenti\n got %v\nwant %v", b, want)
	}
	// senza frontmatter: il primo # Titolo, poi il nome del file
	if n, _ := Analizza("x", "testo\n# Primo\n# Secondo\n"); n.Titolo != "Primo" {
		t.Errorf("titolo %q", n.Titolo)
	}
	if n, _ := Analizza("dir/nome file", "```\n# no\n```\nniente"); n.Titolo != "nome file" {
		t.Errorf("titolo %q", n.Titolo)
	}
	// un frontmatter non chiuso non è un frontmatter
	if n, _ := Analizza("x", "---\ntitle: a\nniente\n"); n.Titolo != "x" {
		t.Errorf("titolo %q", n.Titolo)
	}
}

func vaultDiProva(t *testing.T) (*Vault, string) {
	t.Helper()
	d := t.TempDir()
	scrivi(t, d, "Teoria dei grafi.md", "# Teoria dei grafi\n\nVedi [[Nodo]] e [[archi]].\n")
	scrivi(t, d, "nodo.md", "---\naliases: [Vertice]\ntags: [base]\n---\n# Nodo\n\nUn nodo. Torna a [[Teoria dei grafi#Intro|teoria]].\n")
	scrivi(t, d, "sub/archi.md", "# Archi\n\nCollegano un [[Vertice]] a un altro nodo. La teoria dei grafi li studia.\n[su](../Teoria%20dei%20grafi.md)\n")
	scrivi(t, d, "sub/nodo.md", "# Nodo locale\n\n[[nodo]] qui è quello della cartella sub.\n")
	scrivi(t, d, "isolata.md", "# Isolata\n\nNomina Nodo e la Teoria dei grafi senza collegarle. `Nodo` no. [[Inesistente]]\n")
	scrivi(t, d, ".obsidian/workspace.md", "# Nascosta\n")
	v, err := Apri(d)
	if err != nil {
		t.Fatal(err)
	}
	return v, d
}

func TestRisoluzione(t *testing.T) {
	v, _ := vaultDiProva(t)
	if v.Nota(".obsidian/workspace") != nil {
		t.Error("le cartelle nascoste non sono note")
	}
	casi := map[[2]string]string{
		{"Teoria dei grafi", "Nodo"}:  "nodo", // nome uguale: quello più vicino (radice)
		{"sub/nodo", "nodo"}:          "sub/nodo",
		{"Teoria dei grafi", "archi"}: "sub/archi",
		{"sub/archi", "Vertice"}:      "nodo", // alias
		{"x", "teoria dei GRAFI"}:     "Teoria dei grafi",
		{"x", "sub/nodo"}:             "sub/nodo",
		{"x", "Nodo locale"}:          "sub/nodo", // titolo
		{"x", "Inesistente"}:          "",
	}
	for k, want := range casi {
		if got := v.Risolvi(k[0], k[1]); got != want {
			t.Errorf("Risolvi(%q, %q) = %q, voglio %q", k[0], k[1], got, want)
		}
	}
	// link Markdown relativo
	for _, c := range v.Uscenti("sub/archi") {
		if c.Markdown && c.Risolto != "Teoria dei grafi" {
			t.Errorf("link markdown risolto in %q", c.Risolto)
		}
	}
	ent := v.Entranti("Teoria dei grafi")
	if len(ent) != 2 {
		t.Fatalf("backlink %+v", ent)
	}
	if ent[0].ID != "sub/archi" || ent[1].ID != "nodo" || !strings.Contains(ent[1].Righe[0].Testo, "[[Teoria dei grafi#Intro|teoria]]") {
		t.Errorf("backlink %+v", ent)
	}
	s := v.Scopri()
	if len(s.Rotti) != 1 || s.Rotti[0].Bersaglio != "Inesistente" {
		t.Errorf("rotti %+v", s.Rotti)
	}
	// sub/nodo collega solo se stessa ([[nodo]] nella sua cartella)
	if len(s.Orfane) != 2 || s.Orfane[0].ID != "isolata" || s.Orfane[1].ID != "sub/nodo" {
		t.Errorf("orfane %+v", s.Orfane)
	}
	if tg := v.Tags(); len(tg) != 1 || tg[0].Nome != "base" {
		t.Errorf("tag %+v", tg)
	}
	if v.NomeLink("nodo") != "nodo" && v.NomeLink("nodo") != "Nodo" {
		t.Errorf("nome link %q", v.NomeLink("nodo"))
	}
	if v.NomeLink("sub/archi") != "archi" {
		t.Errorf("nome link %q", v.NomeLink("sub/archi"))
	}
}

func TestMenzioniECollega(t *testing.T) {
	v, _ := vaultDiProva(t)
	m := v.Menzioni("Teoria dei grafi", 0)
	if len(m) != 2 {
		t.Fatalf("menzioni %+v", m)
	}
	// "isolata" la nomina; "sub/archi" anche (in minuscolo)
	var iso Menzione
	for _, x := range m {
		if x.ID == "isolata" {
			iso = x
		}
	}
	if len(iso.Righe) != 1 || iso.Righe[0].Parola != "Teoria dei grafi" {
		t.Fatalf("menzioni di isolata %+v", iso)
	}
	// il nodo: "Nodo" nel testo sì, `Nodo` nel codice no, "nodo" nel link no
	mn := v.Menzioni("nodo", 0)
	for _, x := range mn {
		for _, r := range x.Righe {
			if strings.Contains(r.Testo, "`Nodo`") && r.Da > 0 && strings.Contains(r.Testo[:r.Da], "`") {
				t.Errorf("menzione nel codice: %+v", r)
			}
		}
	}
	r := iso.Righe[0]
	if err := v.Collega("isolata", r.Offset, r.Parola, "Teoria dei grafi"); err != nil {
		t.Fatal(err)
	}
	testo, _, _ := v.Leggi("isolata")
	if !strings.Contains(testo, "la [[Teoria dei grafi]] senza") {
		t.Errorf("collegata: %q", testo)
	}
	// un offset vecchio non deve rovinare il testo
	if err := v.Collega("isolata", r.Offset, r.Parola, "Teoria dei grafi"); err == nil {
		t.Error("collegare due volte dovrebbe fallire")
	}
	// in minuscolo: [[Nome|testo]] solo se non si risolve già da sé
	ma := v.Menzioni("Teoria dei grafi", 0)
	for _, x := range ma {
		if x.ID == "sub/archi" {
			rr := x.Righe[0]
			if err := v.Collega(x.ID, rr.Offset, rr.Parola, "Teoria dei grafi"); err != nil {
				t.Fatal(err)
			}
		}
	}
	testo, _, _ = v.Leggi("sub/archi")
	if !strings.Contains(testo, "La [[teoria dei grafi]] li") {
		t.Errorf("collegata: %q", testo)
	}
}

func TestRinomina(t *testing.T) {
	v, d := vaultDiProva(t)
	scrivi(t, d, "titolo.md", "# Riferimenti\n\n[[Nodo locale]] per titolo, [[sub/nodo|percorso]], [[Teoria dei grafi]] e [[#Sezione]].\n")
	scrivi(t, d, "codice.md", "# Codice\n\n`[[Teoria dei grafi]]` resta.\n")
	v.Aggiorna()
	es, err := v.Rinomina("Teoria dei grafi", "Grafi e reti", "")
	if err != nil {
		t.Fatal(err)
	}
	if es.ID != "Grafi e reti" {
		t.Errorf("nuovo id %q", es.ID)
	}
	if _, err := os.Stat(filepath.Join(d, "Teoria dei grafi.md")); !os.IsNotExist(err) {
		t.Error("il vecchio file c'è ancora")
	}
	if got := leggi(t, d, "Grafi e reti.md"); !strings.HasPrefix(got, "# Grafi e reti\n") {
		t.Errorf("titolo dentro la nota: %q", got)
	}
	if got := leggi(t, d, "nodo.md"); !strings.Contains(got, "[[Grafi e reti#Intro|teoria]]") {
		t.Errorf("nodo: %q", got)
	}
	if got := leggi(t, d, "sub/archi.md"); !strings.Contains(got, "[su](../Grafi%20e%20reti.md)") {
		t.Errorf("link markdown: %q", got)
	}
	if got := leggi(t, d, "titolo.md"); !strings.Contains(got, "[[Grafi e reti]] e [[#Sezione]]") {
		t.Errorf("titolo.md: %q", got)
	}
	if got := leggi(t, d, "codice.md"); !strings.Contains(got, "`[[Teoria dei grafi]]`") {
		t.Errorf("il codice non si tocca: %q", got)
	}
	if len(v.Entranti("Grafi e reti")) != 3 {
		t.Errorf("backlink dopo la rinomina: %+v", v.Entranti("Grafi e reti"))
	}

	// per titolo (stile zettelnote) e con lo stesso nome in due cartelle
	es, err = v.Rinomina("sub/nodo", "Nodo interno", "")
	if err != nil {
		t.Fatal(err)
	}
	got := leggi(t, d, "titolo.md")
	if !strings.Contains(got, "[[Nodo interno]] per titolo, [[Nodo interno|percorso]]") {
		t.Errorf("titolo.md: %q", got)
	}
	// il link della nota a se stessa ([[nodo]] in sub/nodo puntava a sé)
	if got := leggi(t, d, "sub/Nodo interno.md"); !strings.Contains(got, "[[Nodo interno]] qui") {
		t.Errorf("auto-link: %q", got)
	}
	// alias: resta
	v.Rinomina("nodo", "Punto", "")
	if got := leggi(t, d, "sub/archi.md"); !strings.Contains(got, "[[Vertice]]") {
		t.Errorf("alias: %q", got)
	}
	if v.Risolvi("sub/archi", "Vertice") != "Punto" {
		t.Error("l'alias non porta più alla nota")
	}
	// frontmatter title
	scrivi(t, d, "fm.md", "---\ntitle: Vecchio\n---\n# Altro\n")
	v.Aggiorna()
	if _, err := v.Rinomina("fm", "Nuovo: sì", ""); err != nil {
		t.Fatal(err)
	}
	if got := leggi(t, d, "Nuovo sì.md"); got != "---\ntitle: \"Nuovo: sì\"\n---\n# Altro\n" {
		t.Errorf("frontmatter: %q", got)
	}
	// conflitto
	if _, err := v.Rinomina("isolata", "Punto", ""); err == nil {
		t.Error("rinominare sopra un'altra nota dovrebbe fallire")
	}
	// in un'altra cartella
	if es, err = v.Rinomina("isolata", "Isolata", "archivio"); err != nil || es.ID != "archivio/Isolata" {
		t.Errorf("spostamento: %+v %v", es, err)
	}
	if _, err := v.Rinomina("Punto", "x", "../fuori"); err == nil {
		t.Error("fuori dal vault")
	}
}

func TestStileSlug(t *testing.T) {
	v, d := vaultDiProva(t)
	v.StileNomi = "slug"
	id, err := v.Crea("Nuova Idea!", "", "corpo")
	if err != nil || id != "nuova-idea" {
		t.Fatalf("crea: %q %v", id, err)
	}
	if got := leggi(t, d, "nuova-idea.md"); got != "# Nuova Idea!\n\ncorpo\n" {
		t.Errorf("testo: %q", got)
	}
	id2, _ := v.Crea("Nuova Idea!", "", "")
	if id2 != "nuova-idea-2" {
		t.Errorf("secondo: %q", id2)
	}
	v.StileNomi = "title"
	id3, _ := v.Crea("A/B: c?", "", "")
	if id3 != "A/B c" {
		t.Errorf("con percorso: %q", id3)
	}
}

func TestSalvaConflitto(t *testing.T) {
	v, d := vaultDiProva(t)
	_, mt, err := v.Leggi("isolata")
	if err != nil {
		t.Fatal(err)
	}
	time.Sleep(10 * time.Millisecond)
	scrivi(t, d, "isolata.md", "# Cambiata fuori\n")
	if _, err := v.Salva("isolata", "# Mia\n", mt, false); err != ErrConflitto {
		t.Errorf("conflitto atteso, ho %v", err)
	}
	m2, err := v.Salva("isolata", "# Mia\n", mt, true)
	if err != nil || m2 == 0 {
		t.Fatal(err)
	}
	if v.Nota("isolata").Titolo != "Mia" {
		t.Error("indice non aggiornato")
	}
	dest, err := v.Elimina("isolata")
	if err != nil || !strings.Contains(dest, ".trash") {
		t.Fatalf("elimina: %q %v", dest, err)
	}
	if v.Nota("isolata") != nil {
		t.Error("ancora nell'indice")
	}
	if _, _, err := v.Leggi("../fuori"); err == nil {
		t.Error("lettura fuori dal vault")
	}
}

func TestAnteprima(t *testing.T) {
	v, d := vaultDiProva(t)
	scrivi(t, d, "img.png", "x")
	a := v.Rendi("nodo", "---\ntags: [x]\n---\n# T\n[[Teoria dei grafi#Intro|teoria]] [[Manca]] #tag ![[img.png]] `[[codice]] #no` [a](sub/archi.md)\n"+
		"Web: https://x.org/a#b. e [sito](https://y.org) <https://z.org>\n")
	f := func(tipo, t string) string { return `<font color="zk-` + tipo + `">` + t + `</font>` }
	want := "# T\n[" + f("link", "teoria") + "](zk:Teoria%20dei%20grafi#Intro) [" + f("broken", "Manca ?") + "](zknew:Manca) [" + f("tag:tag", "#tag") +
		"](tag:tag) ![](file://" + d + "/img.png) `[[codice]] #no` [" + f("link", "a") + "](zk:sub%2Farchi)\n" +
		"Web: [" + f("link", "https://x.org/a#b") + "](https://x.org/a#b). e [" + f("link", "sito") + "](https://y.org) <https://z.org>\n"
	if a.Markdown != want {
		t.Errorf("anteprima\n got %q\nwant %q", a.Markdown, want)
	}
	if !reflect.DeepEqual(a.Tag, []string{"x", "tag"}) {
		t.Errorf("tag %v", a.Tag)
	}
}

func TestGrafo(t *testing.T) {
	v, _ := vaultDiProva(t)
	g := v.Grafo("", 0, false, "")
	if len(g.Nodi) != 3 || len(g.Archi) != 3 {
		t.Fatalf("grafo %d nodi %d archi: %+v", len(g.Nodi), len(g.Archi), g)
	}
	g2 := v.Grafo("", 0, false, "")
	if !reflect.DeepEqual(g, g2) {
		t.Error("il grafo deve restare uguale da un calcolo all'altro")
	}
	if g3 := v.Grafo("", 0, true, ""); len(g3.Nodi) != 5 {
		t.Errorf("con le orfane: %d", len(g3.Nodi))
	}
	l := v.Grafo("sub/nodo", 1, false, "")
	if len(l.Nodi) != 1 || !l.Nodi[0].Centro {
		t.Errorf("locale %+v", l)
	}
	l = v.Grafo("Teoria dei grafi", 2, false, "")
	if len(l.Nodi) != 3 {
		t.Errorf("locale profondità 2: %+v", l.Nodi)
	}
	// nodi non sovrapposti
	for i := range g.Nodi {
		for j := i + 1; j < len(g.Nodi); j++ {
			dx, dy := g.Nodi[i].X-g.Nodi[j].X, g.Nodi[i].Y-g.Nodi[j].Y
			if dx*dx+dy*dy < 100 {
				t.Errorf("nodi sovrapposti %v %v", g.Nodi[i], g.Nodi[j])
			}
		}
	}
}

func TestCerca(t *testing.T) {
	v, _ := vaultDiProva(t)
	r := v.Cerca("nodo", 0)
	if len(r) < 3 || r[0].ID != "nodo" && r[0].ID != "sub/nodo" {
		t.Errorf("cerca %+v", r)
	}
	if r := v.Cerca("#base", 0); len(r) != 1 || r[0].ID != "nodo" {
		t.Errorf("per tag %+v", r)
	}
	if r := v.Cerca("cartella sub", 0); len(r) != 1 || r[0].ID != "sub/nodo" || len(r[0].Righe) == 0 {
		t.Errorf("parole %+v", r)
	}
}

func TestServerEOsserva(t *testing.T) {
	v, d := vaultDiProva(t)
	_ = v
	inR, inW := io.Pipe()
	outR, outW := io.Pipe()
	s := &Server{Lingua: "it"}
	go func() { s.Servi(d, inR, outW); outW.Close() }()
	// le uscite del server si leggono sempre, come fa l'app: le pipe non hanno
	// memoria, e un evento non letto mentre si manda una richiesta bloccherebbe
	// il server e la prova, ciascuno in attesa dell'altro
	uscite := make(chan map[string]any, 1024)
	go func() {
		defer close(uscite)
		righe := bufio.NewScanner(outR)
		righe.Buffer(make([]byte, 1<<20), 1<<24)
		for righe.Scan() {
			var m map[string]any
			json.Unmarshal(righe.Bytes(), &m)
			uscite <- m
		}
	}()
	invia := func(x map[string]any) {
		b, _ := json.Marshal(x)
		inW.Write(append(b, '\n'))
	}
	attendi := func(cond func(map[string]any) bool) map[string]any {
		t.Helper()
		scade := time.After(5 * time.Second)
		for {
			select {
			case m, ok := <-uscite:
				if !ok {
					t.Fatal("il server ha chiuso")
				}
				if cond(m) {
					return m
				}
			case <-scade:
				t.Fatal("tempo scaduto")
			}
		}
	}
	invia(map[string]any{"id": 1, "op": "list"})
	m := attendi(func(m map[string]any) bool { return m["re"] == 1.0 })
	if l, _ := m["data"].([]any); len(l) != 5 {
		t.Fatalf("list %v", m)
	}
	invia(map[string]any{"id": 2, "op": "read", "note": "isolata"})
	m = attendi(func(m map[string]any) bool { return m["re"] == 2.0 })
	dati := m["data"].(map[string]any)
	mt := dati["mtime"].(string)
	// una data diversa da quella letta, qualunque sia la sua ultima cifra
	altra := "7"
	if strings.HasSuffix(mt, altra) {
		altra = "3"
	}
	invia(map[string]any{"id": 3, "op": "save", "note": "isolata", "text": "# Nuova\n", "mtime": mt[:len(mt)-1] + altra})
	m = attendi(func(m map[string]any) bool { return m["re"] == 3.0 })
	if m["conflict"] != true {
		t.Errorf("conflitto atteso: %v", m)
	}
	// con la data giusta (tutte le cifre: i ns non stanno in un double) si salva
	invia(map[string]any{"id": 5, "op": "save", "note": "isolata", "text": "# Nuova\n", "mtime": mt})
	m = attendi(func(m map[string]any) bool { return m["re"] == 5.0 })
	if m["ok"] != true {
		t.Errorf("salvataggio: %v", m)
	}
	// un file scritto da fuori: arriva l'evento
	scrivi(t, d, "esterna.md", "# Esterna\n[[nodo]]\n")
	m = attendi(func(m map[string]any) bool {
		return m["event"] == "changed" && strings.Contains(strings.Join(toStrings(m["ids"]), ","), "esterna")
	})
	invia(map[string]any{"id": 4, "op": "details", "note": "nodo"})
	m = attendi(func(m map[string]any) bool { return m["re"] == 4.0 })
	if bl := m["data"].(map[string]any)["backlinks"].([]any); len(bl) != 3 {
		t.Errorf("backlink: %v", bl)
	}
	// un'espressione che esplode non ferma le altre richieste, e il suo errore
	// è un dato
	invia(map[string]any{"id": 6, "op": "find", "text": strings.Repeat("a", 40) + "!", "find": map[string]any{"pattern": "(a+)+$", "regex": true}})
	invia(map[string]any{"id": 7, "op": "read", "note": "nodo"})
	m = attendi(func(m map[string]any) bool { return m["re"] == 6.0 || m["re"] == 7.0 })
	if m["re"] != 7.0 {
		t.Errorf("la ricerca lenta è passata davanti: %v", m)
	}
	invia(map[string]any{"id": 8, "op": "find", "live": true, "text": "x", "find": map[string]any{"pattern": "x"}})
	invia(map[string]any{"id": 9, "op": "find", "live": true, "text": "Ada Lovelace", "find": map[string]any{"pattern": `(?<n>\w+) (?<c>\w+)`, "regex": true, "replace": "${c}, ${n}"}})
	m = attendi(func(m map[string]any) bool { return m["re"] == 6.0 })
	if d := m["data"].(map[string]any); d["code"] != "slow" {
		t.Errorf("espressione lenta: %v", m)
	}
	// di quelle fatte mentre si scrive conta l'ultima
	viste := 0
	for viste < 2 {
		m = attendi(func(m map[string]any) bool { return m["re"] == 8.0 || m["re"] == 9.0 })
		viste++
		d := m["data"].(map[string]any)
		if m["re"] == 8.0 && d["code"] != "superseded" {
			t.Errorf("superata: %v", m)
		}
		if m["re"] == 9.0 {
			l := d["matches"].([]any)
			if len(l) != 1 || l[0].(map[string]any)["r"] != "Lovelace, Ada" {
				t.Errorf("sostituzione: %v", m)
			}
		}
	}
	invia(map[string]any{"id": 10, "op": "find", "text": "x", "find": map[string]any{"pattern": "(", "regex": true}})
	m = attendi(func(m map[string]any) bool { return m["re"] == 10.0 })
	if d := m["data"].(map[string]any); m["ok"] != true || d["code"] != "pattern" || d["error"] == "" {
		t.Errorf("espressione sbagliata: %v", m)
	}
	invia(map[string]any{"id": 11, "op": "create", "title": "Con tag", "tags": []string{"Idee", "progetto/analisi"}})
	attendi(func(m map[string]any) bool { return m["re"] == 11.0 && m["ok"] == true })
	if s := leggi(t, d, "Con tag.md"); s != "---\ntags: [Idee, progetto/analisi]\n---\n# Con tag\n\n" {
		t.Errorf("nota con tag: %q", s)
	}
	inW.Close()
}

func TestTagNuovaNota(t *testing.T) {
	v, d := vaultDiProva(t)
	for _, c := range []struct{ da, a string }{
		{"", ""},
		{"#idee, Progetto/Analisi  idee IDEE", "idee Progetto/Analisi"},
		{"/a//b/", "a/b"},
		{"città,perché_no", "città perché_no"},
	} {
		l, err := PulisciTag([]string{c.da})
		if err != nil || strings.Join(l, " ") != c.a {
			t.Errorf("%q → %v %v", c.da, l, err)
		}
	}
	for _, x := range []string{"2026", "a:b", "a]", "#", "è!", "\"x\""} {
		if l, err := PulisciTag([]string{x}); err == nil {
			t.Errorf("%q accettato: %v", x, l)
		}
	}
	// scritti e riletti: gli stessi tag, anche quelli che YAML fraintende
	id, err := v.Crea("Prova", "", "corpo #nel-testo", "no", "2026-12", "true", "a/b")
	if err != nil {
		t.Fatal(err)
	}
	if s := leggi(t, d, id+".md"); s != "---\ntags: [\"no\", \"2026-12\", \"true\", a/b]\n---\n# Prova\n\ncorpo #nel-testo\n" {
		t.Errorf("%q", s)
	}
	n := v.Nota(id)
	if n.Titolo != "Prova" {
		t.Errorf("titolo %q", n.Titolo)
	}
	for _, x := range []string{"no", "2026-12", "true", "a/b", "nel-testo"} {
		if !HaTag(n, x) {
			t.Errorf("manca %s: %v", x, n.Tag)
		}
	}
	if _, err := v.Crea("Sbagliata", "", "", "a:b"); err == nil {
		t.Error("tag sbagliato accettato")
	}
	if v.Nota("Sbagliata") != nil {
		t.Error("nota creata lo stesso")
	}
}

func toStrings(x any) []string {
	var out []string
	l, _ := x.([]any)
	for _, s := range l {
		out = append(out, s.(string))
	}
	return out
}
