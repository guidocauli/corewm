// xdg.go — Guido Cauli <guido.cauli@gmail.com>
//
// Compatibilità di un'app con un tipo di file, come la intende xdg:
//   - il tipo è nel MimeType= del .desktop (anche con un jolly, image/*);
//   - il tipo è nelle [Added Associations] di un mimeapps.list;
//   - l'app apre un tipo padre (shared-mime-info: subclasses, text/* è
//     sempre anche text/plain);
//   - meno le [Removed Associations].
// Più le app custom di Core:WM: .desktop scritti in ~/.local/share/applications
// (corewm-custom-*.desktop) per un comando qualsiasi.

package mime

import (
	"bufio"
	"crypto/sha1"
	"encoding/hex"
	"encoding/xml"
	"fmt"
	"os"
	osexec "os/exec"
	"path"
	"path/filepath"
	"sort"
	"strings"

	"corewm/internal/desktop"
	"corewm/internal/i18n"
)

// Perché un'app è compatibile (campo App.Reason).
const (
	ReasonDeclared = "declared" // nel MimeType=
	ReasonAdded    = "added"    // [Added Associations]
	ReasonWildcard = "wildcard" // MimeType= con un jolly (Via: il jolly)
	ReasonParent   = "parent"   // apre un tipo padre (Via: il padre)
)

// CustomPrefix: prefisso dei .desktop delle app custom.
const CustomPrefix = "corewm-custom-"

func mimeDirs() []string {
	l := []string{filepath.Join(desktop.DataHome(), "mime")}
	for _, d := range desktop.DataDirs() {
		l = append(l, filepath.Join(d, "mime"))
	}
	return l
}

// coppie "tipo altro" di un file di shared-mime-info (aliases, subclasses)
func pairs(name string) map[string][]string {
	m := map[string][]string{}
	for _, d := range mimeDirs() {
		f, err := os.Open(filepath.Join(d, name))
		if err != nil {
			continue
		}
		sc := bufio.NewScanner(f)
		for sc.Scan() {
			a, b, ok := strings.Cut(strings.TrimSpace(sc.Text()), " ")
			if ok && a != "" && b != "" {
				m[a] = append(m[a], strings.TrimSpace(b))
			}
		}
		f.Close()
	}
	return m
}

// Canonical: il tipo vero di un alias (application/acrobat → application/pdf).
func Canonical(kind string) string {
	if l := pairs("aliases")[kind]; len(l) > 0 {
		return l[0]
	}
	return kind
}

// Parents: i tipi padre, dal più vicino; text/* ha sempre text/plain.
// application/octet-stream resta fuori: lo "apre" qualsiasi cosa.
func Parents(kind string) []string {
	sub := pairs("subclasses")
	seen := map[string]bool{kind: true}
	var out []string
	queue := []string{kind}
	for len(queue) > 0 {
		k := queue[0]
		queue = queue[1:]
		next := append([]string{}, sub[k]...)
		if strings.HasPrefix(k, "text/") && k != "text/plain" {
			next = append(next, "text/plain")
		}
		for _, p := range next {
			p = Canonical(p)
			if seen[p] || p == "application/octet-stream" {
				continue
			}
			seen[p] = true
			out = append(out, p)
			queue = append(queue, p)
		}
	}
	return out
}

// Comment: la descrizione del tipo nella lingua chiesta (o in inglese).
func Comment(kind, lang string) string {
	type comment struct {
		Lang string `xml:"http://www.w3.org/XML/1998/namespace lang,attr"`
		Text string `xml:",chardata"`
	}
	var doc struct {
		Comments []comment `xml:"comment"`
	}
	for _, d := range mimeDirs() {
		b, err := os.ReadFile(filepath.Join(d, kind+".xml"))
		if err != nil || xml.Unmarshal(b, &doc) != nil {
			continue
		}
		base, short := "", strings.SplitN(lang, "_", 2)[0]
		for _, c := range doc.Comments {
			switch c.Lang {
			case lang, short:
				if lang != "" {
					return strings.TrimSpace(c.Text)
				}
			case "":
				base = strings.TrimSpace(c.Text)
			}
		}
		return base
	}
	return ""
}

