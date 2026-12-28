// corewmctl — Guido Cauli <guido.cauli@gmail.com>
//
// Driver PipeWire nativo (senza pipewire-pulse): lo stato da pw-dump, i
// comandi da wpctl e pw-metadata.

package audio

import (
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"os/exec"
	"sort"
	"strconv"
	"strings"

	"corewm/internal/i18n"
)

type pipewire struct{ dump, wpctl, meta string }

func newPipewire() (Driver, error) {
	d, err1 := exec.LookPath("pw-dump")
	w, err2 := exec.LookPath("wpctl")
	switch {
	case err2 != nil:
		return nil, errors.New("wpctl: " + i18n.Msg("not installed"))
	case err1 != nil:
		return nil, errors.New("pw-dump: " + i18n.Msg("not installed"))
	}
	m, _ := exec.LookPath("pw-metadata")
	if _, err := run(w, "status"); err != nil {
		return nil, err
	}
	return &pipewire{dump: d, wpctl: w, meta: m}, nil
}

func (p *pipewire) Name() string { return "pipewire" }

type pwProfile struct {
	Index       int    `json:"index"`
	Name        string `json:"name"`
	Description string `json:"description"`
	Available   string `json:"available"`
	Priority    int    `json:"priority"`
}

type pwObject struct {
	ID       int    `json:"id"`
	Type     string `json:"type"`
	Metadata []struct {
		Subject int             `json:"subject"`
		Key     string          `json:"key"`
		Value   json.RawMessage `json:"value"`
	} `json:"metadata"`
	Props map[string]any `json:"props"`
	Info  *struct {
		Props      map[string]any `json:"props"`
		OutputNode int            `json:"output-node-id"`
		InputNode  int            `json:"input-node-id"`
		Params     struct {
			Props []struct {
				ChannelVolumes []float64 `json:"channelVolumes"`
				Mute           *bool     `json:"mute"`
			} `json:"Props"`
			EnumProfile []pwProfile `json:"EnumProfile"`
			Profile     []pwProfile `json:"Profile"`
		} `json:"params"`
	} `json:"info"`
}

func (o pwObject) props() map[string]string {
	m := map[string]string{}
	if o.Info == nil {
		return m
	}
	for k, v := range o.Info.Props {
		switch x := v.(type) {
		case string:
			m[k] = x
		case float64:
			m[k] = strconv.FormatFloat(x, 'f', -1, 64)
		case bool:
			m[k] = strconv.FormatBool(x)
		}
	}
	return m
}

func (o pwObject) volume() (int, bool) {
	if o.Info == nil || len(o.Info.Params.Props) == 0 {
		return 0, false
	}
	vol, mute, n := 0.0, false, 0
	for _, p := range o.Info.Params.Props {
		if len(p.ChannelVolumes) > 0 && n == 0 {
			for _, c := range p.ChannelVolumes {
				vol += c
			}
			vol /= float64(len(p.ChannelVolumes))
			n = 1
		}
		if p.Mute != nil {
			mute = *p.Mute
		}
	}
	return cubic(vol), mute
}

func (p *pipewire) objects() ([]pwObject, error) {
	out, err := run(p.dump)
	if err != nil {
		return nil, err
	}
	var l []pwObject
	if err := json.Unmarshal(out, &l); err != nil {
		return nil, fmt.Errorf("pw-dump: %w", err)
	}
	return l, nil
}

