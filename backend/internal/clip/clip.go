// Package clip: clipin, da stdin agli appunti di sistema e viceversa.
//
// Lo usano l'eseguibile clipin (statico, da copiare su qualunque Linux) e
// "corewmctl clip". Sceglie da sé la strada: Wayland e X11 parlati
// direttamente, senza programmi esterni; il terminale (OSC 52) via SSH; una
// memoria sua nella console pura, dove appunti di sistema non ce ne sono.
//
// clipin — Guido Cauli <guido.cauli@gmail.com>
// Licenza GPL-3.0
package clip

import (
	"bufio"
	"bytes"
	"errors"
	"fmt"
	"io"
	"os"
	"os/exec"
	"strconv"
	"strings"
	"syscall"
	"time"

	"corewm/internal/i18n"
)

const segretoDefault = 45 * time.Second

type opzioni struct {
	tipo     string
	taglia   bool
	incolla  bool
	elenca   bool
	svuota   bool
	primaria bool
	dettagli bool
	segreto  time.Duration
	via      string // auto, wayland, x11, terminal, console
	file     string
	aiuto    bool
	versione bool
	servi    bool // interno: il processo che resta a servire gli appunti
}

// errUso: riga di comando sbagliata (uscita 2).
type errUso struct{ error }

func uso(f string, a ...any) error { return errUso{i18n.Errorf(f, a...)} }

func leggiArgomenti(args []string) (opzioni, error) {
	o := opzioni{via: "auto"}
	lunghe := map[string]string{"--type": "t", "--trim": "s", "--paste": "o", "--list": "l", "--clear": "c",
		"--primary": "p", "--verbose": "v", "--help": "h", "--version": "V", "--via": "via", "--secret": "segreto", "--serve-internal": "servi"}
	soloFile := false
	for i := 0; i < len(args); i++ {
		a := args[i]
		if soloFile || a == "-" || !strings.HasPrefix(a, "-") {
			if o.file != "" {
				return o, uso("only one file at a time: %s", a)
			}
			o.file = a
			continue
		}
		if a == "--" {
			soloFile = true
			continue
		}
		var nomi []string
		nome, valore, conValore := a, "", false
		if strings.HasPrefix(a, "--") {
			nome, valore, conValore = strings.Cut(a, "=")
			n, ok := lunghe[nome]
			if !ok {
				return o, uso("unknown option: %s", nome)
			}
			nomi = []string{n}
		} else {
			// -st TIPO, -ttext/html
			for j, r := range a[1:] {
				nomi = append(nomi, string(r))
				if r == 't' {
					if resto := a[1+j+1:]; resto != "" {
						valore, conValore = resto, true
					}
					break
				}
			}
		}
		for _, n := range nomi {
			if n == "t" || n == "via" {
				if !conValore {
					if i+1 >= len(args) {
						return o, uso("%s needs a value", a)
					}
					i++
					valore = args[i]
				}
				if valore == "" {
					return o, uso("%s needs a value", nome)
				}
			} else if conValore && strings.HasPrefix(a, "--") && n != "segreto" {
				return o, uso("%s takes no value", nome)
			}
			switch n {
			case "t":
				if strings.ContainsAny(valore, "\x00\r\n") || len(valore) > 255 {
					return o, uso("invalid type: %q", valore)
				}
				o.tipo = valore
			case "via":
				switch valore {
				case "auto", "wayland", "x11", "terminal", "console":
					o.via = valore
				default:
					return o, uso("--via: auto, wayland, x11, terminal or console, not %q", valore)
				}
			case "segreto":
				o.segreto = segretoDefault
				if conValore {
					s, err := strconv.Atoi(valore)
					if err != nil || s < 1 || s > 86400 {
						return o, uso("--secret: seconds from 1 to 86400, not %q", valore)
					}
					o.segreto = time.Duration(s) * time.Second
				}
			case "s":
				o.taglia = true
			case "o":
				o.incolla = true
			case "l":
				o.elenca = true
			case "c":
				o.svuota = true
			case "p":
				o.primaria = true
			case "v":
				o.dettagli = true
			case "h":
				o.aiuto = true
			case "V":
				o.versione = true
			case "servi":
				o.servi = true
			default:
				return o, uso("unknown option: -%s", n)
			}
		}
	}
	modi := 0
	for _, m := range []bool{o.incolla, o.elenca, o.svuota} {
		if m {
			modi++
		}
	}
	if modi > 1 {
		return o, uso("--paste, --list and --clear exclude each other")
	}
	if modi == 1 && (o.file != "" || o.segreto > 0) {
		return o, uso("a file and --secret are only for copying")
	}
	return o, nil
}

