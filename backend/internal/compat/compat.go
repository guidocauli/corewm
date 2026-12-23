// compat — Guido Cauli <guido.cauli@gmail.com>
//
// Compatibilità con i file delle versioni precedenti, che avevano chiavi e
// valori in italiano: si leggono traducendo chiavi e valori nei nomi attuali
// (inglesi). Le voci già con il nome attuale vincono su quelle vecchie.

package compat

import (
	"bytes"
	"os"
	"strconv"
	"strings"

	"github.com/BurntSushi/toml"
)

// Key restituisce il nome attuale di una chiave (quella data se è già attuale).
func Key(k string) string {
	if n, ok := keys[k]; ok {
		return n
	}
	return k
}

// Value restituisce il valore attuale di un valore enumerato.
func Value(v string) string {
	if n, ok := values[v]; ok {
		return n
	}
	return v
}

// Schema dice quali parti di un documento hanno chiavi fisse (da tradurre) e
// quali valori tradurre.
type Schema struct {
	// Free: le chiavi di questa tabella sono nomi scelti dall'utente.
	Free bool
	// Keys: traduzioni delle chiavi proprie di questa tabella (vincono).
	Keys map[string]string
	// KeyFn: traduzione propria delle chiavi (vince su tutto).
	KeyFn func(string) string
	// Children: schema delle voci, per chiave attuale; "*" vale per tutte.
	Children map[string]*Schema
	// Values: i valori testuali (anche in elenchi) si traducono con Value.
	Values bool
	// Fn: traduzione propria dei valori testuali (vince su Values).
	Fn func(string) string
	// Text: la voce è un testo; un numero scritto senza virgolette vale lo stesso.
	Text bool
}

// V è lo schema di una voce con valore enumerato.
var V = &Schema{Values: true}

func (s *Schema) child(k string) *Schema {
	if s == nil || s.Children == nil {
		return nil
	}
	if c, ok := s.Children[k]; ok {
		return c
	}
	return s.Children["*"]
}

func (s *Schema) value(v string) string {
	switch {
	case s == nil:
		return v
	case s.Fn != nil:
		return s.Fn(v)
	case s.Values:
		return Value(v)
	}
	return v
}

// Translate traduce chiavi e valori di un documento TOML già letto.
func Translate(m map[string]any, s *Schema) map[string]any {
	out := make(map[string]any, len(m))
	// prima le chiavi attuali, poi le vecchie solo se manca l'attuale
	for _, vecchie := range []bool{false, true} {
		for k, v := range m {
			n := k
			if s != nil && s.KeyFn != nil {
				n = s.KeyFn(k)
			} else if s != nil && s.Keys != nil && s.Keys[k] != "" {
				n = s.Keys[k]
			} else if s == nil || !s.Free {
				n = Key(k)
			}
			if (n != k) != vecchie {
				continue
			}
			if _, ok := out[n]; ok {
				continue
			}
			out[n] = translateValue(v, s.child(n))
		}
	}
	return out
}

func translateValue(v any, s *Schema) any {
	switch x := v.(type) {
	case map[string]any:
		return Translate(x, s)
	case []map[string]any:
		l := make([]map[string]any, len(x))
		for i, e := range x {
			l[i] = Translate(e, s)
		}
		return l
	case []any:
		l := make([]any, len(x))
		for i, e := range x {
			l[i] = translateValue(e, s)
		}
		return l
	case string:
		return s.value(x)
	case int64:
		if s != nil && s.Text {
			return strconv.FormatInt(x, 10)
		}
	case float64:
		if s != nil && s.Text {
			return strconv.FormatFloat(x, 'f', -1, 64)
		}
	}
	return v
}

