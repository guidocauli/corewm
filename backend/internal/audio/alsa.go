// corewmctl — Guido Cauli <guido.cauli@gmail.com>
//
// Driver ALSA (senza server audio): i controlli Master e Capture della
// scheda predefinita, con amixer.

package audio

import (
	"context"
	"errors"
	"os"
	"os/exec"
	"regexp"
	"strconv"
	"strings"
	"time"

	"corewm/internal/i18n"
)

type alsa struct{ bin string }

func newAlsa() (Driver, error) {
	bin, err := exec.LookPath("amixer")
	if err != nil {
		return nil, errors.New("amixer: " + i18n.Msg("not installed"))
	}
	if _, err := run(bin, "-M", "sget", "Master"); err != nil {
		return nil, err
	}
	return &alsa{bin: bin}, nil
}

func (a *alsa) Name() string { return "alsa" }

var reCanale = regexp.MustCompile(`(Playback|Capture)\s+-?\d+\s+\[(\d+)%\](?:.*\[(on|off)\])?`)

// ParseAmixer legge volume e stato da "amixer -M sget CONTROLLO".
func ParseAmixer(out string) (vol int, mute bool, ok bool) {
	tot, n, acceso := 0, 0, false
	interruttore := false
	for _, l := range strings.Split(out, "\n") {
		m := reCanale.FindStringSubmatch(l)
		if m == nil {
			continue
		}
		p, _ := strconv.Atoi(m[2])
		tot += p
		n++
		if m[3] != "" {
			interruttore = true
			if m[3] == "on" {
				acceso = true
			}
		}
	}
	if n == 0 {
		return 0, false, false
	}
	return (tot + n/2) / n, interruttore && !acceso, true
}

// nome della prima scheda, da /proc/asound/cards
func alsaCard() string {
	b, err := os.ReadFile("/proc/asound/cards")
	if err != nil {
		return ""
	}
	for _, l := range strings.Split(string(b), "\n") {
		if i := strings.Index(l, " - "); i >= 0 {
			return strings.TrimSpace(l[i+3:])
		}
	}
	return ""
}

func (a *alsa) State() (State, error) {
	st := State{Driver: "alsa", Server: "alsa", Outputs: []Device{}, Inputs: []Device{}, Playback: []Stream{}, Record: []Stream{}, Cards: []Card{}}
	scheda := alsaCard()
	desc := func(s string) string {
		if scheda != "" {
			return scheda + " · " + s
		}
		return s
	}
	out, err := run(a.bin, "-M", "sget", "Master")
	if err != nil {
		return st, err
	}
	if v, m, ok := ParseAmixer(string(out)); ok {
		st.Outputs = append(st.Outputs, Device{ID: "Master", Name: "Master", Description: desc("Master"), Volume: v, Mute: m, Default: true, Icon: "speaker"})
	}
	if out, err := run(a.bin, "-M", "sget", "Capture"); err == nil {
		if v, m, ok := ParseAmixer(string(out)); ok {
			st.Inputs = append(st.Inputs, Device{ID: "Capture", Name: "Capture", Description: desc("Capture"), Volume: v, Mute: m, Default: true, Icon: "mic"})
		}
	}
	return st, nil
}

func (a *alsa) control(kind, id string) (string, error) {
	switch {
	case kind == Output && (id == Default || id == "Master"):
		return "Master", nil
	case kind == Input && (id == Default || id == "Capture"):
		return "Capture", nil
	}
	return "", ErrUnsupported
}

func (a *alsa) SetVolume(kind, id string, percent int) error {
	c, err := a.control(kind, id)
	if err != nil {
		return err
	}
	if percent > 100 {
		percent = 100
	}
	return runQuiet(a.bin, "-q", "-M", "sset", c, strconv.Itoa(percent)+"%")
}

func (a *alsa) SetMute(kind, id string, mute bool) error {
	c, err := a.control(kind, id)
	if err != nil {
		return err
	}
	v := "unmute"
	switch {
	case c == "Capture" && mute:
		v = "nocap"
	case c == "Capture":
		v = "cap"
	case mute:
		v = "mute"
	}
	return runQuiet(a.bin, "-q", "sset", c, v)
}

func (a *alsa) SetDefault(kind, id string) error        { return ErrUnsupported }
func (a *alsa) Move(kind, stream, device string) error  { return ErrUnsupported }
func (a *alsa) SetProfile(card, profile string) error   { return ErrUnsupported }
func (a *alsa) SetPort(kind, id, port string) error     { return ErrUnsupported }

// ALSA non avvisa dei cambi: si guarda ogni secondo (chi chiama confronta)
func (a *alsa) Watch(ctx context.Context, changed func()) error {
	t := time.NewTicker(time.Second)
	defer t.Stop()
	for {
		select {
		case <-ctx.Done():
			return nil
		case <-t.C:
			changed()
		}
	}
}
