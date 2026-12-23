// Package pacchetti — Core:WM — Guido Cauli <guido.cauli@gmail.com>
//
// Aggiornamenti e pacchetti per Impostazioni → Aggiornamenti: il gestore
// della distribuzione (pacman, apt, dnf, zypper), l'AUR (paru o yay) e
// Flatpak. Leggere (aggiornamenti, ricerca, riavvio) si fa da utente;
// aggiornare, installare e togliere i pacchetti di sistema da root (il
// chiamante si rilancia con pkexec). AUR e Flatpak restano dell'utente.
package pacchetti

import (
	"bufio"
	"bytes"
	"context"
	"errors"
	"os"
	"os/exec"
	"regexp"
	"sort"
	"strings"

	"corewm/internal/i18n"
)

// Gestore: cosa c'è su questa macchina.
type Gestore struct {
	Sistema string `json:"system"`  // pacman, apt, dnf, zypper o ""
	Distro  string `json:"distro"`  // PRETTY_NAME di os-release
	AUR     string `json:"aur"`     // paru, yay o ""
	Flatpak bool   `json:"flatpak"` // flatpak presente
	Check   bool   `json:"check"`   // pacman: checkupdates (pacman-contrib) presente
}

// Aggiornamento: un pacchetto con una versione nuova.
type Aggiornamento struct {
	Nome  string `json:"name"`
	Da    string `json:"from"`
	A     string `json:"to"`
	Fonte string `json:"source"` // system, aur, flatpak
}

// Pacchetto: un risultato della ricerca.
type Pacchetto struct {
	Nome        string `json:"name"`
	Versione    string `json:"version"`
	Descrizione string `json:"description"`
	Installato  bool   `json:"installed"`
	Fonte       string `json:"source"` // system, flatpak
	Remoto      string `json:"remote,omitempty"`
	Titolo      string `json:"title,omitempty"` // flatpak: il nome leggibile
}

var trova = exec.LookPath

func presente(p string) bool { _, err := trova(p); return err == nil }

var gestori = []struct{ nome, prog string }{{"pacman", "pacman"}, {"apt", "apt-get"}, {"dnf", "dnf"}, {"zypper", "zypper"}}

// gestoreDistro: il gestore della famiglia, da ID e ID_LIKE di os-release.
// Il comando da solo non basta: Debian e Ubuntu hanno nei repository anche
// pacman, dnf e zypper, Arch e Fedora hanno apt.
func gestoreDistro() string {
	for _, id := range strings.Fields(strings.ToLower(campoOS("ID") + " " + campoOS("ID_LIKE"))) {
		switch {
		case id == "arch" || id == "archlinux" || id == "archarm":
			return "pacman"
		case id == "debian" || id == "ubuntu":
			return "apt"
		case id == "fedora" || id == "rhel" || id == "centos":
			return "dnf"
		case id == "suse" || strings.HasPrefix(id, "opensuse") || id == "sles":
			return "zypper"
		}
	}
	return ""
}

// Rileva il gestore (quello della distribuzione; se non si riconosce, il
// primo trovato) e gli extra.
func Rileva() Gestore {
	g := Gestore{Distro: distro()}
	suo := gestoreDistro()
	for _, s := range gestori {
		if s.nome == suo && presente(s.prog) {
			g.Sistema = s.nome
		}
	}
	for _, s := range gestori {
		if g.Sistema == "" && presente(s.prog) {
			g.Sistema = s.nome
		}
	}
	if g.Sistema == "pacman" {
		for _, a := range []string{"paru", "yay"} {
			if presente(a) {
				g.AUR = a
				break
			}
		}
		g.Check = presente("checkupdates")
	}
	g.Flatpak = presente("flatpak")
	return g
}

var osRelease = "/etc/os-release"