// associazioni di tutti i mimeapps.list: aggiunte (in ordine di precedenza)
// e tolte
func associations(kind string) (added []string, removed map[string]bool) {
	removed = map[string]bool{}
	for _, p := range readings() {
		added = append(added, section(p, "Added Associations")[kind]...)
		for _, id := range section(p, "Removed Associations")[kind] {
			removed[id] = true
		}
	}
	return added, removed
}

// IsCustom: un'app custom di Core:WM.
func IsCustom(v *desktop.Entry) bool {
	return v.Key("X-CoreWM-Custom") == "true" || strings.HasPrefix(v.ID, CustomPrefix)
}

func appOf(v *desktop.Entry) App {
	return App{ID: v.ID, Name: v.Name, Icon: v.Icon, Exec: v.Exec, Custom: IsCustom(v)}
}

// Compatible: le app che aprono il tipo secondo xdg, prima le dichiarate e
// aggiunte, poi i jolly, poi i tipi padre (dal più vicino).
func Compatible(allOf []*desktop.Entry, kind string) []App {
	kind = Canonical(kind)
	added, removed := associations(kind)
	byID := map[string]*desktop.Entry{}
	for _, v := range allOf {
		byID[v.ID] = v
	}
	seen := map[string]bool{}
	var out []App
	add := func(v *desktop.Entry, reason, via string) {
		if v == nil || seen[v.ID] || removed[v.ID] || !v.Installed() {
			return
		}
		seen[v.ID] = true
		a := appOf(v)
		a.Reason, a.Via = reason, via
		out = append(out, a)
	}
	declares := func(v *desktop.Entry, t string) bool {
		for _, m := range v.Mime {
			if m == t || Canonical(m) == t {
				return true
			}
		}
		return false
	}
	// 1. aggiunte (l'ordine dei file conta) e dichiarate
	for _, id := range added {
		add(byID[id], ReasonAdded, "")
	}
	var group []App
	for _, v := range allOf {
		if declares(v, kind) && !seen[v.ID] && !removed[v.ID] && v.Installed() {
			seen[v.ID] = true
			a := appOf(v)
			a.Reason = ReasonDeclared
			group = append(group, a)
		}
	}
	byName(group)
	out = append(out, group...)
	// 2. jolly (image/*)
	group = nil
	for _, v := range allOf {
		for _, m := range v.Mime {
			if ok, _ := path.Match(m, kind); ok && strings.Contains(m, "*") && !seen[v.ID] && !removed[v.ID] && v.Installed() {
				seen[v.ID] = true
				a := appOf(v)
				a.Reason, a.Via = ReasonWildcard, m
				group = append(group, a)
				break
			}
		}
	}
	byName(group)
	out = append(out, group...)
	// 3. tipi padre
	for _, p := range Parents(kind) {
		group = nil
		padd, prem := associations(p)
		for _, id := range padd {
			if v := byID[id]; v != nil && !seen[id] && !removed[id] && !prem[id] && v.Installed() {
				seen[id] = true
				a := appOf(v)
				a.Reason, a.Via = ReasonParent, p
				group = append(group, a)
			}
		}
		for _, v := range allOf {
			if declares(v, p) && !seen[v.ID] && !removed[v.ID] && !prem[v.ID] && v.Installed() {
				seen[v.ID] = true
				a := appOf(v)
				a.Reason, a.Via = ReasonParent, p
				group = append(group, a)
			}
		}
		byName(group)
		out = append(out, group...)
	}
	return out
}

// Others: le app installate e visibili nei menu che non sono tra le compatibili.
func Others(allOf []*desktop.Entry, compatible []App) []App {
	seen := map[string]bool{}
	for _, a := range compatible {
		seen[a.ID] = true
	}
	var out []App
	for _, v := range allOf {
		if seen[v.ID] || v.NoDisplay || !v.Visible() || !v.Installed() || v.Exec == "" {
			continue
		}
		out = append(out, appOf(v))
	}
	byName(out)
	return out
}

func byName(l []App) {
	sort.SliceStable(l, func(i, j int) bool { return strings.ToLower(l[i].Name) < strings.ToLower(l[j].Name) })
}

// ------------------------------------------------------------ scrittura

