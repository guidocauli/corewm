// corewmctl — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
package main

import (
	"image"
	"image/color"
	"image/png"
	"os"
	"path/filepath"
	"testing"
)

func scrivi(t *testing.T, p, v string) {
	t.Helper()
	if err := os.MkdirAll(filepath.Dir(p), 0o755); err != nil {
		t.Fatal(err)
	}
	if err := os.WriteFile(p, []byte(v), 0o644); err != nil {
		t.Fatal(err)
	}
}

func TestBacklightScelta(t *testing.T) {
	r := t.TempDir()
	t.Setenv("COREWM_SYSFS", r)
	scrivi(t, r+"/class/backlight/acpi_video0/max_brightness", "15")
	scrivi(t, r+"/class/backlight/acpi_video0/brightness", "7")
	scrivi(t, r+"/class/backlight/acpi_video0/type", "firmware")
	scrivi(t, r+"/class/backlight/intel_backlight/max_brightness", "96000")
	scrivi(t, r+"/class/backlight/intel_backlight/brightness", "48000")
	scrivi(t, r+"/class/backlight/intel_backlight/type", "raw")
	d, err := findBacklight()
	if err != nil || d.Name != "acpi_video0" {
		t.Fatalf("scelta: %+v %v", d, err)
	}
	// firmware sparito: resta raw
	os.RemoveAll(r + "/class/backlight/acpi_video0")
	d, _ = findBacklight()
	if d.Name != "intel_backlight" || percentOf(d.Value, d.Max) != 50 {
		t.Fatalf("raw: %+v", d)
	}
	for _, c := range []struct {
		req  string
		want int
	}{{"+5", 52800}, {"-60", 960}, {"30", 28800}, {"0", 960}, {"150", 96000}} {
		v, err := newLightValue(d, c.req, 0)
		if err != nil || v != c.want {
			t.Errorf("%s: %d %v, voluto %d", c.req, v, err, c.want)
		}
	}
	if _, err := newLightValue(d, "abc", 0); err == nil {
		t.Error("abc accettato")
	}
	// scrittura nel file (il /sys finto non passa da logind)
	via, err := setLight(d, 1000)
	if err != nil || via != "sysfs" {
		t.Fatal(via, err)
	}
	if v, _ := readInt(r + "/class/backlight/intel_backlight/brightness"); v != 1000 {
		t.Fatal("non scritto", v)
	}
}

func TestTastieraLivelli(t *testing.T) {
	r := t.TempDir()
	t.Setenv("COREWM_SYSFS", r)
	scrivi(t, r+"/class/leds/tpacpi::kbd_backlight/max_brightness", "2")
	scrivi(t, r+"/class/leds/tpacpi::kbd_backlight/brightness", "1")
	d, err := findKbdLight()
	if err != nil {
		t.Fatal(err)
	}
	if v, _ := newLightValue(d, "+5", 0); v != 2 {
		t.Error("su", v)
	}
	if v, _ := newLightValue(d, "-5", 0); v != 0 {
		t.Error("giù", v)
	}
	if v, _ := newLightValue(d, "toggle", 0); v != 0 {
		t.Error("toggle spento", v)
	}
	d.Value = 0
	if v, _ := newLightValue(d, "toggle", 1); v != 1 {
		t.Error("toggle riacceso", v)
	}
}