func campoOS(chiave string) string {
	b, err := os.ReadFile(osRelease)
	if err != nil {
		return ""
	}
	for _, r := range strings.Split(string(b), "\n") {
		if v, ok := strings.CutPrefix(r, chiave+"="); ok {
			return strings.Trim(v, `"'`)
		}
	}
	return ""
}

func distro() string { return campoOS("PRETTY_NAME") }

// esegui un comando e ne restituisce l'uscita; codiciOk sono gli esiti non
// zero che non sono errori (checkupdates 2, dnf check-update 100).
func esegui(ctx context.Context, codiciOk []int, nome string, arg ...string) (string, int, error) {
	c := exec.CommandContext(ctx, nome, arg...)
	c.Env = append(os.Environ(), "LC_ALL=C", "LANG=C")
	var out, errb bytes.Buffer
	c.Stdout, c.Stderr = &out, &errb
	err := c.Run()
	codice := 0
	var ee *exec.ExitError
	if errors.As(err, &ee) {
		codice = ee.ExitCode()
		for _, k := range codiciOk {
			if k == codice {
				return out.String(), codice, nil
			}
		}
		msg := strings.TrimSpace(errb.String())
		if msg == "" {
			msg = strings.TrimSpace(out.String())
		}
		if i := strings.LastIndex(msg, "\n"); i >= 0 && len(msg) > 400 {
			msg = msg[i+1:]
		}
		return out.String(), codice, i18n.Errorf("%s: %s", nome, msg)
	}
	return out.String(), codice, err
}

// Aggiornamenti di tutte le fonti; un errore di una fonte non ferma le
// altre e finisce negli avvisi.
func Aggiornamenti(ctx context.Context, g Gestore) ([]Aggiornamento, []string) {
	var tutti []Aggiornamento
	var avvisi []string
	aggiungi := func(a []Aggiornamento, err error) {
		tutti = append(tutti, a...)
		if err != nil {
			avvisi = append(avvisi, err.Error())
		}
	}
	switch g.Sistema {
	case "pacman":
		if g.Check {
			// checkupdates sincronizza una copia dei database: niente root
			out, _, err := esegui(ctx, []int{2}, "checkupdates")
			aggiungi(leggiFreccia(out, "system"), err)
		} else {
			out, _, err := esegui(ctx, []int{1}, "pacman", "-Qu")
			aggiungi(leggiFreccia(out, "system"), err)
		}
		if g.AUR != "" {
			out, _, err := esegui(ctx, []int{1}, g.AUR, "-Qua")
			aggiungi(leggiFreccia(out, "aur"), err)
		}
	case "apt":
		out, _, err := esegui(ctx, nil, "apt", "list", "--upgradable")
		aggiungi(leggiApt(out), err)
	case "dnf":
		out, _, err := esegui(ctx, []int{100}, "dnf", "-q", "check-update")
		a := leggiDnf(out)
		if len(a) > 0 && presente("rpm") {
			versioniRpm(ctx, a)
		}
		aggiungi(a, err)
	case "zypper":
		out, _, err := esegui(ctx, nil, "zypper", "-q", "--non-interactive", "list-updates")
		aggiungi(leggiZypper(out), err)
	}
	if g.Flatpak {
		a, err := aggiornamentiFlatpak(ctx)
		aggiungi(a, err)
	}
	sort.SliceStable(tutti, func(i, j int) bool {
		if tutti[i].Fonte != tutti[j].Fonte {
			return ordineFonte(tutti[i].Fonte) < ordineFonte(tutti[j].Fonte)
		}
		return tutti[i].Nome < tutti[j].Nome
	})
	return tutti, avvisi
}

func ordineFonte(f string) int {
	switch f {
	case "system":
		return 0
	case "aur":
		return 1
	}
	return 2
}

