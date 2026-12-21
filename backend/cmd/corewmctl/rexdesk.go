// corewmctl — Guido Cauli <guido.cauli@gmail.com>
//
// rexdesk: le connessioni di RexDesk (il client SSH/RDP/VNC grafico basato
// su gorex), ad albero come nella sua barra laterale, per l'inventario di
// Monarch. Solo lettura di config.json (REXDESK_HOME o la cartella di
// configurazione dell'utente/RexDesk): le password stanno nel portachiavi e
// qui non arrivano. Utente, porta e host di salto si ereditano dai gruppi
// come in RexDesk.

package main

import (
	"encoding/json"
	"os"
	"os/exec"
	"path/filepath"
	"sort"
	"strings"
)

type rexDefaults struct {
	SSHUser  string `json:"ssh_user"`
	SSHPort  int    `json:"ssh_port"`
	JumpHost string `json:"jump_host"`
	KeyFile  string `json:"key_file"`
	Color    string `json:"color"`
}

type rexGroup struct {
	Name        string      `json:"name"`
	Parent      string      `json:"parent"`
	Description string      `json:"description"`
	Defaults    rexDefaults `json:"defaults"`
}

type rexServer struct {
	ID          string   `json:"id"`
	Name        string   `json:"name"`
	Description string   `json:"description"`
	Protocol    string   `json:"protocol"`
	Host        string   `json:"host"`
	Port        int      `json:"port"`
	Groups      []string `json:"groups"`
	Tags        []string `json:"tags"`
	Disabled    bool     `json:"disabled"`
	Favorite    bool     `json:"favorite"`
	rexDefaults
}

type rexConfig struct {
	Groups  []*rexGroup  `json:"groups"`
	Servers []*rexServer `json:"servers"`
}

// RexConn: una connessione risolta, per Monarch.
type RexConn struct {
	ID          string   `json:"id"`
	Name        string   `json:"name"`
	Description string   `json:"description,omitempty"`
	Protocol    string   `json:"protocol"`
	Host        string   `json:"host"`
	Port        int      `json:"port"`
	User        string   `json:"user,omitempty"`
	Jump        string   `json:"jump,omitempty"`
	Key         string   `json:"key,omitempty"`
	Color       string   `json:"color,omitempty"`
	Group       string   `json:"group,omitempty"` // il primo gruppo (percorso a/b/c)
	Tags        []string `json:"tags,omitempty"`
	Favorite    bool     `json:"favorite,omitempty"`
	Disabled    bool     `json:"disabled,omitempty"`
}

// RexNode: un gruppo con i sottogruppi e le sue connessioni.
type RexNode struct {
	Name        string    `json:"name"`
	Path        string    `json:"path"`
	Description string    `json:"description,omitempty"`
	Children    []RexNode `json:"children"`
	Servers     []RexConn `json:"servers"`
	Count       int       `json:"count"` // connessioni nel ramo
}

func rexConfigPath() string {
	if d := os.Getenv("REXDESK_HOME"); d != "" {
		return filepath.Join(d, "config.json")
	}
	base, err := os.UserConfigDir()
	if err != nil {
		return ""
	}
	return filepath.Join(base, "RexDesk", "config.json")
}

var rexDefaultPort = map[string]int{"ssh": 22, "sftp": 22, "ftp": 21, "ftps": 21, "rdp": 3389, "vnc": 5900}

