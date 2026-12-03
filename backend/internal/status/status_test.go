package status

import (
	"context"
	"errors"
	"testing"
	"time"

	"corewm/internal/hosts"
)

func TestCheck(t *testing.T) {
	s := Probe{
		TCP: func(ctx context.Context, a string) (time.Duration, error) {
			if a == "10.0.0.1:22" || a == "10.0.0.3:2222" {
				return 5 * time.Millisecond, nil
			}
			return 0, errors.New("rifiutata")
		},
		Ping: func(ctx context.Context, h string) bool { return h == "10.0.0.2" },
	}
	cases := []struct {
		h     hosts.Host
		state string
	}{
		{hosts.Host{Name: "a", Address: "10.0.0.1"}, "up"},
		{hosts.Host{Name: "b", Address: "10.0.0.2"}, "ping"},
		{hosts.Host{Name: "c", Address: "10.0.0.3", Port: 2222}, "up"},
		{hosts.Host{Name: "d", Address: "10.0.0.4"}, "down"},
		{hosts.Host{Name: "e", Address: "10.0.0.1", Maintenance: true}, "maintenance"},
	}
	var items []hosts.Host
	for _, c := range cases {
		items = append(items, c.h)
	}
	r := s.All(context.Background(), items, 0)
	for i, c := range cases {
		if r[i].State != c.state || r[i].Host != c.h.Name {
			t.Errorf("%s: %s, atteso %s", c.h.Name, r[i].State, c.state)
		}
	}
}
