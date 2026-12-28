// corewmctl — Guido Cauli <guido.cauli@gmail.com>
//
// corewmctl audio eq, audio profile-*: equalizzatore e profili audio per il
// pannello Audio della shell (e da terminale).

package main

import (
	"fmt"
	"sort"
	"strconv"
	"strings"

	"corewm/internal/audio"
	"corewm/internal/i18n"
)

type audioProfileOut struct {
	Name string `json:"name"`
	audio.Scene
}

func profileList(s audio.Settings) []audioProfileOut {
	l := []audioProfileOut{}
	for n, p := range s.Profiles {
		p.EQ.Normalize()
		l = append(l, audioProfileOut{n, p})
	}
	sort.Slice(l, func(i, j int) bool { return strings.ToLower(l[i].Name) < strings.ToLower(l[j].Name) })
	return l
}

// audioSettings: quello che serve al pannello oltre allo stato
func audioSettings() error {
	s, err := audio.Load()
	if err != nil {
		return err
	}
	motivo := ""
	if d, err := audio.Detect(); err != nil {
		motivo = err.Error()
	} else if st, err := d.State(); err != nil {
		motivo = err.Error()
	} else if err := audio.EQSupported(st.Server); err != nil {
		motivo = err.Error()
	}
	return printJSON(map[string]any{
		"eq": s.EQ, "preamp": s.EQ.Effective(), "supported": motivo == "", "reason": motivo,
		"bands": audio.EQBands, "max": audio.EQMax, "presets": s.AllPresets(), "profiles": profileList(s),
	})
}

// eqValori legge "3,0,-2.5,…" (dieci guadagni in dB) e --preamp X|auto
func eqValori(args []string, e *audio.EQ) error {
	if len(args) == 0 {
		return i18n.E("cli.form", i18n.Msg(audioForm))
	}
	p := strings.Split(args[0], ",")
	if len(p) != len(audio.EQBands) {
		return i18n.Errorf("equalizer: %d gains in dB separated by commas", len(audio.EQBands))
	}
	g := make([]float64, len(p))
	for i, x := range p {
		v, err := strconv.ParseFloat(strings.TrimSpace(x), 64)
		if err != nil {
			return i18n.Errorf("equalizer: %d gains in dB separated by commas", len(audio.EQBands))
		}
		g[i] = v
	}
	e.Gains, e.Preset = g, ""
	for i := 1; i+1 < len(args); i++ {
		if args[i] != "--preamp" {
			continue
		}
		if args[i+1] == "auto" {
			e.Auto = true
			continue
		}
		v, err := strconv.ParseFloat(args[i+1], 64)
		if err != nil {
			return i18n.Errorf("equalizer: the preamplifier is auto or a number of dB")
		}
		e.Auto, e.Preamp = false, v
	}
	e.Normalize()
	return nil
}

// eqApplica porta le scelte salvate all'equalizzatore, se è acceso
func eqApplica() error {
	s, err := audio.Load()
	if err != nil || !s.EQ.Enabled {
		return err
	}
	d, err := audio.Detect()
	if err != nil {
		return err
	}
	return audio.StartEQ(d)
}

func audioEQ(args []string) error {
	forma := i18n.E("cli.form", i18n.Msg(audioForm))
	if len(args) == 0 {
		s, err := audio.Load()
		if err != nil {
			return err
		}
		if jsonOut {
			return audioSettings()
		}
		stato := i18n.Msg("off")
		if s.EQ.Enabled {
			stato = i18n.Msg("on")
		}
		fmt.Printf("%s  %s  preamp %.1f dB\n", stato, s.EQ.Preset, s.EQ.Effective())
		for i, f := range audio.EQBands {
			fmt.Printf("  %6.0f Hz  %+5.1f dB\n", f, s.EQ.Gains[i])
		}
		return nil
	}
	nome := func(i int) (string, error) {
		if len(args) <= i {
			return "", forma
		}
		return audio.CleanName(args[i])
	}
	switch args[0] {
	case "on", "off":
		acceso := args[0] == "on"
		d, err := audio.Detect()
		if err != nil {
			return err
		}
		if acceso {
			st, err := d.State()
			if err != nil {
				return err
			}
			if err := audio.EQSupported(st.Server); err != nil {
				return err
			}
		}
		cambia := func(v bool) error {
			return audio.Update(func(s *audio.Settings) error { s.EQ.Enabled = v; return nil })
		}
		if err := cambia(acceso); err != nil {
			return err
		}
		if !acceso {
			return audio.StopEQ(d)
		}
		if err := audio.StartEQ(d); err != nil {
			_ = cambia(false)
			_ = audio.StopEQ(d)
			return err
		}
		return nil
	case "restore":
		return audio.RestoreEQ()
	case "live":
		// mentre si trascina: solo il suono, niente file
		s, err := audio.Load()
		if err != nil {
			return err
		}
		if err := eqValori(args[1:], &s.EQ); err != nil {
			return err
		}
		if !s.EQ.Enabled {
			return nil
		}
		return audio.EQApplyLive(s.EQ)
	case "set":
		if err := audio.Update(func(s *audio.Settings) error { return eqValori(args[1:], &s.EQ) }); err != nil {
			return err
		}
		return eqApplica()
	case "preset":
		if len(args) < 2 {
			return forma
		}
		if err := audio.Update(func(s *audio.Settings) error {
			p, ok := s.Preset(args[1])
			if !ok {
				return i18n.Errorf("equalizer: preset %s not found", args[1])
			}
			s.EQ.Preset, s.EQ.Gains = p.ID, append([]float64(nil), p.Gains...)
			return nil
		}); err != nil {
			return err
		}
		return eqApplica()
	case "save":
		n, err := nome(1)
		if err != nil {
			return err
		}
		return audio.Update(func(s *audio.Settings) error {
			if err := presetLibero(n); err != nil {
				return err
			}
			s.Presets[n] = audio.Curve{Gains: append([]float64(nil), s.EQ.Gains...)}
			s.EQ.Preset = n
			return nil
		})
	case "delete":
		if len(args) < 2 {
			return forma
		}
		return audio.Update(func(s *audio.Settings) error {
			if _, ok := s.Presets[args[1]]; !ok {
				return i18n.Errorf("equalizer: preset %s not found", args[1])
			}
			delete(s.Presets, args[1])
			if s.EQ.Preset == args[1] {
				s.EQ.Preset = ""
			}
			return nil
		})
	case "rename":
		n, err := nome(2)
		if err != nil {
			return err
		}
		return audio.Update(func(s *audio.Settings) error {
			c, ok := s.Presets[args[1]]
			if !ok {
				return i18n.Errorf("equalizer: preset %s not found", args[1])
			}
			if n == args[1] {
				return nil
			}
			if err := presetLibero(n); err != nil {
				return err
			}
			if _, c := s.Presets[n]; c {
				return i18n.Errorf("the name %s is already used", n)
			}
			delete(s.Presets, args[1])
			s.Presets[n] = c
			if s.EQ.Preset == args[1] {
				s.EQ.Preset = n
			}
			for k, p := range s.Profiles {
				if p.EQ.Preset == args[1] {
					p.EQ.Preset = n
					s.Profiles[k] = p
				}
			}
			return nil
		})
	}
	return forma
}

