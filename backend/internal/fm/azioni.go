// Core:File — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Azioni personalizzate: voci del menu dei file per certi tipi (nome o tipo
// MIME), con un comando. Alcune vengono già con Core:File, secondo la
// distribuzione (installare un pacchetto .pkg.tar.zst su Arch, .deb su
// Debian e Ubuntu, .rpm su Fedora e RHEL, un .flatpakref, rendere eseguibile
// un AppImage); le altre si scrivono in ~/.config/corewm/file-actions.toml:
//
//   [[action]]
//   id = "pacman-install"             # stesso id di una di serie: la sostituisce
//   name = "Install or update"        # nome nel menu
//   name_it = "Installa o aggiorna"   # nome per lingua (name_LINGUA)
//   patterns = ["*.pkg.tar.zst"]      # nomi dei file (glob, senza maiuscole)
//   mime = ["application/x-rpm"]      # oppure tipi MIME (anche "image/*")
//   command = "pacman -U --noconfirm {files}"
//   root = true                       # con sudo: la password si chiede in una finestra
//   output = true                     # mostra l'uscita del comando in una finestra
//   multiple = true                   # anche con più file scelti
//   folders = false                   # anche (o solo) per le cartelle
//   confirm = true                    # chiede conferma prima
//   requires = "pacman"               # compare solo se il programma c'è
//   disabled = true                   # nasconde (anche una di serie)
//
// Nel comando: {file} il primo file, {files} tutti, {dir} la cartella,
// {name} il nome del primo file; tutti già quotati per la shell.

package fm

import (
	"bufio"
	"bytes"
	"context"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"path"
	"path/filepath"
	"sort"
	"strings"
	"sync"
	"syscall"
	"time"

	"github.com/BurntSushi/toml"

	"corewm/internal/desktop"
	"corewm/internal/i18n"
)

// Azione: una voce personalizzata del menu dei file
type Azione struct {
	ID       string            `toml:"id" json:"id"`
	Nome     string            `toml:"name" json:"name"`
	Nomi     map[string]string `toml:"-" json:"-"`
	Modelli  []string          `toml:"patterns" json:"patterns"`
	Mime     []string          `toml:"mime" json:"mime"`
	Comando  string            `toml:"command" json:"command"`
	Root     bool              `toml:"root" json:"root"`
	Uscita   bool              `toml:"output" json:"output"`
	Multipli bool              `toml:"multiple" json:"multiple"`
	Cartelle bool              `toml:"folders" json:"folders"`
	Conferma bool              `toml:"confirm" json:"confirm"`
	Richiede string            `toml:"requires" json:"requires"`
	Spenta   bool              `toml:"disabled" json:"disabled"`
	// Distribuzioni: solo per le azioni di serie (ID e ID_LIKE di os-release)
	Distro []string `toml:"-" json:"-"`
	// DiSerie: viene con Core:File (Modificata: cambiata dal file dell'utente)
	DiSerie    bool `toml:"-" json:"builtin"`
	Modificata bool `toml:"-" json:"customized"`
	Presente   bool `toml:"-" json:"available"`
}