// Main è il programma: args senza il nome, me è come rilanciarsi (percorso ed
// eventuale sottocomando). Dà il codice di uscita.
func Main(args []string, versione string, me ...string) int {
	o, err := leggiArgomenti(args)
	if err == nil {
		switch {
		case o.aiuto:
			fmt.Print("clipin " + versione + " — Guido Cauli <guido.cauli@gmail.com>\n\n" + i18n.T("cli.clip_usage"))
			return 0
		case o.versione:
			fmt.Println("clipin " + versione + " — Guido Cauli <guido.cauli@gmail.com>")
			return 0
		case o.servi:
			serviInterno(o)
			return 0
		case o.incolla || o.elenca:
			err = incolla(o)
		case o.svuota:
			err = svuota(o)
		default:
			err = copia(o, me)
		}
	}
	if err == nil {
		return 0
	}
	fmt.Fprintln(os.Stderr, "clipin:", err)
	var u errUso
	if errors.As(err, &u) {
		i18n.Fprintln(os.Stderr, "clipin --help lists the options")
		return 2
	}
	return 1
}

func eTerminale(f *os.File) bool {
	i, err := f.Stat()
	if err != nil || i.Mode()&os.ModeCharDevice == 0 {
		return false
	}
	// /dev/null è un dispositivo a caratteri ma non un terminale
	return terminaleVero(f)
}

func (o opzioni) nota(f string, a ...any) {
	if o.dettagli {
		fmt.Fprintln(os.Stderr, "clipin:", i18n.Sprintf(f, a...))
	}
}

func leggiIngresso(o opzioni) ([]byte, error) {
	if o.file != "" && o.file != "-" {
		return os.ReadFile(o.file)
	}
	if eTerminale(os.Stdin) {
		return nil, uso("nothing to read: use a pipe, a redirection or a file")
	}
	return io.ReadAll(os.Stdin)
}

// strade in ordine di preferenza. Via SSH gli appunti utili sono quelli del
// computer da cui ci si collega: prima il terminale. La console è l'ultima,
// e c'è sempre.
func strade(o opzioni) []string {
	if o.via != "auto" {
		return []string{o.via}
	}
	var v []string
	terminale := !consolePura()
	if viaSSH() && terminale {
		v = append(v, "terminal")
	}
	if os.Getenv("WAYLAND_DISPLAY") != "" {
		v = append(v, "wayland")
	}
	if os.Getenv("DISPLAY") != "" {
		v = append(v, "x11")
	}
	if !viaSSH() && terminale {
		v = append(v, "terminal")
	}
	return append(v, "console")
}

func copia(o opzioni, me []string) error {
	b, err := leggiIngresso(o)
	if err != nil {
		return err
	}
	if o.taglia {
		b = bytes.TrimRight(b, "\r\n")
	}
	tipo := o.tipo
	if tipo == "" {
		tipo = Riconosci(b)
	}
	var errori []error
	for _, s := range strade(o) {
		switch s {
		case "wayland":
			err = copiaWayland(b, tipo, o, me)
		case "x11":
			err = copiaX11(b, tipo, o, me)
		case "terminal":
			err = perTerminale(b, tipo, o)
		case "console":
			err = perConsole(b, tipo, o, me)
			if err == nil && (len(errori) > 0 || viaSSH()) {
				// non dove ci si aspettava: va detto
				for _, e := range errori {
					fmt.Fprintln(os.Stderr, "clipin:", e)
				}
				i18n.Fprintln(os.Stderr, "clipin: copied only on this machine, clipin --paste reads it back")
			}
		}
		if err == nil {
			o.nota("copied %d bytes as %s (%s)", len(b), tipo, s)
			return nil
		}
		o.nota("%s: %v", s, err)
		errori = append(errori, fmt.Errorf("%s: %w", s, err))
	}
	return errors.Join(errori...)
}

func perTerminale(b []byte, tipo string, o opzioni) error {
	if o.segreto > 0 {
		return i18n.Errorf("--secret is not possible through the terminal: it cannot be cleared on a timer nor kept out of the history")
	}
	if !comeTesto(tipo) {
		return i18n.Errorf("the terminal carries only text, not %s", tipo)
	}
	if err := copiaTerminale(b, o.primaria); err != nil {
		return err
	}
	// anche qui, perché --paste lo ritrovi
	_ = copiaConsole(b, tipo, o.primaria)
	if len(b) > limiteTerminale {
		fmt.Fprintln(os.Stderr, "clipin:", i18n.Sprintf("%d bytes through the terminal: beyond %d some terminals drop them", len(b), limiteTerminale))
	}
	return nil
}

