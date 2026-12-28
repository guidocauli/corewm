// corewmctl — Guido Cauli <guido.cauli@gmail.com>
//
// Equalizzatore a dieci bande per PipeWire: un'uscita virtuale (corewm_eq)
// con i filtri del modulo filter-chain, che suona nel dispositivo scelto.
// Finché è attivo è lei l'uscita predefinita; tutto il resto di Core:WM
// continua a vedere il dispositivo vero (vedi equalized): volume, muto,
// porte e «Default» sono i suoi. Non dipende dalla versione di WirePlumber.
// I guadagni cambiano dal vivo (pw-cli set-param), senza interruzioni.

package audio

import (
	"errors"
	"fmt"
	"math"
	"os"
	"os/exec"
	"path/filepath"
	"strconv"
	"strings"
	"time"

	"corewm/internal/i18n"
)

// Nomi dei nodi PipeWire dell'equalizzatore.
const (
	EQNode    = "corewm_eq"
	EQOutNode = "corewm_eq_out"
)

// EQBands sono le frequenze delle bande (Hz); la prima e l'ultima sono
// filtri a scaffale, le altre a campana larghi un'ottava.
var EQBands = []float64{31, 62, 125, 250, 500, 1000, 2000, 4000, 8000, 16000}

// EQMax è il guadagno massimo di una banda, in dB (anche in negativo).
const EQMax = 12.0

const (
	eqRate   = 48000.0
	eqShelfQ = 0.7
	eqPeakQ  = 1.41
)

// EQPreset è una curva con un nome; quelle di serie hanno un id e il nome
// tradotto nell'interfaccia (ui.eq_ID).
type EQPreset struct {
	ID      string    `json:"id"`
	Builtin bool      `json:"builtin"`
	Gains   []float64 `json:"gains"`
}

// EQPresets: le curve di serie.
var EQPresets = []EQPreset{
	{"flat", true, []float64{0, 0, 0, 0, 0, 0, 0, 0, 0, 0}},
	{"bass", true, []float64{6, 5.5, 4.5, 2.5, 0.5, 0, 0, 0, 0, 0}},
	{"treble", true, []float64{0, 0, 0, 0, 0, 0.5, 2, 4, 5, 6}},
	{"loudness", true, []float64{5, 4, 2, 0, -1, -1, 0, 1.5, 3.5, 5}},
	{"voice", true, []float64{-6, -4, -2, 0, 2, 3.5, 4, 2.5, 0, -2}},
	{"rock", true, []float64{4.5, 3.5, 2.5, 0.5, -1, -0.5, 1, 2.5, 3.5, 4}},
	{"pop", true, []float64{-1, 0.5, 2, 3, 3, 2, 0.5, 0, -0.5, -1}},
	{"electronic", true, []float64{5, 4.5, 2, 0, -1.5, 0.5, 0.5, 1.5, 4, 5}},
	{"jazz", true, []float64{3, 2.5, 1, 1.5, -1, -1, 0, 1, 2.5, 3}},
	{"classical", true, []float64{3.5, 3, 2, 1.5, -0.5, -0.5, 0, 1.5, 2.5, 3}},
	{"cinema", true, []float64{4, 4, 2.5, 0, -0.5, 1.5, 3, 2.5, 1.5, 1}},
	{"small", true, []float64{-6, -3, 3, 4, 2, 0, 0.5, 1.5, 2, 1}},
}

// EQ sono le scelte dell'equalizzatore (audio.toml, [eq]).
type EQ struct {
	Enabled bool   `toml:"enabled" json:"enabled"`
	Preset  string `toml:"preset" json:"preset"` // "" = curva modificata a mano
	// Auto: il preamplificatore abbassa quanto basta per non distorcere
	Auto   bool      `toml:"auto_preamp" json:"auto"`
	Preamp float64   `toml:"preamp" json:"preamp"`
	Gains  []float64 `toml:"gains" json:"gains"`
	// Output: il nome del dispositivo in cui suona
	Output string `toml:"output" json:"output"`
}

