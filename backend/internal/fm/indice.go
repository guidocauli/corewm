// indice.go — Core:File — Guido Cauli <guido.cauli@gmail.com>
//
// Ricerca nell'indice dei documenti di Core:Index (corewm-index): il
// programma a parte tiene SQLite fuori da corewmctl; qui i risultati
// diventano voci come quelle della ricerca per nome, con estratto e tag.

package fm

import (
	"context"
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"strings"
	"time"

	"corewm/internal/i18n"
)

// IndexBin: il programma dell'indice (COREWM_INDEX, accanto a corewmctl o nel PATH).
func IndexBin() string {
	if p := os.Getenv("COREWM_INDEX"); p != "" {
		return p
	}
	if exe, err := os.Executable(); err == nil {
		if p := filepath.Join(filepath.Dir(exe), "corewm-index"); fileOK(p) {
			return p
		}
	}
	if p, err := exec.LookPath("corewm-index"); err == nil {
		return p
	}
	return ""
}

func fileOK(p string) bool { st, err := os.Stat(p); return err == nil && !st.IsDir() }

// IndexSearch cerca nell'indice sotto dir (se la richiesta non dice già in:).
func IndexSearch(text, dir string) ([]Entry, error) {
	bin := IndexBin()
	if bin == "" {
		return nil, i18n.Errorf("document index not installed (corewm-index)")
	}
	q := strings.TrimSpace(text)
	if !strings.Contains(q, "in:") && dir != "" && dir != "/" {
		q += " in:\"" + dir + "\""
	}
	ctx, stop := context.WithTimeout(context.Background(), 20*time.Second)
	defer stop()
	out, err := exec.CommandContext(ctx, bin, "--json", "search", q, "--limit", "500").Output()
	if err != nil {
		if e, ok := err.(*exec.ExitError); ok && len(e.Stderr) > 0 {
			return nil, i18n.Errorf("%s", strings.TrimPrefix(strings.TrimSpace(string(e.Stderr)), "corewm-index: "))
		}
		return nil, err
	}
	var res []struct {
		Path    string   `json:"path"`
		Snippet string   `json:"snippet"`
		Tags    []string `json:"tags"`
	}
	if err := json.Unmarshal(out, &res); err != nil {
		return nil, err
	}
	l := []Entry{}
	for _, x := range res {
		st, err := os.Lstat(x.Path)
		if err != nil {
			continue // sparito dopo l'ultima indicizzazione
		}
		v := Describe(Local{}, filepath.Dir(x.Path), st)
		v.Snippet, v.Tags = x.Snippet, x.Tags
		l = append(l, v)
	}
	return l, nil
}
