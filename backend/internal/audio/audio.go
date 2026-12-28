// corewmctl — Guido Cauli <guido.cauli@gmail.com>
//
// Audio: volume, dispositivi, flussi delle app e profili delle schede.
// Tre driver scelti in automatico: pactl (PulseAudio e PipeWire con
// pipewire-pulse), pw-dump con wpctl (PipeWire senza lo strato Pulse) e
// amixer (solo ALSA).

package audio

import (
	"context"
	"errors"
	"math"
	"os"
	"os/exec"
	"strconv"
	"strings"
	"time"

	"corewm/internal/i18n"
)

// Tipi di oggetto.
const (
	Output   = "output"   // uscite (sink)
	Input    = "input"    // ingressi (source)
	Playback = "playback" // app che riproducono
	Record   = "record"   // app che registrano
)

// Default indica il dispositivo predefinito al posto dell'identificativo.
const Default = "@default"

// Port è una porta di un dispositivo (cuffie, altoparlanti, HDMI…).
type Port struct {
	Name        string `json:"name"`
	Description string `json:"description"`
	Available   bool   `json:"available"`
}

// Device è un'uscita o un ingresso.
type Device struct {
	ID          string `json:"id"`
	Name        string `json:"name"`
	Description string `json:"description"`
	Volume      int    `json:"volume"`
	Mute        bool   `json:"mute"`
	Default     bool   `json:"default"`
	Icon        string `json:"icon"` // headphones, bluetooth, hdmi, usb, speaker, mic
	Ports       []Port `json:"ports,omitempty"`
	Port        string `json:"port,omitempty"`
}

// Stream è il flusso di un'app.
type Stream struct {
	ID     string `json:"id"`
	App    string `json:"app"`
	Icon   string `json:"icon,omitempty"`
	Title  string `json:"title,omitempty"`
	Volume int    `json:"volume"`
	Mute   bool   `json:"mute"`
	Device string `json:"device"` // ID del dispositivo collegato
	Paused bool   `json:"paused,omitempty"`
	// PID: il processo dell'app (application.process.id), 0 se non si sa
	PID int `json:"pid,omitempty"`
	// Node: node.name di PipeWire (per riconoscere l'equalizzatore)
	Node string `json:"-"`
}

// Profile è un profilo di una scheda (stereo analogico, HDMI, A2DP…).
type Profile struct {
	Name        string `json:"name"`
	Description string `json:"description"`
	Available   bool   `json:"available"`
}

// Card è una scheda audio con i suoi profili.
type Card struct {
	ID          string    `json:"id"`
	Name        string    `json:"name"`
	Description string    `json:"description"`
	Profile     string    `json:"profile"`
	Profiles    []Profile `json:"profiles"`
}

// State è lo stato completo dell'audio.
type State struct {
	Server   string   `json:"server"` // pipewire, pulseaudio, alsa, "" se assente
	Driver   string   `json:"driver"` // pactl, pipewire, alsa
	Outputs  []Device `json:"outputs"`
	Inputs   []Device `json:"inputs"`
	Playback []Stream `json:"playback"`
	Record   []Stream `json:"record"`
	Cards    []Card   `json:"cards"`
	// Equalizer: l'equalizzatore è acceso sull'uscita predefinita
	Equalizer bool `json:"equalizer"`
	// Error: perché non c'è un server o lo stato non si legge
	Error string `json:"error,omitempty"`
}

// Empty è lo stato senza server, con il motivo.
func Empty(err error) State {
	st := State{Outputs: []Device{}, Inputs: []Device{}, Playback: []Stream{}, Record: []Stream{}, Cards: []Card{}}
	if err != nil {
		st.Error = err.Error()
	}
	return st
}

// Driver controlla un server audio.
type Driver interface {
	Name() string
	State() (State, error)
	SetVolume(kind, id string, percent int) error
	SetMute(kind, id string, mute bool) error
	SetDefault(kind, id string) error
	Move(kind, stream, device string) error
	SetProfile(card, profile string) error
	SetPort(kind, id, port string) error
	// Watch chiama changed a ogni cambio, finché ctx non finisce.
	Watch(ctx context.Context, changed func()) error
}

// ErrNoServer: nessun server audio raggiungibile.
var ErrNoServer = errors.New("no audio server: pactl, wpctl or amixer not available")

// ErrUnsupported: il driver non sa fare l'operazione.
var ErrUnsupported = errors.New("operation not supported by this audio server")

// Detect sceglie il driver: pactl, poi PipeWire nativo, poi ALSA.
// COREWM_AUDIO=pactl|pipewire|alsa impone il driver.
func Detect() (Driver, error) {
	scelto := os.Getenv("COREWM_AUDIO")
	var motivi []string
	for _, x := range []struct {
		nome string
		f    func() (Driver, error)
	}{{"pactl", newPulse}, {"pipewire", newPipewire}, {"alsa", newAlsa}} {
		if scelto != "" && scelto != x.nome {
			continue
		}
		d, err := x.f()
		if err == nil {
			return &equalized{Driver: d}, nil
		}
		// il primo rigo basta (amixer e ALSA ne scrivono parecchi)
		m := strings.TrimSpace(err.Error())
		if i := strings.IndexByte(m, '\n'); i > 0 {
			m = m[:i]
		}
		motivi = append(motivi, m)
	}
	// perché nessuno va: il motivo di ciascun driver
	return nil, errors.New(i18n.Msg(ErrNoServer.Error()) + " (" + strings.Join(motivi, "; ") + ")")
}

