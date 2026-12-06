// Core:WM — Guido Cauli — Licenza GPL-3.0
package themes

import (
	"math"
	"os"
	"path/filepath"
	"testing"
)

func TestNormalize(t *testing.T) {
	var x Theme
	x.Colors.Background = "#ABCDEF"
	x.Colors.Accent = "rosso"
	x.Shapes.Gap = 500
	x.Shapes.Line = 0
	x.Shapes.Bevel = -3
	x.Shapes.AnimationMs = 99999
	x.Shapes.Transparency = math.NaN()
	x.Twin = "../x"
	Normalize(&x)
	if x.Colors.Background != "#abcdef" || x.Colors.Accent != "#19f0ff" {
		t.Fatalf("colori: %q %q", x.Colors.Background, x.Colors.Accent)
	}
	if x.Shapes.Gap != MaxGap || x.Shapes.Line != 1 || x.Shapes.Bevel != 0 || x.Shapes.AnimationMs != MaxAnimationMs || x.Shapes.Transparency != 0 {
		t.Fatalf("forme: %+v", x.Shapes)
	}
	if x.Twin != "" || x.Chars.Mono == "" || x.Scheme != Light {
		t.Fatalf("gemello %q, mono %q, schema %q", x.Twin, x.Chars.Mono, x.Scheme)
	}
}

func TestPutAndImport(t *testing.T) {
	dir := t.TempDir()
	base, err := Load(dir, "tensor")
	if err != nil || !base.Builtin {
		t.Fatal(err, base.Builtin)
	}
	if _, err := Put(dir, "tensor", base); err == nil {
		t.Fatal("un tema di serie non si sovrascrive")
	}
	base.Title = "Tensor"
	a, err := Put(dir, "", base)
	if err != nil || a.Name != "tensor-2" || !a.User {
		t.Fatalf("%v %q", err, a.Name)
	}
	b, err := Put(dir, "", base)
	if err != nil || b.Name != "tensor-3" {
		t.Fatalf("%v %q", err, b.Name)
	}
	// stesso nome esplicito: si sovrascrive
	base.Colors.Accent = "#123456"
	c, err := Put(dir, "tensor-2", base)
	if err != nil || c.Colors.Accent != "#123456" {
		t.Fatalf("%v %q", err, c.Colors.Accent)
	}
	f := filepath.Join(t.TempDir(), "x.toml")
	if err := Export(dir, "tensor-2", f, nil); err != nil {
		t.Fatal(err)
	}
	d, err := Import(dir, f, false)
	if err != nil || d.Name != "tensor-2-2" || d.Colors.Accent != "#123456" {
		t.Fatalf("%v %q %q", err, d.Name, d.Colors.Accent)
	}
	e, err := Import(dir, f, true)
	if err != nil || e.Name != "tensor-2" {
		t.Fatalf("%v %q", err, e.Name)
	}
	// un file non TOML
	bad := filepath.Join(t.TempDir(), "bad.toml")
	os.WriteFile(bad, []byte("[[[["), 0o644)
	if _, err := Import(dir, bad, false); err == nil {
		t.Fatal("file non valido accettato")
	}
}
