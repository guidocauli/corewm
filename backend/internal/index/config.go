// config.go — Core:Index — Guido Cauli <guido.cauli@gmail.com>
//
// Impostazioni dell'indice (~/.config/corewm/index.toml): cartelle da
// indicizzare, nomi da saltare, dimensione massima per leggere il testo,
// file nascosti. Senza file: le cartelle Documenti e Scrivania dell'utente.

package index

import (
	"bufio"
	"os"
	"path/filepath"
	"sort"
	"strings"

	"github.com/BurntSushi/toml"

	"corewm/internal/config"
	"corewm/internal/desktop"
	"corewm/internal/i18n"
)

// Impostazioni dell'indice.
type Impostazioni struct {
	Cartelle []string `toml:"folders" json:"folders"`
	Escludi  []string `toml:"exclude" json:"exclude"`
	MaxMB    int      `toml:"max_size_mb" json:"max_size_mb"`
	Nascosti bool     `toml:"hidden" json:"hidden"`
}

// nomi di cartelle e file che non si visitano mai
var sempreEsclusi = []string{".git", ".hg", ".svn", "node_modules", "__pycache__", ".cache", ".Trash", "Trash",
	".venv", "venv", "site-packages", "target", ".tox", ".mypy_cache", ".gradle", ".idea", "lost+found"}

// FileImpostazioni: ~/.config/corewm/index.toml
func FileImpostazioni() string { return config.Path("index.toml") }

// FileIndice: il database (COREWM_INDEX_DB per le prove).
func FileIndice() string {
	if p := os.Getenv("COREWM_INDEX_DB"); p != "" {
		return p
	}
	return filepath.Join(desktop.DataHome(), "corewm", "index.db")
}

// cartelle XDG dell'utente (user-dirs.dirs): DOCUMENTS, DESKTOP…
func cartellaUtente(nome string) string {
	home, _ := os.UserHomeDir()
	f, err := os.Open(filepath.Join(desktop.ConfigHome(), "user-dirs.dirs"))
	if err != nil {
		return ""
	}
	defer f.Close()
	sc := bufio.NewScanner(f)
	for sc.Scan() {
		k, v, ok := strings.Cut(strings.TrimSpace(sc.Text()), "=")
		if !ok || k != "XDG_"+nome+"_DIR" {
			continue
		}
		v = strings.Trim(v, `"`)
		v = strings.Replace(v, "$HOME", home, 1)
		if v == home || v == home+"/" {
			return "" // DESKTOP=$HOME: tutta la home non si indicizza per caso
		}
		return v
	}
	return ""
}

// CartelleDefault: Documenti e Scrivania (XDG, o i nomi italiani e inglesi).
func CartelleDefault() []string {
	home, _ := os.UserHomeDir()
	var out []string
	visti := map[string]bool{}
	for _, nome := range []string{"DOCUMENTS", "DESKTOP"} {
		if d := cartellaUtente(nome); d != "" && esisteCartella(d) && !visti[d] {
			visti[d] = true
			out = append(out, d)
		}
	}
	if len(out) == 0 {
		for _, n := range []string{"Documenti", "Documents", "Scrivania", "Desktop"} {
			if d := filepath.Join(home, n); esisteCartella(d) && !visti[d] {
				visti[d] = true
				out = append(out, d)
			}
		}
	}
	return out
}

func esisteCartella(p string) bool { st, err := os.Stat(p); return err == nil && st.IsDir() }

// Espandi: ~ e percorsi relativi diventano assoluti e puliti.
func Espandi(p string) string {
	home, _ := os.UserHomeDir()
	if p == "~" {
		return home
	}
	if strings.HasPrefix(p, "~/") {
		p = filepath.Join(home, p[2:])
	}
	if a, err := filepath.Abs(p); err == nil {
		p = a
	}
	return filepath.Clean(p)
}

// Carica le impostazioni (con i default per quello che manca).
func Carica() Impostazioni {
	var s Impostazioni
	esiste := false
	if b, err := os.ReadFile(FileImpostazioni()); err == nil {
		esiste = true
		_, _ = toml.Decode(string(b), &s)
	}
	if !esiste {
		s.Cartelle = CartelleDefault()
	}
	for i, c := range s.Cartelle {
		s.Cartelle[i] = Espandi(c)
	}
	if s.MaxMB <= 0 {
		s.MaxMB = 50
	}
	if s.Escludi == nil {
		s.Escludi = []string{}
	}
	return s
}

// Salva le impostazioni (le cartelle restano con ~ quando stanno nella home).
func Salva(s Impostazioni) error {
	home, _ := os.UserHomeDir()
	c := s
	c.Cartelle = nil
	visti := map[string]bool{}
	for _, d := range s.Cartelle {
		d = Espandi(d)
		if visti[d] {
			continue
		}
		visti[d] = true
		if strings.HasPrefix(d, home+"/") {
			d = "~/" + strings.TrimPrefix(d, home+"/")
		}
		c.Cartelle = append(c.Cartelle, d)
	}
	sort.Strings(c.Cartelle)
	if c.Cartelle == nil {
		c.Cartelle = []string{}
	}
	if err := os.MkdirAll(filepath.Dir(FileImpostazioni()), 0o755); err != nil {
		return err
	}
	var b strings.Builder
	b.WriteString("# Core:Index — cartelle indicizzate (corewm-index folders, Core:File → Opzioni)\n")
	if err := toml.NewEncoder(&b).Encode(c); err != nil {
		return err
	}
	tmp := FileImpostazioni() + ".corewm"
	if err := os.WriteFile(tmp, []byte(b.String()), 0o644); err != nil {
		return err
	}
	return os.Rename(tmp, FileImpostazioni())
}

// AggiungiCartella / TogliCartella aggiornano index.toml.
func AggiungiCartella(d string) error {
	d = Espandi(d)
	if !esisteCartella(d) {
		return i18n.Errorf("%s: not a folder", d)
	}
	s := Carica()
	for _, c := range s.Cartelle {
		if c == d {
			return nil
		}
	}
	s.Cartelle = append(s.Cartelle, d)
	return Salva(s)
}

func TogliCartella(d string) error {
	d = Espandi(d)
	s := Carica()
	var l []string
	for _, c := range s.Cartelle {
		if c != d {
			l = append(l, c)
		}
	}
	if len(l) == len(s.Cartelle) {
		return i18n.Errorf("%s: not an indexed folder", d)
	}
	s.Cartelle = l
	return Salva(s)
}

// escluso: un nome da saltare (sempre, o scelto dall'utente; con * e ?).
func (s Impostazioni) escluso(nome string) bool {
	if !s.Nascosti && strings.HasPrefix(nome, ".") {
		return true
	}
	for _, e := range sempreEsclusi {
		if nome == e {
			return true
		}
	}
	for _, e := range s.Escludi {
		if ok, _ := filepath.Match(e, nome); ok || e == nome {
			return true
		}
	}
	return false
}

// Contiene: il percorso sta in una delle cartelle (e non in una parte esclusa)?
func (s Impostazioni) Contiene(p string) bool {
	for _, c := range s.Cartelle {
		if p == c || strings.HasPrefix(p, c+"/") {
			rel := strings.TrimPrefix(p, c)
			for _, parte := range strings.Split(strings.Trim(rel, "/"), "/") {
				if parte != "" && s.escluso(parte) {
					return false
				}
			}
			return true
		}
	}
	return false
}