// "nome vecchia -> nuova" (checkupdates, pacman -Qu, paru/yay -Qua)
func leggiFreccia(out, fonte string) []Aggiornamento {
	var r []Aggiornamento
	for _, riga := range strings.Split(out, "\n") {
		c := strings.Fields(riga)
		if len(c) >= 4 && c[2] == "->" {
			r = append(r, Aggiornamento{Nome: c[0], Da: c[1], A: c[3], Fonte: fonte})
		}
	}
	return r
}

// apt list --upgradable: "nome/suite nuova arch [upgradable from: vecchia]"
var rigaApt = regexp.MustCompile(`^([^/\s]+)/\S+\s+(\S+)\s+\S+\s+\[upgradable from: ([^\]]+)\]`)

func leggiApt(out string) []Aggiornamento {
	var r []Aggiornamento
	for _, riga := range strings.Split(out, "\n") {
		if m := rigaApt.FindStringSubmatch(riga); m != nil {
			r = append(r, Aggiornamento{Nome: m[1], Da: m[3], A: m[2], Fonte: "system"})
		}
	}
	return r
}

// dnf check-update: "nome.arch versione repo"; si ferma a "Obsoleting".
func leggiDnf(out string) []Aggiornamento {
	var r []Aggiornamento
	visti := map[string]bool{}
	for _, riga := range strings.Split(out, "\n") {
		if strings.HasPrefix(riga, "Obsoleting") || strings.HasPrefix(riga, "Security:") {
			break
		}
		c := strings.Fields(riga)
		if len(c) != 3 || strings.HasPrefix(riga, " ") {
			continue
		}
		i := strings.LastIndex(c[0], ".")
		if i <= 0 {
			continue
		}
		nome := c[0][:i]
		if visti[nome] {
			continue
		}
		visti[nome] = true
		r = append(r, Aggiornamento{Nome: nome, A: c[1], Fonte: "system"})
	}
	return r
}

// le versioni installate da rpm, per dnf (che non le dice)
func versioniRpm(ctx context.Context, a []Aggiornamento) {
	arg := []string{"-q", "--qf", "%{NAME} %{VERSION}-%{RELEASE}\n"}
	for _, x := range a {
		arg = append(arg, x.Nome)
	}
	out, _, _ := esegui(ctx, []int{1, 2, 3, 4, 5, 6, 7, 8, 9}, "rpm", arg...)
	v := map[string]string{}
	for _, riga := range strings.Split(out, "\n") {
		if c := strings.Fields(riga); len(c) == 2 {
			v[c[0]] = c[1]
		}
	}
	for i := range a {
		a[i].Da = v[a[i].Nome]
	}
}

// zypper list-updates: "v | repo | nome | attuale | disponibile | arch"
func leggiZypper(out string) []Aggiornamento {
	var r []Aggiornamento
	for _, riga := range strings.Split(out, "\n") {
		c := strings.Split(riga, "|")
		if len(c) < 6 || strings.TrimSpace(c[0]) != "v" {
			continue
		}
		r = append(r, Aggiornamento{Nome: strings.TrimSpace(c[2]), Da: strings.TrimSpace(c[3]), A: strings.TrimSpace(c[4]), Fonte: "system"})
	}
	return r
}

func aggiornamentiFlatpak(ctx context.Context) ([]Aggiornamento, error) {
	out, _, err := esegui(ctx, nil, "flatpak", "remote-ls", "--updates", "--columns=application,version")
	if err != nil {
		return nil, err
	}
	inst, _, _ := esegui(ctx, nil, "flatpak", "list", "--columns=application,version")
	da := map[string]string{}
	for _, riga := range strings.Split(inst, "\n") {
		c := strings.Split(riga, "\t")
		if len(c) >= 2 {
			da[strings.TrimSpace(c[0])] = strings.TrimSpace(c[1])
		}
	}
	return leggiFlatpak(out, da), nil
}

