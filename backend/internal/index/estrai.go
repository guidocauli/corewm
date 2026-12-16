// estrai.go — Core:Index — Guido Cauli <guido.cauli@gmail.com>
//
// Testo dei documenti: testo semplice e codice, HTML, Markdown, PDF
// (pdftotext di poppler), OpenDocument (odt, ods, odp), Office Open XML
// (docx, xlsx, pptx), EPUB e RTF. Gli altri file (immagini, audio, archivi…)
// si indicizzano per nome, percorso e tipo.

package index

import (
	"archive/zip"
	"bytes"
	"context"
	"encoding/xml"
	"html"
	"io"
	"os"
	"os/exec"
	"path"
	"path/filepath"
	"regexp"
	"sort"
	"strings"
	"time"
	"unicode/utf8"
)

// MaxTesto: quanto testo si tiene di un documento (il resto non si indicizza).
const MaxTesto = 4 << 20

// legature tipografiche dei PDF (ﬁ → fi): altrimenti una parola ne diventa due
var legature = strings.NewReplacer("ﬀ", "ff", "ﬁ", "fi", "ﬂ", "fl", "ﬃ", "ffi", "ﬄ", "ffl", "ﬅ", "st", "ﬆ", "st", "­", "")

// stile dei commenti per estensione (gli altri: // e /* */)
var stileCommenti = map[string]string{
	".py": "#", ".sh": "#", ".bash": "#", ".zsh": "#", ".rb": "#", ".pl": "#", ".r": "#", ".jl": "#", ".nim": "#",
	".ps1": "#", ".ex": "#", ".sql": "--", ".lua": "--", ".hs": "--", ".tex": "%", ".m": "%", ".erl": "%",
	".asm": ";", ".s": ";", ".bas": "'", ".f90": "!",
}

var (
	reCommC     = regexp.MustCompile(`(?s)/\*.*?\*/|(?m)//[^\n]*`)
	reDocstring = regexp.MustCompile(`(?s)"""(.*?)"""`)
)

// Commenti: il testo dei commenti di un sorgente (lì c'è il significato;
// gli identificatori come tag sono rumore).
func Commenti(testo, nome string) string {
	ext := strings.ToLower(filepath.Ext(nome))
	var b strings.Builder
	segno := stileCommenti[ext]
	if segno == "" {
		for _, m := range reCommC.FindAllString(testo, -1) {
			b.WriteString(strings.Trim(m, "/*"))
			b.WriteByte('\n')
		}
		return b.String()
	}
	for _, r := range strings.Split(testo, "\n") {
		if i := strings.Index(r, segno); i >= 0 {
			// non dentro una stringa (alla buona: virgolette pari prima)
			if strings.Count(r[:i], `"`)%2 == 0 && strings.Count(r[:i], "'")%2 == 0 {
				b.WriteString(r[i+len(segno):])
				b.WriteByte('\n')
			}
		}
	}
	if ext == ".py" {
		for _, m := range reDocstring.FindAllStringSubmatch(testo, -1) {
			b.WriteString(m[1])
			b.WriteByte('\n')
		}
	}
	return b.String()
}

// Contenuto estratto da un documento.
type Contenuto struct {
	Titolo  string
	Testo   string
	Titoli  []string // intestazioni (pesano di più nei tag)
	Chiavi  []string // parole chiave dichiarate nel documento (metadati)
	Formato string   // text, code, html, pdf, office, epub… ("" = solo nome)
}

// famiglie di tipi
func formatoDi(mime, nome string) string {
	ext := strings.ToLower(filepath.Ext(nome))
	switch {
	case mime == "application/pdf":
		return "pdf"
	case strings.HasPrefix(mime, "application/vnd.oasis.opendocument."):
		return "odf"
	case strings.HasPrefix(mime, "application/vnd.openxmlformats-officedocument."):
		return "ooxml"
	case mime == "application/epub+zip":
		return "epub"
	case mime == "application/rtf" || mime == "text/rtf":
		return "rtf"
	case mime == "text/html" || mime == "application/xhtml+xml":
		return "html"
	case mime == "text/markdown" || ext == ".md" || ext == ".markdown":
		return "markdown"
	case linguaggi[ext] != "":
		return "code"
	case strings.HasPrefix(mime, "text/"), strings.Contains(mime, "json"), strings.Contains(mime, "xml"),
		strings.Contains(mime, "yaml"), strings.Contains(mime, "toml"), mime == "application/x-shellscript",
		mime == "application/sql", mime == "application/x-desktop":
		return "text"
	}
	return ""
}