// le azioni di serie
func azioniDiSerie() []Azione {
	return []Azione{
		{ID: "pacman-install", Nome: "Install or update the package", Nomi: map[string]string{"it": "Installa o aggiorna il pacchetto"},
			Modelli: []string{"*.pkg.tar.zst", "*.pkg.tar.xz", "*.pkg.tar.gz"}, Comando: "pacman -U --noconfirm {files}",
			Root: true, Uscita: true, Multipli: true, Conferma: true, Richiede: "pacman", Distro: []string{"arch"}},
		{ID: "apt-install", Nome: "Install or update the package", Nomi: map[string]string{"it": "Installa o aggiorna il pacchetto"},
			Modelli: []string{"*.deb"}, Comando: "DEBIAN_FRONTEND=noninteractive apt-get install -y {files}",
			Root: true, Uscita: true, Multipli: true, Conferma: true, Richiede: "apt-get", Distro: []string{"debian"}},
		{ID: "dnf-install", Nome: "Install or update the package", Nomi: map[string]string{"it": "Installa o aggiorna il pacchetto"},
			Modelli: []string{"*.rpm"}, Comando: "dnf install -y {files}",
			Root: true, Uscita: true, Multipli: true, Conferma: true, Richiede: "dnf", Distro: []string{"fedora", "rhel"}},
		{ID: "zypper-install", Nome: "Install or update the package", Nomi: map[string]string{"it": "Installa o aggiorna il pacchetto"},
			Modelli: []string{"*.rpm"}, Comando: "zypper --non-interactive install {files}",
			Root: true, Uscita: true, Multipli: true, Conferma: true, Richiede: "zypper", Distro: []string{"suse"}},
		{ID: "flatpak-install", Nome: "Install with Flatpak", Nomi: map[string]string{"it": "Installa con Flatpak"},
			Modelli: []string{"*.flatpakref", "*.flatpak"}, Comando: "flatpak install --user -y {file}",
			Uscita: true, Conferma: true, Richiede: "flatpak"},
		{ID: "appimage-exec", Nome: "Make executable", Nomi: map[string]string{"it": "Rendi eseguibile"},
			Modelli: []string{"*.appimage"}, Comando: "chmod +x {files}", Multipli: true},
	}
}

// FileAzioni: ~/.config/corewm/file-actions.toml (COREWM_FILE_ACTIONS per le prove)
func FileAzioni() string {
	if p := os.Getenv("COREWM_FILE_ACTIONS"); p != "" {
		return p
	}
	return filepath.Join(desktop.ConfigHome(), "corewm", "file-actions.toml")
}

// distribuzione: ID e ID_LIKE di /etc/os-release
var leggiOsRelease = func() []string {
	b, err := os.ReadFile("/etc/os-release")
	if err != nil {
		b, _ = os.ReadFile("/usr/lib/os-release")
	}
	var out []string
	for _, r := range strings.Split(string(b), "\n") {
		k, v, ok := strings.Cut(r, "=")
		if ok && (k == "ID" || k == "ID_LIKE") {
			out = append(out, strings.Fields(strings.Trim(v, `"'`))...)
		}
	}
	return out
}

var cercaProgramma = exec.LookPath

// fileAzioni: il contenuto del file dell'utente
type fileAzioni struct {
	Azioni []map[string]any `toml:"action"`
}

func leggiFileAzioni() ([]map[string]any, error) {
	var f fileAzioni
	if _, err := toml.DecodeFile(FileAzioni(), &f); err != nil && !errors.Is(err, os.ErrNotExist) {
		return nil, err
	}
	return f.Azioni, nil
}

func daMappa(m map[string]any) Azione {
	var a Azione
	s := func(k string) string { v, _ := m[k].(string); return v }
	bo := func(k string) bool { v, _ := m[k].(bool); return v }
	l := func(k string) []string {
		var out []string
		if v, ok := m[k].([]any); ok {
			for _, x := range v {
				if t, ok := x.(string); ok && strings.TrimSpace(t) != "" {
					out = append(out, strings.TrimSpace(t))
				}
			}
		}
		return out
	}
	a.ID, a.Nome, a.Comando, a.Richiede = s("id"), s("name"), s("command"), s("requires")
	a.Modelli, a.Mime = l("patterns"), l("mime")
	a.Root, a.Uscita, a.Multipli, a.Cartelle, a.Conferma, a.Spenta = bo("root"), bo("output"), bo("multiple"), bo("folders"), bo("confirm"), bo("disabled")
	a.Nomi = map[string]string{}
	for k, v := range m {
		if t, ok := v.(string); ok && strings.HasPrefix(k, "name_") && t != "" {
			a.Nomi[strings.TrimPrefix(k, "name_")] = t
		}
	}
	return a
}

