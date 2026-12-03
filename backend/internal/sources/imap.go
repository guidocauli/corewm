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
package sources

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
	"corewm/internal/i18n"
)

// Posta è una mail nuova (le intestazioni che servono).
type Mail struct {
	UID     int
	From    string
	Subject string
}

// ConnessioneIMAP: il minimo di IMAP4rev1 per seguire una cartella.
type IMAPConn struct {
	c   net.Conn
	r   *bufio.Reader
	tag int
}

func (x *IMAPConn) row() (string, error) {
	l, err := x.r.ReadString('\n')
	return strings.TrimRight(l, "\r\n"), err
}

// leggiLetterale: dopo una riga che finisce con {N} arrivano N byte.
func (x *IMAPConn) readLiteral(l string) (string, error) {
	i := strings.LastIndex(l, "{")
	if i < 0 || !strings.HasSuffix(l, "}") {
		return "", nil
	}
	n, err := strconv.Atoi(l[i+1 : len(l)-1])
	if err != nil || n < 0 || n > 1<<20 {
		return "", i18n.Errorf("invalid literal")
	}
	b := make([]byte, n)
	if _, err := ioReadFull(x.r, b); err != nil {
		return "", err
	}
	return string(b), nil
}

// Comando manda un comando e raccoglie le risposte non taggate fino a quella
// taggata (OK, o errore).
func (x *IMAPConn) Command(cmd string) ([]string, error) {
	x.tag++
	t := fmt.Sprintf("c%d", x.tag)
	if _, err := fmt.Fprintf(x.c, "%s %s\r\n", t, cmd); err != nil {
		return nil, err
	}
	var out []string
	for {
		l, err := x.row()
		if err != nil {
			return out, err
		}
		if strings.HasPrefix(l, t+" ") {
			if strings.HasPrefix(l[len(t)+1:], "OK") {
				return out, nil
			}
			return out, errors.New(strings.TrimSpace(l[len(t)+1:]))
		}
		if reads, err := x.readLiteral(l); err != nil {
			return out, err
		} else if reads != "" {
			l += "\n" + reads
		}
		out = append(out, l)
	}
}