func copiaWayland(b []byte, tipo string, o opzioni, me []string) error {
	w, err := apriWayland()
	if err == nil {
		w.chiudi()
		return staccato(b, tipo, "wayland", o, me)
	}
	if !raggiunto(err) {
		return err
	}
	if !ceProgramma("wl-copy") {
		if !errors.Is(err, errSenzaControllo) {
			return err
		}
		return i18n.Errorf("the compositor does not offer data-control and wl-copy is not installed (wl-clipboard package)")
	}
	if o.segreto > 0 {
		return staccato(b, tipo, "wl-copy", o, me)
	}
	return esegui(b, 0, nil, "wl-copy", argomentiWlCopy(tipo, o)...)
}

func copiaX11(b []byte, tipo string, o opzioni, me []string) error {
	x, err := apriX11(o.primaria)
	if err != nil {
		return err
	}
	x.chiudi()
	return staccato(b, tipo, "x11", o, me)
}

func perConsole(b []byte, tipo string, o opzioni, me []string) error {
	if o.segreto > 0 {
		return staccato(b, tipo, "console", o, me)
	}
	return copiaConsole(b, tipo, o.primaria)
}

// staccato avvia il processo che resta a servire gli appunti dopo di noi:
// riceve il contenuto da stdin e risponde "ok" quando ne è il proprietario.
func staccato(b []byte, tipo, come string, o opzioni, me []string) error {
	a := append(append([]string{}, me[1:]...), "--serve-internal", "--type="+tipo)
	if o.primaria {
		a = append(a, "--primary")
	}
	if o.segreto > 0 {
		a = append(a, "--secret="+strconv.Itoa(int(o.segreto/time.Second)))
	}
	c := exec.Command(me[0], append(a, "--", come)...)
	c.Dir = "/"
	c.SysProcAttr = &syscall.SysProcAttr{Setsid: true}
	c.Stdin = bytes.NewReader(b)
	r, w, err := os.Pipe()
	if err != nil {
		return err
	}
	defer r.Close()
	c.Stdout = w
	err = c.Start()
	w.Close()
	if err != nil {
		return err
	}
	riga, _ := bufio.NewReader(r).ReadString('\n')
	riga = strings.TrimSpace(riga)
	switch {
	case riga == "ok":
		return nil
	case riga != "":
		return errors.New(riga)
	}
	return i18n.Errorf("the clipboard process ended unexpectedly")
}

func serviInterno(o opzioni) {
	pronto := func() {
		fmt.Println("ok")
		// chi ci ha avviati non deve restare legato a noi
		if n, err := os.OpenFile(os.DevNull, os.O_RDWR, 0); err == nil {
			for _, f := range []int{0, 1, 2} {
				_ = duplica(int(n.Fd()), f)
			}
		}
	}
	male := func(err error) { fmt.Println(strings.ReplaceAll(err.Error(), "\n", " ")) }
	b, err := io.ReadAll(os.Stdin)
	if err != nil {
		male(err)
		return
	}
	pulizia := make(chan struct{})
	if o.segreto > 0 {
		// cliphist registra la copia appena la vede; quello recente capisce
		// l'indizio e la salta, dagli altri si toglie
		go func() {
			defer close(pulizia)
			for _, a := range []time.Duration{400 * time.Millisecond, 1500 * time.Millisecond} {
				time.Sleep(a)
				TogliDallaCronologia(string(b))
			}
		}()
	} else {
		close(pulizia)
	}
	switch o.file {
	case "wayland":
		w, err := apriWayland()
		if err == nil {
			err = w.offri(offerti(o.tipo, o.segreto > 0), o.primaria, func(t string, f *os.File) {
				defer f.Close()
				if t == indizioSegreto {
					_, _ = f.WriteString("secret")
					return
				}
				_, _ = f.Write(b)
			})
		}
		if err != nil {
			male(err)
			return
		}
		pronto()
		var scadenza time.Time
		if o.segreto > 0 {
			scadenza = time.Now().Add(o.segreto)
		}
		w.servi(scadenza)
		// chiudendo la sorgente sparisce, e con lei il contenuto
		w.chiudi()
		w.aspettaInvii(30 * time.Second)
	case "wl-copy":
		err = esegui(b, o.segreto, pronto, "wl-copy", argomentiWlCopy(o.tipo, o)...)
	case "x11":
		x, e := apriX11(o.primaria)
		if err = e; err == nil {
			err = x.servi(b, offerti(o.tipo, o.segreto > 0), o.segreto > 0, o.segreto, pronto)
			x.chiudi()
		}
	case "console":
		if err = copiaConsole(b, o.tipo, o.primaria); err == nil {
			pronto()
			time.Sleep(o.segreto)
			scadiConsole(b, o.primaria)
		}
	}
	if err != nil {
		male(err)
		return
	}
	<-pulizia
	if o.segreto > 0 {
		TogliDallaCronologia(string(b))
	}
}