// Azioni: quelle di serie per questa distribuzione, unite a quelle
// dell'utente (con lo stesso id le sostituiscono). tutte: anche le spente
// e quelle il cui programma manca (per le impostazioni).
func Azioni(lingua string, tutte bool) ([]Azione, error) {
	distro := leggiOsRelease()
	var out []Azione
	per := map[string]int{}
	for _, a := range azioniDiSerie() {
		if len(a.Distro) > 0 {
			ok := false
			for _, d := range a.Distro {
				for _, x := range distro {
					ok = ok || d == x
				}
			}
			if !ok {
				continue
			}
		}
		a.DiSerie = true
		per[a.ID] = len(out)
		out = append(out, a)
	}
	utente, err := leggiFileAzioni()
	for i, m := range utente {
		a := daMappa(m)
		if a.ID == "" {
			a.ID = fmt.Sprintf("action-%d", i+1)
		}
		if j, ok := per[a.ID]; ok {
			// una di serie cambiata: i campi non scritti restano quelli di serie
			b := out[j]
			if _, ok := m["disabled"]; ok {
				b.Spenta = a.Spenta
			}
			if a.Nome != "" {
				b.Nome, b.Nomi = a.Nome, a.Nomi
			}
			if len(a.Modelli) > 0 || len(a.Mime) > 0 {
				b.Modelli, b.Mime = a.Modelli, a.Mime
			}
			if a.Comando != "" {
				b.Comando = a.Comando
			}
			for k, c := range map[string]*bool{"root": &b.Root, "output": &b.Uscita, "multiple": &b.Multipli, "folders": &b.Cartelle, "confirm": &b.Conferma} {
				if v, ok := m[k].(bool); ok {
					*c = v
				}
			}
			if _, ok := m["requires"]; ok {
				b.Richiede = a.Richiede
			}
			b.Modificata = true
			out[j] = b
			continue
		}
		if a.Comando == "" || (len(a.Modelli) == 0 && len(a.Mime) == 0) {
			continue
		}
		per[a.ID] = len(out)
		out = append(out, a)
	}
	res := []Azione{}
	for _, a := range out {
		prog := a.Richiede
		if prog == "" {
			prog = primoProgramma(a.Comando)
		}
		_, e := cercaProgramma(prog)
		a.Presente = prog == "" || e == nil
		if t, ok := a.Nomi[lingua]; ok {
			a.Nome = t
		}
		if a.Nome == "" {
			a.Nome = a.ID
		}
		if !tutte && (a.Spenta || !a.Presente) {
			continue
		}
		res = append(res, a)
	}
	return res, err
}

// parole della shell e comandi interni: non sono programmi da cercare
var paroleShell = map[string]bool{"for": true, "if": true, "while": true, "until": true, "case": true, "{": true, "(": true,
	"[": true, "[[": true, "!": true, "echo": true, "test": true, "cd": true, "exec": true, "export": true, "set": true,
	"true": true, "false": true, "printf": true, "read": true, ":": true, ".": true, "eval": true, "exit": true}

// primoProgramma: il primo comando di "VAR=x prog …" ("" se è della shell)
func primoProgramma(c string) string {
	for _, p := range strings.Fields(c) {
		if strings.Contains(p, "=") && !strings.HasPrefix(p, "=") {
			continue
		}
		p = strings.TrimRight(p, ";&|")
		if paroleShell[p] || strings.ContainsAny(p, "{}()$`") {
			return ""
		}
		return p
	}
	return ""
}

// Vale: l'azione vale per questi file (nome e tipo MIME)
func (a Azione) Vale(nomi, mime []string, cartelle []bool) bool {
	if len(nomi) == 0 || (len(nomi) > 1 && !a.Multipli) {
		return false
	}
	for i, n := range nomi {
		if cartelle[i] && !a.Cartelle {
			return false
		}
		ok := false
		low := strings.ToLower(n)
		for _, m := range a.Modelli {
			if v, _ := path.Match(strings.ToLower(m), low); v {
				ok = true
			}
		}
		for _, m := range a.Mime {
			if i < len(mime) && (m == mime[i] || (strings.HasSuffix(m, "/*") && strings.HasPrefix(mime[i], strings.TrimSuffix(m, "*")))) {
				ok = true
			}
		}
		if !ok {
			return false
		}
	}
	return true
}

// ComponiComando: i segnaposto con i percorsi
func ComponiComando(c string, paths []string, dir string) string {
	q := make([]string, len(paths))
	for i, p := range paths {
		q[i] = quota(p)
	}
	primo, nome := "", ""
	if len(paths) > 0 {
		primo, nome = quota(paths[0]), quota(filepath.Base(paths[0]))
	}
	return strings.NewReplacer("{files}", strings.Join(q, " "), "{file}", primo, "{dir}", quota(dir), "{name}", nome).Replace(c)
}