func leggiFlatpak(out string, da map[string]string) []Aggiornamento {
	var r []Aggiornamento
	visti := map[string]bool{}
	for _, riga := range strings.Split(out, "\n") {
		c := strings.Split(riga, "\t")
		id := strings.TrimSpace(c[0])
		if id == "" || visti[id] || id == "Application ID" {
			continue
		}
		visti[id] = true
		a := Aggiornamento{Nome: id, Da: da[id], Fonte: "flatpak"}
		if len(c) > 1 {
			a.A = strings.TrimSpace(c[1])
		}
		r = append(r, a)
	}
	return r
}

// --- nomi e ricerche ---------------------------------------------------------------

var nomeValido = regexp.MustCompile(`^[A-Za-z0-9@_+][A-Za-z0-9@._+:-]{0,199}$`)

// NomeValido: un nome di pacchetto (o un id Flatpak) senza sorprese per la
// riga di comando: niente spazi e niente "-" all'inizio.
func NomeValido(n string) bool { return nomeValido.MatchString(n) }

// Cerca nei repository del sistema e, se c'è, in Flatpak.
func Cerca(ctx context.Context, g Gestore, q string, max int) ([]Pacchetto, []string, error) {
	q = strings.TrimSpace(q)
	if q == "" || strings.HasPrefix(q, "-") || strings.ContainsAny(q, "\n\x00") {
		return nil, nil, i18n.Errorf("invalid search: %s", q)
	}
	var r []Pacchetto
	var avvisi []string
	var err error
	switch g.Sistema {
	case "pacman":
		var out string
		out, _, err = esegui(ctx, []int{1}, "pacman", "-Ss", "--", q)
		r = leggiPacmanSs(out)
	case "apt":
		var out string
		out, _, err = esegui(ctx, nil, "apt-cache", "search", "--", q)
		r = leggiAptSearch(out)
		if len(r) > max {
			r = ordinaPerNome(r, q)[:max]
		}
		installatiDpkg(ctx, r)
	case "dnf":
		var out string
		out, _, err = esegui(ctx, []int{1}, "dnf", "-q", "search", "--", q)
		r = leggiDnfSearch(out)
		if len(r) > max {
			r = ordinaPerNome(r, q)[:max]
		}
		installatiRpm(ctx, r)
	case "zypper":
		var out string
		out, _, err = esegui(ctx, []int{104}, "zypper", "-q", "--non-interactive", "search", "-s", "--", q)
		r = leggiZypperSearch(out)
	}
	if err != nil {
		avvisi = append(avvisi, err.Error())
	}
	if g.Flatpak {
		fp, e := cercaFlatpak(ctx, q)
		if e != nil {
			avvisi = append(avvisi, e.Error())
		}
		r = append(r, fp...)
	}
	r = ordinaPerNome(r, q)
	if len(r) > max {
		r = r[:max]
	}
	if len(r) == 0 && len(avvisi) > 0 {
		return nil, nil, errors.New(strings.Join(avvisi, "; "))
	}
	return r, avvisi, nil
}

// prima i nomi uguali alla ricerca, poi quelli che la contengono, poi gli altri
func ordinaPerNome(r []Pacchetto, q string) []Pacchetto {
	q = strings.ToLower(q)
	peso := func(p Pacchetto) int {
		n := strings.ToLower(p.Nome)
		t := strings.ToLower(p.Titolo)
		switch {
		case n == q || t == q:
			return 0
		case strings.HasPrefix(n, q) || strings.HasPrefix(t, q):
			return 1
		case strings.Contains(n, q) || strings.Contains(t, q):
			return 2
		}
		return 3
	}
	sort.SliceStable(r, func(i, j int) bool { return peso(r[i]) < peso(r[j]) })
	return r
}

