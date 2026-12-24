// IPP, il minimo per interrogare una stampante — Core:WM — Guido Cauli <guido.cauli@gmail.com>
//
// Get-Printer-Attributes (RFC 8011) scritto a mano: dice modello, linguaggi
// e se la stampante funziona senza driver, da utente e senza altri
// programmi. Si legge soltanto.
package stampa

import (
	"bytes"
	"context"
	"crypto/tls"
	"encoding/binary"
	"errors"
	"io"
	"net/http"
	"time"
)

// gli attributi chiesti alla stampante
var attributiIPP = []string{
	"printer-make-and-model", "printer-device-id", "printer-info", "printer-location",
	"document-format-supported", "ipp-versions-supported", "printer-uri-supported",
}

func richiestaIPP(uri string) []byte {
	var b bytes.Buffer
	b.Write([]byte{2, 0, 0, 0x0B, 0, 0, 0, 1, 1}) // 2.0, Get-Printer-Attributes, id 1, attributi dell'operazione
	attr := func(tag byte, nome, v string) {
		b.WriteByte(tag)
		_ = binary.Write(&b, binary.BigEndian, uint16(len(nome)))
		b.WriteString(nome)
		_ = binary.Write(&b, binary.BigEndian, uint16(len(v)))
		b.WriteString(v)
	}
	attr(0x47, "attributes-charset", "utf-8")
	attr(0x48, "attributes-natural-language", "en")
	attr(0x45, "printer-uri", uri)
	for i, a := range attributiIPP {
		n := "requested-attributes"
		if i > 0 {
			n = "" // un altro valore dello stesso attributo
		}
		attr(0x44, n, a)
	}
	b.WriteByte(3)
	return b.Bytes()
}

var errIPP = errors.New("invalid IPP answer")

// leggiIPP: gli attributi di testo di una risposta riuscita.
func leggiIPP(b []byte) (map[string][]string, error) {
	if len(b) < 9 {
		return nil, errIPP
	}
	if stato := binary.BigEndian.Uint16(b[2:]); stato > 0xFF {
		return nil, errIPP // client-error, server-error
	}
	r := map[string][]string{}
	nome := ""
	b = b[8:]
	for len(b) > 0 {
		tag := b[0]
		b = b[1:]
		if tag == 3 {
			return r, nil
		}
		if tag < 0x10 {
			nome = ""
			continue
		}
		campo := func() (string, bool) {
			if len(b) < 2 {
				return "", false
			}
			n := int(binary.BigEndian.Uint16(b))
			if len(b) < 2+n {
				return "", false
			}
			v := string(b[2 : 2+n])
			b = b[2+n:]
			return v, true
		}
		n, ok := campo()
		if !ok {
			return nil, errIPP
		}
		v, ok := campo()
		if !ok {
			return nil, errIPP
		}
		if n != "" {
			nome = n
		}
		// i valori di testo (testo, nome, parola chiave, URI, tipo MIME…);
		// quelli con lingua (0x35, 0x36): lingua e testo, ciascuno con la lunghezza
		switch {
		case tag == 0x35 || tag == 0x36:
			if len(v) >= 2 {
				l := int(binary.BigEndian.Uint16([]byte(v)))
				if len(v) >= 4+l {
					r[nome] = append(r[nome], v[4+l:])
				}
			}
		case tag >= 0x40 && tag < 0x4A:
			r[nome] = append(r[nome], v)
		}
	}
	return nil, errIPP
}

// interrogaIPP: gli attributi della stampante a url (http o https). Il
// certificato non si verifica: quelli delle stampanti sono autofirmati, e
// qui non si manda nulla di riservato.
func interrogaIPP(ctx context.Context, url, uri string) (map[string][]string, error) {
	ctx, fine := context.WithTimeout(ctx, 4*time.Second)
	defer fine()
	req, err := http.NewRequestWithContext(ctx, http.MethodPost, url, bytes.NewReader(richiestaIPP(uri)))
	if err != nil {
		return nil, err
	}
	req.Header.Set("Content-Type", "application/ipp")
	c := &http.Client{
		Transport: &http.Transport{
			Proxy:             nil,                                                                 // la stampante è in rete locale
			TLSClientConfig:   &tls.Config{InsecureSkipVerify: true, MinVersion: tls.VersionTLS10}, //nolint:gosec
			DisableKeepAlives: true,
		},
		CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse },
	}
	resp, err := c.Do(req)
	if err != nil {
		return nil, err
	}
	defer resp.Body.Close()
	if resp.StatusCode != http.StatusOK {
		return nil, errIPP
	}
	b, err := io.ReadAll(io.LimitReader(resp.Body, 512*1024))
	if err != nil {
		return nil, err
	}
	return leggiIPP(b)
}
