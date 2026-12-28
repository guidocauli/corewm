package audio

import (
	"math"
	"os"
	"path/filepath"
	"strings"
	"testing"
)

func TestCurva(t *testing.T) {
	g := make([]float64, 10)
	if v := EQResponse(g, 1000); v != 0 {
		t.Errorf("piatta: %v", v)
	}
	g[5] = 6
	if v := EQResponse(g, 1000); math.Abs(v-6) > 0.01 {
		t.Errorf("1 kHz: %v", v)
	}
	if v := EQResponse(g, 60); math.Abs(v) > 0.1 {
		t.Errorf("lontano dalla banda: %v", v)
	}
	// misurati con PipeWire 1.0.5 (stessi filtri, seno a 1 kHz e a 40 Hz)
	e := EQ{Gains: g, Auto: true}
	e.Normalize()
	if e.Effective() != -6 {
		t.Errorf("preamplificatore: %v", e.Effective())
	}
	for _, p := range EQPresets {
		e := EQ{Gains: p.Gains, Auto: true}
		e.Normalize()
		for hz := 20.0; hz < 20000; hz *= 1.02 {
			if v := EQResponse(e.Gains, hz) + e.Effective(); v > 0.05 {
				t.Errorf("%s: %.2f dB a %.0f Hz oltre lo zero", p.ID, v, hz)
			}
		}
	}
	e = EQ{Gains: []float64{99, math.NaN(), -99}, Preamp: 50}
	e.Normalize()
	if len(e.Gains) != 10 || e.Gains[0] != 12 || e.Gains[1] != 0 || e.Gains[2] != -12 || e.Preamp != 12 {
		t.Errorf("limiti: %+v", e)
	}
	if c := EQConfig(EQ{Gains: e.Gains, Output: `a" b`}); strings.Contains(c, "target.object") {
		t.Error("un nome con le virgolette non va nella configurazione")
	}
}

type finto struct {
	Driver
	st    State
	log   []string
	persi int
}

func (f *finto) Name() string                  { return "pactl" }
func (f *finto) State() (State, error)         { return f.st, nil }
func (f *finto) SetDefault(k, id string) error { f.log = append(f.log, "default "+id); return nil }
func (f *finto) Move(k, s, d string) error {
	f.log = append(f.log, "move "+s+" "+d)
	// la prima richiesta si perde, come succede con WirePlumber
	if f.persi++; f.persi == 1 {
		return nil
	}
	for i := range f.st.Playback {
		if f.st.Playback[i].ID == s {
			f.st.Playback[i].Device = d
		}
	}
	return nil
}
func (f *finto) SetVolume(k, i string, v int) error { f.log = append(f.log, "volume "+i); return nil }

func TestNascosto(t *testing.T) {
	t.Setenv("COREWM_CONFIG", t.TempDir())
	f := &finto{st: State{
		Outputs:  []Device{{ID: "1", Name: "casse"}, {ID: "2", Name: "cuffie"}, {ID: "9", Name: EQNode, Default: true, Volume: 100}},
		Playback: []Stream{{ID: "20", App: "Firefox", Device: "9"}, {ID: "21", Node: EQOutNode, Device: "1"}, {ID: "22", App: "mpv", Device: "2"}},
	}}
	e := &equalized{Driver: f}
	st, _ := e.State()
	if len(st.Outputs) != 2 || !st.Outputs[0].Default || st.Outputs[1].Default || !st.Equalizer {
		t.Errorf("uscite: %+v", st.Outputs)
	}
	if len(st.Playback) != 2 || st.Playback[0].Device != "1" || st.Playback[1].Device != "2" {
		t.Errorf("flussi: %+v", st.Playback)
	}
	_ = e.SetVolume(Output, Default, 40)
	_ = e.Move(Playback, "22", "1")
	_ = e.Move(Playback, "20", "2")
	_ = e.SetDefault(Output, "cuffie")
	if g := strings.Join(f.log, "; "); g != "volume 1; move 22 9; move 22 9; move 20 2; move 21 2" {
		t.Errorf("comandi: %s", g)
	}
	if s, _ := Load(); s.EQ.Output != "cuffie" {
		t.Errorf("uscita ricordata: %q", s.EQ.Output)
	}
}

func TestImpostazioni(t *testing.T) {
	d := t.TempDir()
	t.Setenv("COREWM_CONFIG", d)
	s, err := Load()
	if err != nil || len(s.EQ.Gains) != 10 || !s.EQ.Auto || s.EQ.Preset != "flat" {
		t.Fatalf("di serie: %+v %v", s, err)
	}
	st := State{Outputs: []Device{{Name: "c", Description: "Cuffie", Volume: 30, Default: true, Port: "p"}}, Cards: []Card{{Name: "k", Profile: "stereo"}}}
	if err := Update(func(s *Settings) error {
		s.Presets["Mio \"1\""] = Curve{Gains: []float64{1, 2}}
		s.Profiles["Riunione è"] = Capture(st, s.EQ)
		return nil
	}); err != nil {
		t.Fatal(err)
	}
	s, _ = Load()
	p := s.Profiles["Riunione è"]
	if p.Output == nil || p.Output.Volume != 30 || p.Output.Port != "p" || p.Input != nil || p.Cards["k"] != "stereo" {
		t.Errorf("profilo: %+v", p)
	}
	if c, ok := s.Preset("Mio \"1\""); !ok || len(c.Gains) != 10 || c.Builtin {
		t.Errorf("curva: %+v", c)
	}
	// un file rotto non si sovrascrive
	f := filepath.Join(d, "audio.toml")
	_ = os.WriteFile(f, []byte("rotto ["), 0o644)
	if err := Update(func(*Settings) error { return nil }); err == nil {
		t.Error("il file rotto è stato accettato")
	}
	if b, _ := os.ReadFile(f); string(b) != "rotto [" {
		t.Error("il file rotto è stato sovrascritto")
	}
	for _, n := range []string{"", "  ", "a\nb", strings.Repeat("x", 41)} {
		if _, err := CleanName(n); err == nil {
			t.Errorf("nome %q accettato", n)
		}
	}
}