func svuota(o opzioni) error {
	var errori []error
	for _, s := range strade(o) {
		var err error
		switch s {
		case "wayland":
			var w *wl
			if w, err = apriWayland(); err == nil {
				err = w.svuota(o.primaria)
				w.chiudi()
			} else if raggiunto(err) && ceProgramma("wl-copy") {
				a := []string{"--clear"}
				if o.primaria {
					a = append(a, "--primary")
				}
				err = esegui(nil, 0, nil, "wl-copy", a...)
			}
		case "x11":
			var x *x11
			if x, err = apriX11(o.primaria); err == nil {
				err = x.svuota()
				x.chiudi()
			}
		case "terminal":
			if err = copiaTerminale(nil, o.primaria); err == nil {
				err = svuotaConsole(o.primaria)
			}
		case "console":
			err = svuotaConsole(o.primaria)
		}
		if err == nil {
			return nil
		}
		errori = append(errori, fmt.Errorf("%s: %w", s, err))
	}
	return errors.Join(errori...)
}

func incolla(o opzioni) error {
	var errori []error
	for _, s := range strade(o) {
		var err error
		switch s {
		case "wayland":
			err = incollaWayland(o)
		case "x11":
			err = incollaX11(o)
		case "terminal":
			// i terminali non lasciano leggere gli appunti: si ritrova ciò
			// che è stato copiato da qui
			err = incollaConsole(o)
		case "console":
			err = incollaConsole(o)
		}
		if err == nil {
			return nil
		}
		errori = append(errori, fmt.Errorf("%s: %w", s, err))
		// vuoti o senza quel tipo: è la risposta, le altre strade no
		if errors.Is(err, errVuoti) || errors.Is(err, errTipo) {
			break
		}
	}
	if n := len(errori); n > 0 && (errors.Is(errori[n-1], errVuoti) || errors.Is(errori[n-1], errTipo)) {
		return errors.Unwrap(errori[n-1])
	}
	return errors.Join(errori...)
}

type errTesto string

func (e errTesto) Error() string { return i18n.Msg(string(e)) }

const (
	errVuoti = errTesto("the clipboard is empty")
	errTipo  = errTesto("the clipboard does not have that type (--list shows the available ones)")
)

// mostra elenca i tipi, o sceglie quello da scrivere su stdout.
func mostra(tipi []string, o opzioni) (string, error) {
	if len(tipi) == 0 {
		return "", errVuoti
	}
	if o.elenca {
		for _, t := range tipi {
			fmt.Println(t)
		}
		return "", nil
	}
	t, ok := scegliTipo(tipi, o.tipo)
	if !ok {
		return "", errTipo
	}
	if !comeTesto(t) && eTerminale(os.Stdout) {
		return "", i18n.Errorf("the clipboard holds %s: redirect it to a file", t)
	}
	return t, nil
}

func incollaWayland(o opzioni) error {
	w, err := apriWayland()
	if err != nil && raggiunto(err) && ceProgramma("wl-paste") {
		a := []string{"--no-newline"}
		if o.primaria {
			a = append(a, "--primary")
		}
		return incollaCon(o, "wl-paste", append(a, "--list-types"), func(t string) []string { return append(a, "--type", t) })
	}
	if err != nil {
		return err
	}
	defer w.chiudi()
	t, err := mostra(w.tipi(o.primaria), o)
	if err != nil || t == "" {
		return err
	}
	return scrivi(o, func(d io.Writer) error { return w.ricevi(t, o.primaria, d) })
}

func incollaX11(o opzioni) error {
	x, err := apriX11(o.primaria)
	if err != nil {
		return err
	}
	defer x.chiudi()
	tipi, err := x.tipi()
	if err != nil {
		return err
	}
	t, err := mostra(tipi, o)
	if err != nil || t == "" {
		return err
	}
	return scrivi(o, func(d io.Writer) error {
		c, err := x.ricevi(t, d)
		if err == nil && !c {
			return errTipo
		}
		return err
	})
}

func incollaCon(o opzioni, prog string, elenco []string, con func(string) []string) error {
	out, _ := exec.Command(prog, elenco...).Output()
	var tipi []string
	for _, t := range strings.Split(string(out), "\n") {
		if t != "" {
			tipi = append(tipi, t)
		}
	}
	t, err := mostra(tipi, o)
	if err != nil || t == "" {
		return err
	}
	return scrivi(o, func(d io.Writer) error {
		c := exec.Command(prog, con(t)...)
		c.Stdout = d
		return c.Run()
	})
}

// scrivi su stdout, senza gli a capo finali con --trim.
func scrivi(o opzioni, da func(io.Writer) error) error {
	if !o.taglia {
		return da(os.Stdout)
	}
	var b bytes.Buffer
	if err := da(&b); err != nil {
		return err
	}
	_, err := os.Stdout.Write(bytes.TrimRight(b.Bytes(), "\r\n"))
	return err
}