// presetLibero: gli id delle curve di serie non si possono usare
func presetLibero(n string) error {
	for _, p := range audio.EQPresets {
		if p.ID == n {
			return i18n.Errorf("the name %s is already used", n)
		}
	}
	return nil
}

func audioProfiles(cmd string, args []string) error {
	forma := i18n.E("cli.form", i18n.Msg(audioForm))
	mancante := func(n string) error { return i18n.Errorf("audio profile %s not found", n) }
	if cmd == "profiles" {
		s, err := audio.Load()
		if err != nil {
			return err
		}
		l := profileList(s)
		if jsonOut {
			return printJSON(l)
		}
		for _, p := range l {
			o := "—"
			if p.Output != nil {
				o = fmt.Sprintf("%s %d%%", p.Output.Description, p.Output.Volume)
			}
			fmt.Printf("%-24s %s\n", p.Name, o)
		}
		return nil
	}
	if len(args) == 0 {
		return forma
	}
	switch cmd {
	case "profile-save":
		n, err := audio.CleanName(args[0])
		if err != nil {
			return err
		}
		d, err := audio.Detect()
		if err != nil {
			return err
		}
		st, err := d.State()
		if err != nil {
			return err
		}
		return audio.Update(func(s *audio.Settings) error {
			p := audio.Capture(st, s.EQ)
			// aggiornare un profilo non ne cambia l'attivazione automatica
			p.Auto = s.Profiles[n].Auto
			s.Profiles[n] = p
			return nil
		})
	case "profile-apply":
		s, err := audio.Load()
		if err != nil {
			return err
		}
		p, ok := s.Profiles[args[0]]
		if !ok {
			return mancante(args[0])
		}
		d, err := audio.Detect()
		if err != nil {
			return err
		}
		m, err := audio.Apply(d, p)
		if err != nil {
			return err
		}
		if jsonOut {
			if m == nil {
				m = []string{}
			}
			return printJSON(map[string]any{"applied": args[0], "missing": m})
		}
		for _, x := range m {
			fmt.Println(i18n.Sprintf("not connected: %s", x))
		}
		return nil
	case "profile-delete":
		return audio.Update(func(s *audio.Settings) error {
			if _, ok := s.Profiles[args[0]]; !ok {
				return mancante(args[0])
			}
			delete(s.Profiles, args[0])
			return nil
		})
	case "profile-rename":
		if len(args) < 2 {
			return forma
		}
		n, err := audio.CleanName(args[1])
		if err != nil {
			return err
		}
		return audio.Update(func(s *audio.Settings) error {
			p, ok := s.Profiles[args[0]]
			if !ok {
				return mancante(args[0])
			}
			if n == args[0] {
				return nil
			}
			if _, c := s.Profiles[n]; c {
				return i18n.Errorf("the name %s is already used", n)
			}
			delete(s.Profiles, args[0])
			s.Profiles[n] = p
			return nil
		})
	case "profile-auto":
		if len(args) < 2 || (args[1] != "on" && args[1] != "off") {
			return forma
		}
		return audio.Update(func(s *audio.Settings) error {
			p, ok := s.Profiles[args[0]]
			if !ok {
				return mancante(args[0])
			}
			p.Auto = args[1] == "on"
			// un'uscita richiama un profilo solo
			if p.Auto && p.Output != nil {
				for k, x := range s.Profiles {
					if x.Auto && x.Output != nil && x.Output.Name == p.Output.Name {
						x.Auto = false
						s.Profiles[k] = x
					}
				}
			}
			s.Profiles[args[0]] = p
			return nil
		})
	}
	return forma
}
