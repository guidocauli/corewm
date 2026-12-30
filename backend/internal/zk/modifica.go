// Core:Zettel — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Scritture nel vault: salvare, creare, rinominare (aggiornando i
// collegamenti in tutte le note), eliminare (nel cestino .trash, come
// Obsidian), trasformare una menzione in collegamento. Ogni file si
// scrive in modo atomico (file temporaneo e rinomina).

package zk

import (
	"errors"
	"fmt"
	"net/url"
	"os"
	"path"
	"path/filepath"
	"sort"
	"strings"
	"time"
	"unicode"

	"corewm/internal/i18n"
)

// ErrConflitto: il file è cambiato su disco dopo che l'editor l'ha letto
var ErrConflitto = errors.New("conflict")

func (v *Vault) percorso(id string) string {
	return filepath.Join(v.Dir, filepath.FromSlash(id)+".md")
}

// dentro: il percorso resta nel vault (niente ../)
func (v *Vault) dentro(p string) bool {
	r, err := filepath.Rel(v.Dir, p)
	return err == nil && r != ".." && !strings.HasPrefix(r, ".."+string(filepath.Separator)) && !filepath.IsAbs(r)
}

// Leggi: testo e data di modifica (ns) di una nota
func (v *Vault) Leggi(id string) (string, int64, error) {
	p := v.percorso(id)
	if n := v.Nota(id); n != nil {
		p = n.Percorso
	}
	if !v.dentro(p) {
		return "", 0, i18n.Errorf("note outside the folder: %s", id)
	}
	b, err := os.ReadFile(p)
	if err != nil {
		if os.IsNotExist(err) {
			return "", 0, i18n.Errorf("note not found: %s", id)
		}
		return "", 0, err
	}
	info, err := os.Stat(p)
	if err != nil {
		return "", 0, err
	}
	return string(b), info.ModTime().UnixNano(), nil
}

// scriviAtomico: file temporaneo nella stessa cartella, poi rinomina
func scriviAtomico(p, testo string) error {
	if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
		return err
	}
	modo := os.FileMode(0o644)
	if info, err := os.Stat(p); err == nil {
		modo = info.Mode().Perm()
	}
	f, err := os.CreateTemp(filepath.Dir(p), ".zk-*.tmp")
	if err != nil {
		return err
	}
	tmp := f.Name()
	_, err = f.WriteString(testo)
	if err == nil {
		err = f.Sync()
	}
	if e := f.Close(); err == nil {
		err = e
	}
	if err == nil {
		err = os.Chmod(tmp, modo)
	}
	if err == nil {
		err = os.Rename(tmp, p)
	}
	if err != nil {
		os.Remove(tmp)
	}
	return err
}

// Salva: scrive il testo della nota. Se il file è cambiato dopo
// "atteso" (la data letta dall'editor) e non si forza: ErrConflitto.
func (v *Vault) Salva(id, testo string, atteso int64, forza bool) (int64, error) {
	p := v.percorso(id)
	if n := v.Nota(id); n != nil {
		p = n.Percorso
	}
	if !v.dentro(p) {
		return 0, i18n.Errorf("note outside the folder: %s", id)
	}
	if info, err := os.Stat(p); err == nil && !forza && atteso != 0 && info.ModTime().UnixNano() != atteso {
		return info.ModTime().UnixNano(), ErrConflitto
	}
	if err := scriviAtomico(p, testo); err != nil {
		return 0, err
	}
	v.aggiornaUna(id, p, testo)
	info, err := os.Stat(p)
	if err != nil {
		return 0, err
	}
	return info.ModTime().UnixNano(), nil
}

// nomeLibero: nome.md, o "nome 2.md", "nome 3.md"… se c'è già
func (v *Vault) nomeLibero(cartella, nome string) string {
	for i := 1; ; i++ {
		n := nome
		if i > 1 {
			n = fmt.Sprintf("%s %d", nome, i)
			if v.StileNomi == "slug" {
				n = fmt.Sprintf("%s-%d", nome, i)
			}
		}
		id := strings.TrimPrefix(path.Join(cartella, n), "/")
		if _, err := os.Stat(v.percorso(id)); os.IsNotExist(err) && v.Nota(id) == nil {
			return id
		}
	}
}

func (v *Vault) nomeDaTitolo(t string) string {
	if v.StileNomi == "slug" {
		return Slug(t)
	}
	return NomeFile(t)
}