// editList cambia la lista di un tipo in una sezione di ~/.config/mimeapps.list,
// lasciando il resto com'è; una lista vuota toglie la riga.
func editList(section, kind string, fn func([]string) []string) error {
	return editListIn(File(), section, kind, fn)
}

func editListIn(p, section, kind string, fn func([]string) []string) error {
	b, err := os.ReadFile(p)
	if err != nil && !os.IsNotExist(err) {
		return err
	}
	var rows []string
	if len(b) > 0 {
		rows = strings.Split(strings.TrimRight(string(b), "\n"), "\n")
	}
	head := "[" + section + "]"
	start, end, at := -1, len(rows), -1
	for i, r := range rows {
		t := strings.TrimSpace(r)
		if strings.HasPrefix(t, "[") {
			if start >= 0 {
				end = i
				break
			}
			if t == head {
				start = i
			}
			continue
		}
		if start >= 0 {
			if k, _, ok := strings.Cut(t, "="); ok && strings.TrimSpace(k) == kind {
				at = i
			}
		}
	}
	var cur []string
	if at >= 0 {
		_, v, _ := strings.Cut(rows[at], "=")
		for _, x := range strings.Split(v, ";") {
			if x = strings.TrimSpace(x); x != "" {
				cur = append(cur, x)
			}
		}
	}
	next := fn(cur)
	row := ""
	if len(next) > 0 {
		row = kind + "=" + strings.Join(next, ";") + ";"
	}
	var out []string
	switch {
	case at >= 0 && row == "":
		out = append(append(out, rows[:at]...), rows[at+1:]...)
	case at >= 0:
		out = append(append(append(out, rows[:at]...), row), rows[at+1:]...)
	case row == "":
		return nil
	case start >= 0:
		// in fondo alla sezione, prima delle righe vuote che la chiudono
		e := end
		for e > start+1 && strings.TrimSpace(rows[e-1]) == "" {
			e--
		}
		out = append(append(append(out, rows[:e]...), row), rows[e:]...)
	default:
		out = rows
		if len(out) > 0 {
			out = append(out, "")
		}
		out = append(out, head, row)
	}
	if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
		return err
	}
	tmp := p + ".corewm"
	if err := os.WriteFile(tmp, []byte(strings.Join(out, "\n")+"\n"), 0o644); err != nil {
		return err
	}
	return os.Rename(tmp, p)
}

func withDesktop(id string) string {
	if !strings.HasSuffix(id, ".desktop") {
		return id + ".desktop"
	}
	return id
}

// Associate mette l'app in testa alle [Added Associations] del tipo e la
// toglie dalle [Removed Associations]: così la vede anche chi legge solo il
// MimeType dichiarato (xdg-mime, GIO).
func Associate(kind, id string) error {
	id = withDesktop(id)
	if err := editList("Removed Associations", kind, func(l []string) []string { return without(l, id) }); err != nil {
		return err
	}
	return editList("Added Associations", kind, func(l []string) []string { return append([]string{id}, without(l, id)...) })
}

// Dissociate toglie l'app dalle [Added Associations] del tipo.
func Dissociate(kind, id string) error {
	id = withDesktop(id)
	return editList("Added Associations", kind, func(l []string) []string { return without(l, id) })
}

func without(l []string, id string) []string {
	var out []string
	for _, x := range l {
		if x != id {
			out = append(out, x)
		}
	}
	return out
}

// Declares: l'app dichiara il tipo (anche con un jolly)?
func Declares(v *desktop.Entry, kind string) bool {
	for _, m := range v.Mime {
		if ok, _ := path.Match(m, kind); ok || Canonical(m) == kind {
			return true
		}
	}
	return false
}

// ------------------------------------------------------------ app custom

// codici di campo dell'Exec: un comando senza nessuno riceve il file in fondo
var fieldCodes = []string{"%f", "%F", "%u", "%U"}

