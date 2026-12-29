package clip

// Gli appunti di X11 senza xclip né xsel: il protocollo delle selezioni
// (ICCCM), trasferimenti a pezzi (INCR) compresi. Vale anche con il DISPLAY
// inoltrato da ssh -X e, su GNOME Wayland, attraverso Xwayland.

import (
	"io"
	"log"
	"os"
	"time"

	"corewm/internal/i18n"

	"github.com/jezek/xgb"
	"github.com/jezek/xgb/xproto"
)

// pezzo: oltre questa misura il contenuto si passa un po' per volta (INCR).
const pezzo = 200 << 10

const attesaX = 5 * time.Second

type x11 struct {
	c      *xgb.Conn
	fin    xproto.Window
	atomi  map[string]xproto.Atom
	sel    xproto.Atom
	eventi chan xgb.Event // chiuso quando il server se ne va
	basta  chan struct{}
}

func apriX11(primaria bool) (*x11, error) {
	if os.Getenv("DISPLAY") == "" {
		return nil, i18n.Errorf("DISPLAY is not set")
	}
	xgb.Logger = log.New(io.Discard, "", 0)
	c, err := xgb.NewConn()
	if err != nil {
		return nil, err
	}
	x := &x11{c: c, atomi: map[string]xproto.Atom{}, eventi: make(chan xgb.Event, 64), basta: make(chan struct{})}
	male := func(err error) (*x11, error) { x.chiudi(); return nil, err }
	if x.fin, err = xproto.NewWindowId(c); err != nil {
		return male(err)
	}
	s := xproto.Setup(c).DefaultScreen(c)
	err = xproto.CreateWindowChecked(c, 0, x.fin, s.Root, -10, -10, 1, 1, 0, xproto.WindowClassInputOnly, 0,
		xproto.CwEventMask, []uint32{xproto.EventMaskPropertyChange}).Check()
	if err != nil {
		return male(err)
	}
	nome := "CLIPBOARD"
	if primaria {
		nome = "PRIMARY"
	}
	if x.sel, err = x.atomo(nome); err != nil {
		return male(err)
	}
	go func() {
		defer close(x.eventi)
		for {
			e, err := c.WaitForEvent()
			if e == nil && err == nil {
				return // connessione chiusa
			}
			if e == nil {
				continue // chi incollava ha chiuso la finestra: non è un guaio
			}
			select {
			case x.eventi <- e:
			case <-x.basta:
				return
			}
		}
	}()
	return x, nil
}

func (x *x11) chiudi() {
	close(x.basta)
	x.c.Close()
}

func (x *x11) atomo(nome string) (xproto.Atom, error) {
	if a, ok := x.atomi[nome]; ok {
		return a, nil
	}
	r, err := xproto.InternAtom(x.c, false, uint16(len(nome)), nome).Reply()
	if err != nil {
		return 0, err
	}
	x.atomi[nome] = r.Atom
	return r.Atom, nil
}

// adesso: l'ora del server, che serve per prendere una selezione.
func (x *x11) adesso() (xproto.Timestamp, error) {
	p, err := x.atomo("CLIPIN_ORA")
	if err != nil {
		return 0, err
	}
	xproto.ChangeProperty(x.c, xproto.PropModeAppend, x.fin, p, xproto.AtomString, 8, 0, nil)
	fine := time.After(attesaX)
	for {
		select {
		case e, ok := <-x.eventi:
			if !ok {
				return 0, io.ErrUnexpectedEOF
			}
			if n, ok := e.(xproto.PropertyNotifyEvent); ok && n.Atom == p {
				return n.Time, nil
			}
		case <-fine:
			return 0, i18n.Errorf("the X server does not answer")
		}
	}
}

func atomiInByte(v []xproto.Atom) []byte {
	b := make([]byte, 4*len(v))
	for i, a := range v {
		xgb.Put32(b[4*i:], uint32(a))
	}
	return b
}

// invio a pezzi in corso verso una finestra.
type invio struct {
	tipo  xproto.Atom
	resto []byte
	fine  bool // mandato il pezzo vuoto che chiude
	visto time.Time
}

type destinazione struct {
	fin  xproto.Window
	prop xproto.Atom
}