// pulisciCartella: relativa al vault, con "/", senza .. e senza cartelle nascoste
func pulisciCartella(c string) (string, error) {
	c = strings.Trim(filepath.ToSlash(strings.TrimSpace(c)), "/")
	if c == "" || c == "." {
		return "", nil
	}
	c = path.Clean(c)
	for _, p := range strings.Split(c, "/") {
		if p == ".." || nascosto(p) {
			return "", i18n.Errorf("invalid folder: %s", c)
		}
	}
	return c, nil
}

// Crea: una nota nuova con il titolo ("# Titolo"); testo facoltativo dopo
// I tag vanno nel frontmatter.
func (v *Vault) Crea(titolo, cartella, testo string, tag ...string) (string, error) {
	tag, err := PulisciTag(tag)
	if err != nil {
		return "", err
	}
	titolo = strings.TrimSpace(titolo)
	if titolo == "" {
		titolo = i18n.Msg("Untitled")
	}
	// "cartella/Titolo" da un [[link]] con il percorso
	if i := strings.LastIndexByte(titolo, '/'); i >= 0 {
		cartella = path.Join(cartella, titolo[:i])
		titolo = strings.TrimSpace(titolo[i+1:])
	}
	c, err := pulisciCartella(cartella)
	if err != nil {
		return "", err
	}
	id := v.nomeLibero(c, v.nomeDaTitolo(titolo))
	corpo := frontmatterTag(tag) + "# " + titolo + "\n\n"
	if testo != "" {
		corpo += strings.TrimLeft(testo, "\n")
		if !strings.HasSuffix(corpo, "\n") {
			corpo += "\n"
		}
	}
	p := v.percorso(id)
	if !v.dentro(p) {
		return "", i18n.Errorf("note outside the folder: %s", id)
	}
	f, err := creaEsclusivo(p)
	if err != nil {
		return "", err
	}
	_, err = f.WriteString(corpo)
	if e := f.Close(); err == nil {
		err = e
	}
	if err != nil {
		os.Remove(p)
		return "", err
	}
	v.aggiornaUna(id, p, corpo)
	return id, nil
}

// PulisciTag: i tag come si scrivono nel frontmatter, senza # e senza doppi
// (maiuscole e minuscole sono lo stesso tag). Ogni voce può contenerne più
// d'uno, separati da virgole o spazi.
func PulisciTag(l []string) ([]string, error) {
	var out []string
	visti := map[string]bool{}
	for _, voce := range l {
		for _, t := range strings.FieldsFunc(voce, func(r rune) bool { return r == ',' || r == ';' || unicode.IsSpace(r) }) {
			var parti []string
			for _, x := range strings.Split(strings.TrimLeft(t, "#"), "/") {
				if x != "" {
					parti = append(parti, x)
				}
			}
			p := strings.Join(parti, "/")
			n := normaTag(p)
			if n == "" || strings.ContainsFunc(p, func(r rune) bool { return !carattereTag(r) }) {
				return nil, i18n.Errorf("invalid tag: %s", t)
			}
			if !visti[n] {
				visti[n] = true
				out = append(out, p)
			}
		}
	}
	return out, nil
}

func frontmatterTag(tag []string) string {
	if len(tag) == 0 {
		return ""
	}
	l := make([]string, len(tag))
	for i, t := range tag {
		l[i] = t
		// ciò che YAML leggerebbe come numero, data, vero o falso va tra virgolette
		switch strings.ToLower(t) {
		case "true", "false", "yes", "no", "on", "off", "y", "n", "null":
			l[i] = `"` + t + `"`
		default:
			if t[0] >= '0' && t[0] <= '9' || t[0] == '-' {
				l[i] = `"` + t + `"`
			}
		}
	}
	return "---\ntags: [" + strings.Join(l, ", ") + "]\n---\n"
}

func creaEsclusivo(p string) (*os.File, error) {
	if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
		return nil, err
	}
	return os.OpenFile(p, os.O_WRONLY|os.O_CREATE|os.O_EXCL, 0o644)
}

// modifica: sostituzione di [da, a) con testo
type modifica struct {
	da, a int
	testo string
}

func applica(s string, ms []modifica) string {
	sort.Slice(ms, func(i, j int) bool { return ms[i].da > ms[j].da })
	ultimo := len(s) + 1
	for _, m := range ms {
		if m.a > ultimo || m.da < 0 || m.a > len(s) || m.da > m.a { // sovrapposte: si salta
			continue
		}
		s = s[:m.da] + m.testo + s[m.a:]
		ultimo = m.da
	}
	return s
}

