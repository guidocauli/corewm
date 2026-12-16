// rete.go — Core:Cal — Guido Cauli
//
// Client HTTP dei calendari online: User-Agent del programma, autenticazione
// Basic (CalDAV) o OAuth2 (Google, Microsoft) con il token che si rinnova da
// sé e si risalva nel portachiavi. Accesso OAuth: Google con il redirect su
// 127.0.0.1 e PKCE (il browser si apre da sé), Microsoft con il codice del
// dispositivo (microsoft.com/devicelogin).

package cal

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"fmt"
	"net"
	"net/http"
	"os/exec"
	"strings"
	"sync"
	"time"

	"golang.org/x/oauth2"

	"corewm/internal/i18n"
)

// Versione: la imposta il programma (per lo User-Agent).
var Versione = "dev"

type trasporto struct {
	base http.RoundTripper
	auth func(*http.Request)
}

func (t *trasporto) RoundTrip(r *http.Request) (*http.Response, error) {
	r = r.Clone(r.Context())
	r.Header.Set("User-Agent", "CoreCal/"+Versione+" (Core:WM)")
	if t.auth != nil {
		t.auth(r)
	}
	b := t.base
	if b == nil {
		b = http.DefaultTransport
	}
	return b.RoundTrip(r)
}

func clientBasic(utente, password string) *http.Client {
	return &http.Client{Timeout: 60 * time.Second, Transport: &trasporto{auth: func(r *http.Request) {
		if utente != "" || password != "" {
			r.SetBasicAuth(utente, password)
		}
	}}}
}

// ---------------------------------------------------------------- OAuth2

func configOAuth(a Account) *oauth2.Config {
	a = conClient(a)
	if a.ClientID == "" {
		return nil
	}
	switch a.Tipo {
	case TipoGoogle:
		return &oauth2.Config{
			ClientID: a.ClientID, ClientSecret: a.ClientSecret,
			Endpoint: oauth2.Endpoint{AuthURL: "https://accounts.google.com/o/oauth2/auth", TokenURL: "https://oauth2.googleapis.com/token"},
			Scopes:   []string{"https://www.googleapis.com/auth/calendar", "https://www.googleapis.com/auth/tasks"},
		}
	case TipoMicrosoft:
		t := a.Tenant
		if t == "" {
			t = "common"
		}
		base := "https://login.microsoftonline.com/" + t + "/oauth2/v2.0/"
		return &oauth2.Config{
			ClientID: a.ClientID,
			Endpoint: oauth2.Endpoint{AuthURL: base + "authorize", TokenURL: base + "token", DeviceAuthURL: base + "devicecode"},
			Scopes:   []string{"offline_access", "Calendars.ReadWrite", "Tasks.ReadWrite"},
		}
	}
	return nil
}

// sorgente di token che risalva quello rinnovato
type tokenSalvato struct {
	mu   sync.Mutex
	base oauth2.TokenSource
	id   string
	ult  string
}

func (t *tokenSalvato) Token() (*oauth2.Token, error) {
	t.mu.Lock()
	defer t.mu.Unlock()
	tok, err := t.base.Token()
	if err != nil {
		return nil, i18n.Errorf("login expired: sign in to the account again (%v)", err)
	}
	if tok.AccessToken != t.ult {
		t.ult = tok.AccessToken
		if b, err := json.Marshal(tok); err == nil {
			SalvaSegreto(t.id, string(b))
		}
	}
	return tok, nil
}

func clientOAuth(ctx context.Context, a Account) (*http.Client, error) {
	s, err := Segreto(a)
	if err != nil {
		return nil, i18n.Errorf("%s: sign in first (corewm-cal login %s)", a.Nome, a.ID)
	}
	var tok oauth2.Token
	if err := json.Unmarshal([]byte(s), &tok); err != nil {
		return nil, i18n.Errorf("%s: sign in first (corewm-cal login %s)", a.Nome, a.ID)
	}
	ts := &tokenSalvato{base: configOAuth(a).TokenSource(context.Background(), &tok), id: a.ID, ult: tok.AccessToken}
	return &http.Client{Timeout: 60 * time.Second, Transport: &trasporto{auth: func(r *http.Request) {
		if t, err := ts.Token(); err == nil {
			t.SetAuthHeader(r)
		}
	}}}, nil
}