// rexTree costruisce l'albero: i gruppi radice (senza genitore o con un
// genitore che non c'è), i sottogruppi, e le connessioni senza gruppo.
func rexTree(c rexConfig) (roots []RexNode, ungrouped []RexConn, total int) {
	byName := map[string]*rexGroup{}
	for _, g := range c.Groups {
		if g != nil && g.Name != "" {
			byName[g.Name] = g
		}
	}
	// percorso e catena dei gruppi (con un limite contro i cicli)
	chain := func(name string) []*rexGroup {
		var l []*rexGroup
		seen := map[string]bool{}
		for g := byName[name]; g != nil && !seen[g.Name] && len(l) < 32; g = byName[g.Parent] {
			seen[g.Name] = true
			l = append(l, g)
		}
		return l
	}
	path := func(name string) string {
		l := chain(name)
		p := make([]string, len(l))
		for i, g := range l {
			p[len(l)-1-i] = g.Name
		}
		return strings.Join(p, "/")
	}
	resolve := func(s *rexServer) RexConn {
		r := RexConn{ID: s.ID, Name: s.Name, Description: s.Description, Protocol: strings.ToLower(s.Protocol),
			Host: s.Host, User: s.SSHUser, Jump: s.JumpHost, Key: s.KeyFile, Color: s.Color,
			Tags: s.Tags, Favorite: s.Favorite, Disabled: s.Disabled}
		if r.Protocol == "" {
			r.Protocol = "ssh"
		}
		if r.Name == "" {
			r.Name = s.Host
		}
		port := s.Port
		if r.Protocol == "ssh" || r.Protocol == "sftp" {
			port = s.SSHPort
		}
		if len(s.Groups) > 0 {
			r.Group = path(s.Groups[0])
			for _, g := range chain(s.Groups[0]) {
				d := g.Defaults
				if r.User == "" {
					r.User = d.SSHUser
				}
				if port == 0 && (r.Protocol == "ssh" || r.Protocol == "sftp") {
					port = d.SSHPort
				}
				if r.Jump == "" {
					r.Jump = d.JumpHost
				}
				if r.Key == "" {
					r.Key = d.KeyFile
				}
				if r.Color == "" {
					r.Color = d.Color
				}
			}
		}
		if port == 0 {
			port = rexDefaultPort[r.Protocol]
		}
		r.Port = port
		return r
	}
	members := map[string][]RexConn{}
	for _, s := range c.Servers {
		if s == nil {
			continue
		}
		total++
		r := resolve(s)
		placed := false
		for _, g := range s.Groups {
			if byName[g] != nil {
				members[g] = append(members[g], r)
				placed = true
			}
		}
		if !placed {
			ungrouped = append(ungrouped, r)
		}
	}
	children := map[string][]string{}
	var rootNames []string
	for n, g := range byName {
		if g.Parent != "" && byName[g.Parent] != nil && g.Parent != n {
			children[g.Parent] = append(children[g.Parent], n)
		} else {
			rootNames = append(rootNames, n)
		}
	}
	byConnName := func(l []RexConn) {
		sort.SliceStable(l, func(i, j int) bool { return strings.ToLower(l[i].Name) < strings.ToLower(l[j].Name) })
	}
	var build func(n string, depth int) RexNode
	build = func(n string, depth int) RexNode {
		g := byName[n]
		node := RexNode{Name: n, Path: path(n), Description: g.Description, Children: []RexNode{}, Servers: members[n]}
		if node.Servers == nil {
			node.Servers = []RexConn{}
		}
		byConnName(node.Servers)
		node.Count = len(node.Servers)
		kids := children[n]
		sort.Strings(kids)
		if depth < 32 {
			for _, k := range kids {
				c := build(k, depth+1)
				node.Count += c.Count
				node.Children = append(node.Children, c)
			}
		}
		return node
	}
	sort.Strings(rootNames)
	roots = []RexNode{}
	for _, n := range rootNames {
		roots = append(roots, build(n, 0))
	}
	if ungrouped == nil {
		ungrouped = []RexConn{}
	}
	byConnName(ungrouped)
	return roots, ungrouped, total
}

// cmdRexDesk: corewmctl rexdesk — { installed, binary, config, groups,
// ungrouped, total }. "installed": c'è il programma o la sua configurazione.
func cmdRexDesk(args []string) error {
	out := map[string]any{"installed": false, "groups": []RexNode{}, "ungrouped": []RexConn{}, "total": 0}
	bin, _ := exec.LookPath("rexdesk")
	out["binary"] = bin
	path := rexConfigPath()
	out["config"] = path
	b, err := os.ReadFile(path)
	if err != nil {
		out["installed"] = bin != ""
		return printJSON(out)
	}
	out["installed"] = true
	var c rexConfig
	if err := json.Unmarshal(b, &c); err != nil {
		out["error"] = err.Error()
		return printJSON(out)
	}
	roots, ungrouped, total := rexTree(c)
	out["groups"], out["ungrouped"], out["total"] = roots, ungrouped, total
	return printJSON(out)
}
