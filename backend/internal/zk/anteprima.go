// Core:Zettel — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// L'anteprima: il testo della nota trasformato nel Markdown che Qt sa
// mostrare (Text.MarkdownText). [[collegamenti]] e #tag diventano link con
// schemi propri (zk:, zknew:, tag:) che l'app intercetta; il frontmatter
// esce dal testo e torna a parte (tag e alias si mostrano sopra).

package zk

import (
	"net/url"
	"os"
	"path"
	"path/filepath"
	"regexp"
	"strings"
	"unicode"
	"unicode/utf8"
)

// Anteprima: il Markdown da mostrare e la cartella della nota (per le immagini)
type Anteprima struct {
	Markdown string   `json:"markdown"`
	Base     string   `json:"base"` // URL file:// della cartella, con "/" in fondo
	Tag      []string `json:"tags"`
	Alias    []string `json:"aliases"`
	Titolo   string   `json:"title"`
}

var immagini = map[string]bool{".png": true, ".jpg": true, ".jpeg": true, ".gif": true, ".webp": true, ".svg": true, ".bmp": true}

// colore: il testo di un link dentro <font color="zk-…">, che l'app
// sostituisce con i colori del tema (Qt mostra i link Markdown in blu e
// non lascia scegliere il colore: l'HTML in linea sì)
func colore(tipo, testo string) string {
	return `<font color="zk-` + tipo + `">` + testo + `</font>`
}

var (
	reLinkGen = regexp.MustCompile(`(!?)\[([^\[\]\n]*)\]\(([^()\s]+)(?:\s+"[^"\n]*")?\)`)
	reURL     = regexp.MustCompile(`https?://[^\s<>()\[\]]+`)
)

