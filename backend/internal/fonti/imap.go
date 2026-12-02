// imap.go — fonti — Guido Cauli <guido.cauli@gmail.com>
//
// Fonte IMAP: resta collegata a una casella (TLS, IDLE) e manda una notifica
// per ogni mail nuova che passa il filtro.
//
//	imap|SERVER[:PORTA]|UTENTE|COMANDO_PASSWORD[|CARTELLA[|FILTRO]]
//
// La password non sta nel file: la scrive su stdout COMANDO_PASSWORD
// (secret-tool lookup …, pass show …). FILTRO è un'espressione regolare su
// mittente e oggetto. Il livello viene dall'oggetto (CRITICAL, ERROR, WARN…).
package fonti

import (
	"bufio"
	"context"
	"crypto/tls"
	"errors"
	"fmt"
	"mime"
	"net"
	"os/exec"
	"regexp"
	"strconv"
	"strings"
	"time"

	"corewm/internal/config"
)

// Posta è una mail nuova (le intestazioni che servono).
type Posta struct {
	UID     int
	Da      string
	Oggetto string
}

// ConnessioneIMAP: il minimo di IMAP4rev1 per seguire una cartella.
type ConnessioneIMAP struct {
	c   net.Conn
	r   *bufio.Reader
	tag int
}

func (x *ConnessioneIMAP) riga() (string, error) {
	l, err := x.r.ReadString('\n')
	return strings.TrimRight(l, "\r\n"), err
}

// leggiLetterale: dopo una riga che finisce con {N} arrivano N byte.
func (x *ConnessioneIMAP) leggiLetterale(l string) (string, error) {
	i := strings.LastIndex(l, "{")
	if i < 0 || !strings.HasSuffix(l, "}") {
		return "", nil
	}
	n, err := strconv.Atoi(l[i+1 : len(l)-1])
	if err != nil || n < 0 || n > 1<<20 {
		return "", errors.New("letterale non valido")
	}
	b := make([]byte, n)
	if _, err := ioReadFull(x.r, b); err != nil {
		return "", err
	}
	return string(b), nil
}

// Comando manda un comando e raccoglie le risposte non taggate fino a quella
// taggata (OK, o errore).
func (x *ConnessioneIMAP) Comando(cmd string) ([]string, error) {
	x.tag++
	t := fmt.Sprintf("c%d", x.tag)
	if _, err := fmt.Fprintf(x.c, "%s %s\r\n", t, cmd); err != nil {
		return nil, err
	}
	var out []string
	for {
		l, err := x.riga()
		if err != nil {
			return out, err
		}
		if strings.HasPrefix(l, t+" ") {
			if strings.HasPrefix(l[len(t)+1:], "OK") {
				return out, nil
			}
			return out, errors.New(strings.TrimSpace(l[len(t)+1:]))
		}
		if lett, err := x.leggiLetterale(l); err != nil {
			return out, err
		} else if lett != "" {
			l += "\n" + lett
		}
		out = append(out, l)
	}
}