// CustomExec: il comando con il file (%f in fondo se non c'è un codice).
func CustomExec(command string) (string, error) {
	command = strings.TrimSpace(command)
	argv, err := desktop.Split(command)
	if err != nil || len(argv) == 0 {
		return "", i18n.Errorf("invalid command")
	}
	prog := argv[0]
	if strings.Contains(prog, "/") {
		if st, err := os.Stat(prog); err != nil || st.IsDir() || st.Mode()&0o111 == 0 {
			return "", i18n.Errorf("%s: not an executable file", prog)
		}
	} else if _, err := lookPath(prog); err != nil {
		return "", i18n.Errorf("%s: command not found", prog)
	}
	for _, c := range fieldCodes {
		if strings.Contains(command, c) {
			return command, nil
		}
	}
	return command + " %f", nil
}

// NewCustom crea (o aggiorna, a parità di comando) un'app custom per il tipo
// e la associa; restituisce l'id del .desktop.
func NewCustom(kind, name, command string, terminal bool) (string, error) {
	exec, err := CustomExec(command)
	if err != nil {
		return "", err
	}
	name = strings.TrimSpace(name)
	if name == "" {
		argv, _ := desktop.Split(exec)
		name = filepath.Base(argv[0])
	}
	h := sha1.Sum([]byte(exec + fmt.Sprint(terminal)))
	id := CustomPrefix + hex.EncodeToString(h[:])[:10] + ".desktop"
	dir := filepath.Join(desktop.DataHome(), "applications")
	p := filepath.Join(dir, id)
	types := []string{kind}
	if old, err := desktop.Read(p, id); err == nil {
		for _, m := range old.Mime {
			if m != kind {
				types = append(types, m)
			}
		}
	}
	argv, _ := desktop.Split(exec)
	icon := iconFor(filepath.Base(argv[0]), terminal)
	var b strings.Builder
	b.WriteString("[Desktop Entry]\n# app custom di Core:WM (Core:File, Applicazione per tipo)\n")
	b.WriteString("Type=Application\n")
	b.WriteString("Name=" + oneLine(name) + "\n")
	b.WriteString("Exec=" + oneLine(exec) + "\n")
	b.WriteString("Icon=" + oneLine(icon) + "\n")
	fmt.Fprintf(&b, "Terminal=%v\n", terminal)
	b.WriteString("NoDisplay=true\n")
	b.WriteString("MimeType=" + strings.Join(types, ";") + ";\n")
	b.WriteString("X-CoreWM-Custom=true\n")
	if err := os.MkdirAll(dir, 0o755); err != nil {
		return "", err
	}
	if err := os.WriteFile(p+".corewm", []byte(b.String()), 0o644); err != nil {
		return "", err
	}
	if err := os.Rename(p+".corewm", p); err != nil {
		return "", err
	}
	return strings.TrimSuffix(id, ".desktop"), Associate(kind, id)
}

var lookPath = osexec.LookPath

// iconFor: l'icona con il nome del programma se il tema hicolor o pixmaps
// ce l'hanno, altrimenti una generica (terminale o eseguibile).
func iconFor(prog string, terminal bool) string {
	dirs := append([]string{desktop.DataHome()}, desktop.DataDirs()...)
	for _, d := range dirs {
		for _, pattern := range []string{"icons/hicolor/*/apps/" + prog + ".*", "pixmaps/" + prog + ".*"} {
			if l, _ := filepath.Glob(filepath.Join(d, pattern)); len(l) > 0 {
				return prog
			}
		}
	}
	if terminal {
		return "utilities-terminal"
	}
	return "application-x-executable"
}

func oneLine(s string) string { return strings.NewReplacer("\n", " ", "\r", " ").Replace(s) }

// RemoveCustom cancella un'app custom e le sue associazioni (aggiunte e
// predefinite) per tutti i tipi che dichiarava.
func RemoveCustom(id string) error {
	id = withDesktop(id)
	if !strings.HasPrefix(id, CustomPrefix) || strings.ContainsAny(id, "/\\") {
		return i18n.Errorf("%s: not a custom app", id)
	}
	p := filepath.Join(desktop.DataHome(), "applications", id)
	v, err := desktop.Read(p, id)
	if err != nil {
		return i18n.Errorf("%s: not a custom app", id)
	}
	for _, m := range v.Mime {
		if err := Dissociate(m, id); err != nil {
			return err
		}
		if l := section(File(), "Default Applications")[m]; len(l) > 0 && l[0] == id {
			if err := Set([]string{m}, ""); err != nil {
				return err
			}
		}
	}
	return os.Remove(p)
}