func escTesto(s string) string {
	r := strings.NewReplacer(`\`, `\\`, "[", `\[`, "]", `\]`, "*", `\*`, "_", `\_`, "`", "\\`", "<", `\<`)
	return r.Replace(s)
}

// Rendi: l'anteprima del testo della nota id (anche non salvato)
func (v *Vault) Rendi(id, testo string) Anteprima {
	fm := LeggiFrontmatter(testo)
	m := Maschera(testo, fm.Fine)
	n, _ := Analizza(id, testo)
	a := Anteprima{Tag: n.Tag, Alias: fm.Alias, Titolo: n.Titolo}
	if a.Tag == nil {
		a.Tag = []string{}
	}
	if a.Alias == nil {
		a.Alias = []string{}
	}
	dir := filepath.Join(v.Dir, filepath.FromSlash(path.Dir(id)))
	a.Base = (&url.URL{Scheme: "file", Path: dir + "/"}).String()

	var ms []modifica
	// via il frontmatter (si mostra a parte)
	if fm.Fine > 0 {
		ms = append(ms, modifica{0, fm.Fine, ""})
	}
	occupato := make([]bool, len(m))
	segna := func(da, a int) {
		for i := da; i < a; i++ {
			occupato[i] = true
		}
	}
	v.mu.RLock()
	for _, c := range n.Link {
		segna(c.Inizio, c.Fine)
		if c.Markdown {
			r := v.risolvi(id, c)
			if r == "" {
				continue
			}
			// [testo](nota.md#sezione) → zk:ID#sezione (resta il testo scritto)
			ms = append(ms, modifica{c.DaT, c.AT, "zk:" + url.PathEscape(r)})
			if !c.Incorpora {
				da := c.Inizio + 1
				ms = append(ms, modifica{da, da + len(c.Testo), colore("link", c.Testo)})
			}
			continue
		}
		mostra := c.Testo
		if mostra == "" {
			mostra = c.Bersaglio
			if c.Sezione != "" {
				if mostra == "" {
					mostra = c.Sezione
				} else {
					mostra += " › " + c.Sezione
				}
			}
		}
		ext := strings.ToLower(path.Ext(c.Bersaglio))
		if c.Incorpora && immagini[ext] {
			if p := v.allegato(id, c.Bersaglio); p != "" {
				ms = append(ms, modifica{c.Inizio, c.Fine, "![" + escTesto(c.Testo) + "](" + (&url.URL{Scheme: "file", Path: p}).String() + ")"})
				continue
			}
		}
		r := v.risolvi(id, c)
		dest := ""
		if r != "" {
			dest = "zk:" + url.PathEscape(r)
			if c.Sezione != "" {
				dest += "#" + url.PathEscape(c.Sezione)
			}
		} else {
			dest = "zknew:" + url.PathEscape(c.Bersaglio)
			mostra += " ?"
		}
		pre := ""
		if c.Incorpora {
			pre = "↳ "
		}
		tipo := "link"
		if r == "" {
			tipo = "broken"
		}
		ms = append(ms, modifica{c.Inizio, c.Fine, pre + "[" + colore(tipo, escTesto(mostra)) + "](" + dest + ")"})
	}
	v.mu.RUnlock()
	// gli altri link Markdown (web, file) e gli indirizzi scritti nudi
	for _, loc := range reLinkGen.FindAllSubmatchIndex(m, -1) {
		if occupato[loc[0]] {
			continue
		}
		segna(loc[0], loc[1])
		if loc[3] > loc[2] { // immagine
			continue
		}
		ms = append(ms, modifica{loc[4], loc[5], colore("link", testo[loc[4]:loc[5]])})
	}
	for _, loc := range reURL.FindAllIndex(m, -1) {
		if occupato[loc[0]] || loc[0] > 0 && m[loc[0]-1] == '<' {
			continue
		}
		u := strings.TrimRight(testo[loc[0]:loc[1]], ".,;:!?")
		ms = append(ms, modifica{loc[0], loc[0] + len(u), "[" + colore("link", escTesto(u)) + "](" + u + ")"})
	}
	// i #tag (non dentro i link né nel codice)
	for i := fm.Fine; i < len(m); i++ {
		if m[i] != '#' || occupato[i] {
			continue
		}
		if i > 0 {
			p, _ := utf8.DecodeLastRune(m[:i])
			if !(unicode.IsSpace(p) || p == '(' || p == ',' || p == ';') {
				continue
			}
		}
		j := i + 1
		for j < len(m) {
			r, w := utf8.DecodeRune(m[j:])
			if !carattereTag(r) {
				break
			}
			j += w
		}
		t := normaTag(string(m[i+1 : j]))
		if t != "" {
			scritto := testo[i:j]
			ms = append(ms, modifica{i, j, "[" + colore("tag:"+t, escTesto(scritto)) + "](tag:" + url.PathEscape(t) + ")"})
			segna(i, j)
		}
		i = j - 1
	}
	a.Markdown = applica(testo, ms)
	return a
}

// allegato: un file incorporato con ![[nome]]: accanto alla nota, nella
// radice del vault, in attachments/ o ovunque nel vault (il primo trovato)
func (v *Vault) allegato(id, nome string) string {
	prova := []string{
		filepath.Join(v.Dir, filepath.FromSlash(path.Dir(id)), filepath.FromSlash(nome)),
		filepath.Join(v.Dir, filepath.FromSlash(nome)),
		filepath.Join(v.Dir, "attachments", filepath.FromSlash(nome)),
	}
	for _, p := range prova {
		if v.dentro(p) {
			if _, err := os.Stat(p); err == nil {
				return p
			}
		}
	}
	base := path.Base(nome)
	trovato := ""
	filepath.WalkDir(v.Dir, func(p string, d os.DirEntry, err error) error {
		if trovato != "" {
			return filepath.SkipAll
		}
		if err != nil {
			return nil
		}
		if d.IsDir() && p != v.Dir && nascosto(d.Name()) {
			return filepath.SkipDir
		}
		if !d.IsDir() && d.Name() == base {
			trovato = p
			return filepath.SkipAll
		}
		return nil
	})
	return trovato
}
