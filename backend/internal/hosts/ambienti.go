// Core:WM — Guido Cauli <guido.cauli@gmail.com>
// Licenza GPL-3.0
//
// Ambienti degli host. Un ambiente è il valore del campo environment di un
// host (production, test, o un nome qualsiasi); la tabella [environment.NOME]
// gli dà un'etichetta (barra del titolo), un colore (di partenza quello del
// tema per production e test), la conferma prima di connettersi e
// l'evidenziazione delle barre del titolo. Le definizioni scritte da Core:WM
// stanno in hosts.local.toml e prevalgono su quelle di hosts.toml. production
// e test ci sono sempre e non si eliminano.

package hosts

import (
	"regexp"
	"sort"
	"strings"

	"corewm/internal/i18n"
)

// EnvFields: i campi di [environment.NOME].
type EnvFields struct {
	Label     *string `toml:"label,omitempty"`
	Color     *string `toml:"color,omitempty"`
	Confirm   *bool   `toml:"confirm,omitempty"`
	Highlight *bool   `toml:"highlight,omitempty"`
}

// Env: un ambiente risolto.
type Env struct {
	Name  string `json:"name"`
	Label string `json:"label"` // "" = quella di serie (traduzione o nome)
	Color string `json:"color"` // "" = quello del tema (production, test)
	// Confirm: chiedere conferma prima di connettersi agli host
	Confirm bool `json:"confirm"`
	// Highlight: barre del titolo colorate con l'etichetta
	Highlight bool `json:"highlight"`
	Builtin   bool `json:"builtin"`
	// Declared: c'è una tabella [environment.NOME] (se no è solo usato)
	Declared bool `json:"declared"`
	// Origin: "primary" (hosts.toml), "local", "both" o ""
	Origin string `json:"origin"`
	Hosts  int    `json:"hosts"` // host che lo usano
}

// BuiltinEnvs: gli ambienti che ci sono sempre.
var BuiltinEnvs = []string{"production", "test"}

var reEnv = regexp.MustCompile(`^[A-Za-z0-9][A-Za-z0-9_.-]{0,39}$`)

// ValidEnvName: lettere, cifre, punto, trattino e trattino basso.
func ValidEnvName(n string) bool { return reEnv.MatchString(n) && n != "maintenance" }

func isBuiltin(n string) bool {
	for _, b := range BuiltinEnvs {
		if b == n {
			return true
		}
	}
	return false
}

func envEntry(m map[string]*EnvFields, n string) *EnvFields {
	if m == nil {
		return nil
	}
	if e, ok := m[n]; ok {
		return e
	}
	for k, e := range m {
		if strings.EqualFold(k, n) {
			return e
		}
	}
	return nil
}

func applyEnv(e *Env, f *EnvFields) {
	if f == nil {
		return
	}
	if f.Label != nil {
		e.Label = *f.Label
	}
	if f.Color != nil {
		e.Color = *f.Color
	}
	if f.Confirm != nil {
		e.Confirm = *f.Confirm
	}
	if f.Highlight != nil {
		e.Highlight = *f.Highlight
	}
}

// Env risolve un ambiente (anche non dichiarato: valori di serie).
func (inv *Inventory) Env(name string) Env {
	e := Env{Name: name, Builtin: isBuiltin(name), Highlight: true}
	if name == "" {
		e.Highlight = false
		return e
	}
	m, l := envEntry(inv.Main.Environments, name), envEntry(inv.Local.Environments, name)
	applyEnv(&e, m)
	applyEnv(&e, l)
	e.Declared = m != nil || l != nil
	switch {
	case m != nil && l != nil:
		e.Origin = "both"
	case m != nil:
		e.Origin = "primary"
	case l != nil:
		e.Origin = "local"
	}
	return e
}

// Environments: quelli di serie, quelli dichiarati e quelli usati dagli
// host, con il numero di host.
func (inv *Inventory) Environments() []Env {
	nomi := map[string]bool{}
	for _, b := range BuiltinEnvs {
		nomi[b] = true
	}
	for _, m := range []map[string]*EnvFields{inv.Main.Environments, inv.Local.Environments} {
		for k := range m {
			nomi[k] = true
		}
	}
	conta := map[string]int{}
	for _, h := range inv.List() {
		if h.Environment != "" {
			nomi[h.Environment] = true
			conta[h.Environment]++
		}
	}
	l := []Env{}
	for n := range nomi {
		e := inv.Env(n)
		e.Hosts = conta[n]
		l = append(l, e)
	}
	sort.Slice(l, func(i, j int) bool {
		if l[i].Builtin != l[j].Builtin {
			return l[i].Builtin
		}
		return strings.ToLower(l[i].Name) < strings.ToLower(l[j].Name)
	})
	return l
}

