// corewmctl — Guido Cauli <guido.cauli@gmail.com>
//
// Driver pactl: PulseAudio e PipeWire attraverso pipewire-pulse (pactl 16 o
// successivo, per l'uscita JSON).

package audio

import (
	"bufio"
	"context"
	"encoding/json"
	"errors"
	"fmt"
	"math"
	"os/exec"
	"sort"
	"strconv"
	"strings"

	"corewm/internal/i18n"
)

type pulse struct{ bin string }

func newPulse() (Driver, error) {
	bin, err := exec.LookPath("pactl")
	if err != nil {
		return nil, errors.New("pactl: " + i18n.Msg("not installed"))
	}
	// serve il server e l'uscita JSON (pactl 16 o successivo)
	if _, err := run(bin, "-f", "json", "info"); err != nil {
		return nil, err
	}
	return &pulse{bin: bin}, nil
}

func (p *pulse) Name() string { return "pactl" }

type pVolume map[string]struct {
	Value        int    `json:"value"`
	ValuePercent string `json:"value_percent"`
}

func (v pVolume) percent() int {
	if len(v) == 0 {
		return 0
	}
	t := 0.0
	for _, c := range v {
		t += float64(c.Value)
	}
	return int(math.Round(t / float64(len(v)) / 65536 * 100))
}

// pactl scrive i numeri a volte come stringhe ("N/A" per i campi vuoti)
type pIndex string

func (x *pIndex) UnmarshalJSON(b []byte) error {
	s := strings.Trim(string(b), `"`)
	if s == "null" || strings.EqualFold(s, "n/a") {
		s = ""
	}
	*x = pIndex(s)
	return nil
}

type pPort struct {
	Name         string `json:"name"`
	Description  string `json:"description"`
	Availability string `json:"availability"`
}

type pDevice struct {
	Index       pIndex            `json:"index"`
	Name        string            `json:"name"`
	Description string            `json:"description"`
	Mute        bool              `json:"mute"`
	Volume      pVolume           `json:"volume"`
	Properties  map[string]string `json:"properties"`
	Ports       []pPort           `json:"ports"`
	ActivePort  *string           `json:"active_port"`
	MonitorOf   pIndex            `json:"monitor_of_sink"`
	Card        pIndex            `json:"card"`
	Sink        pIndex            `json:"sink"`
	Source      pIndex            `json:"source"`
	Corked      bool              `json:"corked"`
}

// le schede hanno "ports" come oggetto (nome → porta), non come elenco
type pCard struct {
	Index      pIndex            `json:"index"`
	Name       string            `json:"name"`
	Properties map[string]string `json:"properties"`
	ActiveProf string            `json:"active_profile"`
	Profiles   map[string]struct {
		Description string `json:"description"`
		Available   bool   `json:"available"`
		Priority    int    `json:"priority"`
	} `json:"profiles"`
}

func (p *pulse) list(what string) ([]pDevice, error) {
	out, err := run(p.bin, "-f", "json", "list", what)
	if err != nil {
		return nil, err
	}
	var l []pDevice
	if err := json.Unmarshal(out, &l); err != nil {
		return nil, fmt.Errorf("pactl list %s: %w", what, err)
	}
	return l, nil
}

func available(a string) bool { return a != "not available" }

func (p *pulse) State() (State, error) {
	out, err := run(p.bin, "-f", "json", "info")
	if err != nil {
		return State{}, err
	}
	var info struct {
		ServerName    string `json:"server_name"`
		DefaultSink   string `json:"default_sink_name"`
		DefaultSource string `json:"default_source_name"`
	}
	if err := json.Unmarshal(out, &info); err != nil {
		return State{}, fmt.Errorf("pactl info: %w", err)
	}
	st := State{Driver: "pactl", Server: "pulseaudio", Outputs: []Device{}, Inputs: []Device{}, Playback: []Stream{}, Record: []Stream{}, Cards: []Card{}}
	if strings.Contains(strings.ToLower(info.ServerName), "pipewire") {
		st.Server = "pipewire"
	}
	dev := func(d pDevice, input bool, def string) Device {
		x := Device{ID: string(d.Index), Name: d.Name, Description: d.Description, Volume: d.Volume.percent(), Mute: d.Mute, Default: d.Name == def}
		if x.Description == "" {
			x.Description = d.Name
		}
		if d.ActivePort != nil {
			x.Port = *d.ActivePort
		}
		for _, pp := range d.Ports {
			x.Ports = append(x.Ports, Port{Name: pp.Name, Description: pp.Description, Available: available(pp.Availability)})
		}
		x.Icon = iconFor(input, d.Properties, x.Port)
		return x
	}
	sinks, err := p.list("sinks")
	if err != nil {
		return st, err
	}
	for _, d := range sinks {
		st.Outputs = append(st.Outputs, dev(d, false, info.DefaultSink))
	}
	sources, err := p.list("sources")
	if err != nil {
		return st, err
	}
	for _, d := range sources {
		// i monitor delle uscite non sono ingressi veri
		if d.MonitorOf != "" || d.Properties["device.class"] == "monitor" {
			continue
		}
		st.Inputs = append(st.Inputs, dev(d, true, info.DefaultSource))
	}
	stream := func(d pDevice, device pIndex) (Stream, bool) {
		pr := d.Properties
		// i misuratori dei mixer (pavucontrol) non sono flussi da mostrare
		if pr["stream.monitor"] == "true" || pr["media.name"] == "Peak detect" || pr["application.id"] == "org.PulseAudio.pavucontrol" {
			return Stream{}, false
		}
		app := pr["application.name"]
		if app == "" {
			app = pr["node.name"]
		}
		icon := pr["application.icon_name"]
		if icon == "" {
			icon = strings.ToLower(pr["application.process.binary"])
		}
		return Stream{ID: string(d.Index), App: app, Icon: icon, Title: pr["media.name"], Volume: d.Volume.percent(), Mute: d.Mute, Device: string(device), Paused: d.Corked, PID: atoiPid(pr["application.process.id"]), Node: pr["node.name"]}, true
	}
	ins, err := p.list("sink-inputs")
	if err != nil {
		return st, err
	}
	for _, d := range ins {
		if s, ok := stream(d, d.Sink); ok {
			st.Playback = append(st.Playback, s)
		}
	}
	outs, err := p.list("source-outputs")
	if err != nil {
		return st, err
	}
	monitors := map[string]bool{}
	for _, d := range sources {
		if d.MonitorOf != "" || d.Properties["device.class"] == "monitor" {
			monitors[string(d.Index)] = true
		}
	}
	for _, d := range outs {
		// registrare il monitor di un'uscita (es. la registrazione dello schermo)
		// resta visibile ma non ha un ingresso da scegliere
		if s, ok := stream(d, d.Source); ok {
			if monitors[s.Device] {
				s.Device = ""
			}
			st.Record = append(st.Record, s)
		}
	}
	// le schede servono solo per i profili: un errore qui non toglie il resto
	if out, err := run(p.bin, "-f", "json", "list", "cards"); err == nil {
		st.Cards = ParsePulseCards(out)
	}
	return st, nil
}

