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

func systemctl(ctx context.Context, user bool, args ...string) ([]byte, error) {
	if user {
		args = append([]string{"--user"}, args...)
	}
	c, cancel := context.WithTimeout(ctx, 20*time.Second)
	defer cancel()
	cmd := exec.CommandContext(c, "systemctl", append(args, "--no-pager")...)
	out, err := cmd.Output()
	if err != nil {
		if ee, ok := err.(*exec.ExitError); ok && len(ee.Stderr) > 0 {
			return out, fmt.Errorf("%s", strings.TrimSpace(string(ee.Stderr)))
		}
	}
	return out, err
}

// Services: le unità .service caricate e quelle installate.
func Services(ctx context.Context, user bool) ([]Service, error) {
	if _, err := exec.LookPath("systemctl"); err != nil {
		return nil, fmt.Errorf("systemctl not found")
	}
	byName := map[string]*Service{}
	// unità caricate (con lo stato)
	if b, err := systemctl(ctx, user, "list-units", "--type=service", "--all", "--output=json"); err == nil && len(b) > 0 {
		var l []struct {
			Unit, Load, Active, Sub, Description string
		}
		if json.Unmarshal(b, &l) == nil {
			for _, u := range l {
				byName[u.Unit] = &Service{Name: u.Unit, Description: u.Description, Load: u.Load, Active: u.Active, Sub: u.Sub}
			}
		}
	} else if err != nil && !strings.Contains(err.Error(), "output") {
		return nil, err
	}
	if len(byName) == 0 {
		// systemd senza --output=json: righe di testo
		b, err := systemctl(ctx, user, "list-units", "--type=service", "--all", "--plain", "--no-legend")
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
	if b, err := systemctl(ctx, user, "list-unit-files", "--type=service", "--plain", "--no-legend"); err == nil {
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

// ServiceDo esegue un'azione su un servizio (systemctl, polkit per quelli
// di sistema).
func ServiceDo(ctx context.Context, action, name string, user bool) error {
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
	_, err := systemctl(ctx, user, args...)
	return err
}

// Journal: le ultime righe del log del servizio.
func Journal(ctx context.Context, name string, user bool, lines int) (string, error) {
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
	out, err := exec.CommandContext(c, "journalctl", args...).CombinedOutput()
	if err != nil && len(out) == 0 {
		return "", err
	}
	return string(out), nil
}