// ParsePipewire costruisce lo stato dall'uscita di pw-dump (anche per i test).
func ParsePipewire(l []pwObject) State {
	st := State{Driver: "pipewire", Server: "pipewire", Outputs: []Device{}, Inputs: []Device{}, Playback: []Stream{}, Record: []Stream{}, Cards: []Card{}}
	defaults := map[string]string{}
	links := map[int]int{}   // stream in riproduzione → uscita
	linksIn := map[int]int{} // stream in registrazione ← ingresso
	for _, o := range l {
		switch {
		case strings.HasSuffix(o.Type, "Metadata") && o.Props != nil && o.Props["metadata.name"] == "default":
			for _, m := range o.Metadata {
				if m.Subject != 0 {
					continue
				}
				var v struct {
					Name string `json:"name"`
				}
				if json.Unmarshal(m.Value, &v) == nil && v.Name != "" {
					defaults[m.Key] = v.Name
				}
			}
		case strings.HasSuffix(o.Type, "Link") && o.Info != nil:
			links[o.Info.OutputNode] = o.Info.InputNode
			linksIn[o.Info.InputNode] = o.Info.OutputNode
		}
	}
	for _, o := range l {
		pr := o.props()
		id := strconv.Itoa(o.ID)
		switch {
		case strings.HasSuffix(o.Type, "Node"):
			class := pr["media.class"]
			vol, mute := o.volume()
			desc := pr["node.description"]
			if desc == "" {
				desc = pr["node.nick"]
			}
			if desc == "" {
				desc = pr["node.name"]
			}
			switch {
			case class == "Audio/Sink" || class == "Audio/Duplex":
				st.Outputs = append(st.Outputs, Device{ID: id, Name: pr["node.name"], Description: desc, Volume: vol, Mute: mute,
					Default: pr["node.name"] == defaults["default.audio.sink"], Icon: iconFor(false, pr, "")})
			case strings.HasPrefix(class, "Audio/Source"):
				st.Inputs = append(st.Inputs, Device{ID: id, Name: pr["node.name"], Description: desc, Volume: vol, Mute: mute,
					Default: pr["node.name"] == defaults["default.audio.source"], Icon: iconFor(true, pr, "")})
			case class == "Stream/Output/Audio" || class == "Stream/Input/Audio":
				if pr["stream.monitor"] == "true" {
					continue
				}
				app := pr["application.name"]
				if app == "" {
					app = pr["node.name"]
				}
				icon := pr["application.icon_name"]
				if icon == "" {
					icon = strings.ToLower(pr["application.process.binary"])
				}
				s := Stream{ID: id, App: app, Icon: icon, Title: pr["media.name"], Volume: vol, Mute: mute, PID: atoiPid(pr["application.process.id"]), Node: pr["node.name"]}
				if class == "Stream/Output/Audio" {
					if d, ok := links[o.ID]; ok {
						s.Device = strconv.Itoa(d)
					}
					st.Playback = append(st.Playback, s)
				} else {
					if d, ok := linksIn[o.ID]; ok {
						s.Device = strconv.Itoa(d)
					}
					st.Record = append(st.Record, s)
				}
			}
		case strings.HasSuffix(o.Type, "Device") && pr["media.class"] == "Audio/Device":
			c := Card{ID: id, Name: pr["device.name"], Description: pr["device.description"], Profiles: []Profile{}}
			if c.Description == "" {
				c.Description = pr["device.nick"]
			}
			if c.Description == "" {
				c.Description = c.Name
			}
			if o.Info != nil {
				if len(o.Info.Params.Profile) > 0 {
					c.Profile = o.Info.Params.Profile[0].Name
				}
				ps := append([]pwProfile(nil), o.Info.Params.EnumProfile...)
				sort.SliceStable(ps, func(i, j int) bool { return ps[i].Priority > ps[j].Priority })
				for _, x := range ps {
					d := x.Description
					if d == "" {
						d = x.Name
					}
					c.Profiles = append(c.Profiles, Profile{Name: x.Name, Description: d, Available: x.Available != "no"})
				}
			}
			st.Cards = append(st.Cards, c)
		}
	}
	// gli stream collegati a qualcosa che non è un dispositivo (es. un altro stream)
	known := map[string]bool{}
	for _, d := range st.Outputs {
		known[d.ID] = true
	}
	for _, d := range st.Inputs {
		known[d.ID] = true
	}
	for i := range st.Playback {
		if !known[st.Playback[i].Device] {
			st.Playback[i].Device = ""
		}
	}
	for i := range st.Record {
		if !known[st.Record[i].Device] {
			st.Record[i].Device = ""
		}
	}
	return st
}

func (p *pipewire) State() (State, error) {
	l, err := p.objects()
	if err != nil {
		return State{}, err
	}
	return ParsePipewire(l), nil
}

func (p *pipewire) target(kind, id string) string {
	if id == Default {
		if kind == Output {
			return "@DEFAULT_AUDIO_SINK@"
		}
		return "@DEFAULT_AUDIO_SOURCE@"
	}
	return id
}

func (p *pipewire) SetVolume(kind, id string, percent int) error {
	return runQuiet(p.wpctl, "set-volume", p.target(kind, id), strconv.FormatFloat(float64(percent)/100, 'f', 2, 64))
}

func (p *pipewire) SetMute(kind, id string, mute bool) error {
	v := "0"
	if mute {
		v = "1"
	}
	return runQuiet(p.wpctl, "set-mute", p.target(kind, id), v)
}

func (p *pipewire) SetDefault(kind, id string) error {
	return runQuiet(p.wpctl, "set-default", id)
}

func (p *pipewire) Move(kind, stream, device string) error {
	if p.meta == "" {
		return ErrUnsupported
	}
	l, err := p.objects()
	if err != nil {
		return err
	}
	st := ParsePipewire(l)
	dk := Output
	if kind == Record {
		dk = Input
	}
	d, _, ok := Find(st, dk, device)
	if !ok {
		return i18n.Errorf("audio: %s %s not found", dk, device)
	}
	// come pipewire-pulse: sul predefinito lo stream torna a seguirlo (-1),
	// altrimenti si fissa al nodo (id e numero di serie)
	nodo, serie := "-1", "-1"
	if !d.Default {
		nodo = d.ID
		for _, o := range l {
			if strconv.Itoa(o.ID) == d.ID {
				serie = o.props()["object.serial"]
			}
		}
		if serie == "" || serie == "-1" {
			serie = d.ID
		}
	}
	if err := runQuiet(p.meta, "-n", "default", "--", stream, "target.node", nodo, "Spa:Id"); err != nil {
		return err
	}
	return runQuiet(p.meta, "-n", "default", "--", stream, "target.object", serie, "Spa:Id")
}

func (p *pipewire) SetProfile(card, profile string) error {
	l, err := p.objects()
	if err != nil {
		return err
	}
	for _, o := range l {
		if strconv.Itoa(o.ID) != card || o.Info == nil {
			continue
		}
		for _, x := range o.Info.Params.EnumProfile {
			if x.Name == profile || strconv.Itoa(x.Index) == profile {
				return runQuiet(p.wpctl, "set-profile", card, strconv.Itoa(x.Index))
			}
		}
	}
	return i18n.Errorf("audio: profile %s not found", profile)
}

func (p *pipewire) SetPort(kind, id, port string) error { return ErrUnsupported }

func (p *pipewire) Watch(ctx context.Context, changed func()) error {
	c := exec.CommandContext(ctx, p.dump, "-m", "-N")
	out, err := c.StdoutPipe()
	if err != nil {
		return err
	}
	if err := c.Start(); err != nil {
		return err
	}
	buf := make([]byte, 32*1024)
	for {
		// ogni blocco scritto da pw-dump -m è un cambio del grafo
		if _, err := out.Read(buf); err != nil {
			break
		}
		changed()
	}
	return c.Wait()
}
