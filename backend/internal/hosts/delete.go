// Core:WM — Guido Cauli <guido.cauli@gmail.com>
// Licenza GPL-3.0
//
// Eliminazione di un host da hosts.toml (il file scritto a mano): si toglie
// il suo testo lasciando intatto il resto, commenti compresi. La voce può
// essere una tabella ([host.NOME], con le sue sottotabelle), una tabella in
// linea o chiavi puntate nella tabella [host]. I commenti attaccati sopra la
// tabella dell'host vanno via con lei; quelli sopra la tabella seguente
// restano. Prima di scrivere si tiene una copia (hosts.toml.bak) e si
// controlla che il file risultante si legga e non abbia più l'host.

package hosts

import (
	"bytes"
	"errors"
	"os"
	"path/filepath"
	"regexp"
	"strings"

	"github.com/BurntSushi/toml"

	"corewm/internal/i18n"
)

// la chiave dell'host com'è scritta nel file (maiuscole comprese)
func mainKey(m map[string]*Fields, name string) string {
	if _, ok := m[name]; ok {
		return name
	}
	for k := range m {
		if strings.EqualFold(k, name) {
			return k
		}
	}
	return ""
}

var (
	reHeader  = regexp.MustCompile(`^\s*\[`)
	reComment = regexp.MustCompile(`^\s*(#.*)?$`)
)

// keyPattern: la chiave dell'host nuda o tra virgolette (doppie o singole)
func keyPattern(k string) string {
	q := regexp.QuoteMeta(k)
	return `(?:` + q + `|"` + q + `"|'` + q + `')`
}

// removeHostText toglie l'host dal testo di hosts.toml.
func removeHostText(text, key string) (string, bool) {
	lines := strings.Split(text, "\n")
	kp := keyPattern(key)
	// [host.NOME] e [host.NOME.altro]
	tab := regexp.MustCompile(`(?i)^\s*\[\s*host\s*\.\s*` + kp + `\s*(\.[^\]]*)?\]\s*(#.*)?$`)
	// dentro [host]: NOME = { … } o NOME.chiave = …
	hostTab := regexp.MustCompile(`^\s*\[\s*host\s*\]\s*(#.*)?$`)
	inline := regexp.MustCompile(`^\s*` + kp + `\s*(\.|=)`)
	drop := make([]bool, len(lines))
	found := false
	inHost := false
	for i := 0; i < len(lines); i++ {
		l := lines[i]
		if reHeader.MatchString(l) {
			inHost = hostTab.MatchString(l)
			if !tab.MatchString(l) {
				continue
			}
			found = true
			// fino alla tabella seguente, lasciandole i commenti che ha sopra
			end := len(lines)
			for j := i + 1; j < len(lines); j++ {
				if reHeader.MatchString(lines[j]) {
					end = j
					break
				}
			}
			last := end - 1
			for last > i && reComment.MatchString(lines[last]) {
				last--
			}
			for j := i; j <= last; j++ {
				drop[j] = true
			}
			// una riga vuota dopo, perché non se ne accumulino
			if last+1 < end && strings.TrimSpace(lines[last+1]) == "" {
				drop[last+1] = true
			}
			// i commenti attaccati sopra (senza righe vuote in mezzo)
			for j := i - 1; j >= 0 && strings.HasPrefix(strings.TrimSpace(lines[j]), "#") && !drop[j]; j-- {
				drop[j] = true
			}
			i = last
			continue
		}
		if inHost && inline.MatchString(l) {
			drop[i] = true
			found = true
		}
	}
	if !found {
		return text, false
	}
	out := make([]string, 0, len(lines))
	for i, l := range lines {
		if !drop[i] {
			out = append(out, l)
		}
	}
	return strings.Join(out, "\n"), true
}

// DeleteEverywhere toglie l'host da hosts.local.toml e da hosts.toml.
func (inv *Inventory) DeleteEverywhere(name string) error {
	if k := mainKey(inv.Main.Host, name); k != "" {
		path := filepath.Join(inv.dir, "hosts.toml")
		b, err := os.ReadFile(path)
		if err != nil {
			return err
		}
		text, ok := removeHostText(string(b), k)
		if !ok {
			return i18n.Errorf("%s: cannot find host %s in the text of the file: remove it by hand", path, k)
		}
		// il risultato si deve leggere e non avere più l'host
		var f File
		if _, err := toml.NewDecoder(bytes.NewReader([]byte(text))).Decode(&f); err != nil {
			return i18n.Errorf("%s: removing %s would break the file (%v): remove it by hand", path, k, err)
		}
		if mainKey(f.Host, k) != "" {
			return i18n.Errorf("%s: cannot find host %s in the text of the file: remove it by hand", path, k)
		}
		st, err := os.Stat(path)
		if err != nil {
			return err
		}
		if err := os.WriteFile(path+".bak", b, st.Mode().Perm()); err != nil {
			return err
		}
		tmp, err := os.CreateTemp(inv.dir, ".hosts.*.toml")
		if err != nil {
			return err
		}
		defer os.Remove(tmp.Name())
		if _, err := tmp.WriteString(text); err != nil {
			tmp.Close()
			return err
		}
		if err := tmp.Close(); err != nil {
			return err
		}
		os.Chmod(tmp.Name(), st.Mode().Perm())
		if err := os.Rename(tmp.Name(), path); err != nil {
			return err
		}
		delete(inv.Main.Host, k)
	}
	if err := inv.Delete(name, true); err != nil && !errors.Is(err, ErrMain) {
		return err
	}
	return nil
}