// Change è una variazione di volume: assoluta (50) o relativa (+5, -5).
type Change struct {
	Value    int
	Relative bool
}

// ParseChange legge 50, 50%, +5, -5%.
func ParseChange(s string) (Change, error) {
	s = strings.TrimSuffix(strings.TrimSpace(s), "%")
	rel := strings.HasPrefix(s, "+") || strings.HasPrefix(s, "-")
	n, err := strconv.Atoi(s)
	if err != nil || s == "" {
		return Change{}, i18n.Errorf("invalid volume: %s (50, +5, -5)", s)
	}
	return Change{Value: n, Relative: rel}, nil
}

// Apply calcola il nuovo volume, fra 0 e max.
func (c Change) Apply(current, max int) int {
	v := c.Value
	if c.Relative {
		v = current + c.Value
		// un passo in su non supera il limite, ma da sopra non si taglia
		if c.Value > 0 && current <= max && v > max {
			v = max
		}
		if c.Value > 0 && current > max {
			v = current
		}
	}
	if v < 0 {
		v = 0
	}
	if !c.Relative && v > max {
		v = max
	}
	return v
}

// Find cerca un dispositivo o un flusso (anche @default) nello stato.
func Find(st State, kind, id string) (Device, Stream, bool) {
	var list []Device
	switch kind {
	case Output:
		list = st.Outputs
	case Input:
		list = st.Inputs
	case Playback, Record:
		l := st.Playback
		if kind == Record {
			l = st.Record
		}
		for _, s := range l {
			if s.ID == id {
				return Device{}, s, true
			}
		}
		return Device{}, Stream{}, false
	}
	for _, d := range list {
		if d.ID == id || d.Name == id || (id == Default && d.Default) {
			return d, Stream{}, true
		}
	}
	return Device{}, Stream{}, false
}

// Current è il volume e il muto attuali di un oggetto.
func Current(st State, kind, id string) (int, bool, error) {
	d, s, ok := Find(st, kind, id)
	if !ok {
		return 0, false, i18n.Errorf("audio: %s %s not found", kind, id)
	}
	if kind == Playback || kind == Record {
		return s.Volume, s.Mute, nil
	}
	return d.Volume, d.Mute, nil
}

// Resolve trasforma @default (o un nome) nell'ID del dispositivo.
func Resolve(st State, kind, id string) (string, error) {
	d, s, ok := Find(st, kind, id)
	if !ok {
		return "", i18n.Errorf("audio: %s %s not found", kind, id)
	}
	if kind == Playback || kind == Record {
		return s.ID, nil
	}
	return d.ID, nil
}

// ValidKind controlla il tipo.
func ValidKind(kind string, devicesOnly bool) error {
	switch kind {
	case Output, Input:
		return nil
	case Playback, Record:
		if !devicesOnly {
			return nil
		}
	}
	if devicesOnly {
		return i18n.Errorf("audio: output or input")
	}
	return i18n.Errorf("audio: output, input, playback or record")
}

// --- strumenti comuni ---------------------------------------------------

func run(name string, args ...string) ([]byte, error) {
	ctx, cancel := context.WithTimeout(context.Background(), 5*time.Second)
	defer cancel()
	out, err := exec.CommandContext(ctx, name, args...).Output()
	if err != nil {
		var ee *exec.ExitError
		if errors.As(err, &ee) && len(ee.Stderr) > 0 {
			return out, errors.New(name + ": " + strings.TrimSpace(string(ee.Stderr)))
		}
		return out, errors.New(name + ": " + err.Error())
	}
	return out, nil
}

func runQuiet(name string, args ...string) error {
	_, err := run(name, args...)
	return err
}

// iconFor sceglie l'icona di un dispositivo dalle sue proprietà.
func iconFor(input bool, props map[string]string, port string) string {
	ff := strings.ToLower(props["device.form_factor"])
	bus := strings.ToLower(props["device.bus"])
	api := strings.ToLower(props["device.api"])
	p := strings.ToLower(port + " " + props["device.icon_name"] + " " + props["node.name"])
	switch {
	case bus == "bluetooth" || api == "bluez5" || strings.Contains(p, "bluez"):
		return "bluetooth"
	case ff == "headphone" || ff == "headset" || strings.Contains(p, "headphone") || strings.Contains(p, "headset"):
		return "headphones"
	case strings.Contains(p, "hdmi") || strings.Contains(p, "displayport"):
		return "hdmi"
	case bus == "usb":
		return "usb"
	case input || ff == "microphone" || ff == "webcam":
		return "mic"
	}
	return "speaker"
}

// cubic converte il volume lineare di PipeWire nella scala percepita (come wpctl).
func cubic(linear float64) int {
	if linear <= 0 {
		return 0
	}
	return int(math.Round(math.Cbrt(linear) * 100))
}
