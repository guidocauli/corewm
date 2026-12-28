// corewmctl — Guido Cauli <guido.cauli@gmail.com>
//
// corewmctl audio: stato e comandi del server audio (PipeWire, PulseAudio,
// ALSA), per la barra, il mixer e i tasti multimediali.

package main

import (
	"context"
	"encoding/json"
	"fmt"
	"os"
	"strconv"
	"strings"
	"time"

	"corewm/internal/audio"
	"corewm/internal/i18n"
)

const audioForm = "audio [status [--follow]] | volume KIND ID VALUE [--max N] | mute KIND ID [on|off|toggle] | default output|input ID | move playback|record STREAM DEVICE | profile CARD PROFILE | port output|input ID PORT | settings | eq on|off|set|live|preset|save|delete|rename | profiles | profile-save|profile-apply|profile-delete NAME | profile-rename OLD NEW | profile-auto NAME on|off"

func cmdAudio(args []string) error {
	if len(args) == 0 {
		args = []string{"status"}
	}
	if args[0] == "status" {
		follow := len(args) > 1 && (args[1] == "--follow" || args[1] == "-f")
		if follow {
			return audioFollow()
		}
		d, err := audio.Detect()
		if err != nil {
			return err
		}
		st, err := d.State()
		if err != nil {
			return err
		}
		if jsonOut {
			return printJSON(st)
		}
		printAudio(st)
		return nil
	}
	switch args[0] {
	case "settings":
		return audioSettings()
	case "eq":
		return audioEQ(args[1:])
	case "eq-run":
		return audio.RunEQ()
	case "profiles", "profile-save", "profile-apply", "profile-delete", "profile-rename", "profile-auto":
		return audioProfiles(args[0], args[1:])
	}
	d, err := audio.Detect()
	if err != nil {
		return err
	}
	ok := func(e error) error {
		if e == audio.ErrUnsupported {
			return i18n.Errorf("%s", e.Error())
		}
		return e
	}
	switch args[0] {
	case "volume":
		if err := atLeast(args, 4, audioForm); err != nil {
			return err
		}
		kind, id := args[1], args[2]
		if err := audio.ValidKind(kind, false); err != nil {
			return err
		}
		ch, err := audio.ParseChange(args[3])
		if err != nil {
			return err
		}
		max := 150
		if len(args) > 5 && args[4] == "--max" {
			if n, err := strconv.Atoi(args[5]); err == nil && n > 0 && n <= 150 {
				max = n
			}
		}
		st, err := d.State()
		if err != nil {
			return err
		}
		cur, _, err := audio.Current(st, kind, id)
		if err != nil {
			return err
		}
		target, err := audio.Resolve(st, kind, id)
		if err != nil {
			return err
		}
		return ok(d.SetVolume(kind, target, ch.Apply(cur, max)))
	case "mute":
		if err := atLeast(args, 3, audioForm); err != nil {
			return err
		}
		kind, id := args[1], args[2]
		if err := audio.ValidKind(kind, false); err != nil {
			return err
		}
		st, err := d.State()
		if err != nil {
			return err
		}
		_, muto, err := audio.Current(st, kind, id)
		if err != nil {
			return err
		}
		target, _ := audio.Resolve(st, kind, id)
		op := "toggle"
		if len(args) > 3 {
			op = args[3]
		}
		switch op {
		case "on", "1", "true":
			muto = true
		case "off", "0", "false":
			muto = false
		case "toggle":
			muto = !muto
		default:
			return i18n.E("cli.form", i18n.Msg(audioForm))
		}
		return ok(d.SetMute(kind, target, muto))
	case "default":
		if err := atLeast(args, 3, audioForm); err != nil {
			return err
		}
		if err := audio.ValidKind(args[1], true); err != nil {
			return err
		}
		st, err := d.State()
		if err != nil {
			return err
		}
		dev, _, found := audio.Find(st, args[1], args[2])
		if !found {
			return i18n.Errorf("audio: %s %s not found", args[1], args[2])
		}
		// pactl vuole il nome, wpctl l'identificativo
		id := dev.ID
		if d.Name() == "pactl" {
			id = dev.Name
		}
		return ok(d.SetDefault(args[1], id))
	case "move":
		if err := atLeast(args, 4, audioForm); err != nil {
			return err
		}
		if args[1] != audio.Playback && args[1] != audio.Record {
			return i18n.Errorf("audio: playback or record")
		}
		return ok(d.Move(args[1], args[2], args[3]))
	case "profile":
		if err := atLeast(args, 3, audioForm); err != nil {
			return err
		}
		return ok(d.SetProfile(args[1], args[2]))
	case "port":
		if err := atLeast(args, 4, audioForm); err != nil {
			return err
		}
		if err := audio.ValidKind(args[1], true); err != nil {
			return err
		}
		return ok(d.SetPort(args[1], args[2], args[3]))
	}
	return i18n.E("cli.form", i18n.Msg(audioForm))
}