// pacman -Ss: "repo/nome versione [gruppi] [installed]" + descrizione rientrata
func leggiPacmanSs(out string) []Pacchetto {
	var r []Pacchetto
	sc := bufio.NewScanner(strings.NewReader(out))
	for sc.Scan() {
		riga := sc.Text()
		if strings.HasPrefix(riga, " ") {
			if len(r) > 0 && r[len(r)-1].Descrizione == "" {
				r[len(r)-1].Descrizione = strings.TrimSpace(riga)
			}
			continue
		}
		c := strings.Fields(riga)
		if len(c) < 2 {
			continue
		}
		i := strings.Index(c[0], "/")
		if i < 0 {
			continue
		}
		r = append(r, Pacchetto{Nome: c[0][i+1:], Versione: c[1], Fonte: "system", Installato: strings.Contains(riga, "[installed")})
	}
	return r
}

// apt-cache search: "nome - descrizione"
func leggiAptSearch(out string) []Pacchetto {
	var r []Pacchetto
	for _, riga := range strings.Split(out, "\n") {
		n, d, ok := strings.Cut(riga, " - ")
		if ok && n != "" && !strings.Contains(n, " ") {
			r = append(r, Pacchetto{Nome: n, Descrizione: d, Fonte: "system"})
		}
	}
	return r
}

func installatiDpkg(ctx context.Context, r []Pacchetto) {
	if len(r) == 0 || !presente("dpkg-query") {
		return
	}
	arg := []string{"-W", "-f", "${Package} ${Version} ${db:Status-Abbrev}\n"}
	for _, p := range r {
		arg = append(arg, p.Nome)
	}
	out, _, _ := esegui(ctx, []int{1}, "dpkg-query", arg...)
	v := map[string]string{}
	inst := map[string]bool{}
	for _, riga := range strings.Split(out, "\n") {
		c := strings.Fields(riga)
		if len(c) >= 3 {
			v[c[0]] = c[1]
			inst[c[0]] = strings.HasPrefix(c[2], "ii")
		}
	}
	for i := range r {
		if inst[r[i].Nome] {
			r[i].Installato = true
			r[i].Versione = v[r[i].Nome]
		}
	}
}

// dnf search: "nome.arch : descrizione" (dnf4) o " nome.arch\tdescrizione" (dnf5)
func leggiDnfSearch(out string) []Pacchetto {
	var r []Pacchetto
	visti := map[string]bool{}
	for _, riga := range strings.Split(out, "\n") {
		t := strings.TrimSpace(riga)
		if t == "" || strings.HasPrefix(t, "=") || strings.HasPrefix(t, "Matched fields") || strings.HasPrefix(t, "Last metadata") {
			continue
		}
		var n, d string
		if a, b, ok := strings.Cut(t, " : "); ok {
			n, d = strings.TrimSpace(a), strings.TrimSpace(b)
		} else if a, b, ok := strings.Cut(t, "\t"); ok {
			n, d = strings.TrimSpace(a), strings.TrimSpace(b)
		} else {
			continue
		}
		if i := strings.LastIndex(n, "."); i > 0 {
			n = n[:i]
		}
		if n == "" || strings.Contains(n, " ") || visti[n] {
			continue
		}
		visti[n] = true
		r = append(r, Pacchetto{Nome: n, Descrizione: d, Fonte: "system"})
	}
	return r
}

func installatiRpm(ctx context.Context, r []Pacchetto) {
	if len(r) == 0 || !presente("rpm") {
		return
	}
	arg := []string{"-q", "--qf", "%{NAME} %{VERSION}-%{RELEASE}\n"}
	for _, p := range r {
		arg = append(arg, p.Nome)
	}
	out, _, _ := esegui(ctx, []int{1, 2, 3, 4, 5, 6, 7, 8, 9, 10, 20, 30, 40, 50, 60}, "rpm", arg...)
	v := map[string]string{}
	for _, riga := range strings.Split(out, "\n") {
		if c := strings.Fields(riga); len(c) == 2 {
			v[c[0]] = c[1]
		}
	}
	for i := range r {
		if x, ok := v[r[i].Nome]; ok {
			r[i].Installato = true
			r[i].Versione = x
		}
	}
}