// Normalize rimette le bande e i limiti giusti.
func (e *EQ) Normalize() {
	g := make([]float64, len(EQBands))
	copy(g, e.Gains)
	for i := range g {
		g[i] = clampDB(g[i])
	}
	e.Gains = g
	e.Preamp = clampDB(e.Preamp)
}

func clampDB(v float64) float64 {
	if math.IsNaN(v) || math.IsInf(v, 0) {
		return 0
	}
	return math.Round(math.Max(-EQMax, math.Min(EQMax, v))*10) / 10
}

// Effective è il preamplificatore applicato.
func (e EQ) Effective() float64 {
	if !e.Auto {
		return e.Preamp
	}
	m := 0.0
	for i := 0; i <= 240; i++ {
		m = math.Max(m, EQResponse(e.Gains, 20*math.Pow(1000, float64(i)/240)))
	}
	return -math.Ceil(m*10) / 10
}

// EQResponse: il guadagno in dB della curva a una frequenza (gli stessi
// filtri biquad di PipeWire; la stessa formula è in shell/Curva.js).
func EQResponse(gains []float64, hz float64) float64 {
	w := 2 * math.Pi * hz / eqRate
	c1, s1, c2, s2 := math.Cos(w), math.Sin(w), math.Cos(2*w), math.Sin(2*w)
	tot := 0.0
	for i, g := range gains {
		if g == 0 || i >= len(EQBands) {
			continue
		}
		a := math.Pow(10, g/40)
		w0 := 2 * math.Pi * EQBands[i] / eqRate
		cw, q := math.Cos(w0), eqPeakQ
		if i == 0 || i == len(EQBands)-1 {
			q = eqShelfQ
		}
		al := math.Sin(w0) / (2 * q)
		var b0, b1, b2, a0, a1, a2 float64
		r := 2 * math.Sqrt(a) * al
		switch i {
		case 0:
			b0, b1, b2 = a*((a+1)-(a-1)*cw+r), 2*a*((a-1)-(a+1)*cw), a*((a+1)-(a-1)*cw-r)
			a0, a1, a2 = (a+1)+(a-1)*cw+r, -2*((a-1)+(a+1)*cw), (a+1)+(a-1)*cw-r
		case len(EQBands) - 1:
			b0, b1, b2 = a*((a+1)+(a-1)*cw+r), -2*a*((a-1)+(a+1)*cw), a*((a+1)+(a-1)*cw-r)
			a0, a1, a2 = (a+1)-(a-1)*cw+r, 2*((a-1)-(a+1)*cw), (a+1)-(a-1)*cw-r
		default:
			b0, b1, b2 = 1+al*a, -2*cw, 1-al*a
			a0, a1, a2 = 1+al/a, -2*cw, 1-al/a
		}
		n := math.Hypot(b0+b1*c1+b2*c2, b1*s1+b2*s2)
		d := math.Hypot(a0+a1*c1+a2*c2, a1*s1+a2*s2)
		tot += 20 * math.Log10(n/d)
	}
	return tot
}

func num(v float64) string { return strconv.FormatFloat(v, 'f', 2, 64) }