// audioFollow scrive lo stato (JSON, una riga) all'avvio e a ogni cambio.
// Se il server audio si ferma o cambia, lo si ritrova.
func audioFollow() error {
	enc := json.NewEncoder(os.Stdout)
	ultimo := ""
	scrivi := func(st audio.State) {
		b, err := json.Marshal(st)
		if err != nil || string(b) == ultimo {
			return
		}
		ultimo = string(b)
		_ = enc.Encode(json.RawMessage(b))
	}
	for {
		d, err := audio.Detect()
		if err != nil {
			scrivi(audio.Empty(err))
			time.Sleep(5 * time.Second)
			continue
		}
		if st, err := d.State(); err == nil {
			scrivi(st)
		} else {
			scrivi(audio.Empty(err))
		}
		ctx, cancel := context.WithCancel(context.Background())
		segnale := make(chan struct{}, 1)
		finito := make(chan struct{})
		go func() {
			_ = d.Watch(ctx, func() {
				select {
				case segnale <- struct{}{}:
				default:
				}
			})
			close(finito)
		}()
	giro:
		for {
			select {
			case <-segnale:
				// i cambi arrivano a raffiche: si aspetta che si calmino
				time.Sleep(80 * time.Millisecond)
				select {
				case <-segnale:
				default:
				}
				if st, err := d.State(); err == nil {
					scrivi(st)
				} else {
					scrivi(audio.Empty(err))
				}
			case <-finito:
				break giro
			}
		}
		cancel()
		time.Sleep(2 * time.Second)
	}
}

func printAudio(st audio.State) {
	if st.Server == "" {
		fmt.Println(i18n.Msg("no audio server"))
		return
	}
	fmt.Printf("%s (%s)\n", st.Server, st.Driver)
	dev := func(title string, l []audio.Device) {
		fmt.Println("\n" + title)
		for _, d := range l {
			mark := " "
			if d.Default {
				mark = "*"
			}
			m := ""
			if d.Mute {
				m = " [" + i18n.Msg("muted") + "]"
			}
			fmt.Printf(" %s %-6s %3d%%%s  %s\n", mark, d.ID, d.Volume, m, d.Description)
		}
	}
	dev(i18n.Msg("Outputs"), st.Outputs)
	dev(i18n.Msg("Inputs"), st.Inputs)
	str := func(title string, l []audio.Stream) {
		if len(l) == 0 {
			return
		}
		fmt.Println("\n" + title)
		for _, s := range l {
			m := ""
			if s.Mute {
				m = " [" + i18n.Msg("muted") + "]"
			}
			t := s.App
			if s.Title != "" {
				t += " · " + s.Title
			}
			fmt.Printf("   %-6s %3d%%%s  %s → %s\n", s.ID, s.Volume, m, strings.TrimSpace(t), s.Device)
		}
	}
	str(i18n.Msg("Playback"), st.Playback)
	str(i18n.Msg("Recording"), st.Record)
	if len(st.Cards) > 0 {
		fmt.Println("\n" + i18n.Msg("Cards"))
		for _, c := range st.Cards {
			fmt.Printf("   %-6s %s · %s\n", c.ID, c.Description, c.Profile)
		}
	}
}
