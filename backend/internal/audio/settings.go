// corewmctl — Guido Cauli <guido.cauli@gmail.com>
//
// Impostazioni dell'audio in ~/.config/corewm/audio.toml: equalizzatore,
// curve salvate e profili audio (dispositivi, volumi, porte, profili delle
// schede ed equalizzatore richiamati insieme con un nome).

package audio

import (
	"bytes"
	"errors"
	"io/fs"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"syscall"
	"time"

	"github.com/BurntSushi/toml"

	"corewm/internal/config"
	"corewm/internal/i18n"
)

// Curve è una curva salvata.
type Curve struct {
	Gains []float64 `toml:"gains"`
}

// Endpoint: un dispositivo di un profilo con il suo volume. Il nome lo
// ritrova dopo un riavvio, la descrizione serve a mostrarlo se non c'è.
type Endpoint struct {
	Name        string `toml:"name" json:"name"`
	Description string `toml:"description" json:"description"`
	Volume      int    `toml:"volume" json:"volume"`
	Mute        bool   `toml:"mute" json:"mute"`
	Port        string `toml:"port,omitempty" json:"port,omitempty"`
}

// Scene è un profilo audio.
type Scene struct {
	Output *Endpoint `toml:"output,omitempty" json:"output,omitempty"`
	Input  *Endpoint `toml:"input,omitempty" json:"input,omitempty"`
	// Cards: nome della scheda → profilo della scheda
	Cards map[string]string `toml:"cards,omitempty" json:"cards,omitempty"`
	EQ    EQ                `toml:"eq" json:"eq"`
	// Auto: si applica da solo quando compare la sua uscita
	Auto bool `toml:"auto" json:"auto"`
}

// Settings è audio.toml.
type Settings struct {
	EQ       EQ               `toml:"eq"`
	Presets  map[string]Curve `toml:"presets"`
	Profiles map[string]Scene `toml:"profiles"`
}

// File è il percorso di audio.toml.
func File() string { return config.Path("audio.toml") }

// Load legge le impostazioni; senza file quelle di serie.
func Load() (Settings, error) {
	s := Settings{EQ: EQ{Preset: "flat", Auto: true}}
	b, err := os.ReadFile(File())
	if err != nil && !errors.Is(err, fs.ErrNotExist) {
		return s, err
	}
	if err == nil {
		if err := toml.Unmarshal(b, &s); err != nil {
			return s, errors.New("audio.toml: " + err.Error())
		}
	}
	s.EQ.Normalize()
	if s.Presets == nil {
		s.Presets = map[string]Curve{}
	}
	if s.Profiles == nil {
		s.Profiles = map[string]Scene{}
	}
	return s, nil
}

// Update legge, cambia e riscrive audio.toml; un blocco evita che due
// comandi insieme si cancellino a vicenda. Un file illeggibile non si
// sovrascrive.
func Update(f func(*Settings) error) error {
	p := File()
	if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
		return err
	}
	if l, err := os.OpenFile(filepath.Join(filepath.Dir(p), ".audio.lock"), os.O_CREATE|os.O_RDWR, 0o600); err == nil {
		defer l.Close()
		_ = syscall.Flock(int(l.Fd()), syscall.LOCK_EX)
	}
	s, err := Load()
	if err != nil {
		return err
	}
	if err := f(&s); err != nil {
		return err
	}
	s.EQ.Normalize()
	var b bytes.Buffer
	b.WriteString("# Core:WM: equalizzatore e profili audio (corewmctl audio)\n\n")
	if err := toml.NewEncoder(&b).Encode(s); err != nil {
		return err
	}
	if v, err := os.ReadFile(p); err == nil && bytes.Equal(v, b.Bytes()) {
		return nil
	}
	t, err := os.CreateTemp(filepath.Dir(p), ".audio-*.tmp")
	if err != nil {
		return err
	}
	_, err = t.Write(b.Bytes())
	if err == nil {
		err = t.Chmod(0o644)
	}
	if e := t.Close(); err == nil {
		err = e
	}
	if err == nil {
		err = os.Rename(t.Name(), p)
	}
	if err != nil {
		os.Remove(t.Name())
	}
	return err
}

