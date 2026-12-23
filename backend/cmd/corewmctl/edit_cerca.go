// corewmctl — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// La ricerca di Core:Edit (internal/espr) e l'elenco di una cartella su un
// host, per il selettore dei file:
//
//	corewmctl edit find < RICHIESTA        nel testo della richiesta
//	corewmctl edit search < RICHIESTA      nei file di una cartella
//	corewmctl edit diff < {"a", "b", …}    le differenze fra due testi
//	corewmctl edit list [--host HOST] [--hidden] [DIR]
//
// La richiesta è JSON su stdin (il testo e l'espressione non si vedono fra i
// processi): {"text", "pattern", "replace", "regex", "extended", "case",
// "word", "dotall", "from", "to", "limit", "lines", "with_groups"}; per i
// file anche {"root", "files": "*.go !*_test.go", "recursive", "hidden",
// "apply": [FILE…]} (apply sostituisce in quei file).
package main

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"io"
	"os"
	"path"
	"path/filepath"
	"strings"

	"corewm/internal/config"
	"corewm/internal/confronto"
	"corewm/internal/espr"
	"corewm/internal/fm"
	"corewm/internal/hosts"
	"corewm/internal/i18n"
	"corewm/internal/ssh"
	"corewm/internal/testo"
	"corewm/internal/trova"
)

const (
	trovatePerFile = 1000
	trovateInTutto = 10000
)

// richiesta letta da stdin; l'errore ha code "pattern" se è l'espressione
func leggiRichiesta(v any) error {
	return json.NewDecoder(io.LimitReader(os.Stdin, testo.Limite*8)).Decode(v)
}

func errRicerca(err error, code string) error {
	printJSON(map[string]string{"error": i18n.Msg(err.Error()), "code": code})
	os.Exit(1)
	return nil
}

func editFind() error {
	var r struct {
		espr.Richiesta
		Testo string `json:"text"`
	}
	if err := leggiRichiesta(&r); err != nil {
		return errRicerca(err, "other")
	}
	c, err := espr.Compila(r.Richiesta)
	if err != nil {
		return errRicerca(err, "pattern")
	}
	e, err := c.Cerca(r.Testo)
	if err != nil {
		return errRicerca(err, "slow")
	}
	return json.NewEncoder(os.Stdout).Encode(e)
}

func editDiff() error {
	var r struct {
		confronto.Opzioni
		A string `json:"a"`
		B string `json:"b"`
	}
	if err := leggiRichiesta(&r); err != nil {
		return errRicerca(err, "other")
	}
	return json.NewEncoder(os.Stdout).Encode(map[string]any{"blocks": confronto.Confronta(r.A, r.B, r.Opzioni)})
}