// Decode legge un documento TOML in v traducendo le parti delle versioni
// precedenti secondo lo schema.
func Decode(text string, s *Schema, v any) (toml.MetaData, error) {
	var m map[string]any
	if _, err := toml.Decode(text, &m); err != nil {
		return toml.MetaData{}, err
	}
	var b bytes.Buffer
	if err := toml.NewEncoder(&b).Encode(Translate(m, s)); err != nil {
		return toml.MetaData{}, err
	}
	return toml.Decode(b.String(), v)
}

// DecodeFile è Decode su un file; l'errore di file mancante è quello di os.
func DecodeFile(path string, s *Schema, v any) (toml.MetaData, error) {
	b, err := os.ReadFile(path)
	if err != nil {
		return toml.MetaData{}, err
	}
	return Decode(string(b), s, v)
}

// Rule traduce una regola di posizionamento ("spazio=3, monitor=DP-1,
// fluttuante, larghezza=0.5"): nomi e voci senza valore.
func Rule(r string) string {
	parti := strings.Split(r, ",")
	for i, p := range parti {
		t := strings.TrimSpace(p)
		k, v, ok := strings.Cut(t, "=")
		k = strings.TrimSpace(k)
		if n, ok := ruleWords[k]; ok {
			k = n
		}
		if ok {
			t = k + "=" + strings.TrimSpace(v)
		} else {
			t = k
		}
		if i > 0 {
			t = " " + t
		}
		parti[i] = t
	}
	return strings.Join(parti, ",")
}

var ruleWords = map[string]string{
	"spazio": "workspace", "larghezza": "width", "fluttuante": "floating",
	"tessera": "tile", "massimizzata": "maximized",
}

// Pipe traduce il primo campo di un valore "tipo|…" (fonti di notifiche).
func Pipe(v string) string {
	t, rest, ok := strings.Cut(v, "|")
	t = Value(t)
	if ok {
		return t + "|" + rest
	}
	return t
}

// Last traduce l'ultimo campo di un valore "…|modo" (sfondi).
func Last(v string) string {
	i := strings.LastIndex(v, "|")
	if i < 0 {
		return v
	}
	return v[:i+1] + Value(v[i+1:])
}

// Action traduce "azione:NOME" in "action:NAME".
func Action(v string) string {
	if a, ok := strings.CutPrefix(v, "azione:"); ok {
		return "action:" + Value(a)
	}
	return v
}

// Rename porta i file e le cartelle dei vecchi nomi a quelli attuali, se
// quelli attuali non ci sono ancora.
func Rename(dir string, pairs map[string]string) {
	for vecchio, nuovo := range pairs {
		v, n := dir+"/"+vecchio, dir+"/"+nuovo
		if _, err := os.Lstat(v); err != nil {
			continue
		}
		if _, err := os.Lstat(n); err == nil {
			continue
		}
		_ = os.Rename(v, n)
	}
}

// Entry traduce una voce data come percorso ("barra.destra", "input.mouse_velocita")
// e il suo valore (anche un elenco separato da virgole).
func (s *Schema) Entry(path, value string) (string, string) {
	parti := strings.Split(path, ".")
	cur := s
	for i := 0; i < len(parti); i++ {
		p := parti[i]
		if cur != nil && cur.KeyFn != nil {
			// chiavi composte (N.nome): il resto del percorso è una chiave sola
			k := cur.KeyFn(strings.Join(parti[i:], "."))
			parti = append(parti[:i], k)
			cur = cur.child(k)
			break
		}
		switch {
		case cur != nil && cur.Keys != nil && cur.Keys[p] != "":
			parti[i] = cur.Keys[p]
		case cur == nil || !cur.Free:
			parti[i] = Key(p)
		}
		cur = cur.child(parti[i])
	}
	if cur != nil && (cur.Values || cur.Fn != nil) {
		if cur.Fn == nil && strings.Contains(value, ",") {
			l := strings.Split(value, ",")
			for i, x := range l {
				l[i] = cur.value(strings.TrimSpace(x))
			}
			value = strings.Join(l, ",")
		} else {
			value = cur.value(value)
		}
	}
	return strings.Join(parti, "."), value
}