// servi prende la selezione, chiama pronto e risponde a chi incolla finché un
// altro programma non la prende o non passa durata (0: mai).
func (x *x11) servi(b []byte, tipi []string, segreto bool, durata time.Duration, pronto func()) error {
	ora, err := x.adesso()
	if err != nil {
		return err
	}
	bersagli, err := x.atomo("TARGETS")
	if err != nil {
		return err
	}
	quando, err := x.atomo("TIMESTAMP")
	if err != nil {
		return err
	}
	incr, err := x.atomo("INCR")
	if err != nil {
		return err
	}
	elenco := []xproto.Atom{bersagli, quando}
	offerti := map[xproto.Atom]string{}
	for _, t := range tipi {
		a, err := x.atomo(t)
		if err != nil {
			return err
		}
		elenco = append(elenco, a)
		offerti[a] = t
	}
	xproto.SetSelectionOwner(x.c, x.fin, x.sel, ora)
	if r, err := xproto.GetSelectionOwner(x.c, x.sel).Reply(); err != nil {
		return err
	} else if r.Owner != x.fin {
		return i18n.Errorf("the X server did not grant the clipboard")
	}
	pronto()

	invii := map[destinazione]*invio{}
	avanti := func(d destinazione, i *invio) {
		n := min(len(i.resto), pezzo)
		xproto.ChangeProperty(x.c, xproto.PropModeReplace, d.fin, d.prop, i.tipo, 8, uint32(n), i.resto[:n])
		i.resto, i.fine, i.visto = i.resto[n:], n == 0, time.Now()
	}
	var scadenza <-chan time.Time
	if durata > 0 {
		scadenza = time.After(durata)
	}
	nostra := true
	var ultimo <-chan time.Time // ceduta la selezione, si finiscono gli invii
	cedi := func() {
		if nostra {
			nostra = false
			ultimo = time.After(30 * time.Second)
		}
	}
	for nostra || len(invii) > 0 {
		select {
		case <-scadenza:
			scadenza = nil
			if nostra {
				xproto.SetSelectionOwner(x.c, xproto.WindowNone, x.sel, ora)
				x.c.Sync()
			}
			cedi()
		case <-ultimo:
			return nil
		case e, ok := <-x.eventi:
			if !ok {
				return nil
			}
			switch e := e.(type) {
			case xproto.SelectionClearEvent:
				if e.Selection == x.sel {
					cedi()
				}
			case xproto.PropertyNotifyEvent:
				d := destinazione{e.Window, e.Atom}
				if i := invii[d]; i != nil && e.State == xproto.PropertyDelete {
					if i.fine {
						delete(invii, d)
					} else {
						avanti(d, i)
					}
				}
			case xproto.SelectionRequestEvent:
				// chi ha smesso a metà non tiene occupata la memoria
				for d, i := range invii {
					if time.Since(i.visto) > time.Minute {
						delete(invii, d)
					}
				}
				prop := e.Property
				if prop == xproto.AtomNone {
					prop = e.Target // programmi molto vecchi
				}
				d := destinazione{e.Requestor, prop}
				switch t, nostro := offerti[e.Target]; {
				case e.Selection != x.sel || !nostra:
					prop = xproto.AtomNone
				case e.Target == bersagli:
					xproto.ChangeProperty(x.c, xproto.PropModeReplace, e.Requestor, prop, xproto.AtomAtom, 32, uint32(len(elenco)), atomiInByte(elenco))
				case e.Target == quando:
					xproto.ChangeProperty(x.c, xproto.PropModeReplace, e.Requestor, prop, xproto.AtomInteger, 32, 1, u32(uint32(ora)))
				case !nostro:
					prop = xproto.AtomNone
				default:
					dati := b
					if segreto && t == indizioSegreto {
						dati = []byte("secret")
					}
					if len(dati) <= pezzo {
						xproto.ChangeProperty(x.c, xproto.PropModeReplace, e.Requestor, prop, e.Target, 8, uint32(len(dati)), dati)
						break
					}
					if e.Requestor != x.fin {
						xproto.ChangeWindowAttributes(x.c, e.Requestor, xproto.CwEventMask, []uint32{xproto.EventMaskPropertyChange})
					}
					invii[d] = &invio{tipo: e.Target, resto: dati, visto: time.Now()}
					quanti := make([]byte, 4)
					xgb.Put32(quanti, uint32(len(dati)))
					xproto.ChangeProperty(x.c, xproto.PropModeReplace, e.Requestor, prop, incr, 32, 1, quanti)
				}
				r := xproto.SelectionNotifyEvent{Time: e.Time, Requestor: e.Requestor, Selection: e.Selection, Target: e.Target, Property: prop}
				xproto.SendEvent(x.c, false, e.Requestor, xproto.EventMaskNoEvent, string(r.Bytes()))
			}
		}
	}
	return nil
}

