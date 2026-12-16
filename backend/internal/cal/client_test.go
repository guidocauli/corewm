package cal

import (
	"context"
	"encoding/json"
	"io"
	"net"
	"net/http"
	"net/http/httptest"
	"net/url"
	"os"
	"path/filepath"
	"strings"
	"testing"

	"golang.org/x/oauth2"
)

func TestDaEmail(t *testing.T) {
	t.Setenv("XDG_CONFIG_HOME", t.TempDir())
	vecchio, vecchioRealm := cercaMX, dominioMicrosoft
	defer func() { cercaMX, dominioMicrosoft = vecchio, vecchioRealm }()
	// un ente con la posta filtrata da un suo server ma il tenant Microsoft 365
	dominioMicrosoft = func(_ context.Context, e string) bool { return strings.HasSuffix(e, "@ricerca.it") }
	cercaMX = func(_ context.Context, dom string) ([]*net.MX, error) {
		switch dom {
		case "azienda.it":
			return []*net.MX{{Host: "aspmx.l.google.com.", Pref: 1}}, nil
		case "ente.it":
			return []*net.MX{{Host: "ente-it.mail.protection.outlook.com.", Pref: 0}}, nil
		}
		return nil, &net.DNSError{Err: "no such host", Name: dom}
	}
	casi := map[string][2]string{
		"Mario.Rossi@Gmail.com":   {TipoGoogle, ""},
		"a@hotmail.it":            {TipoMicrosoft, ""},
		"a@outlook.de":            {TipoMicrosoft, ""},
		"a@icloud.com":            {TipoCalDAV, "https://caldav.icloud.com/"},
		"a@azienda.it":            {TipoGoogle, ""},
		"a@ente.it":               {TipoMicrosoft, ""},
		"a@casa.example":          {TipoCalDAV, "https://casa.example/"},
		"nome.cognome@ricerca.it": {TipoMicrosoft, ""},
		"niente":                  {"", ""},
	}
	for e, atteso := range casi {
		p := DaEmail(context.Background(), e)
		if p.Tipo != atteso[0] || p.URL != atteso[1] {
			t.Errorf("%s: %+v", e, p)
		}
	}
	if p := DaEmail(context.Background(), "x@gmail.com"); p.Serve != "client" || p.Email != "x@gmail.com" {
		t.Errorf("senza client: %+v", p)
	}
	// con il file dei client l'accesso non chiede niente
	os.MkdirAll(filepath.Join(os.Getenv("XDG_CONFIG_HOME"), "corewm"), 0o755)
	os.WriteFile(filepath.Join(os.Getenv("XDG_CONFIG_HOME"), "corewm", "calendar-oauth.toml"),
		[]byte("[google]\nclient_id = \"g\"\nclient_secret = \"s\"\n[microsoft]\nclient_id = \"m\"\n"), 0o644)
	if p := DaEmail(context.Background(), "x@gmail.com"); p.Serve != "oauth" {
		t.Errorf("con il client: %+v", p)
	}
	if a := conClient(Account{Tipo: TipoGoogle}); a.ClientID != "g" || a.ClientSecret != "s" {
		t.Errorf("client Google: %+v", a)
	}
	// il client proprio dell'account vince
	if a := conClient(Account{Tipo: TipoMicrosoft, ClientID: "mio"}); a.ClientID != "mio" {
		t.Errorf("client proprio: %+v", a)
	}
}

// accesso dal browser (PKCE, loopback): un "browser" finto segue l'indirizzo
// e un server di token finto controlla codice e verificatore
func TestAccessoLoopback(t *testing.T) {
	for _, tipo := range []string{TipoGoogle, TipoMicrosoft} {
		var sfida string
		token := httptest.NewServer(http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
			r.ParseForm()
			if r.Form.Get("code") != "CODICE" || r.Form.Get("code_verifier") == "" {
				http.Error(w, "bad", 400)
				return
			}
			w.Header().Set("Content-Type", "application/json")
			json.NewEncoder(w).Encode(map[string]any{"access_token": "AT", "refresh_token": "RT", "token_type": "Bearer", "expires_in": 3600})
		}))
		cfg := &oauth2.Config{ClientID: "id", Endpoint: oauth2.Endpoint{AuthURL: "https://accesso.example/auth", TokenURL: token.URL}}
		a := Account{Tipo: tipo, Utente: "guido@example.org"}
		tok, err := accessoLoopback(context.Background(), a, cfg, func(x Accesso) {
			u, _ := url.Parse(x.URL)
			q := u.Query()
			sfida = q.Get("code_challenge")
			if q.Get("login_hint") != "guido@example.org" || q.Get("code_challenge_method") != "S256" {
				t.Errorf("%s: indirizzo di accesso %s", tipo, x.URL)
			}
			rit := q.Get("redirect_uri")
			if (tipo == TipoMicrosoft) != strings.HasPrefix(rit, "http://localhost:") {
				t.Errorf("%s: redirect %s", tipo, rit)
			}
			// il browser torna all'app (in un'altra goroutine: mostra non deve bloccare)
			go func() {
				r, err := http.Get(strings.Replace(rit, "localhost", "127.0.0.1", 1) + "?state=" + url.QueryEscape(q.Get("state")) + "&code=CODICE")
				if err == nil {
					io.Copy(io.Discard, r.Body)
					r.Body.Close()
				}
			}()
		})
		token.Close()
		if err != nil || tok.AccessToken != "AT" || tok.RefreshToken != "RT" || sfida == "" {
			t.Fatalf("%s: %v %+v", tipo, err, tok)
		}
	}
}