// hrefRelativo: il percorso di "a" (ID) visto dalla nota "da", per i link Markdown
func hrefRelativo(da, a string) string {
	r, err := filepath.Rel(filepath.FromSlash(path.Dir("/"+da)), filepath.FromSlash("/"+a+".md"))
	if err != nil {
		r = a + ".md"
	}
	parti := strings.Split(filepath.ToSlash(r), "/")
	for i, p := range parti {
		parti[i] = url.PathEscape(p)
	}
	return strings.Join(parti, "/")
}

// EsitoRinomina: la nota col nuovo ID e le note riscritte
type EsitoRinomina struct {
	ID           string   `json:"id"`
	Path         string   `json:"path"`
	Aggiornate   []string `json:"updated"`
	Collegamenti int      `json:"links"`
}

// Rinomina: nuovo titolo (e nome del file) ed eventualmente nuova
// cartella ("" = la stessa, "/" = la radice). I [[collegamenti]] e i link
// Markdown che portavano alla nota si riscrivono in tutte le note; quelli
// che usano un alias restano come sono (l'alias vale ancora).
func (v *Vault) Rinomina(id, titolo, cartella string) (*EsitoRinomina, error) {
	titolo = strings.TrimSpace(titolo)
	n := v.Nota(id)
	if n == nil {
		return nil, i18n.Errorf("note not found: %s", id)
	}
	if titolo == "" {
		return nil, i18n.Errorf("empty title")
	}
	dir := path.Dir(id)
	if dir == "." {
		dir = ""
	}
	if cartella != "" {
		c, err := pulisciCartella(cartella)
		if err != nil {
			return nil, err
		}
		dir = c
	}
	nuovoID := strings.TrimPrefix(path.Join(dir, v.nomeDaTitolo(titolo)), "/")
	nuovoP := v.percorso(nuovoID)
	if !v.dentro(nuovoP) {
		return nil, i18n.Errorf("note outside the folder: %s", nuovoID)
	}
	if nuovoID != id {
		// c'è già un file con quel nome (e non è lo stesso: solo maiuscole
		// diverse su un file system che non le distingue)
		if ni, err := os.Stat(nuovoP); err == nil {
			if vi, err := os.Stat(n.Percorso); err != nil || !os.SameFile(ni, vi) {
				return nil, i18n.Errorf("a note with this name already exists: %s", nuovoID)
			}
		}
	}

	// come scrivere il nuovo collegamento: il nome del file se nessun'altra
	// nota ha lo stesso nome, altrimenti il percorso
	v.mu.RLock()
	nuovoNome := path.Base(nuovoID)
	unico := true
	for _, x := range v.perNome[strings.ToLower(nuovoNome)] {
		if x != id {
			unico = false
		}
	}
	vecchioTitolo := strings.ToLower(n.Titolo)
	fonti := append([]string{}, v.entrata[id]...)
	v.mu.RUnlock()
	link := nuovoNome
	if !unico {
		link = nuovoID
	}
	fonti = append(fonti, id)

	type scrittura struct {
		id, p, testo string
		n            int
	}
	var scritture []scrittura
	totale := 0
	for _, f := range fonti {
		fn := v.Nota(f)
		if fn == nil {
			continue
		}
		b, err := os.ReadFile(fn.Percorso)
		if err != nil {
			return nil, err
		}
		testo := string(b)
		nn, _ := Analizza(f, testo)
		var ms []modifica
		quanti := 0
		// la fonte, se è la nota stessa, cambia ID: i link Markdown
		// relativi si calcolano dal nuovo posto
		daID := f
		if f == id {
			daID = nuovoID
		}
		v.mu.RLock()
		for _, c := range nn.Link {
			if v.risolvi(f, c) != id || c.Bersaglio == "" {
				continue
			}
			if c.Markdown {
				ms = append(ms, modifica{c.DaT, c.AT, hrefRelativo(daID, nuovoID)})
				quanti++
				continue
			}
			b := strings.ToLower(strings.TrimSuffix(c.Bersaglio, ".md"))
			nome := strings.ToLower(path.Base(id))
			switch {
			case b == strings.ToLower(id) || b == nome || strings.HasSuffix(strings.ToLower(id), "/"+b) || strings.Contains(b, "/"):
				ms = append(ms, modifica{c.DaT, c.AT, link})
			case b == vecchioTitolo:
				// collegamento per titolo (zettelnote): il nuovo titolo, se porta qui
				ms = append(ms, modifica{c.DaT, c.AT, titolo})
			default:
				continue // alias
			}
			quanti++
		}
		v.mu.RUnlock()
		if f == id {
			// il titolo dentro la nota: frontmatter "title" o primo "# Titolo"
			fm := LeggiFrontmatter(testo)
			if r, ok := fm.righe["title"]; ok && fm.Titolo != "" {
				riga := testo[r[0]:r[1]]
				k, _, _ := strings.Cut(riga, ":")
				ms = append(ms, modifica{r[0], r[1], k + ": " + yamlStringa(titolo)})
			} else if loc := reTitolo.FindSubmatchIndex(Maschera(testo, fm.Fine)); loc != nil {
				ms = append(ms, modifica{loc[2], loc[3], titolo})
			}
		}
		if len(ms) == 0 {
			continue
		}
		nuovo := applica(testo, ms)
		if nuovo == testo && f != id {
			continue
		}
		scritture = append(scritture, scrittura{f, fn.Percorso, nuovo, quanti})
		totale += quanti
	}

	// prima il file, poi i testi (anche quello della nota, nel nuovo posto)
	if nuovoP != n.Percorso {
		if err := os.MkdirAll(filepath.Dir(nuovoP), 0o755); err != nil {
			return nil, err
		}
		if err := os.Rename(n.Percorso, nuovoP); err != nil {
			return nil, err
		}
	}
	es := &EsitoRinomina{ID: nuovoID, Path: nuovoP, Aggiornate: []string{}, Collegamenti: totale}
	var primoErr error
	for _, s := range scritture {
		p := s.p
		sid := s.id
		if s.id == id {
			p, sid = nuovoP, nuovoID
		}
		if err := scriviAtomico(p, s.testo); err != nil && primoErr == nil {
			primoErr = err
			continue
		}
		if s.id != id {
			es.Aggiornate = append(es.Aggiornate, sid)
		}
	}
	if _, err := v.Aggiorna(); err != nil && primoErr == nil {
		primoErr = err
	}
	return es, primoErr
}