// SalvaAzione: aggiunge o cambia un'azione nel file dell'utente (per le
// azioni di serie si scrivono solo i campi che le cambiano)
func SalvaAzione(a Azione) error {
	l, err := leggiFileAzioni()
	if err != nil {
		return err
	}
	m := map[string]any{"id": a.ID}
	var diSerie *Azione
	for _, d := range azioniDiSerie() {
		if d.ID == a.ID {
			d := d
			diSerie = &d
		}
	}
	if diSerie == nil {
		if strings.TrimSpace(a.Nome) == "" || strings.TrimSpace(a.Comando) == "" || (len(a.Modelli) == 0 && len(a.Mime) == 0) {
			return i18n.Errorf("an action needs a name, a command and at least a file pattern or type")
		}
		if a.ID == "" {
			a.ID = fmt.Sprintf("action-%d", time.Now().UnixNano()%1e9)
			m["id"] = a.ID
		}
		m["name"], m["command"] = a.Nome, a.Comando
		if len(a.Modelli) > 0 {
			m["patterns"] = a.Modelli
		}
		if len(a.Mime) > 0 {
			m["mime"] = a.Mime
		}
		for k, v := range map[string]bool{"root": a.Root, "output": a.Uscita, "multiple": a.Multipli, "folders": a.Cartelle, "confirm": a.Conferma, "disabled": a.Spenta} {
			if v {
				m[k] = v
			}
		}
		if a.Richiede != "" {
			m["requires"] = a.Richiede
		}
	} else {
		d := *diSerie
		if a.Spenta {
			m["disabled"] = true
		}
		if a.Comando != "" && a.Comando != d.Comando {
			m["command"] = a.Comando
		}
		if len(a.Modelli) > 0 && strings.Join(a.Modelli, "\x00") != strings.Join(d.Modelli, "\x00") {
			m["patterns"] = a.Modelli
		}
		for k, c := range map[string][2]bool{"root": {a.Root, d.Root}, "output": {a.Uscita, d.Uscita}, "multiple": {a.Multipli, d.Multipli}, "confirm": {a.Conferma, d.Conferma}} {
			if c[0] != c[1] {
				m[k] = c[0]
			}
		}
	}
	nuovo := []map[string]any{}
	trovata := false
	for _, x := range l {
		if id, _ := x["id"].(string); id == a.ID {
			trovata = true
			if len(m) > 1 {
				nuovo = append(nuovo, m)
			}
			continue
		}
		nuovo = append(nuovo, x)
	}
	if !trovata && len(m) > 1 {
		nuovo = append(nuovo, m)
	}
	return scriviFileAzioni(nuovo)
}

// TogliAzione: dal file dell'utente (una di serie torna com'era)
func TogliAzione(id string) error {
	l, err := leggiFileAzioni()
	if err != nil {
		return err
	}
	nuovo := []map[string]any{}
	for _, x := range l {
		if v, _ := x["id"].(string); v != id {
			nuovo = append(nuovo, x)
		}
	}
	return scriviFileAzioni(nuovo)
}

func scriviFileAzioni(l []map[string]any) error {
	p := FileAzioni()
	if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
		return err
	}
	var b bytes.Buffer
	b.WriteString("# Core:File — azioni personalizzate del menu dei file (vedi il manuale)\n")
	b.WriteString("# {file} il primo file, {files} tutti, {dir} la cartella, {name} il nome del primo file\n\n")
	// chiavi in un ordine fisso: id, name… poi il resto
	ordine := []string{"id", "name", "patterns", "mime", "command", "root", "output", "multiple", "folders", "confirm", "requires", "disabled"}
	for _, m := range l {
		b.WriteString("[[action]]\n")
		visti := map[string]bool{}
		scrivi := func(k string) {
			v, ok := m[k]
			if !ok || visti[k] {
				return
			}
			visti[k] = true
			var t bytes.Buffer
			if err := toml.NewEncoder(&t).Encode(map[string]any{k: v}); err == nil {
				b.Write(t.Bytes())
			}
		}
		for _, k := range ordine {
			scrivi(k)
		}
		var altri []string
		for k := range m {
			altri = append(altri, k)
		}
		sort.Strings(altri)
		for _, k := range altri {
			scrivi(k)
		}
		b.WriteString("\n")
	}
	tmp := p + ".corewm"
	if err := os.WriteFile(tmp, b.Bytes(), 0o644); err != nil {
		return err
	}
	return os.Rename(tmp, p)
}