// Accesso: cosa mostrare all'utente durante il login OAuth.
type Accesso struct {
	URL    string `json:"url"`
	Codice string `json:"code,omitempty"` // Microsoft: il codice del dispositivo
}

// Accedi fa il login OAuth di un account e salva il token. mostra riceve
// l'indirizzo da aprire appena è pronto (con dispositivo anche il codice da
// inserire: per i computer senza browser, Microsoft).
func Accedi(ctx context.Context, a Account, dispositivo bool, mostra func(Accesso)) error {
	cfg := configOAuth(a)
	if cfg == nil {
		if a.Tipo == TipoGoogle || a.Tipo == TipoMicrosoft {
			return i18n.Errorf("%s: no OAuth client for this service (see calendar-oauth.toml in the README)", a.Nome)
		}
		return i18n.Errorf("%s: this account has no OAuth login", a.Nome)
	}
	var tok *oauth2.Token
	var err error
	if dispositivo && a.Tipo == TipoMicrosoft {
		d, err := cfg.DeviceAuth(ctx)
		if err != nil {
			return err
		}
		mostra(Accesso{URL: d.VerificationURI, Codice: d.UserCode})
		apriBrowser(d.VerificationURI)
		if tok, err = cfg.DeviceAccessToken(ctx, d); err != nil {
			return err
		}
	} else if tok, err = accessoLoopback(ctx, a, cfg, mostra); err != nil {
		return err
	}
	b, _ := json.Marshal(tok)
	return SalvaSegreto(a.ID, string(b))
}

func apriBrowser(url string) {
	for _, c := range []string{"core-open", "xdg-open"} {
		if p, err := exec.LookPath(c); err == nil {
			cmd := exec.Command(p, url)
			if cmd.Start() == nil {
				go cmd.Wait()
				return
			}
		}
	}
}

// getJSON / inviaJSON: richieste REST (Graph, Google)
func getJSON(ctx context.Context, hc *http.Client, url string, v any) error {
	req, _ := http.NewRequestWithContext(ctx, http.MethodGet, url, nil)
	req.Header.Set("Accept", "application/json")
	res, err := hc.Do(req)
	if err != nil {
		return err
	}
	defer res.Body.Close()
	if res.StatusCode >= 300 {
		return erroreREST(res)
	}
	return json.NewDecoder(res.Body).Decode(v)
}

func inviaJSON(ctx context.Context, hc *http.Client, metodo, url, etag string, corpo, v any) error {
	var r *strings.Reader
	if corpo != nil {
		b, _ := json.Marshal(corpo)
		r = strings.NewReader(string(b))
	} else {
		r = strings.NewReader("")
	}
	req, _ := http.NewRequestWithContext(ctx, metodo, url, r)
	req.Header.Set("Content-Type", "application/json")
	req.Header.Set("Accept", "application/json")
	if etag != "" {
		req.Header.Set("If-Match", etag)
	}
	res, err := hc.Do(req)
	if err != nil {
		return err
	}
	defer res.Body.Close()
	switch {
	case res.StatusCode == http.StatusPreconditionFailed:
		return errConflitto
	case res.StatusCode == http.StatusNotFound || res.StatusCode == http.StatusGone:
		return errNonTrovato
	case res.StatusCode >= 300:
		return erroreREST(res)
	}
	if v != nil && res.StatusCode != http.StatusNoContent {
		return json.NewDecoder(res.Body).Decode(v)
	}
	return nil
}

