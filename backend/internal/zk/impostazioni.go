// Core:Zettel — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Impostazioni in ~/.config/corewm/zettel.toml: la cartella delle note,
// lo stile dei nomi dei file, le cartelle aperte di recente.
// La cartella, in ordine: --dir, COREWM_ZK_DIR, zettel.toml, quella di
// zettelnote (ZETTEL_NOTES_DIR o ~/.config/zettel/config.yaml), poi
// Documenti/Zettelkasten.

package zk

import (
	"bufio"
	"os"
	"os/exec"
	"path/filepath"
	"strings"

	"github.com/BurntSushi/toml"

	"corewm/internal/config"
)

// Impostazioni di Core:Zettel
type Impostazioni struct {
	Dir     string   `toml:"dir" json:"dir"`
	Nomi    string   `toml:"filenames" json:"filenames"` // "title" o "slug"
	Recenti []string `toml:"recent" json:"recent"`
}

func FileImpostazioni() string { return config.Path("zettel.toml") }

func LeggiImpostazioni() Impostazioni {
	var s Impostazioni
	toml.DecodeFile(FileImpostazioni(), &s)
	if s.Nomi != "slug" {
		s.Nomi = "title"
	}
	if s.Recenti == nil {
		s.Recenti = []string{}
	}
	return s
}

func ScriviImpostazioni(s Impostazioni) error {
	p := FileImpostazioni()
	if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
		return err
	}
	var b strings.Builder
	b.WriteString("# Core:Zettel — impostazioni (scritte dall'app)\n")
	if err := toml.NewEncoder(&b).Encode(s); err != nil {
		return err
	}
	return scriviAtomico(p, b.String())
}

// Espandi: ~ e ~/…
func Espandi(d string) string {
	d = strings.TrimSpace(d)
	h, _ := os.UserHomeDir()
	if d == "~" {
		return h
	}
	if strings.HasPrefix(d, "~/") {
		return filepath.Join(h, d[2:])
	}
	return d
}

// CartellaZettelnote: quella configurata per zettelnote, se c'è
func CartellaZettelnote() string {
	if d := os.Getenv("ZETTEL_NOTES_DIR"); d != "" {
		return Espandi(d)
	}
	h, err := os.UserHomeDir()
	if err != nil {
		return ""
	}
	f, err := os.Open(filepath.Join(h, ".config", "zettel", "config.yaml"))
	if err != nil {
		return ""
	}
	defer f.Close()
	sc := bufio.NewScanner(f)
	for sc.Scan() {
		r := strings.TrimSpace(sc.Text())
		if v, ok := strings.CutPrefix(r, "notes_dir:"); ok {
			return Espandi(pulisciYAML(v))
		}
	}
	return ""
}

// CartellaDefault: Documenti/Zettelkasten (xdg-user-dir), o ~/Zettelkasten
func CartellaDefault() string {
	h, _ := os.UserHomeDir()
	if o, err := exec.Command("xdg-user-dir", "DOCUMENTS").Output(); err == nil {
		if d := strings.TrimSpace(string(o)); d != "" && d != h {
			return filepath.Join(d, "Zettelkasten")
		}
	}
	return filepath.Join(h, "Zettelkasten")
}

// Cartella: quella da usare (scelta: da --dir, può essere vuota)
func Cartella(scelta string) string {
	if scelta != "" {
		return Espandi(scelta)
	}
	if d := os.Getenv("COREWM_ZK_DIR"); d != "" {
		return Espandi(d)
	}
	if d := LeggiImpostazioni().Dir; d != "" {
		return Espandi(d)
	}
	if d := CartellaZettelnote(); d != "" {
		return d
	}
	return CartellaDefault()
}

// Ricorda: la cartella diventa quella di default e va in cima alle recenti
func Ricorda(dir string) error {
	s := LeggiImpostazioni()
	s.Dir = dir
	r := []string{dir}
	for _, x := range s.Recenti {
		if x != dir && len(r) < 10 {
			r = append(r, x)
		}
	}
	s.Recenti = r
	return ScriviImpostazioni(s)
}