// zypper search -s: "S | nome | tipo | versione | arch | repo"
func leggiZypperSearch(out string) []Pacchetto {
	var r []Pacchetto
	visti := map[string]bool{}
	for _, riga := range strings.Split(out, "\n") {
		c := strings.Split(riga, "|")
		if len(c) < 6 {
			continue
		}
		s, n, tipo := strings.TrimSpace(c[0]), strings.TrimSpace(c[1]), strings.TrimSpace(c[2])
		if n == "" || n == "Name" || tipo != "package" || visti[n] {
			continue
		}
		visti[n] = true
		r = append(r, Pacchetto{Nome: n, Versione: strings.TrimSpace(c[3]), Fonte: "system", Installato: strings.HasPrefix(s, "i")})
	}
	return r
}

func cercaFlatpak(ctx context.Context, q string) ([]Pacchetto, error) {
	out, _, err := esegui(ctx, nil, "flatpak", "search", "--columns=application,name,description,version,remotes", "--", q)
	if err != nil {
		return nil, err
	}
	inst, _, _ := esegui(ctx, nil, "flatpak", "list", "--app", "--columns=application")
	installati := map[string]bool{}
	for _, riga := range strings.Split(inst, "\n") {
		installati[strings.TrimSpace(riga)] = true
	}
	return leggiFlatpakSearch(out, installati), nil
}

func leggiFlatpakSearch(out string, installati map[string]bool) []Pacchetto {
	var r []Pacchetto
	for _, riga := range strings.Split(out, "\n") {
		c := strings.Split(riga, "\t")
		if len(c) < 5 || strings.Contains(c[0], " ") || c[0] == "" {
			continue
		}
		remoto := strings.TrimSpace(c[4])
		if i := strings.Index(remoto, ","); i >= 0 {
			remoto = remoto[:i]
		}
		r = append(r, Pacchetto{Nome: c[0], Titolo: c[1], Descrizione: c[2], Versione: c[3], Remoto: remoto, Fonte: "flatpak", Installato: installati[c[0]]})
	}
	return r
}

// --- operazioni --------------------------------------------------------------------

// Comando: la riga per un'operazione sui pacchetti di sistema, da eseguire
// come root. op: upgrade, refresh, install, remove.
func Comando(g Gestore, op string, nomi []string) ([]string, []string, error) {
	for _, n := range nomi {
		if !NomeValido(n) {
			return nil, nil, i18n.Errorf("invalid package name: %s", n)
		}
	}
	if (op == "install" || op == "remove") && len(nomi) == 0 {
		return nil, nil, i18n.Errorf("no package given")
	}
	var env []string
	var c []string
	switch g.Sistema {
	case "pacman":
		switch op {
		case "upgrade", "refresh":
			// mai -Sy da solo: aggiornare gli indici senza i pacchetti porta
			// ad aggiornamenti parziali
			c = []string{"pacman", "-Syu", "--noconfirm"}
		case "install":
			c = append([]string{"pacman", "-S", "--needed", "--noconfirm", "--"}, nomi...)
		case "remove":
			c = append([]string{"pacman", "-Rns", "--noconfirm", "--"}, nomi...)
		}
	case "apt":
		env = []string{"DEBIAN_FRONTEND=noninteractive", "APT_LISTCHANGES_FRONTEND=none"}
		conf := []string{"-o", "Dpkg::Options::=--force-confdef", "-o", "Dpkg::Options::=--force-confold"}
		switch op {
		case "refresh":
			c = []string{"apt-get", "update"}
		case "upgrade":
			c = append(append([]string{"apt-get", "-y"}, conf...), "upgrade", "--with-new-pkgs")
		case "install":
			c = append(append(append([]string{"apt-get", "-y"}, conf...), "install", "--"), nomi...)
		case "remove":
			c = append([]string{"apt-get", "-y", "remove", "--"}, nomi...)
		}
	case "dnf":
		switch op {
		case "refresh":
			c = []string{"dnf", "-y", "makecache", "--refresh"}
		case "upgrade":
			c = []string{"dnf", "-y", "upgrade", "--refresh"}
		case "install":
			c = append([]string{"dnf", "-y", "install", "--"}, nomi...)
		case "remove":
			c = append([]string{"dnf", "-y", "remove", "--"}, nomi...)
		}
	case "zypper":
		switch op {
		case "refresh":
			c = []string{"zypper", "-n", "refresh"}
		case "upgrade":
			// Tumbleweed e Slowroll si aggiornano con dup
			if id := campoOS("ID"); strings.Contains(id, "tumbleweed") || strings.Contains(id, "slowroll") {
				c = []string{"zypper", "-n", "dup"}
			} else {
				c = []string{"zypper", "-n", "update"}
			}
		case "install":
			c = append([]string{"zypper", "-n", "install", "--"}, nomi...)
		case "remove":
			c = append([]string{"zypper", "-n", "remove", "--"}, nomi...)
		}
	default:
		return nil, nil, i18n.Errorf("no supported package manager (pacman, apt, dnf, zypper)")
	}
	if c == nil {
		return nil, nil, i18n.Errorf("unknown operation: %s", op)
	}
	return c, env, nil
}