func erroreREST(res *http.Response) error {
	var e struct {
		Error any `json:"error"`
	}
	json.NewDecoder(res.Body).Decode(&e)
	msg := ""
	switch x := e.Error.(type) {
	case string:
		msg = x
	case map[string]any:
		if m, ok := x["message"].(string); ok {
			msg = m
		}
	}
	if res.StatusCode == http.StatusUnauthorized {
		return i18n.Errorf("access denied (sign in again): %s", msg)
	}
	return fmt.Errorf("HTTP %d: %s", res.StatusCode, msg)
}

// accessoLoopback: il browser torna su un indirizzo locale con il codice
// (PKCE). Google vuole 127.0.0.1, Microsoft localhost (in ascolto su IPv4 e
// IPv6: il browser può risolverlo in tutti e due).
func accessoLoopback(ctx context.Context, a Account, cfg *oauth2.Config, mostra func(Accesso)) (*oauth2.Token, error) {
	l, err := net.Listen("tcp", "127.0.0.1:0")
	if err != nil {
		return nil, err
	}
	porta := l.Addr().(*net.TCPAddr).Port
	ascolti := []net.Listener{l}
	host := "127.0.0.1"
	if a.Tipo == TipoMicrosoft {
		host = "localhost"
		if l6, err := net.Listen("tcp", fmt.Sprintf("[::1]:%d", porta)); err == nil {
			ascolti = append(ascolti, l6)
		}
	}
	cfg.RedirectURL = fmt.Sprintf("http://%s:%d/", host, porta)
	b := make([]byte, 16)
	rand.Read(b)
	stato := hex.EncodeToString(b)
	verifier := oauth2.GenerateVerifier()
	opz := []oauth2.AuthCodeOption{oauth2.S256ChallengeOption(verifier)}
	if a.Tipo == TipoGoogle {
		// Google: il token di rinnovo solo con access_type=offline
		opz = append(opz, oauth2.AccessTypeOffline, oauth2.SetAuthURLParam("prompt", "consent"))
	} else {
		// Microsoft: il rinnovo viene dallo scope offline_access
		opz = append(opz, oauth2.SetAuthURLParam("prompt", "select_account"))
	}
	// l'indirizzo dell'account: la pagina di accesso lo propone già
	if strings.Contains(a.Utente, "@") {
		opz = append(opz, oauth2.SetAuthURLParam("login_hint", a.Utente))
	}
	url := cfg.AuthCodeURL(stato, opz...)
	codici := make(chan [2]string, 1)
	srv := &http.Server{Handler: http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		q := r.URL.Query()
		if q.Get("state") != stato {
			http.Error(w, "state", http.StatusBadRequest)
			return
		}
		w.Header().Set("Content-Type", "text/html; charset=utf-8")
		testo := i18n.T("ui.cal_login_ok")
		if q.Get("error") != "" {
			testo = i18n.T("ui.cal_login_rifiutato")
		}
		fmt.Fprint(w, "<html><body style='font-family:sans-serif;background:#06080e;color:#19f0ff'><h2>Core:Cal</h2><p>"+testo+"</p></body></html>")
		select {
		case codici <- [2]string{q.Get("code"), q.Get("error_description") + q.Get("error")}:
		default:
		}
	})}
	for _, x := range ascolti {
		go srv.Serve(x)
	}
	defer srv.Close()
	mostra(Accesso{URL: url})
	apriBrowser(url)
	var esito [2]string
	select {
	case esito = <-codici:
	case <-ctx.Done():
		return nil, ctx.Err()
	case <-time.After(10 * time.Minute):
		return nil, i18n.Errorf("login timed out")
	}
	if esito[0] == "" {
		if esito[1] != "" {
			return nil, i18n.Errorf("login refused: %s", esito[1])
		}
		return nil, i18n.Errorf("login refused")
	}
	return cfg.Exchange(ctx, esito[0], oauth2.VerifierOption(verifier))
}
