// apri.go — corewmctl, Guido Cauli <guido.cauli@gmail.com>
//
// core-open (corewmctl open): l'xdg-open di Core:WM. Apre un file o un URL
// con l'app predefinita (mimeapps.list), come xdg-open, ma passando dal
// controllo delle istanze: se quell'app tiene una sola istanza ed è già
// aperta su un'altra console, la shell chiede se chiuderla là o aprirla qui
// con un profilo separato. Un file senza app predefinita va a un'app che
// dichiara il suo tipo o, se non ce n'è, alla scelta dell'app di Core:File;
// un URL senza app all'xdg-open del sistema. Un file non va mai al browser
// come ripiego: Firefox ripassa al sistema i tipi che non sa mostrare, e il
// sistema a Firefox, con una scheda nuova a ogni giro.

package main

import (
	"encoding/json"
	"errors"
	"io"
	"net/url"
	"os"
	"os/exec"
	"path/filepath"
	"strings"

	"corewm/internal/comp"
	"corewm/internal/desktop"
	"corewm/internal/fm"
	"corewm/internal/i18n"
	"corewm/internal/mime"
)

// tipoDi: il tipo MIME di un file o di un URL (x-scheme-handler/… per gli URL).
func kindOf(arg string) (kind, target string) {
	// un file che esiste vince sull'aspetto da URL ("note:lunedì.txt")
	_, exists := os.Stat(arg)
	if u, err := url.Parse(arg); exists != nil && err == nil && u.Scheme != "" && len(u.Scheme) > 1 {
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
	t, _ := fm.Kind(filepath.Base(p), st.IsDir(), st.Mode()&0o111 != 0, st.Mode())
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
func systemXdgOpen() string {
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

func openWithSystem(arg string) error {
	x := systemXdgOpen()
	if x == "" {
		return i18n.Errorf("no default app for %s and xdg-open is missing", arg)
	}
	return detached(x, arg)
}

// chooseApp: nessuna app per il tipo, la sceglie l'utente in Core:File. Chi
// chiama xdg-open di solito non mostra gli errori: senza Core:File, notifica.
func chooseApp(p, kind string) error {
	if f, err := exec.LookPath("corewm-file"); err == nil && !jsonOut && (os.Getenv("WAYLAND_DISPLAY") != "" || os.Getenv("DISPLAY") != "") {
		return detached(f, "--open-with", p, kind)
	}
	err := i18n.Errorf("no application for %s (%s)", filepath.Base(p), kind)
	if n, e := exec.LookPath("notify-send"); e == nil && !jsonOut {
		_ = detached(n, "-a", "Core:WM", "-i", "dialog-error", i18n.Msg(err.Error()))
	}
	return err
}

// chiediAllaShell: il conflitto va alla shell di Core:WM, che mostra la
// finestra di scelta; falso se la shell non risponde.
func askShell(id string, file []string, c *conflictErr) bool {
	if os.Getenv("COREWM_SOCK") == "" {
		return false
	}
	b, _ := json.Marshal(map[string]any{"id": strings.TrimSuffix(id, ".desktop"), "file": file, "conflict": c.c})
	return exec.Command("qs", comp.ShellArgs("instance", "ask", string(b))...).Run() == nil
}

// apriCon gestisce core-open / corewmctl open FILE|URL [--takeover|--separate|--anyway].
func openWith(args []string) error {
	mode, arg := "", ""
	for _, a := range args {
		switch a {
		case "--takeover", "--separate", "--anyway":
			mode = a
		default:
			if arg == "" {
				arg = a
			}
		}
	}
	if arg == "" {
		return i18n.Errorf("open: file or URL missing")
	}
	kind, target := kindOf(arg)
	if kind == "" && !strings.Contains(arg, "://") && !strings.Contains(arg, ":") {
		if _, err := os.Stat(target); err != nil {
			return i18n.Errorf("%s: file not found", arg)
		}
	}
	id := ""
	switch {
	case strings.HasPrefix(kind, "x-scheme-handler/"):
		id = mime.Default(kind)
	case kind != "":
		if id = mime.ForFile(desktop.All(), kind); id == "" {
			return chooseApp(target, kind)
		}
	}
	if id == "" {
		return openWithSystem(arg)
	}
	err := launchMode(id, "", []string{target}, mode)
	var c *conflictErr
	if errors.As(err, &c) && mode == "" && !jsonOut && askShell(id, []string{target}, c) {
		return nil
	}
	return err
}
