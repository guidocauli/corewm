// corewmctl — Guido Cauli <guido.cauli@gmail.com>

package audio

import (
	"encoding/json"
	"os"
	"testing"
)

func TestChange(t *testing.T) {
	casi := []struct {
		in       string
		cur, max int
		atteso   int
	}{
		{"50", 20, 100, 50},
		{"50%", 20, 100, 50},
		{"+5", 98, 100, 100},
		{"+5", 120, 100, 120}, // sopra il limite non sale ma non si taglia
		{"-5", 120, 100, 115},
		{"-10", 3, 100, 0},
		{"200", 10, 150, 150},
	}
	for _, c := range casi {
		ch, err := ParseChange(c.in)
		if err != nil {
			t.Fatalf("%s: %v", c.in, err)
		}
		if v := ch.Apply(c.cur, c.max); v != c.atteso {
			t.Errorf("%s da %d (max %d): %d, atteso %d", c.in, c.cur, c.max, v, c.atteso)
		}
	}
	for _, s := range []string{"", "abc", "+", "5x"} {
		if _, err := ParseChange(s); err == nil {
			t.Errorf("%q accettato", s)
		}
	}
}

func TestAmixer(t *testing.T) {
	mono := `Simple mixer control 'Master',0
  Capabilities: pvolume pvolume-joined pswitch pswitch-joined
  Playback channels: Mono
  Limits: Playback 0 - 87
  Mono: Playback 60 [69%] [-20.25dB] [on]`
	if v, m, ok := ParseAmixer(mono); !ok || v != 69 || m {
		t.Errorf("mono: %d %v %v", v, m, ok)
	}
	stereo := `  Front Left: Playback 40 [60%] [off]
  Front Right: Playback 40 [63%] [off]`
	if v, m, ok := ParseAmixer(stereo); !ok || v != 62 || !m {
		t.Errorf("stereo: %d %v %v", v, m, ok)
	}
	cattura := `  Front Left: Capture 40 [50%] [12.00dB] [on]
  Front Right: Capture 40 [50%] [12.00dB] [off]`
	if v, m, ok := ParseAmixer(cattura); !ok || v != 50 || m {
		t.Errorf("capture: %d %v %v", v, m, ok)
	}
	// senza interruttore non è mai muto
	if _, m, ok := ParseAmixer(`  Mono: Playback 10 [11%]`); !ok || m {
		t.Errorf("senza switch: %v %v", m, ok)
	}
	if _, _, ok := ParseAmixer("nulla"); ok {
		t.Error("testo vuoto accettato")
	}
}

func TestPipewire(t *testing.T) {
	b, err := os.ReadFile("testdata/pw-dump.json")
	if err != nil {
		t.Fatal(err)
	}
	var l []pwObject
	if err := json.Unmarshal(b, &l); err != nil {
		t.Fatal(err)
	}
	// una scheda con due profili
	var dev pwObject
	_ = json.Unmarshal([]byte(`{"id":90,"type":"PipeWire:Interface:Device","info":{"props":{"media.class":"Audio/Device","device.name":"alsa_card.pci","device.description":"Audio interno"},
	"params":{"EnumProfile":[{"index":0,"name":"off","description":"Spento","available":"yes","priority":0},{"index":1,"name":"output:hdmi","description":"HDMI","available":"no","priority":5900},{"index":2,"name":"output:analog-stereo","description":"Stereo analogico","available":"yes","priority":6500}],
	"Profile":[{"index":2,"name":"output:analog-stereo"}]}}}`), &dev)
	l = append(l, dev)
	st := ParsePipewire(l)
	if len(st.Outputs) != 2 || len(st.Inputs) != 1 || len(st.Playback) != 1 || len(st.Record) != 1 {
		t.Fatalf("conteggi: %+v", st)
	}
	def := ""
	for _, d := range st.Outputs {
		if d.Default {
			def = d.Name
		}
	}
	if def != "cuffie" {
		t.Errorf("uscita predefinita %q", def)
	}
	if st.Playback[0].PID == 0 {
		t.Errorf("pid della riproduzione: %+v", st.Playback[0])
	}
	if st.Playback[0].App != "Musica" || st.Playback[0].Device == "" {
		t.Errorf("riproduzione: %+v", st.Playback[0])
	}
	if d, _, ok := Find(st, Output, st.Playback[0].Device); !ok || d.Name != "casse" {
		t.Errorf("la musica va su %+v", d)
	}
	if !st.Inputs[0].Default || st.Inputs[0].Icon != "mic" {
		t.Errorf("ingresso: %+v", st.Inputs[0])
	}
	if len(st.Cards) != 1 || st.Cards[0].Profile != "output:analog-stereo" || st.Cards[0].Profiles[0].Name != "output:analog-stereo" || st.Cards[0].Profiles[1].Available {
		t.Errorf("schede: %+v", st.Cards)
	}
}

func TestFind(t *testing.T) {
	st := State{Outputs: []Device{{ID: "1", Name: "a"}, {ID: "2", Name: "b", Default: true}}, Playback: []Stream{{ID: "9", Volume: 40}}}
	if id, _ := Resolve(st, Output, Default); id != "2" {
		t.Errorf("@default: %s", id)
	}
	if id, _ := Resolve(st, Output, "a"); id != "1" {
		t.Errorf("per nome: %s", id)
	}
	if v, _, err := Current(st, Playback, "9"); err != nil || v != 40 {
		t.Errorf("flusso: %d %v", v, err)
	}
	if _, _, err := Current(st, Input, Default); err == nil {
		t.Error("ingresso inesistente trovato")
	}
}