func editSearch() error {
	var r struct {
		espr.Richiesta
		Root        string   `json:"root"`
		File        string   `json:"files"`
		Sottoalbero bool     `json:"recursive"`
		Nascosti    bool     `json:"hidden"`
		Applica     []string `json:"apply"`
	}
	if err := leggiRichiesta(&r); err != nil {
		return errRicerca(err, "other")
	}
	r.Da, r.A, r.Righe, r.Gruppi = 0, 0, true, false
	r.Limite = trovatePerFile
	if len(r.Applica) > 0 {
		if r.Sostituto == nil {
			return errRicerca(errors.New("nothing to replace with"), "other")
		}
		r.Righe, r.Limite = false, 0
	}
	c, err := espr.Compila(r.Richiesta)
	if err != nil {
		return errRicerca(err, "pattern")
	}
	out := bufio.NewWriter(os.Stdout)
	defer out.Flush()
	enc := json.NewEncoder(out)
	enc.SetEscapeHTML(false)
	if len(r.Applica) > 0 {
		n, file := 0, 0
		for _, p := range r.Applica {
			k, err := sostituisciFile(c, p)
			if err != nil {
				msg := err.Error()
				if errors.Is(err, testo.ErrCambiato) || errors.Is(err, testo.ErrPermesso) || errors.Is(err, testo.ErrManca) ||
					errors.Is(err, testo.ErrNonTesto) || errors.Is(err, testo.ErrTroppo) || errors.Is(err, espr.ErrLento) {
					msg = i18n.Msg(msg)
				}
				enc.Encode(map[string]any{"path": p, "error": msg})
				continue
			}
			if k > 0 {
				n, file = n+k, file+1
			}
		}
		return enc.Encode(map[string]any{"done": true, "count": n, "files": file})
	}

	root := r.Root
	if root == "~" || strings.HasPrefix(root, "~/") {
		if h, err := os.UserHomeDir(); err == nil {
			root = h + root[1:]
		}
	}
	if !filepath.IsAbs(root) {
		return errRicerca(errors.New("the folder must be an absolute path"), "other")
	}
	if fi, err := os.Stat(root); err != nil || !fi.IsDir() {
		return errRicerca(errors.New("the folder does not exist"), "other")
	}
	q := strings.TrimSpace(r.File)
	if q == "" {
		q = "*"
	}
	// solo esclusioni: tutto il resto
	if !contieneModello(q) {
		q = "* " + q
	}
	m, err := trova.Compila(q, nil)
	if err != nil {
		return errRicerca(err, "other")
	}
	// ci si ferma quando le occorrenze sono troppe
	ctx, ferma := context.WithCancel(context.Background())
	defer ferma()
	n, file, letti, saltati, troncata := 0, 0, 0, 0, false
	_, tr, err := trova.Cerca(ctx, root, m, trova.Opzioni{Sottoalbero: r.Sottoalbero, Nascosti: r.Nascosti, SoloFile: true, Limite: 100000}, func(v trova.Voce) {
		if ctx.Err() != nil {
			return
		}
		// niente fifo, socket e dispositivi: leggerli bloccherebbe
		if fi, err := os.Stat(v.Path); err != nil || !fi.Mode().IsRegular() {
			return
		}
		f, err := testo.Leggi(v.Path)
		if err != nil {
			if !errors.Is(err, testo.ErrNonTesto) {
				saltati++
			}
			return
		}
		letti++
		e, err := c.Cerca(f.Testo)
		if err != nil {
			saltati++
			return
		}
		if len(e.Trovate) == 0 {
			return
		}
		n, file = n+len(e.Trovate), file+1
		enc.Encode(map[string]any{"path": v.Path, "rel": v.Rel, "matches": e.Trovate, "truncated": e.Troncata})
		out.Flush()
		if n >= trovateInTutto {
			troncata = true
			ferma()
		}
	})
	if err != nil && ctx.Err() == nil {
		return errRicerca(err, "other")
	}
	return enc.Encode(map[string]any{"done": true, "count": n, "files": file, "read": letti, "skipped": saltati, "truncated": troncata || tr})
}

func contieneModello(q string) bool {
	for _, x := range trova.Dividi(q) {
		if !strings.HasPrefix(x, "!") {
			return true
		}
	}
	return false
}

func sostituisciFile(c *espr.Compilata, p string) (int, error) {
	f, err := testo.Leggi(p)
	if err != nil {
		return 0, err
	}
	if !f.Esiste {
		return 0, testo.ErrManca
	}
	e, err := c.Cerca(f.Testo)
	if err != nil || len(e.Trovate) == 0 {
		return 0, err
	}
	nuovo := espr.Applica(f.Testo, e.Trovate)
	if nuovo == f.Testo {
		return 0, nil
	}
	dati, err := testo.Codifica(nuovo, f.Fine, f.Codifica)
	if err != nil {
		return 0, err
	}
	if _, err = testo.Scrivi(p, dati, f.Impronta); err != nil {
		return 0, err
	}
	return len(e.Trovate), nil
}

// editList: le voci di una cartella, su un host via sftp o qui
func editList(dir string, args []string) error {
	host, cart, nascosti := "", "", false
	for i := 0; i < len(args); i++ {
		switch args[i] {
		case "--host":
			if i+1 < len(args) {
				i++
				host = args[i]
			}
		case "--hidden":
			nascosti = true
		default:
			cart = args[i]
		}
	}
	var f fm.FS = fm.Local{}
	if host != "" {
		if strings.HasPrefix(host, "-") {
			return editErr(i18n.Errorf("invalid host: %s", host))
		}
		inv, err := hosts.Load(dir)
		if err != nil {
			return editErr(err)
		}
		g, _ := config.Load()
		r, err := fm.OpenRemote(host, ssh.Args(inv.Resolve(host), g.SSH))
		if err != nil {
			return editErr(err)
		}
		defer r.Close()
		f = r
	}
	if cart == "" {
		cart = "~"
	}
	cart = fm.Clean(f, cart)
	l, err := fm.List(f, cart, nascosti)
	if err != nil {
		return editErr(err)
	}
	type voce struct {
		Nome string `json:"name"`
		Path string `json:"path"`
		Dir  bool   `json:"dir"`
		Peso int64  `json:"size"`
		Ora  int64  `json:"mtime"` // millisecondi
	}
	out := make([]voce, 0, len(l))
	for _, x := range l {
		out = append(out, voce{x.Name, path.Join(cart, x.Name), x.Dir, x.Size, x.Changed * 1000})
	}
	return printJSON(map[string]any{"dir": cart, "home": fm.Clean(f, "~"), "entries": out})
}