func citato(s string) string {
	return `"` + strings.NewReplacer(`\`, `\\`, `"`, `\"`).Replace(s) + `"`
}

var (
	reUIDNext = regexp.MustCompile(`\[UIDNEXT (\d+)\]`)
	reUID     = regexp.MustCompile(`UID (\d+)`)
	reExists  = regexp.MustCompile(`^\* \d+ EXISTS`)
)

// Apri: connessione TLS (o in chiaro sulla 143, per le prove), login, cartella.
// Restituisce UIDNEXT della cartella.
func ApriIMAP(ctx context.Context, server, utente, password, cartella string, inChiaro bool) (*ConnessioneIMAP, int, error) {
	if !strings.Contains(server, ":") {
		server += ":993"
	}
	d := &net.Dialer{Timeout: 15 * time.Second}
	var c net.Conn
	var err error
	if inChiaro {
		c, err = d.DialContext(ctx, "tcp", server)
	} else {
		host, _, _ := net.SplitHostPort(server)
		c, err = tls.DialWithDialer(d, "tcp", server, &tls.Config{ServerName: host})
	}
	if err != nil {
		return nil, 0, err
	}
	x := &ConnessioneIMAP{c: c, r: bufio.NewReader(c)}
	// un server muto non blocca la fonte: un minuto per saluto, login e cartella
	c.SetDeadline(time.Now().Add(time.Minute))
	defer c.SetDeadline(time.Time{})
	if _, err := x.riga(); err != nil { // saluto del server
		c.Close()
		return nil, 0, err
	}
	if _, err := x.Comando("LOGIN " + citato(utente) + " " + citato(password)); err != nil {
		c.Close()
		return nil, 0, fmt.Errorf("login: %v", err)
	}
	r, err := x.Comando("EXAMINE " + citato(cartella))
	if err != nil {
		c.Close()
		return nil, 0, fmt.Errorf("cartella %s: %v", cartella, err)
	}
	prossimo := 1
	for _, l := range r {
		if m := reUIDNext.FindStringSubmatch(l); m != nil {
			prossimo, _ = strconv.Atoi(m[1])
		}
	}
	return x, prossimo, nil
}

// Nuove: le mail con UID ≥ da (mittente e oggetto).
func (x *ConnessioneIMAP) Nuove(da int) ([]Posta, error) {
	x.c.SetDeadline(time.Now().Add(time.Minute))
	defer x.c.SetDeadline(time.Time{})
	r, err := x.Comando(fmt.Sprintf("UID FETCH %d:* (UID BODY.PEEK[HEADER.FIELDS (FROM SUBJECT)])", da))
	if err != nil {
		return nil, err
	}
	var out []Posta
	dec := new(mime.WordDecoder)
	for _, l := range r {
		if !strings.Contains(l, "FETCH") {
			continue
		}
		m := reUID.FindStringSubmatch(l)
		if m == nil {
			continue
		}
		uid, _ := strconv.Atoi(m[1])
		if uid < da {
			continue // "n:*" restituisce sempre almeno l'ultima
		}
		p := Posta{UID: uid}
		_, intest, _ := strings.Cut(l, "\n")
		var ultima *string
		for _, h := range strings.Split(intest, "\n") {
			h = strings.TrimRight(h, "\r")
			if (strings.HasPrefix(h, " ") || strings.HasPrefix(h, "\t")) && ultima != nil {
				*ultima += " " + strings.TrimSpace(h)
				continue
			}
			k, v, ok := strings.Cut(h, ":")
			if !ok {
				continue
			}
			switch strings.ToLower(k) {
			case "from":
				p.Da = strings.TrimSpace(v)
				ultima = &p.Da
			case "subject":
				p.Oggetto = strings.TrimSpace(v)
				ultima = &p.Oggetto
			}
		}
		if s, err := dec.DecodeHeader(p.Oggetto); err == nil {
			p.Oggetto = s
		}
		if s, err := dec.DecodeHeader(p.Da); err == nil {
			p.Da = s
		}
		out = append(out, p)
	}
	return out, nil
}

// Aspetta: IDLE finché il server dice che c'è posta (o scade il tempo).
// Senza IDLE si ripiega su un NOOP ogni minuto.
func (x *ConnessioneIMAP) Aspetta(ctx context.Context, massimo time.Duration) error {
	x.tag++
	t := fmt.Sprintf("c%d", x.tag)
	if _, err := fmt.Fprintf(x.c, "%s IDLE\r\n", t); err != nil {
		return err
	}
	l, err := x.riga()
	if err != nil {
		return err
	}
	if !strings.HasPrefix(l, "+") {
		// niente IDLE: si aspetta e si ricontrolla
		select {
		case <-ctx.Done():
		case <-time.After(time.Minute):
		}
		return nil
	}
	fine := time.Now().Add(massimo)
	for {
		x.c.SetReadDeadline(time.Now().Add(30 * time.Second))
		l, err := x.riga()
		x.c.SetReadDeadline(time.Time{})
		nuovo := err == nil && reExists.MatchString(l)
		scaduto := time.Now().After(fine) || ctx.Err() != nil
		if err != nil && !isTimeout(err) {
			return err
		}
		if nuovo || scaduto {
			fmt.Fprintf(x.c, "DONE\r\n")
			for {
				l, err := x.riga()
				if err != nil {
					return err
				}
				if strings.HasPrefix(l, t+" ") {
					return nil
				}
			}
		}
	}
}

func (x *ConnessioneIMAP) Chiudi() {
	fmt.Fprintf(x.c, "z LOGOUT\r\n")
	x.c.Close()
}

func isTimeout(err error) bool {
	var ne net.Error
	return errors.As(err, &ne) && ne.Timeout()
}

func ioReadFull(r *bufio.Reader, b []byte) (int, error) {
	n := 0
	for n < len(b) {
		k, err := r.Read(b[n:])
		n += k
		if err != nil {
			return n, err
		}
	}
	return n, nil
}

func imapFonte(ctx context.Context, f config.Fonte, u *Uscita) {
	p := f.Parametri
	server, utente, cmdPw := p[0], p[1], p[2]
	cartella := "INBOX"
	if len(p) > 3 && p[3] != "" {
		cartella = p[3]
	}
	var filtro *regexp.Regexp
	if len(p) > 4 && p[4] != "" {
		filtro, _ = regexp.Compile("(?i)" + p[4])
	}
	errore := func(msg string) {
		u.Invia(Notifica{Fonte: f.Nome, Tipo: "imap", Titolo: f.Nome, Testo: msg, Livello: "err"})
		select {
		case <-ctx.Done():
		case <-time.After(5 * time.Minute):
		}
	}
	out, err := exec.CommandContext(ctx, "sh", "-c", cmdPw).Output()
	pw := strings.TrimRight(string(out), "\r\n")
	if err != nil || pw == "" {
		errore("password: il comando non ha dato una password (" + cmdPw + ")")
		return
	}
	x, prossimo, err := ApriIMAP(ctx, server, utente, pw, cartella, strings.HasSuffix(server, ":143"))
	if err != nil {
		errore(err.Error())
		return
	}
	defer x.Chiudi()
	for ctx.Err() == nil {
		if err := x.Aspetta(ctx, 25*time.Minute); err != nil {
			return // Avvia ricollega
		}
		nuove, err := x.Nuove(prossimo)
		if err != nil {
			return
		}
		for _, m := range nuove {
			if m.UID >= prossimo {
				prossimo = m.UID + 1
			}
			if filtro != nil && !filtro.MatchString(m.Da+" "+m.Oggetto) {
				continue
			}
			liv := LivelloDi(m.Oggetto)
			if liv == "" {
				liv = "notice"
			}
			urg := "normale"
			if liv == "emerg" || liv == "alert" || liv == "crit" {
				urg = "critica"
			}
			u.Invia(Notifica{Fonte: f.Nome, Tipo: "imap", Titolo: m.Oggetto, Testo: m.Da, Urgenza: urg, Livello: liv})
		}
	}
}