func TestIcone(t *testing.T) {
	casi := map[string]map[string]string{
		"bluetooth":  {"device.api": "bluez5"},
		"headphones": {"device.form_factor": "headphone"},
		"hdmi":       {"node.name": "alsa_output.pci-0000_00_1f.3.hdmi-stereo"},
		"usb":        {"device.bus": "usb"},
		"speaker":    {},
	}
	for atteso, p := range casi {
		if i := iconFor(false, p, ""); i != atteso {
			t.Errorf("%v: %s, atteso %s", p, i, atteso)
		}
	}
	if iconFor(true, map[string]string{}, "") != "mic" {
		t.Error("ingresso senza icona mic")
	}
	if iconFor(false, map[string]string{}, "analog-output-headphones") != "headphones" {
		t.Error("porta cuffie")
	}
}

// JSON come lo scrive pactl su una macchina vera (scheda ALSA con porte)
func TestPulseReale(t *testing.T) {
	schede := []byte(`[{"index":45,"name":"alsa_card.pci-0000_00_1f.3","driver":"alsa","owner_module":"n/a",
	"properties":{"device.description":"Audio interno","device.bus":"pci"},
	"profiles":{"off":{"description":"Spento","sinks":0,"sources":0,"priority":0,"available":true},
	"output:analog-stereo+input:analog-stereo":{"description":"Duplex stereo analogico","sinks":1,"sources":1,"priority":6565,"available":true},
	"output:hdmi-stereo":{"description":"Uscita digitale stereo (HDMI)","sinks":1,"sources":0,"priority":5900,"available":false}},
	"active_profile":"output:analog-stereo+input:analog-stereo",
	"ports":{"analog-output-speaker":{"description":"Altoparlanti","type":"Speaker","priority":10000,"latency_offset":"0 usec","availability_group":"","availability":"availability unknown","properties":{},"profiles":["output:analog-stereo+input:analog-stereo"]}}}]`)
	c := ParsePulseCards(schede)
	if len(c) != 1 || c[0].Description != "Audio interno" || c[0].Profile != "output:analog-stereo+input:analog-stereo" ||
		len(c[0].Profiles) != 3 || c[0].Profiles[0].Name != "output:analog-stereo+input:analog-stereo" || c[0].Profiles[1].Available {
		t.Fatalf("schede: %+v", c)
	}
	uscite := []byte(`[{"index":56,"state":"SUSPENDED","name":"alsa_output.pci-0000_00_1f.3.analog-stereo","description":"Audio interno Stereo analogico",
	"driver":"PipeWire","sample_specification":"s32le 2ch 48000Hz","channel_map":"front-left,front-right","owner_module":4294967295,"mute":false,
	"volume":{"front-left":{"value":39321,"value_percent":"60%","db":"-13,31 dB"},"front-right":{"value":39321,"value_percent":"60%","db":"-13,31 dB"}},
	"balance":0,"base_volume":{"value":65536,"value_percent":"100%","db":"0,00 dB"},"monitor_source":"alsa_output.pci-0000_00_1f.3.analog-stereo.monitor",
	"latency":{"actual":0,"configured":0},"flags":["HARDWARE","HW_MUTE_CTRL","HW_VOLUME_CTRL","DECIBEL_VOLUME","LATENCY"],
	"properties":{"device.form_factor":"internal","device.bus":"pci","node.name":"alsa_output.pci-0000_00_1f.3.analog-stereo"},
	"ports":[{"name":"analog-output-speaker","description":"Altoparlanti","type":"Speaker","priority":10000,"availability_group":"Legacy 1","availability":"availability unknown"},
	{"name":"analog-output-headphones","description":"Cuffie","type":"Headphones","priority":9900,"availability_group":"Legacy 2","availability":"not available"}],
	"active_port":"analog-output-speaker","formats":["pcm"],"card":45}]`)
	var l []pDevice
	if err := json.Unmarshal(uscite, &l); err != nil {
		t.Fatal(err)
	}
	if l[0].Volume.percent() != 60 || len(l[0].Ports) != 2 || available(l[0].Ports[1].Availability) || l[0].Card != "45" {
		t.Fatalf("uscita: %+v", l[0])
	}
	ingressi := []byte(`[{"index":57,"name":"alsa_output.x.monitor","monitor_of_sink":"alsa_output.x","mute":false,"volume":{},"properties":{"device.class":"monitor"},"ports":[],"active_port":null},
	{"index":58,"name":"alsa_input.x","monitor_of_sink":"n/a","mute":true,"volume":{"mono":{"value":65536}},"properties":{},"ports":[],"active_port":null}]`)
	l = nil
	if err := json.Unmarshal(ingressi, &l); err != nil {
		t.Fatal(err)
	}
	if l[0].MonitorOf == "" || l[1].MonitorOf != "" || l[1].Volume.percent() != 100 {
		t.Fatalf("ingressi: %+v", l)
	}
}