// ComandoFlatpak: le operazioni Flatpak, da utente (flatpak chiede da sé a
// polkit per le installazioni di sistema).
func ComandoFlatpak(op, remoto string, nomi []string) ([]string, error) {
	for _, n := range append(nomi, remoto) {
		if n != "" && !NomeValido(n) {
			return nil, i18n.Errorf("invalid package name: %s", n)
		}
	}
	switch op {
	case "upgrade":
		return []string{"flatpak", "update", "-y", "--noninteractive"}, nil
	case "install":
		if len(nomi) == 0 || remoto == "" {
			return nil, i18n.Errorf("no package given")
		}
		return append([]string{"flatpak", "install", "-y", "--noninteractive", remoto}, nomi...), nil
	case "remove":
		if len(nomi) == 0 {
			return nil, i18n.Errorf("no package given")
		}
		return append([]string{"flatpak", "uninstall", "-y", "--noninteractive"}, nomi...), nil
	}
	return nil, i18n.Errorf("unknown operation: %s", op)
}

// --- riavvio -----------------------------------------------------------------------

var (
	fileRiavvio = "/var/run/reboot-required"
	moduli      = "/usr/lib/modules"
)

// Riavvio: true se un aggiornamento chiede di riavviare (kernel, librerie
// di base). Debian e Ubuntu: /var/run/reboot-required; Fedora e RHEL:
// needs-restarting -r; openSUSE: zypper needs-rebooting; Arch: il kernel in
// uso non ha più i suoi moduli.
func Riavvio(ctx context.Context, g Gestore) bool {
	if _, err := os.Stat(fileRiavvio); err == nil {
		return true
	}
	switch g.Sistema {
	case "dnf":
		if presente("needs-restarting") {
			_, k, _ := esegui(ctx, []int{1}, "needs-restarting", "-r")
			return k == 1
		}
		_, k, err := esegui(ctx, []int{1}, "dnf", "-q", "needs-restarting", "-r")
		return err == nil && k == 1
	case "zypper":
		_, k, _ := esegui(ctx, []int{102}, "zypper", "needs-rebooting")
		return k == 102
	case "pacman":
		return kernelSenzaModuli()
	}
	return false
}

func kernelSenzaModuli() bool {
	b, err := os.ReadFile("/proc/sys/kernel/osrelease")
	if err != nil {
		return false
	}
	k := strings.TrimSpace(string(b))
	if k == "" {
		return false
	}
	if _, err := os.Stat(moduli); err != nil {
		return false
	}
	_, err = os.Stat(moduli + "/" + k)
	return os.IsNotExist(err)
}
