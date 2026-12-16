// Core:Cal — Guido Cauli — Licenza GPL-3.0
//
// Client OAuth di Core:Cal per gli account normali di Google (Gmail) e
// Microsoft (Outlook.com, Hotmail, Live, Microsoft 365): con questi
// all'utente basta accedere dal browser, senza registrare un'app sua.
// Vengono, in quest'ordine, da:
//   - l'account stesso (client_id e client_secret: un client proprio);
//   - ~/.config/corewm/calendar-oauth.toml, poi /etc/corewm/calendar-oauth.toml;
//   - la compilazione (make legge oauth.env, fuori dal repository):
//     -ldflags "-X corewm/internal/cal.GoogleClientID=…" e simili.
// Per un'app desktop i dati del client non sono segreti (li hanno tutti i
// programmi installati): proteggono gli accessi PKCE e il loopback locale.

package cal

import (
	"context"
	"encoding/json"
	"io"
	"net"
	"net/http"
	"net/url"
	"os"
	"strings"
	"time"

	"corewm/internal/config"

	"github.com/BurntSushi/toml"
)

// i server di posta di un dominio (sostituibile nei test)
var cercaMX = net.DefaultResolver.LookupMX

// impostati alla compilazione
var (
	GoogleClientID     string
	GoogleClientSecret string
	MicrosoftClientID  string
)

type fileClient struct {
	Google struct {
		ClientID     string `toml:"client_id"`
		ClientSecret string `toml:"client_secret"`
	} `toml:"google"`
	Microsoft struct {
		ClientID string `toml:"client_id"`
		Tenant   string `toml:"tenant"`
	} `toml:"microsoft"`
}

func leggiFileClient() fileClient {
	var f fileClient
	for _, p := range []string{config.Path("calendar-oauth.toml"), "/etc/corewm/calendar-oauth.toml"} {
		b, err := os.ReadFile(p)
		if err != nil {
			continue
		}
		var x fileClient
		if _, err := toml.Decode(string(b), &x); err != nil {
			continue
		}
		if f.Google.ClientID == "" && x.Google.ClientID != "" {
			f.Google = x.Google
		}
		if f.Microsoft.ClientID == "" && x.Microsoft.ClientID != "" {
			f.Microsoft = x.Microsoft
		}
	}
	return f
}

// conClient: l'account con il client OAuth da usare (il suo, se ne ha uno)
func conClient(a Account) Account {
	if strings.TrimSpace(a.ClientID) != "" {
		return a
	}
	f := leggiFileClient()
	switch a.Tipo {
	case TipoGoogle:
		if f.Google.ClientID != "" {
			a.ClientID, a.ClientSecret = f.Google.ClientID, f.Google.ClientSecret
		} else {
			a.ClientID, a.ClientSecret = GoogleClientID, GoogleClientSecret
		}
	case TipoMicrosoft:
		if f.Microsoft.ClientID != "" {
			a.ClientID = f.Microsoft.ClientID
			if a.Tenant == "" {
				a.Tenant = f.Microsoft.Tenant
			}
		} else {
			a.ClientID = MicrosoftClientID
		}
	}
	return a
}

// ClientDisponibili: per quali servizi c'è un client di Core:Cal (l'utente
// non deve inserire niente)
func ClientDisponibili() map[string]bool {
	return map[string]bool{
		TipoGoogle:    conClient(Account{Tipo: TipoGoogle}).ClientID != "",
		TipoMicrosoft: conClient(Account{Tipo: TipoMicrosoft}).ClientID != "",
	}
}

// Proposta: il tipo di account dedotto da un indirizzo email.
type Proposta struct {
	Tipo  string `json:"type"`            // google, microsoft, caldav ("" = non si sa)
	URL   string `json:"url,omitempty"`   // CalDAV
	Nome  string `json:"name"`            // nome dell'account
	Email string `json:"email"`           // per l'accesso (login_hint) o l'utente CalDAV
	Come  string `json:"how,omitempty"`   // dominio noto, mx, dominio
	Serve string `json:"needs,omitempty"` // oauth, password, client (manca il client)
}

