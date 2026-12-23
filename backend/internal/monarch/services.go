// services.go — Monarch, Guido Cauli <guido.cauli@gmail.com>
//
// Servizi systemd di sistema e dell'utente: elenco con stato e avvio
// automatico, avvio/arresto/riavvio/abilitazione (systemctl: per quelli di
// sistema chiede polkit), log dal journal.

package monarch

import (
	"context"
	"encoding/json"
	"fmt"
	"os/exec"
	"sort"
	"strconv"
	"strings"
	"time"

	"corewm/internal/remoto"
)

// Service: un'unità .service.
type Service struct {
	Name        string `json:"name"`
	Description string `json:"description"`
	Load        string `json:"load"`
	Active      string `json:"active"` // active, inactive, failed…
	Sub         string `json:"sub"`    // running, exited, dead…
	Enabled     string `json:"enabled"`
}

func systemctl(ctx context.Context, h *remoto.Host, user bool, args ...string) ([]byte, error) {
	if user {
		args = append([]string{"--user"}, args...)
	}
	c, cancel := context.WithTimeout(ctx, 20*time.Second)
	defer cancel()
	return h.Esegui(c, append(append([]string{"systemctl"}, args...), "--no-pager")...)
}

// Services: le unità .service caricate e quelle installate.
func Services(ctx context.Context, h *remoto.Host, user bool) ([]Service, error) {
	if _, err := exec.LookPath("systemctl"); err != nil && !h.Remoto() {
		return nil, fmt.Errorf("systemctl not found")
	}
	byName := map[string]*Service{}
	// unità caricate (con lo stato)
	if b, err := systemctl(ctx, h, user, "list-units", "--type=service", "--all", "--output=json"); err == nil && len(b) > 0 {
		var l []struct {
			Unit, Load, Active, Sub, Description string
		}
		if json.Unmarshal(b, &l) == nil {
			for _, u := range l {
				byName[u.Unit] = &Service{Name: u.Unit, Description: u.Description, Load: u.Load, Active: u.Active, Sub: u.Sub}
			}
		}
	} else if err != nil && !strings.Contains(strings.ToLower(err.Error()), "output") {
		return nil, err
	}
	if len(byName) == 0 {
		// systemd senza --output=json: righe di testo
		b, err := systemctl(ctx, h, user, "list-units", "--type=service", "--all", "--plain", "--no-legend")
		if err != nil {
			return nil, err
		}
		for _, l := range strings.Split(string(b), "\n") {
			f := strings.Fields(l)
			if len(f) >= 4 {
				byName[f[0]] = &Service{Name: f[0], Load: f[1], Active: f[2], Sub: f[3], Description: strings.Join(f[4:], " ")}
			}
		}
	}
	// avvio automatico (anche delle unità non caricate)
	if b, err := systemctl(ctx, h, user, "list-unit-files", "--type=service", "--plain", "--no-legend"); err == nil {
		for _, l := range strings.Split(string(b), "\n") {
			f := strings.Fields(l)
			if len(f) < 2 || strings.Contains(f[0], "@.") {
				continue
			}
			s := byName[f[0]]
			if s == nil {
				s = &Service{Name: f[0], Active: "inactive", Sub: "dead", Load: "not-loaded"}
				byName[f[0]] = s
			}
			s.Enabled = f[1]
		}
	}
	out := make([]Service, 0, len(byName))
	for _, s := range byName {
		out = append(out, *s)
	}
	sort.Slice(out, func(i, j int) bool { return out[i].Name < out[j].Name })
	return out, nil
}

// ServiceActions: le azioni ammesse.
var ServiceActions = map[string]bool{"start": true, "stop": true, "restart": true, "reload": true, "enable": true, "disable": true}

// ServiceDo esegue un'azione su un servizio: qui con polkit per quelli di
// sistema, su un host da root o con sudo.
func ServiceDo(ctx context.Context, h *remoto.Host, password, action, name string, user bool) error {
	if !ServiceActions[action] {
		return fmt.Errorf("unknown action %q", action)
	}
	if name == "" || strings.ContainsAny(name, " /") || strings.HasPrefix(name, "-") {
		return fmt.Errorf("invalid unit %q", name)
	}
	args := []string{action, name}
	if action == "enable" || action == "disable" {
		args = []string{action, "--now", name}
	}
	if h.Remoto() && !user {
		c, cancel := context.WithTimeout(ctx, 60*time.Second)
		defer cancel()
		_, err := h.EseguiRoot(c, password, append(append([]string{"systemctl"}, args...), "--no-pager")...)
		return err
	}
	_, err := systemctl(ctx, h, user, args...)
	return err
}

// Journal: le ultime righe del log del servizio.
func Journal(ctx context.Context, h *remoto.Host, name string, user bool, lines int) (string, error) {
	if name == "" || strings.HasPrefix(name, "-") {
		return "", fmt.Errorf("invalid unit %q", name)
	}
	if lines <= 0 || lines > 5000 {
		lines = 300
	}
	args := []string{"-u", name, "-n", strconv.Itoa(lines), "-o", "short-iso", "--no-pager", "-q"}
	if user {
		args = append([]string{"--user"}, args...)
	}
	c, cancel := context.WithTimeout(ctx, 15*time.Second)
	defer cancel()
	out, err := h.Esegui(c, append([]string{"journalctl"}, args...)...)
	if err != nil && len(out) == 0 {
		return "", err
	}
	return string(out), nil
}