// linguaggio di programmazione dall'estensione (diventa un argomento)
var linguaggi = map[string]string{
	".go": "go", ".py": "python", ".rs": "rust", ".c": "c", ".h": "c", ".cpp": "c++", ".cc": "c++", ".hpp": "c++",
	".java": "java", ".js": "javascript", ".mjs": "javascript", ".ts": "typescript", ".tsx": "typescript", ".jsx": "javascript",
	".rb": "ruby", ".php": "php", ".pl": "perl", ".lua": "lua", ".sh": "shell", ".bash": "shell", ".zsh": "shell",
	".qml": "qml", ".kt": "kotlin", ".swift": "swift", ".cs": "c#", ".scala": "scala", ".r": "r", ".jl": "julia",
	".hs": "haskell", ".ex": "elixir", ".erl": "erlang", ".nim": "nim", ".zig": "zig", ".dart": "dart", ".vue": "vue",
	".svelte": "svelte", ".asm": "assembly", ".s": "assembly", ".bas": "basic", ".f90": "fortran", ".m": "matlab",
	".ps1": "powershell", ".tex": "latex", ".sql": "sql",
}

// Estrai legge il contenuto di un file (fino a MaxTesto di testo).
func Estrai(ctx context.Context, p, mime string) (Contenuto, error) {
	c := Contenuto{Formato: formatoDi(mime, p)}
	var err error
	switch c.Formato {
	case "":
		return c, nil
	case "pdf":
		err = pdf(ctx, p, &c)
	case "odf":
		err = odf(p, &c)
	case "ooxml":
		err = ooxml(p, &c)
	case "epub":
		err = epub(p, &c)
	default:
		var b []byte
		b, err = leggiInizio(p, MaxTesto)
		if err != nil {
			return c, err
		}
		if bytes.IndexByte(b[:min(len(b), 8000)], 0) >= 0 {
			return Contenuto{}, nil // binario con un nome da testo
		}
		t := comeUTF8(b)
		switch c.Formato {
		case "html":
			c.Titolo, c.Titoli, c.Testo = dallHTML(t)
		case "markdown":
			c.Titolo, c.Titoli = dalMarkdown(t)
			c.Testo = t
		case "rtf":
			c.Testo = dallRTF(t)
		default:
			c.Testo = t
		}
	}
	c.Testo = legature.Replace(c.Testo)
	c.Titolo = legature.Replace(c.Titolo)
	if len(c.Testo) > MaxTesto {
		c.Testo = c.Testo[:MaxTesto]
		for !utf8.ValidString(c.Testo) && len(c.Testo) > 0 {
			c.Testo = c.Testo[:len(c.Testo)-1]
		}
	}
	c.Titolo = strings.TrimSpace(c.Titolo)
	return c, err
}

func leggiInizio(p string, n int) ([]byte, error) {
	f, err := os.Open(p)
	if err != nil {
		return nil, err
	}
	defer f.Close()
	return io.ReadAll(io.LimitReader(f, int64(n)))
}

// comeUTF8: il testo così com'è se è UTF-8, altrimenti letto come Latin-1.
func comeUTF8(b []byte) string {
	if utf8.Valid(b) {
		return string(b)
	}
	// un carattere troncato in fondo (MaxTesto) non rende il resto Latin-1
	for k := 1; k <= 3 && k < len(b); k++ {
		if utf8.Valid(b[:len(b)-k]) {
			return string(b[:len(b)-k])
		}
	}
	r := make([]rune, len(b))
	for i, c := range b {
		r[i] = rune(c)
	}
	return string(r)
}

