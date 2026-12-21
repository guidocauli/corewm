// corewmctl — Guido Cauli <guido.cauli@gmail.com>
package main

import (
	"testing"

	"github.com/godbus/dbus/v5"
)

func TestLauncherEntry(t *testing.T) {
	st := map[string]*launcherRaw{}
	launcherApply(st, "application://firefox.desktop", map[string]dbus.Variant{
		"progress": dbus.MakeVariant(0.5), "progress-visible": dbus.MakeVariant(true),
		"count": dbus.MakeVariant(int64(3)),
	})
	v := launcherView(st)
	e, ok := v["firefox.desktop"]
	if !ok || e.Progress == nil || *e.Progress != 0.5 || e.Count != nil {
		t.Fatalf("%+v", v)
	}
	// solo le proprietà presenti cambiano
	launcherApply(st, "application://firefox.desktop", map[string]dbus.Variant{"count-visible": dbus.MakeVariant(true)})
	if e := launcherView(st)["firefox.desktop"]; e.Count == nil || *e.Count != 3 || e.Progress == nil {
		t.Fatalf("%+v", e)
	}
	launcherApply(st, "application://firefox.desktop", map[string]dbus.Variant{
		"count-visible": dbus.MakeVariant(false), "progress-visible": dbus.MakeVariant(false)})
	if _, ok := launcherView(st)["firefox.desktop"]; ok {
		t.Fatal("ancora visibile")
	}
	launcherApply(st, "application://x.desktop", map[string]dbus.Variant{"progress": dbus.MakeVariant(7.0), "progress-visible": dbus.MakeVariant(true)})
	if p := launcherView(st)["x.desktop"].Progress; p == nil || *p != 1 {
		t.Fatal("avanzamento oltre 1")
	}
}
