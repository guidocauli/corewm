package stato

import (
	"context"
	"errors"
	"testing"
	"time"

	"corewm/internal/hosts"
)

func TestControlla(t *testing.T) {
	s := Sonda{
		TCP: func(ctx context.Context, a string) (time.Duration, error) {
			if a == "10.0.0.1:22" || a == "10.0.0.3:2222" {
				return 5 * time.Millisecond, nil
			}
			return 0, errors.New("rifiutata")
		},
		Ping: func(ctx context.Context, h string) bool { return h == "10.0.0.2" },
	}
	casi := []struct {
		h     hosts.Host
		stato string
	}{
		{hosts.Host{Nome: "a", Indirizzo: "10.0.0.1"}, "su"},
		{hosts.Host{Nome: "b", Indirizzo: "10.0.0.2"}, "ping"},
		{hosts.Host{Nome: "c", Indirizzo: "10.0.0.3", Porta: 2222}, "su"},
		{hosts.Host{Nome: "d", Indirizzo: "10.0.0.4"}, "giu"},
		{hosts.Host{Nome: "e", Indirizzo: "10.0.0.1", Manutenzione: true}, "manutenzione"},
	}
	var elenco []hosts.Host
	for _, c := range casi {
		elenco = append(elenco, c.h)
	}
	r := s.Tutti(context.Background(), elenco, 0)
	for i, c := range casi {
		if r[i].Stato != c.stato || r[i].Host != c.h.Nome {
			t.Errorf("%s: %s, atteso %s", c.h.Nome, r[i].Stato, c.stato)
		}
	}
}