// EQConfig è la configurazione del processo pipewire dell'equalizzatore.
func EQConfig(e EQ) string {
	var b strings.Builder
	b.WriteString(`# scritto da corewmctl audio eq: non modificare a mano
context.properties = { log.level = 1 }
context.spa-libs = {
  audio.convert.* = audioconvert/libspa-audioconvert
  support.* = support/libspa-support
}
context.modules = [
  { name = libpipewire-module-rt args = { nice.level = -11 } flags = [ ifexists nofail ] }
  { name = libpipewire-module-protocol-native }
  { name = libpipewire-module-client-node }
  { name = libpipewire-module-adapter }
  { name = libpipewire-module-filter-chain
    args = {
      node.description = "Core:WM Equalizer"
      media.name = "Core:WM Equalizer"
      filter.graph = {
        nodes = [
`)
	// uno scaffale alto a 0 Hz è un guadagno uguale per tutto
	fmt.Fprintf(&b, "          { type = builtin name = pre label = bq_highshelf control = { Freq = 0 Q = 1.0 Gain = %s } }\n", num(e.Effective()))
	for i, f := range EQBands {
		label, q := "bq_peaking", eqPeakQ
		switch i {
		case 0:
			label, q = "bq_lowshelf", eqShelfQ
		case len(EQBands) - 1:
			label, q = "bq_highshelf", eqShelfQ
		}
		fmt.Fprintf(&b, "          { type = builtin name = b%d label = %s control = { Freq = %s Q = %s Gain = %s } }\n", i, label, num(f), num(q), num(e.Gains[i]))
	}
	b.WriteString("        ]\n        links = [\n")
	prima := "pre"
	for i := range EQBands {
		fmt.Fprintf(&b, "          { output = \"%s:Out\" input = \"b%d:In\" }\n", prima, i)
		prima = "b" + strconv.Itoa(i)
	}
	fmt.Fprintf(&b, `        ]
      }
      audio.channels = 2
      audio.position = [ FL FR ]
      capture.props = { node.name = "%s" media.class = Audio/Sink }
      playback.props = { node.name = "%s" node.passive = true %s}
    }
  }
]
`, EQNode, EQOutNode, eqTarget(e.Output))
	return b.String()
}

func eqTarget(nome string) string {
	if nome == "" || strings.ContainsAny(nome, "\"\\\n") {
		return ""
	}
	return `target.object = "` + nome + `" `
}

// EQSupported dice perché l'equalizzatore non può funzionare (nil = può).
func EQSupported(server string) error {
	if server != "pipewire" {
		return i18n.Errorf("the equalizer needs PipeWire")
	}
	for _, x := range []string{"pipewire", "pw-cli"} {
		if _, err := exec.LookPath(x); err != nil {
			return errors.New(x + ": " + i18n.Msg("not installed"))
		}
	}
	// il modulo può stare in un pacchetto a parte
	dirs := filepath.SplitList(os.Getenv("PIPEWIRE_MODULE_DIR"))
	noti, _ := filepath.Glob("/usr/lib*/pipewire-0.3")
	multi, _ := filepath.Glob("/usr/lib/*/pipewire-0.3")
	dirs = append(append(dirs, noti...), multi...)
	if len(dirs) == 0 {
		return nil // cartella insolita: decide PipeWire all'avvio
	}
	for _, d := range dirs {
		if _, err := os.Stat(filepath.Join(d, "libpipewire-module-filter-chain.so")); err == nil {
			return nil
		}
	}
	return i18n.Errorf("the PipeWire filter-chain module is not installed")
}

// EQApplyLive cambia i guadagni dell'equalizzatore acceso.
func EQApplyLive(e EQ) error {
	e.Normalize()
	p := `{ params = [ "pre:Gain" ` + num(e.Effective())
	for i, g := range e.Gains {
		p += fmt.Sprintf(` "b%d:Gain" %s`, i, num(g))
	}
	out, err := run("pw-cli", "set-param", EQNode, "Props", p+" ] }")
	if err != nil {
		return err
	}
	// pw-cli scrive l'errore ma esce con 0
	if i := strings.Index(string(out), "Error"); i >= 0 {
		return errors.New("pw-cli: " + strings.TrimSpace(string(out)[i:]))
	}
	return nil
}

// --- il driver con l'equalizzatore nascosto ------------------------------------

// equalized fa vedere il dispositivo vero al posto dell'uscita virtuale.
type equalized struct {
	Driver
	visto        bool
	id, nome     string // l'uscita virtuale, "" se non c'è
	volume       int
	muto         bool
	flusso       string // il suo flusso verso il dispositivo vero
	destinazione string // il dispositivo vero
	attivo       bool   // l'uscita virtuale è la predefinita
}