// CleanName controlla il nome di una curva o di un profilo.
func CleanName(n string) (string, error) {
	n = strings.TrimSpace(n)
	if n == "" || len([]rune(n)) > 40 || strings.IndexFunc(n, func(r rune) bool { return r < 32 }) >= 0 {
		return "", i18n.Errorf("invalid name: 1 to 40 characters")
	}
	return n, nil
}

// AllPresets: le curve di serie e quelle salvate, per nome.
func (s Settings) AllPresets() []EQPreset {
	l := append([]EQPreset(nil), EQPresets...)
	nomi := make([]string, 0, len(s.Presets))
	for n := range s.Presets {
		nomi = append(nomi, n)
	}
	sort.Slice(nomi, func(i, j int) bool { return strings.ToLower(nomi[i]) < strings.ToLower(nomi[j]) })
	for _, n := range nomi {
		e := EQ{Gains: s.Presets[n].Gains}
		e.Normalize()
		l = append(l, EQPreset{ID: n, Gains: e.Gains})
	}
	return l
}

// Preset cerca una curva: prima quelle di serie.
func (s Settings) Preset(id string) (EQPreset, bool) {
	for _, p := range s.AllPresets() {
		if p.ID == id {
			return p, true
		}
	}
	return EQPreset{}, false
}

// --- profili audio -------------------------------------------------------------

// Capture fotografa lo stato attuale in un profilo.
func Capture(st State, eq EQ) Scene {
	sc := Scene{EQ: eq, Cards: map[string]string{}}
	sc.EQ.Output = ""
	punto := func(l []Device) *Endpoint {
		for _, d := range l {
			if d.Default {
				return &Endpoint{Name: d.Name, Description: d.Description, Volume: d.Volume, Mute: d.Mute, Port: d.Port}
			}
		}
		return nil
	}
	sc.Output, sc.Input = punto(st.Outputs), punto(st.Inputs)
	for _, c := range st.Cards {
		if c.Profile != "" {
			sc.Cards[c.Name] = c.Profile
		}
	}
	return sc
}

// Apply richiama un profilo: prima i profili delle schede (fanno comparire i
// dispositivi), poi equalizzatore, dispositivi, porte e volumi. Quello che
// non è collegato si salta e si restituisce.
func Apply(d Driver, sc Scene) (missing []string, err error) {
	st, err := d.State()
	if err != nil {
		return nil, err
	}
	cambiate := false
	for _, c := range st.Cards {
		v, ok := sc.Cards[c.Name]
		if !ok || v == c.Profile {
			continue
		}
		for _, p := range c.Profiles {
			if p.Name == v {
				if d.SetProfile(c.ID, v) == nil {
					cambiate = true
				}
			}
		}
	}
	manca := func(kind string, e *Endpoint) bool {
		if e == nil {
			return false
		}
		_, _, ok := Find(st, kind, e.Name)
		return !ok
	}
	for i := 0; cambiate && i < 15; i++ {
		time.Sleep(200 * time.Millisecond)
		if s, e := d.State(); e == nil {
			st = s
		}
		if !manca(Output, sc.Output) && !manca(Input, sc.Input) {
			break
		}
	}
	var primo error
	fai := func(e error) {
		if e != nil && !errors.Is(e, ErrUnsupported) && primo == nil {
			primo = e
		}
	}
	dispositivo := func(kind string, e *Endpoint) {
		if e == nil {
			return
		}
		x, _, ok := Find(st, kind, e.Name)
		if !ok {
			missing = append(missing, e.Description)
			return
		}
		if e.Port != "" && e.Port != x.Port {
			for _, p := range x.Ports {
				if p.Name == e.Port {
					fai(d.SetPort(kind, x.ID, e.Port))
				}
			}
		}
		// il volume prima del cambio: niente salti nel dispositivo nuovo
		fai(d.SetVolume(kind, x.ID, e.Volume))
		fai(d.SetMute(kind, x.ID, e.Mute))
		if !x.Default {
			id := x.ID
			if d.Name() == "pactl" {
				id = x.Name
			}
			fai(d.SetDefault(kind, id))
		}
	}
	if EQSupported(st.Server) == nil {
		eq := sc.EQ
		fai(Update(func(s *Settings) error {
			eq.Output = s.EQ.Output
			s.EQ = eq
			return nil
		}))
		if eq.Enabled {
			fai(StartEQ(d))
		} else {
			fai(StopEQ(d))
		}
	}
	dispositivo(Output, sc.Output)
	dispositivo(Input, sc.Input)
	return missing, primo
}