func (x *x11) svuota() error {
	ora, err := x.adesso()
	if err != nil {
		return err
	}
	return xproto.SetSelectionOwnerChecked(x.c, xproto.WindowNone, x.sel, ora).Check()
}

// aspetta l'evento che interessa.
func (x *x11) aspetta(al time.Duration, va func(xgb.Event) bool) error {
	fine := time.After(al)
	for {
		select {
		case e, ok := <-x.eventi:
			if !ok {
				return io.ErrUnexpectedEOF
			}
			if va(e) {
				return nil
			}
		case <-fine:
			return i18n.Errorf("the application that owns the clipboard does not answer")
		}
	}
}

// proprieta legge e cancella una proprietà della nostra finestra.
func (x *x11) proprieta(p xproto.Atom, dove io.Writer) (tipo xproto.Atom, n int, err error) {
	for da := uint32(0); ; {
		r, err := xproto.GetProperty(x.c, false, x.fin, p, xproto.GetPropertyTypeAny, da, pezzo/4).Reply()
		if err != nil {
			return 0, n, err
		}
		if _, err := dove.Write(r.Value); err != nil {
			return 0, n, err
		}
		tipo, n, da = r.Type, n+len(r.Value), da+uint32(len(r.Value)/4)
		if r.BytesAfter == 0 {
			break
		}
	}
	return tipo, n, xproto.DeletePropertyChecked(x.c, x.fin, p).Check()
}

// ricevi scrive su dove la selezione nel tipo chiesto; falso se non c'è.
func (x *x11) ricevi(tipo string, dove io.Writer) (bool, error) {
	t, err := x.atomo(tipo)
	if err != nil {
		return false, err
	}
	p, err := x.atomo("CLIPIN")
	if err != nil {
		return false, err
	}
	incr, err := x.atomo("INCR")
	if err != nil {
		return false, err
	}
	xproto.ConvertSelection(x.c, x.fin, x.sel, t, p, xproto.TimeCurrentTime)
	c := false
	if err := x.aspetta(attesaX, func(e xgb.Event) bool {
		n, ok := e.(xproto.SelectionNotifyEvent)
		c = ok && n.Property != xproto.AtomNone
		return ok && n.Selection == x.sel && n.Target == t
	}); err != nil || !c {
		return false, err
	}
	// il tipo prima del contenuto: INCR annuncia i pezzi
	r, err := xproto.GetProperty(x.c, false, x.fin, p, xproto.GetPropertyTypeAny, 0, 0).Reply()
	if err != nil {
		return false, err
	}
	if r.Type != incr {
		_, _, err := x.proprieta(p, dove)
		return true, err
	}
	if _, _, err := x.proprieta(p, io.Discard); err != nil {
		return true, err
	}
	for {
		if err := x.aspetta(2*attesaX, func(e xgb.Event) bool {
			n, ok := e.(xproto.PropertyNotifyEvent)
			return ok && n.Atom == p && n.State == xproto.PropertyNewValue
		}); err != nil {
			return true, err
		}
		_, n, err := x.proprieta(p, dove)
		if err != nil || n == 0 {
			return true, err
		}
	}
}

func (x *x11) tipi() ([]string, error) {
	var b bufferAtomi
	c, err := x.ricevi("TARGETS", &b)
	if err != nil || !c {
		return nil, err
	}
	var v []string
	for i := 0; i+4 <= len(b); i += 4 {
		r, err := xproto.GetAtomName(x.c, xproto.Atom(xgb.Get32(b[i:]))).Reply()
		if err != nil {
			continue
		}
		switch r.Name {
		case "TARGETS", "TIMESTAMP", "MULTIPLE", "SAVE_TARGETS", "DELETE", "INCR":
		default:
			v = append(v, r.Name)
		}
	}
	return v, nil
}

type bufferAtomi []byte

func (b *bufferAtomi) Write(p []byte) (int, error) { *b = append(*b, p...); return len(p), nil }