// --------------------------------------------------------------- HTML

var (
	reBlocchi = regexp.MustCompile(`(?is)<(script|style|noscript|svg)[^>]*>.*?</(script|style|noscript|svg)>`)
	reTitolo  = regexp.MustCompile(`(?is)<title[^>]*>(.*?)</title>`)
	reIntest  = regexp.MustCompile(`(?is)<h[1-3][^>]*>(.*?)</h[1-3]>`)
	reA_capo  = regexp.MustCompile(`(?i)<(br|/p|/div|/li|/tr|/h[1-6]|/section|/article)[^>]*>`)
	reTag     = regexp.MustCompile(`(?s)<[^>]*>`)
	reCommen  = regexp.MustCompile(`(?s)<!--.*?-->`)
)

func dallHTML(t string) (titolo string, titoli []string, testo string) {
	t = reCommen.ReplaceAllString(t, " ")
	t = reBlocchi.ReplaceAllString(t, " ")
	if m := reTitolo.FindStringSubmatch(t); m != nil {
		titolo = html.UnescapeString(reTag.ReplaceAllString(m[1], ""))
	}
	for _, m := range reIntest.FindAllStringSubmatch(t, 50) {
		if h := strings.TrimSpace(html.UnescapeString(reTag.ReplaceAllString(m[1], ""))); h != "" {
			titoli = append(titoli, h)
		}
	}
	t = reA_capo.ReplaceAllString(t, "\n")
	t = reTag.ReplaceAllString(t, " ")
	return strings.TrimSpace(titolo), titoli, html.UnescapeString(t)
}

func dalMarkdown(t string) (titolo string, titoli []string) {
	for _, r := range strings.SplitN(t, "\n", 4000) {
		r = strings.TrimSpace(r)
		if strings.HasPrefix(r, "#") {
			h := strings.TrimSpace(strings.TrimLeft(r, "#"))
			if h == "" {
				continue
			}
			if titolo == "" && strings.HasPrefix(r, "# ") {
				titolo = h
			}
			titoli = append(titoli, h)
		}
	}
	return
}

var (
	reRtfGruppi = regexp.MustCompile(`\{\\\*[^{}]*\}`)
	reRtfCtrl   = regexp.MustCompile(`\\[a-zA-Z]+-?\d* ?`)
	reRtfHex    = regexp.MustCompile(`\\'[0-9a-fA-F]{2}`)
)