func quoted(s string) string {
	return `"` + strings.NewReplacer(`\`, `\\`, `"`, `\"`).Replace(s) + `"`
}

var (
	reUIDNext = regexp.MustCompile(`\[UIDNEXT (\d+)\]`)
	reUID     = regexp.MustCompile(`UID (\d+)`)
	reExists  = regexp.MustCompile(`^\* \d+ EXISTS`)
)

// Apri: connessione TLS (o in chiaro sulla 143, per le prove), login, cartella.
// Restituisce UIDNEXT della cartella.
func OpenIMAP(ctx context.Context, server, user, password, folder string, plaintext bool) (*IMAPConn, int, error) {
	if !strings.Contains(server, ":") {
		server += ":993"
	}
	d := &net.Dialer{Timeout: 15 * time.Second}
	var c net.Conn
	var err error
	if plaintext {
		c, err = d.DialContext(ctx, "tcp", server)
	} else {
		host, _, _ := net.SplitHostPort(server)
		c, err = tls.DialWithDialer(d, "tcp", server, &tls.Config{ServerName: host})
	}
	if err != nil {
		return nil, 0, err
	}
	x := &IMAPConn{c: c, r: bufio.NewReader(c)}
	// un server muto non blocca la fonte: un minuto per saluto, login e cartella
	c.SetDeadline(time.Now().Add(time.Minute))
	defer c.SetDeadline(time.Time{})
	if _, err := x.row(); err != nil { // saluto del server
		c.Close()
		return nil, 0, err
	}
	if _, err := x.Command("LOGIN " + quoted(user) + " " + quoted(password)); err != nil {
		c.Close()
		return nil, 0, fmt.Errorf("login: %v", err)
	}
	r, err := x.Command("EXAMINE " + quoted(folder))
	if err != nil {
		c.Close()
		return nil, 0, i18n.Errorf("folder %s: %v", folder, err)
	}
	following := 1
	for _, l := range r {
		if m := reUIDNext.FindStringSubmatch(l); m != nil {
			following, _ = strconv.Atoi(m[1])
		}
	}
	return x, following, nil
}

// Nuove: le mail con UID ≥ da (mittente e oggetto).
func (x *IMAPConn) NewOnes(from int) ([]Mail, error) {
	x.c.SetDeadline(time.Now().Add(time.Minute))
	defer x.c.SetDeadline(time.Time{})
	r, err := x.Command(fmt.Sprintf("UID FETCH %d:* (UID BODY.PEEK[HEADER.FIELDS (FROM SUBJECT)])", from))
	if err != nil {
		return nil, err
	}
	var out []Mail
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
		if uid < from {
			continue // "n:*" restituisce sempre almeno l'ultima
		}
		p := Mail{UID: uid}
		_, header, _ := strings.Cut(l, "\n")
		var last *string
		for _, h := range strings.Split(header, "\n") {
			h = strings.TrimRight(h, "\r")
			if (strings.HasPrefix(h, " ") || strings.HasPrefix(h, "\t")) && last != nil {
				*last += " " + strings.TrimSpace(h)
				continue
			}
			k, v, ok := strings.Cut(h, ":")
			if !ok {
				continue
			}
			switch strings.ToLower(k) {
			case "from":
				p.From = strings.TrimSpace(v)
				last = &p.From
			case "subject":
				p.Subject = strings.TrimSpace(v)
				last = &p.Subject
			}
		}
		if s, err := dec.DecodeHeader(p.Subject); err == nil {
			p.Subject = s
		}
		if s, err := dec.DecodeHeader(p.From); err == nil {
			p.From = s
		}
		out = append(out, p)
	}
	return out, nil
}

// Aspetta: IDLE finché il server dice che c'è posta (o scade il tempo).
// Senza IDLE si ripiega su un NOOP ogni minuto.
func (x *IMAPConn) Wait(ctx context.Context, maximum time.Duration) error {
	x.tag++
	t := fmt.Sprintf("c%d", x.tag)
	if _, err := fmt.Fprintf(x.c, "%s IDLE\r\n", t); err != nil {
		return err
	}
	l, err := x.row()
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
	end := time.Now().Add(maximum)
	for {
		x.c.SetReadDeadline(time.Now().Add(30 * time.Second))
		l, err := x.row()
		x.c.SetReadDeadline(time.Time{})
		fresh := err == nil && reExists.MatchString(l)
		expired := time.Now().After(end) || ctx.Err() != nil
		if err != nil && !isTimeout(err) {
			return err
		}
		if fresh || expired {
			fmt.Fprintf(x.c, "DONE\r\n")
			for {
				l, err := x.row()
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

func (x *IMAPConn) Close() {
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

func imapSource(ctx context.Context, f config.Source, u *Output) {
	p := f.Params
	server, user, cmdPw := p[0], p[1], p[2]
	folder := "INBOX"
	if len(p) > 3 && p[3] != "" {
		folder = p[3]
	}
	var filter *regexp.Regexp
	if len(p) > 4 && p[4] != "" {
		filter, _ = regexp.Compile("(?i)" + p[4])
	}
	errMsg := func(msg string) {
		u.Send(Notify{Source: f.Name, Kind: "imap", Title: f.Name, Text: msg, Level: "err"})
		select {
		case <-ctx.Done():
		case <-time.After(5 * time.Minute):
		}
	}
	out, err := exec.CommandContext(ctx, "sh", "-c", cmdPw).Output()
	pw := strings.TrimRight(string(out), "\r\n")
	if err != nil || pw == "" {
		errMsg(i18n.Sprintf("password: the command returned no password (%s)", cmdPw))
		return
	}
	x, following, err := OpenIMAP(ctx, server, user, pw, folder, strings.HasSuffix(server, ":143"))
	if err != nil {
		errMsg(err.Error())
		return
	}
	defer x.Close()
	for ctx.Err() == nil {
		if err := x.Wait(ctx, 25*time.Minute); err != nil {
			return // Avvia ricollega
		}
		newOnes, err := x.NewOnes(following)
		if err != nil {
			return
		}
		for _, m := range newOnes {
			if m.UID >= following {
				following = m.UID + 1
			}
			if filter != nil && !filter.MatchString(m.From+" "+m.Subject) {
				continue
			}
			lvl := LevelOf(m.Subject)
			if lvl == "" {
				lvl = "notice"
			}
			urg := "normal"
			if lvl == "emerg" || lvl == "alert" || lvl == "crit" {
				urg = "critical"
			}
			u.Send(Notify{Source: f.Name, Kind: "imap", Title: m.Subject, Text: m.From, Urgency: urg, Level: lvl})
		}
	}
}