// ErrSudo: sudo non ha accettato la password
var ErrSudo = errors.New("sudo password")

// sudo senza password (NOPASSWD): provato una volta per processo
var (
	sudoProva         sync.Once
	sudoSenzaPassword bool
)

// ControllaSudo: la password è giusta (sudo -v); senza password: sudo la
// chiede? (false se non serve, per esempio NOPASSWD)
func ControllaSudo(ctx context.Context, password string) (serve bool, err error) {
	if _, err := cercaProgramma("sudo"); err != nil {
		return false, i18n.Errorf("sudo not available")
	}
	if password == "" {
		// -n: senza chiedere; va se non serve una password. Con la password
		// obbligatoria PAM lo annota nel journal ("auth could not identify
		// password"): la prova si fa una volta sola per processo.
		sudoProva.Do(func() {
			sudoSenzaPassword = exec.CommandContext(ctx, "sudo", "-n", "-k", "-v").Run() == nil
		})
		return !sudoSenzaPassword, nil
	}
	c := exec.CommandContext(ctx, "sudo", "-S", "-k", "-v", "-p", "")
	c.Stdin = strings.NewReader(password + "\n")
	var e bytes.Buffer
	c.Stderr = &e
	if err := c.Run(); err != nil {
		if ctx.Err() != nil {
			return true, ctx.Err()
		}
		msg := strings.TrimSpace(e.String())
		if strings.Contains(msg, "not in the sudoers") || strings.Contains(msg, "non è nel file sudoers") || strings.Contains(msg, "may not run sudo") {
			return true, errors.New(msg)
		}
		return true, ErrSudo
	}
	return true, nil
}

// EseguiAzione: il comando (con sudo, se root), con l'uscita che arriva
// man mano in scrivi; la password va a sudo su stdin e non resta altrove
func EseguiAzione(ctx context.Context, a Azione, paths []string, dir, password string, scrivi func(string)) error {
	cmd := ComponiComando(a.Comando, paths, dir)
	var c *exec.Cmd
	if a.Root && os.Geteuid() != 0 {
		c = exec.CommandContext(ctx, "sudo", "-S", "-k", "-p", "", "--", "sh", "-c", cmd)
		c.Stdin = strings.NewReader(password + "\n")
	} else {
		c = exec.CommandContext(ctx, "sh", "-c", cmd)
	}
	c.Dir = dir
	c.Env = append(os.Environ(), "LC_ALL=C.UTF-8", "TERM=dumb")
	// un gruppo di processi: annullando si ferma anche ciò che il comando avvia
	c.SysProcAttr = &syscall.SysProcAttr{Setpgid: true}
	c.Cancel = func() error {
		if c.Process != nil {
			syscall.Kill(-c.Process.Pid, syscall.SIGTERM)
		}
		return nil
	}
	c.WaitDelay = 5 * time.Second
	r, w := io.Pipe()
	c.Stdout, c.Stderr = w, w
	scrivi("$ " + cmd + "\n")
	if err := c.Start(); err != nil {
		return err
	}
	var wg sync.WaitGroup
	wg.Add(1)
	go func() {
		defer wg.Done()
		br := bufio.NewReader(r)
		buf := make([]byte, 4096)
		for {
			n, err := br.Read(buf)
			if n > 0 {
				scrivi(string(buf[:n]))
			}
			if err != nil {
				return
			}
		}
	}()
	err := c.Wait()
	w.Close()
	wg.Wait()
	if err != nil {
		if ctx.Err() != nil {
			return ctx.Err()
		}
		var ee *exec.ExitError
		if errors.As(err, &ee) {
			return i18n.Errorf("the command ended with code %d", ee.ExitCode())
		}
		return err
	}
	return nil
}