func dallRTF(t string) string {
	t = reRtfGruppi.ReplaceAllString(t, "")
	t = strings.ReplaceAll(t, `\par`, "\n")
	t = reRtfHex.ReplaceAllStringFunc(t, func(h string) string {
		var c byte
		for _, x := range h[2:] {
			c <<= 4
			switch {
			case x >= '0' && x <= '9':
				c |= byte(x - '0')
			case x >= 'a' && x <= 'f':
				c |= byte(x-'a') + 10
			case x >= 'A' && x <= 'F':
				c |= byte(x-'A') + 10
			}
		}
		return string(rune(c)) // cp1252 ≈ Latin-1 per le lettere accentate
	})
	t = reRtfCtrl.ReplaceAllString(t, "")
	return strings.NewReplacer("{", "", "}", "", `\`, "").Replace(t)
}

// --------------------------------------------------------------- PDF

func pdf(ctx context.Context, p string, c *Contenuto) error {
	if _, err := exec.LookPath("pdftotext"); err != nil {
		return nil // senza poppler: solo nome e tipo
	}
	ctx, stop := context.WithTimeout(ctx, 60*time.Second)
	defer stop()
	var out bytes.Buffer
	cmd := exec.CommandContext(ctx, "pdftotext", "-q", "-enc", "UTF-8", "-l", "300", p, "-")
	cmd.Stdout = &limitato{b: &out, n: MaxTesto}
	if err := cmd.Run(); err != nil && out.Len() == 0 {
		return err
	}
	c.Testo = comeUTF8(out.Bytes())
	// titolo e parole chiave dai metadati
	if info, err := exec.CommandContext(ctx, "pdfinfo", "-enc", "UTF-8", p).Output(); err == nil {
		for _, r := range strings.Split(string(info), "\n") {
			k, v, ok := strings.Cut(r, ":")
			v = strings.TrimSpace(v)
			if !ok || v == "" {
				continue
			}
			switch k {
			case "Title":
				c.Titolo = v
			case "Keywords":
				c.Chiavi = append(c.Chiavi, dividiChiavi(v)...)
			}
		}
	}
	return nil
}

// un Writer che tiene i primi n byte e scarta il resto (pdftotext non si blocca)
type limitato struct {
	b *bytes.Buffer
	n int
}

func (l *limitato) Write(p []byte) (int, error) {
	if r := l.n - l.b.Len(); r > 0 {
		l.b.Write(p[:min(len(p), r)])
	}
	return len(p), nil
}

func dividiChiavi(v string) []string {
	var out []string
	for _, k := range strings.FieldsFunc(v, func(r rune) bool { return r == ',' || r == ';' }) {
		if k = strings.TrimSpace(k); k != "" && utf8.RuneCountInString(k) <= 40 {
			out = append(out, strings.ToLower(k))
		}
	}
	return out
}

// --------------------------------------------------------------- XML in zip

// elementi dopo i quali si va a capo (paragrafi, righe, celle, diapositive)
var aCapo = map[string]bool{"p": true, "h": true, "br": true, "tab": true, "tr": true, "li": true, "list-item": true,
	"table-cell": true, "line-break": true, "si": true, "c": true, "sp": true, "title": true, "div": true}

// testoXML: il testo di un documento XML, con gli a capo dei paragrafi;
// intest raccoglie i titoli (text:h di ODF, w:pStyle Heading di docx).
func testoXML(r io.Reader, max int, intest *[]string) string {
	d := xml.NewDecoder(r)
	d.Strict = false
	d.Entity = xml.HTMLEntity
	var b strings.Builder
	inTitolo, titolo := 0, strings.Builder{}
	for b.Len() < max {
		tok, err := d.Token()
		if err != nil {
			break
		}
		switch e := tok.(type) {
		case xml.StartElement:
			if e.Name.Local == "h" || (e.Name.Local == "pStyle" && attr(e, "val") != "" && strings.HasPrefix(strings.ToLower(attr(e, "val")), "heading")) {
				inTitolo++
			}
		case xml.CharData:
			b.Write(e)
			if inTitolo > 0 {
				titolo.Write(e)
			}
		case xml.EndElement:
			if aCapo[e.Name.Local] {
				b.WriteByte('\n')
				if inTitolo > 0 && (e.Name.Local == "h" || e.Name.Local == "p") {
					if t := strings.TrimSpace(titolo.String()); t != "" && intest != nil {
						*intest = append(*intest, t)
					}
					titolo.Reset()
					inTitolo = 0
				}
			} else if e.Name.Local == "t" || e.Name.Local == "span" || e.Name.Local == "r" {
				// i pezzi di una riga non si separano
			}
		}
	}
	return b.String()
}

func attr(e xml.StartElement, nome string) string {
	for _, a := range e.Attr {
		if a.Name.Local == nome {
			return a.Value
		}
	}
	return ""
}

func apriZip(p string) (*zip.ReadCloser, error) { return zip.OpenReader(p) }

func leggiVoce(z *zip.ReadCloser, nome string) (io.ReadCloser, bool) {
	for _, f := range z.File {
		if f.Name == nome {
			r, err := f.Open()
			return r, err == nil
		}
	}
	return nil, false
}

// metadati Dublin Core (meta.xml di ODF, docProps/core.xml, OPF di EPUB)
func metadati(r io.Reader, c *Contenuto) {
	d := xml.NewDecoder(r)
	d.Strict = false
	cur := ""
	for {
		tok, err := d.Token()
		if err != nil {
			return
		}
		switch e := tok.(type) {
		case xml.StartElement:
			cur = e.Name.Local
		case xml.CharData:
			v := strings.TrimSpace(string(e))
			if v == "" {
				continue
			}
			switch cur {
			case "title":
				if c.Titolo == "" {
					c.Titolo = v
				}
			case "keyword", "keywords", "subject":
				c.Chiavi = append(c.Chiavi, dividiChiavi(v)...)
			}
		case xml.EndElement:
			cur = ""
		}
	}
}

func odf(p string, c *Contenuto) error {
	z, err := apriZip(p)
	if err != nil {
		return err
	}
	defer z.Close()
	if r, ok := leggiVoce(z, "content.xml"); ok {
		c.Testo = testoXML(r, MaxTesto, &c.Titoli)
		r.Close()
	}
	if r, ok := leggiVoce(z, "meta.xml"); ok {
		metadati(r, c)
		r.Close()
	}
	return nil
}

func ooxml(p string, c *Contenuto) error {
	z, err := apriZip(p)
	if err != nil {
		return err
	}
	defer z.Close()
	var parti []string
	for _, f := range z.File {
		n := f.Name
		if n == "word/document.xml" || n == "xl/sharedStrings.xml" ||
			(strings.HasPrefix(n, "ppt/slides/slide") && strings.HasSuffix(n, ".xml")) ||
			(strings.HasPrefix(n, "word/") && (strings.HasPrefix(path.Base(n), "header") || strings.HasPrefix(path.Base(n), "footnotes"))) {
			parti = append(parti, n)
		}
	}
	sort.Slice(parti, func(i, j int) bool { return numeroNaturale(parti[i], parti[j]) })
	var b strings.Builder
	for _, n := range parti {
		if b.Len() >= MaxTesto {
			break
		}
		if r, ok := leggiVoce(z, n); ok {
			b.WriteString(testoXML(r, MaxTesto-b.Len(), &c.Titoli))
			b.WriteByte('\n')
			r.Close()
		}
	}
	c.Testo = b.String()
	if r, ok := leggiVoce(z, "docProps/core.xml"); ok {
		metadati(r, c)
		r.Close()
	}
	return nil
}

func epub(p string, c *Contenuto) error {
	z, err := apriZip(p)
	if err != nil {
		return err
	}
	defer z.Close()
	var parti []string
	for _, f := range z.File {
		switch strings.ToLower(path.Ext(f.Name)) {
		case ".xhtml", ".html", ".htm":
			parti = append(parti, f.Name)
		case ".opf":
			if r, err := f.Open(); err == nil {
				metadati(r, c)
				r.Close()
			}
		}
	}
	sort.Slice(parti, func(i, j int) bool { return numeroNaturale(parti[i], parti[j]) })
	var b strings.Builder
	for _, n := range parti {
		if b.Len() >= MaxTesto {
			break
		}
		if r, ok := leggiVoce(z, n); ok {
			x, _ := io.ReadAll(io.LimitReader(r, int64(MaxTesto-b.Len())))
			r.Close()
			_, h, t := dallHTML(comeUTF8(x))
			c.Titoli = append(c.Titoli, h...)
			b.WriteString(t)
			b.WriteByte('\n')
		}
	}
	c.Testo = b.String()
	return nil
}

// slide2 prima di slide10
func numeroNaturale(a, b string) bool {
	na, nb := cifreFinali(a), cifreFinali(b)
	if pa, pb := strings.TrimRight(strings.TrimSuffix(a, path.Ext(a)), "0123456789"), strings.TrimRight(strings.TrimSuffix(b, path.Ext(b)), "0123456789"); pa == pb && na >= 0 && nb >= 0 {
		return na < nb
	}
	return a < b
}

func cifreFinali(s string) int {
	s = strings.TrimSuffix(s, path.Ext(s))
	i := len(s)
	for i > 0 && s[i-1] >= '0' && s[i-1] <= '9' {
		i--
	}
	if i == len(s) {
		return -1
	}
	n := 0
	for _, r := range s[i:] {
		n = n*10 + int(r-'0')
	}
	return n
}
