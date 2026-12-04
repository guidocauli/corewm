// run_test.go — Core:WM, Guido Cauli <guido.cauli@gmail.com>

package scenarios

import (
	"fmt"
	"path/filepath"
	"strings"
	"testing"
	"time"
)

func TestRunWith(t *testing.T) {
	var done []string
	var open []Win
	next := uint64(10)
	env := Env{
		Command: func(cmd string, f map[string]any) error {
			done = append(done, fmt.Sprint(cmd, " ", f))
			if cmd == "exec" {
				app := "foot"
				if strings.Contains(fmt.Sprint(f["command"]), "firefox") {
					app = "firefox"
				}
				next++
				open = append(open, Win{ID: next, App: app})
			}
			return nil
		},
		Windows: func() ([]Win, error) { return append([]Win(nil), open...), nil },
		Hosts: func(sel string) ([]Target, error) {
			if sel == "group:pve" {
				return []Target{{Name: "pve-01"}, {Name: "pve 02", Protocol: "ssh"}, {Name: "web", Protocol: "https", URL: "https://web"}}, nil
			}
			return nil, nil
		},
		Reachable: func(Target, time.Duration) bool { return true },
		Ctl:       "corewmctl", Terminal: "foot",
		Sleep: func(time.Duration) {},
	}
	open = []Win{{ID: 1, App: "foot"}} // già aperta: non è dello scenario
	s := Scenario{Name: "x", Steps: []Step{
		{Workspace: "2", Host: "group:pve", Placement: "width=0.5", Wait: "host"},
		{Exec: "firefox", App: "firefox", Placement: "floating, x=0.1", Wait: "window"},
	}}
	wins, err := RunWith(s, env)
	if err != nil {
		t.Fatal(err)
	}
	got := strings.Join(done, "\n")
	want := strings.Join([]string{
		"go map[number:2]",
		"place map[app:foot rule:workspace=2, width=0.5]",
		"exec map[command:corewmctl ssh pve-01]",
		"place map[app:foot rule:workspace=2, width=0.5]",
		"exec map[command:corewmctl ssh 'pve 02']",
		"exec map[command:corewmctl open https://web]",
		"place map[app:firefox rule:floating, x=0.1]",
		"exec map[command:firefox]",
	}, "\n")
	if got != want {
		t.Fatalf("comandi:\n%s\natteso:\n%s", got, want)
	}
	if len(wins) != 4 || wins[0].ID != 11 {
		t.Fatalf("finestre dello scenario: %+v", wins)
	}

	p := filepath.Join(t.TempDir(), "r.json")
	if err := SaveRunning(p, map[string]Running{"x": {Session: "a", Windows: wins}}); err != nil {
		t.Fatal(err)
	}
	if len(LoadRunning(p, "b")) != 0 || len(LoadRunning(p, "a")["x"].Windows) != 4 {
		t.Fatal("sessioni degli scenari in esecuzione")
	}
	// id riusato da un'altra app: non è più dello scenario
	alive := Alive(Running{Windows: wins}, []Win{{ID: 11, App: "foot"}, {ID: 12, App: "kitty"}})
	if len(alive) != 1 || alive[0].ID != 11 {
		t.Fatalf("finestre vive: %+v", alive)
	}
}