// yamlStringa: tra virgolette se serve
func yamlStringa(s string) string {
	if strings.ContainsAny(s, ":#'\"[]{},&*!|>%@`") || strings.TrimSpace(s) != s {
		return `"` + strings.ReplaceAll(strings.ReplaceAll(s, `\`, `\\`), `"`, `\"`) + `"`
	}
	return s
}

// Elimina: la nota va in .trash/ del vault (si può recuperare a mano, e
// Obsidian usa la stessa cartella). Restituisce dove è finita.
func (v *Vault) Elimina(id string) (string, error) {
	n := v.Nota(id)
	if n == nil {
		return "", i18n.Errorf("note not found: %s", id)
	}
	rel, err := filepath.Rel(v.Dir, n.Percorso)
	if err != nil {
		return "", err
	}
	dest := filepath.Join(v.Dir, ".trash", rel)
	if _, err := os.Stat(dest); err == nil {
		ext := filepath.Ext(dest)
		dest = strings.TrimSuffix(dest, ext) + " " + time.Now().Format("20060102-150405") + ext
	}
	if err := os.MkdirAll(filepath.Dir(dest), 0o755); err != nil {
		return "", err
	}
	if err := os.Rename(n.Percorso, dest); err != nil {
		return "", err
	}
	v.togliUna(id)
	return dest, nil
}

// Collega: trasforma la menzione (parola a offset nella nota "fonte") in
// un collegamento a "bersaglio": [[Nome]] o [[Nome|parola]]
func (v *Vault) Collega(fonte string, offset int, parola, bersaglio string) error {
	testo, mt, err := v.Leggi(fonte)
	if err != nil {
		return err
	}
	if v.Nota(bersaglio) == nil {
		return i18n.Errorf("note not found: %s", bersaglio)
	}
	if offset < 0 || offset+len(parola) > len(testo) || !strings.EqualFold(testo[offset:offset+len(parola)], parola) {
		return i18n.Errorf("the text has changed: reload the note")
	}
	orig := testo[offset : offset+len(parola)]
	link := v.NomeLink(bersaglio)
	var nuovo string
	if v.Risolvi(fonte, orig) == bersaglio {
		nuovo = "[[" + orig + "]]"
	} else {
		nuovo = "[[" + link + "|" + orig + "]]"
	}
	testo = testo[:offset] + nuovo + testo[offset+len(parola):]
	_, err = v.Salva(fonte, testo, mt, false)
	return err
}