// i servizi con un indirizzo CalDAV noto
var davNoti = map[string]string{
	"icloud.com": "https://caldav.icloud.com/", "me.com": "https://caldav.icloud.com/", "mac.com": "https://caldav.icloud.com/",
	"fastmail.com": "https://caldav.fastmail.com/", "fastmail.fm": "https://caldav.fastmail.com/",
	"yahoo.com": "https://caldav.calendar.yahoo.com/", "yahoo.it": "https://caldav.calendar.yahoo.com/",
	"gmx.net": "https://caldav.gmx.net/", "gmx.de": "https://caldav.gmx.net/", "gmx.com": "https://caldav.gmx.com/",
	"web.de": "https://caldav.web.de/", "posteo.de": "https://posteo.de:8443/", "posteo.net": "https://posteo.de:8443/",
	"mailbox.org": "https://dav.mailbox.org/", "zoho.com": "https://calendar.zoho.com/", "zohomail.com": "https://calendar.zoho.com/",
}

var dominiGoogle = map[string]bool{"gmail.com": true, "googlemail.com": true, "google.com": true}

var dominiMicrosoft = map[string]bool{"outlook.com": true, "outlook.it": true, "hotmail.com": true, "hotmail.it": true,
	"live.com": true, "live.it": true, "msn.com": true, "passport.com": true, "windowslive.com": true}

// DaEmail deduce il servizio da un indirizzo: domini noti, poi i server di
// posta (MX) per i domini propri (Google Workspace, Microsoft 365), infine
// la scoperta CalDAV sul dominio.
func DaEmail(ctx context.Context, email string) Proposta {
	email = strings.TrimSpace(strings.ToLower(email))
	p := Proposta{Email: email, Nome: email}
	at := strings.LastIndex(email, "@")
	if at <= 0 || at == len(email)-1 {
		return p
	}
	dom := email[at+1:]
	switch {
	case dominiGoogle[dom]:
		p.Tipo, p.Come = TipoGoogle, "domain"
	case dominiMicrosoft[dom] || strings.HasPrefix(dom, "outlook.") || strings.HasPrefix(dom, "hotmail.") || strings.HasPrefix(dom, "live."):
		p.Tipo, p.Come = TipoMicrosoft, "domain"
	case davNoti[dom] != "":
		p.Tipo, p.URL, p.Come = TipoCalDAV, davNoti[dom], "domain"
	default:
		c, stop := context.WithTimeout(ctx, 3*time.Second)
		defer stop()
		mx, _ := cercaMX(c, dom)
		for _, m := range mx {
			h := strings.ToLower(strings.TrimSuffix(m.Host, "."))
			if strings.HasSuffix(h, ".google.com") || strings.HasSuffix(h, ".googlemail.com") || strings.HasSuffix(h, ".smtp.goog") {
				p.Tipo, p.Come = TipoGoogle, "mx"
				break
			}
			if strings.HasSuffix(h, ".protection.outlook.com") || strings.HasSuffix(h, ".outlook.com") {
				p.Tipo, p.Come = TipoMicrosoft, "mx"
				break
			}
		}
		// i server di posta possono passare da un filtro dell'ente: si chiede a
		// Microsoft se il dominio è di un tenant Microsoft 365
		if p.Tipo == "" && dominioMicrosoft(c, email) {
			p.Tipo, p.Come = TipoMicrosoft, "realm"
		}
		if p.Tipo == "" {
			// dominio proprio: Nextcloud, Radicale… (la scoperta CalDAV
			// parte dal dominio: .well-known e record SRV)
			p.Tipo, p.URL, p.Come = TipoCalDAV, "https://"+dom+"/", "dav"
		}
	}
	switch p.Tipo {
	case TipoGoogle, TipoMicrosoft:
		p.Serve = "oauth"
		if !ClientDisponibili()[p.Tipo] {
			p.Serve = "client"
		}
	case TipoCalDAV:
		p.Serve = "password"
	}
	return p
}

// dominioMicrosoft: il dominio dell'indirizzo è in un tenant Microsoft Entra
// (Microsoft 365)? Lo dice il servizio pubblico "userrealm" usato dalle
// pagine di accesso: Managed o Federated sì, Unknown no.
var dominioMicrosoft = func(ctx context.Context, email string) bool {
	req, err := http.NewRequestWithContext(ctx, "GET", "https://login.microsoftonline.com/common/userrealm/"+url.PathEscape(email)+"?api-version=2.0", nil)
	if err != nil {
		return false
	}
	r, err := (&http.Client{Transport: &trasporto{}}).Do(req)
	if err != nil {
		return false
	}
	defer r.Body.Close()
	var x struct {
		NameSpaceType string `json:"NameSpaceType"`
	}
	if r.StatusCode != 200 || json.NewDecoder(io.LimitReader(r.Body, 1<<16)).Decode(&x) != nil {
		return false
	}
	return x.NameSpaceType == "Managed" || x.NameSpaceType == "Federated"
}