// SetEnv imposta un campo di un ambiente in hosts.local.toml (lo crea se
// serve): label, color, confirm, highlight; valore vuoto = di serie.
func (inv *Inventory) SetEnv(name, field, value string) error {
	if !ValidEnvName(name) {
		return i18n.Errorf("invalid environment name: %s (letters, digits, . _ -)", name)
	}
	if inv.Local.Environments == nil {
		inv.Local.Environments = map[string]*EnvFields{}
	}
	// un ambiente già noto con maiuscole diverse è lo stesso: si usa il suo nome
	for _, e := range inv.Environments() {
		if strings.EqualFold(e.Name, name) {
			name = e.Name
			break
		}
	}
	f := inv.Local.Environments[name]
	if f == nil {
		f = &EnvFields{}
		inv.Local.Environments[name] = f
	}
	bool_ := func(v string) (*bool, error) {
		switch strings.ToLower(v) {
		case "":
			return nil, nil
		case "on", "true", "yes", "si", "sì", "1":
			t := true
			return &t, nil
		case "off", "false", "no", "0":
			t := false
			return &t, nil
		}
		return nil, i18n.Errorf("%s: on or off", field)
	}
	var err error
	switch field {
	case "label":
		if value == "" {
			f.Label = nil
		} else {
			v := value
			f.Label = &v
		}
	case "color":
		if value != "" && !validColor(value) {
			return i18n.E("hosts.invalid_color", value)
		}
		if value == "" {
			f.Color = nil
		} else {
			v := value
			f.Color = &v
		}
	case "confirm":
		f.Confirm, err = bool_(value)
	case "highlight":
		f.Highlight, err = bool_(value)
	case "":
		// solo la dichiarazione
	default:
		return i18n.Errorf("unknown environment field: %s (label, color, confirm, highlight)", field)
	}
	if err != nil {
		return err
	}
	return inv.SaveLocal()
}

// usersOf: gli host che usano l'ambiente (nomi).
func (inv *Inventory) usersOf(name string) []string {
	var l []string
	for _, h := range inv.List() {
		if strings.EqualFold(h.Environment, name) {
			l = append(l, h.Name)
		}
	}
	return l
}

// moveHosts porta gli host da un ambiente a un altro ("" = nessuno),
// scrivendo in hosts.local.toml (hosts.toml non si tocca).
func (inv *Inventory) moveHosts(from, to string) {
	users := inv.usersOf(from)
	// prima le regole locali, poi gli host: così l'host risolto senza la sua
	// modifica locale dice se serve un valore vuoto esplicito
	for i := range inv.Local.Rules {
		if e := inv.Local.Rules[i].Environment; e != nil && strings.EqualFold(*e, from) {
			if to == "" {
				inv.Local.Rules[i].Environment = nil
			} else {
				v := to
				inv.Local.Rules[i].Environment = &v
			}
		}
	}
	for _, n := range users {
		c := inv.Local.Host[n]
		if c == nil {
			c = &Fields{}
			inv.Local.Host[n] = c
		}
		if to == "" {
			// un ambiente che viene da hosts.toml (host o regola) si toglie
			// solo con un valore vuoto esplicito
			c.Environment = nil
			if inv.Resolve(n).Environment != "" {
				v := ""
				c.Environment = &v
			}
		} else {
			v := to
			c.Environment = &v
		}
		if *c == (Fields{}) {
			delete(inv.Local.Host, n)
		}
	}
}

// RenameEnv rinomina un ambiente: la definizione locale e gli host che lo
// usano (con una modifica locale se vengono da hosts.toml).
func (inv *Inventory) RenameEnv(from, to string) error {
	if !ValidEnvName(to) {
		return i18n.Errorf("invalid environment name: %s (letters, digits, . _ -)", to)
	}
	if isBuiltin(from) {
		return i18n.Errorf("%s is a built-in environment: it cannot be renamed (change its label)", from)
	}
	if strings.EqualFold(from, to) {
		return nil
	}
	for _, e := range inv.Environments() {
		if strings.EqualFold(e.Name, to) {
			return i18n.Errorf("environment %s already exists", to)
		}
	}
	if envEntry(inv.Main.Environments, from) != nil {
		return i18n.Errorf("%s is defined in hosts.toml: rename it there", from)
	}
	if inv.Local.Environments != nil {
		for k, f := range inv.Local.Environments {
			if strings.EqualFold(k, from) {
				delete(inv.Local.Environments, k)
				inv.Local.Environments[to] = f
			}
		}
	}
	inv.moveHosts(from, to)
	return inv.SaveLocal()
}

// DeleteEnv elimina la definizione di un ambiente; gli host che lo usano
// passano a move ("" = nessun ambiente) se force, altrimenti è un errore.
func (inv *Inventory) DeleteEnv(name, move string, force bool) error {
	if isBuiltin(name) {
		return i18n.Errorf("%s is a built-in environment: it cannot be deleted", name)
	}
	if envEntry(inv.Main.Environments, name) != nil {
		return i18n.Errorf("%s is defined in hosts.toml: remove it there", name)
	}
	if move != "" && !ValidEnvName(move) {
		return i18n.Errorf("invalid environment name: %s (letters, digits, . _ -)", move)
	}
	if strings.EqualFold(move, name) {
		return i18n.Errorf("cannot move the hosts of %s to itself", name)
	}
	if u := inv.usersOf(name); len(u) > 0 {
		if !force {
			return i18n.Errorf("%d hosts use environment %s: choose where to move them", len(u), name)
		}
		inv.moveHosts(name, move)
	}
	for k := range inv.Local.Environments {
		if strings.EqualFold(k, name) {
			delete(inv.Local.Environments, k)
		}
	}
	return inv.SaveLocal()
}