func TestRadio(t *testing.T) {
	r := t.TempDir()
	t.Setenv("COREWM_SYSFS", r)
	for i, ty := range []string{"wlan", "bluetooth"} {
		d := filepath.Join(r, "class/rfkill", "rfkill"+string(rune('0'+i)))
		scrivi(t, d+"/type", ty)
		scrivi(t, d+"/name", ty+"0")
		scrivi(t, d+"/soft", "0")
		scrivi(t, d+"/hard", "0")
	}
	s := radioStateOf(readRadios())
	if s.Airplane || s.Wifi == nil || !*s.Wifi || s.Bluetooth == nil || !*s.Bluetooth {
		t.Fatalf("iniziale: %+v", s)
	}
	if _, err := setRadio("all", true); err != nil {
		t.Fatal(err)
	}
	if s = radioStateOf(readRadios()); !s.Airplane {
		t.Fatalf("aereo: %+v", s)
	}
	if _, err := setRadio("bluetooth", false); err != nil {
		t.Fatal(err)
	}
	if s = radioStateOf(readRadios()); s.Airplane || !*s.Bluetooth || *s.Wifi {
		t.Fatalf("solo bt: %+v", s)
	}
	if radioStateOf(nil).Airplane {
		t.Error("senza radio non è modalità aereo")
	}
}

func TestModalitaMonitor(t *testing.T) {
	s := func(v string) *string { return &v }
	l := []monitorInfo{{Name: "eDP-1", Active: true}, {Name: "HDMI-A-1", Active: true}}
	if m := currentOutputMode(l); m != "extend" {
		t.Error(m)
	}
	l[1].Mirror = s("eDP-1")
	if m := currentOutputMode(l); m != "duplicate" {
		t.Error(m)
	}
	l[1].Mirror = nil
	l[0].Active = false
	if m := currentOutputMode(l); m != "external" {
		t.Error(m)
	}
	c, err := outputModeChanges(l, "duplicate", "")
	if err != nil || c[1]["mirror"] != "eDP-1" || c[0]["mirror"] != "" || c[0]["active"] != true {
		t.Fatalf("duplica: %v %v", c, err)
	}
	c, _ = outputModeChanges(l, "internal", "")
	if c[0]["active"] != true || c[1]["active"] != false {
		t.Fatalf("interno: %v", c)
	}
	// due esterni: solo estesa e duplicata, sorgente il principale
	l2 := []monitorInfo{{Name: "DP-1", Active: true}, {Name: "DP-2", Active: true}}
	if a := availableOutputModes(l2); len(a) != 2 {
		t.Error(a)
	}
	if _, err := outputModeChanges(l2, "internal", ""); err == nil {
		t.Error("interno senza pannello")
	}
	c, _ = outputModeChanges(l2, "duplicate", "DP-2")
	if c[0]["mirror"] != "DP-2" || c[1]["mirror"] != "" {
		t.Fatalf("principale: %v", c)
	}
	if a := availableOutputModes(l2[:1]); len(a) != 0 {
		t.Error("un monitor", a)
	}
}

func TestRitaglio(t *testing.T) {
	d := t.TempDir()
	// immagine 200×100 per un monitor logico 100×50 (scala 2)
	img := image.NewRGBA(image.Rect(0, 0, 200, 100))
	for y := 0; y < 100; y++ {
		for x := 0; x < 200; x++ {
			img.Set(x, y, color.RGBA{uint8(x), uint8(y), 0, 255})
		}
	}
	f, _ := os.Create(d + "/f.png")
	png.Encode(f, img)
	f.Close()
	r, err := parseGeometry("10,5", "20x10")
	if err != nil {
		t.Fatal(err)
	}
	w, h, err := cropPNG(d+"/f.png", r, 100, 50, d+"/o.png")
	if err != nil || w != 40 || h != 20 {
		t.Fatal(w, h, err)
	}
	g, _ := os.Open(d + "/o.png")
	o, _ := png.Decode(g)
	g.Close()
	if cr, cg, _, _ := o.At(0, 0).RGBA(); cr>>8 != 20 || cg>>8 != 10 {
		t.Fatal("origine sbagliata", cr>>8, cg>>8)
	}
	if _, _, err := cropPNG(d+"/f.png", image.Rect(500, 500, 600, 600), 100, 50, d+"/x.png"); err == nil {
		t.Error("fuori dallo schermo accettato")
	}
	if _, err := parseGeometry("1,2", "0x5"); err == nil {
		t.Error("larghezza 0")
	}
}