// hide toglie dallo stato i nodi dell'equalizzatore.
func (e *equalized) hide(st State) State {
	e.visto = true
	e.id, e.nome, e.flusso, e.destinazione, e.attivo = "", "", "", "", false
	uscite := []Device{}
	for _, d := range st.Outputs {
		if d.Name == EQNode {
			e.id, e.nome, e.attivo, e.volume, e.muto = d.ID, d.Name, d.Default, d.Volume, d.Mute
			continue
		}
		uscite = append(uscite, d)
	}
	if e.id == "" {
		return st
	}
	flussi := []Stream{}
	for _, s := range st.Playback {
		if s.Node == EQOutNode {
			e.flusso, e.destinazione = s.ID, s.Device
			continue
		}
		flussi = append(flussi, s)
	}
	for i := range flussi {
		if flussi[i].Device == e.id {
			flussi[i].Device = e.destinazione
		}
	}
	for i := range uscite {
		if e.attivo {
			uscite[i].Default = uscite[i].ID == e.destinazione
		}
	}
	st.Outputs, st.Playback, st.Equalizer = uscite, flussi, e.attivo
	return st
}

func (e *equalized) State() (State, error) {
	st, err := e.Driver.State()
	if err != nil {
		return st, err
	}
	return e.hide(st), nil
}

func (e *equalized) guarda() {
	if !e.visto {
		_, _ = e.State()
	}
}

// vero: "@default" con l'equalizzatore è il dispositivo in cui suona
func (e *equalized) vero(kind, id string) string {
	if kind == Output && id == Default {
		if e.guarda(); e.attivo && e.destinazione != "" {
			return e.destinazione
		}
	}
	return id
}

func (e *equalized) SetVolume(kind, id string, percent int) error {
	return e.Driver.SetVolume(kind, e.vero(kind, id), percent)
}

func (e *equalized) SetMute(kind, id string, mute bool) error {
	return e.Driver.SetMute(kind, e.vero(kind, id), mute)
}

func (e *equalized) SetPort(kind, id, port string) error {
	return e.Driver.SetPort(kind, e.vero(kind, id), port)
}

// SetDefault con l'equalizzatore acceso cambia dove suona lui.
func (e *equalized) SetDefault(kind, id string) error {
	if kind != Output {
		return e.Driver.SetDefault(kind, id)
	}
	st, err := e.State()
	if err != nil {
		return err
	}
	if e.id == "" || e.flusso == "" {
		return e.Driver.SetDefault(kind, id)
	}
	d, _, ok := Find(st, Output, id)
	if !ok {
		return i18n.Errorf("audio: %s %s not found", kind, id)
	}
	if d.ID != e.destinazione {
		if err := e.sposta(Playback, e.flusso, d.ID); err != nil {
			return err
		}
	}
	// ricordato: al prossimo avvio si riparte da questo dispositivo
	_ = Update(func(s *Settings) error { s.EQ.Output = d.Name; return nil })
	return e.predefinito()
}

// predefinito rende predefinita l'uscita virtuale (pactl vuole il nome)
func (e *equalized) predefinito() error {
	if e.attivo {
		return nil
	}
	id := e.id
	if e.Name() == "pactl" {
		id = e.nome
	}
	return e.Driver.SetDefault(Output, id)
}

// Move sul dispositivo dell'equalizzatore vuol dire passare da lui.
func (e *equalized) Move(kind, stream, device string) error {
	if kind == Playback {
		if e.guarda(); e.attivo && device == e.destinazione {
			device = e.id
		}
	}
	return e.sposta(kind, stream, device)
}

// sposta controlla che il flusso sia arrivato: WirePlumber ogni tanto perde
// la richiesta (anche con pactl), e ripeterla basta. Un flusso in pausa può
// non dire dove va: dopo quattro volte si lascia stare.
func (e *equalized) sposta(kind, stream, device string) error {
	for i := 0; i < 4; i++ {
		if i > 0 {
			// ripetere lo stesso valore può non dire niente: prima si toglie
			for _, k := range []string{"target.object", "target.node"} {
				_, _ = run("pw-metadata", "-n", "default", "-d", stream, k)
			}
		}
		if err := e.Driver.Move(kind, stream, device); err != nil {
			return err
		}
		for k := 0; k < 5; k++ {
			st, err := e.Driver.State()
			if err != nil {
				return err
			}
			if _, s, ok := Find(st, kind, stream); !ok || s.Device == device {
				return nil
			}
			time.Sleep(80 * time.Millisecond)
		}
	}
	return nil
}
