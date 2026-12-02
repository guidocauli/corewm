// apri.go — corewmctl, Guido Cauli <guido.cauli@gmail.com>
//
// core-open (corewmctl open): l'xdg-open di Core:WM. Apre un file o un URL
// con l'app predefinita (mimeapps.list), come xdg-open, ma passando dal
// controllo delle istanze: se quell'app tiene una sola istanza ed è già
// aperta su un'altra console, la shell chiede se chiuderla là o aprirla qui
// con un profilo separato. Senza un'app predefinita (o fuori da Core:WM) si
// passa all'xdg-open del sistema.

package main

import (
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"strings"

	"corewm/internal/comp"
	"corewm/internal/fm"
	"corewm/internal/mime"
)

// tipoDi: il tipo MIME di un file o di un URL (x-scheme-handler/… per gli URL).
func tipoDi(arg string) (tipo, bersaglio string) {
	// un file che esiste vince sull'aspetto da URL ("note:lunedì.txt")
	_, esiste := os.Stat(arg)
	if u, err := url.Parse(arg); esiste != nil && err == nil && u.Scheme != "" && len(u.Scheme) > 1 {
		if u.Scheme != "file" {
			return "x-scheme-handler/" + strings.ToLower(u.Scheme), arg
		}
		if p, err := url.PathUnescape(u.Path); err == nil {
			arg = p
		}
	}
	p, _ := filepath.Abs(arg)
	st, err := os.Stat(p)
	if err != nil {
		return "", p
	}
	t, _ := fm.Tipo(filepath.Base(p), st.IsDir(), st.Mode()&0o111 != 0, st.Mode())
	// estensione sconosciuta: si chiede a xdg-mime, che guarda il contenuto
	if t == "" || t == "application/octet-stream" {
		if out, err := exec.Command("xdg-mime", "query", "filetype", p).Output(); err == nil {
			if x := strings.TrimSpace(string(out)); x != "" {
				t = x
			}
		}
	}
	return t, p
}

// xdgOpenDiSistema: l'xdg-open vero, saltando quello di Core:WM (che
// richiamerebbe core-open all'infinito).
func xdgOpenDiSistema() string {
	for _, d := range filepath.SplitList(os.Getenv("PATH")) {
		p := filepath.Join(d, "xdg-open")
		st, err := os.Stat(p)
		if err != nil || st.IsDir() || st.Mode()&0o111 == 0 {
			continue
		}
		f, err := os.Open(p)
		if err != nil {
			continue
		}
		b := make([]byte, 512)
		n, _ := io.ReadFull(f, b)
		f.Close()
		if strings.Contains(string(b[:n]), "core-open") {
			continue
		}
		return p
	}
	return ""
}

func apriConSistema(arg string) error {
	x := xdgOpenDiSistema()
	if x == "" {
		return fmt.Errorf("nessuna app predefinita per %s e xdg-open non c'è", arg)
	}
	return staccato(x, arg)
}

// chiediAllaShell: il conflitto va alla shell di Core:WM, che mostra la
// finestra di scelta; falso se la shell non risponde.
func chiediAllaShell(id string, file []string, c *conflittoErr) bool {
	if os.Getenv("COREWM_SOCK") == "" {
		return false
	}
	b, _ := json.Marshal(map[string]any{"id": strings.TrimSuffix(id, ".desktop"), "file": file, "conflitto": c.c})
	return exec.Command("qs", comp.ArgomentiShell("instance", "ask", string(b))...).Run() == nil
}

// apriCon gestisce core-open / corewmctl open FILE|URL [--takeover|--separate|--anyway].
func apriCon(args []string) error {
	modo, arg := "", ""
	for _, a := range args {
		switch a {
		case "--takeover", "--separate", "--anyway":
			modo = a
		default:
			if arg == "" {
				arg = a
			}
		}
	}
	if arg == "" {
		return errors.New("open: manca il file o l'URL")
	}
	tipo, bersaglio := tipoDi(arg)
	if tipo == "" && !strings.Contains(arg, "://") && !strings.Contains(arg, ":") {
		if _, err := os.Stat(bersaglio); err != nil {
			return fmt.Errorf("%s: file non trovato", arg)
		}
	}
	id := ""
	if tipo != "" {
		id = mime.Predefinita(tipo)
	}
	if id == "" {
		return apriConSistema(arg)
	}
	err := lanciaModo(id, "", []string{bersaglio}, modo)
	var c *conflittoErr
	if errors.As(err, &c) && modo == "" && !jsonOut && chiediAllaShell(id, []string{bersaglio}, c) {
		return nil
	}
	return err
}