// ParsePulseCards legge "pactl -f json list cards".
func ParsePulseCards(out []byte) []Card {
	var cards []pCard
	if err := json.Unmarshal(out, &cards); err != nil {
		return []Card{}
	}
	res := []Card{}
	for _, c := range cards {
		k := Card{ID: string(c.Index), Name: c.Name, Description: c.Properties["device.description"], Profile: c.ActiveProf}
		if k.Description == "" {
			k.Description = c.Name
		}
		type pr struct {
			Profile
			prio int
		}
		var l []pr
		for n, x := range c.Profiles {
			d := x.Description
			if d == "" {
				d = n
			}
			l = append(l, pr{Profile{Name: n, Description: d, Available: x.Available}, x.Priority})
		}
		sort.Slice(l, func(i, j int) bool {
			if l[i].prio != l[j].prio {
				return l[i].prio > l[j].prio
			}
			return l[i].Name < l[j].Name
		})
		k.Profiles = []Profile{}
		for _, x := range l {
			k.Profiles = append(k.Profiles, x.Profile)
		}
		res = append(res, k)
	}
	return res
}

// oggetto di pactl per tipo
var pulseObj = map[string]string{Output: "sink", Input: "source", Playback: "sink-input", Record: "source-output"}

func (p *pulse) id(kind, id string) string {
	if id == Default {
		if kind == Output {
			return "@DEFAULT_SINK@"
		}
		return "@DEFAULT_SOURCE@"
	}
	return id
}

func (p *pulse) SetVolume(kind, id string, percent int) error {
	return runQuiet(p.bin, "set-"+pulseObj[kind]+"-volume", p.id(kind, id), strconv.Itoa(percent)+"%")
}

func (p *pulse) SetMute(kind, id string, mute bool) error {
	v := "0"
	if mute {
		v = "1"
	}
	return runQuiet(p.bin, "set-"+pulseObj[kind]+"-mute", p.id(kind, id), v)
}

func (p *pulse) SetDefault(kind, id string) error {
	return runQuiet(p.bin, "set-default-"+pulseObj[kind], id)
}

func (p *pulse) Move(kind, stream, device string) error {
	return runQuiet(p.bin, "move-"+pulseObj[kind], stream, device)
}

func (p *pulse) SetProfile(card, profile string) error {
	return runQuiet(p.bin, "set-card-profile", card, profile)
}

func (p *pulse) SetPort(kind, id, port string) error {
	return runQuiet(p.bin, "set-"+pulseObj[kind]+"-port", p.id(kind, id), port)
}

func (p *pulse) Watch(ctx context.Context, changed func()) error {
	c := exec.CommandContext(ctx, p.bin, "subscribe")
	out, err := c.StdoutPipe()
	if err != nil {
		return err
	}
	if err := c.Start(); err != nil {
		return err
	}
	sc := bufio.NewScanner(out)
	for sc.Scan() {
		// "Event 'change' on sink #47": interessano tutti tranne i client
		if l := sc.Text(); !strings.Contains(l, " client ") {
			changed()
		}
	}
	return c.Wait()
}

// atoiPid: il pid di application.process.id (0 se non è un numero)
func atoiPid(v string) int {
	n := 0
	for _, c := range strings.TrimSpace(v) {
		if c < '0' || c > '9' {
			return 0
		}
		n = n*10 + int(c-'0')
		if n > 1<<22 {
			return 0
		}
	}
	return n
}
