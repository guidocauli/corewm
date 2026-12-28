// compat.go — Guido Cauli <guido.cauli@gmail.com>
//
// Lettura dei corewm.toml delle versioni precedenti (chiavi e valori in
// italiano) e dei vecchi nomi dei file nella cartella di configurazione.

package config

import (
	"strconv"
	"strings"

	"corewm/internal/compat"
)

type schema = compat.Schema

func enum() *schema { return &schema{Values: true} }

// fileValues traduce i valori di [file] ("data" vale come ordinamento per data).
func fileValue(v string) string {
	if v == "data" {
		return "date"
	}
	return compat.Value(v)
}

// workspaceKey traduce le chiavi di [spazi]: tasto_centrale, N.nome, N.disposizione.
func workspaceKey(k string) string {
	if k == "tasto_centrale" {
		return "middle_click"
	}
	if n, f, ok := strings.Cut(k, "."); ok {
		return n + "." + compat.Key(f)
	}
	return k
}

// workspaceValues: i valori enumerati di [spazi] (i nomi restano come sono).
func workspaceValues() map[string]*schema {
	m := map[string]*schema{"monitor": enum(), "middle_click": enum()}
	for n := 1; n <= 7; n++ {
		m[strconv.Itoa(n)+".layout"] = enum()
	}
	return m
}

// Schema è lo schema di corewm.toml e corewm.local.toml.
var Schema = &schema{Children: map[string]*schema{
	"layout": enum(), "column_width": enum(), "group_tasks": enum(), "animations": enum(),
	"gap": enum(), "decorations": enum(), "dialogs": enum(), "theme": enum(),
	"bar":                 {Children: map[string]*schema{"left": enum(), "center": enum(), "right": enum(), "tasks": enum(), "position": enum(), "previews": enum(), "ring_click": enum()}},
	"input":               {Children: map[string]*schema{"*": enum()}},
	"file":                {Keys: map[string]string{"data": "date"}, Children: map[string]*schema{"*": {Fn: fileValue}}},
	"power":               {Children: map[string]*schema{"*": enum()}},
	"audio":               {Children: map[string]*schema{"*": enum()}},
	"accessibility":       {Children: map[string]*schema{"*": enum()}},
	"fonts":               {Free: true, Children: map[string]*schema{"*": {Text: true}}},
	"services":            {Children: map[string]*schema{"*": enum()}},
	"ssh":                 {},
	"theme_colors":        {},
	"workspaces":          {KeyFn: workspaceKey, Children: workspaceValues()},
	"shortcuts":           {Free: true, Children: map[string]*schema{"*": {Fn: compat.Action}}},
	"rules":               {Free: true, Children: map[string]*schema{"*": {Fn: compat.Rule}}},
	"notifications":       {Free: true, Children: map[string]*schema{"*": {Fn: compat.Pipe}}},
	"wallpapers":          {Free: true, Children: map[string]*schema{"*": {Fn: compat.Last}}},
	"instances":           {Free: true, Children: map[string]*schema{"*": enum()}},
	"notification_colors": {Free: true, Children: map[string]*schema{"*": enum()}},
	"tunnel":              {Free: true},
	"snippet":             {Free: true},
}}

// OldNames: file e cartelle della configurazione con i nomi delle versioni
// precedenti.
var OldNames = map[string]string{
	"temi": "themes", "tema": "theme", "lingua": "language",
	"scenari.toml": "scenarios.toml", "scenari.local.toml": "scenarios.local.toml",
}

// Migrate porta i file della configurazione ai nomi attuali.
func Migrate() { compat.Rename(Dir(), OldNames) }
