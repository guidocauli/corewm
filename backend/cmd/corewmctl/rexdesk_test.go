// corewmctl — Guido Cauli <guido.cauli@gmail.com>
package main

import (
	"encoding/json"
	"testing"
)

const rexConfigProva = `{"version":3,"settings":{"secret_store":"keyring"},
 "groups":[
  {"name":"CNR","defaults":{"ssh_user":"guido","ssh_port":2222}},
  {"name":"Proxmox","parent":"CNR","defaults":{"jump_host":"bastion"}},
  {"name":"Web","defaults":{}},
  {"name":"Ciclo","parent":"Ciclo"}
 ],
 "servers":[
  {"id":"1","name":"pve-01","host":"10.0.0.1","groups":["Proxmox"]},
  {"id":"2","name":"pve-02","host":"10.0.0.2","groups":["Proxmox"],"ssh_user":"root","ssh_port":22},
  {"id":"3","name":"win","protocol":"rdp","host":"10.0.0.3","groups":["Web","CNR"]},
  {"id":"4","name":"","host":"solo.lan"},
  {"id":"5","name":"orfano","host":"x","groups":["Sparito"]}
 ]}`

func TestRexTree(t *testing.T) {
	var c rexConfig
	if err := json.Unmarshal([]byte(rexConfigProva), &c); err != nil {
		t.Fatal(err)
	}
	roots, ungrouped, total := rexTree(c)
	if total != 5 || len(roots) != 3 || roots[0].Name != "CNR" || roots[1].Name != "Ciclo" || roots[2].Name != "Web" {
		t.Fatalf("%d %+v", total, roots)
	}
	cnr := roots[0]
	if len(cnr.Children) != 1 || cnr.Children[0].Path != "CNR/Proxmox" || cnr.Count != 3 {
		t.Fatalf("%+v", cnr)
	}
	pve := cnr.Children[0].Servers
	// eredità: utente e porta da CNR, salto da Proxmox; pve-02 ha i suoi
	if pve[0].User != "guido" || pve[0].Port != 2222 || pve[0].Jump != "bastion" || pve[0].Group != "CNR/Proxmox" {
		t.Fatalf("%+v", pve[0])
	}
	if pve[1].User != "root" || pve[1].Port != 22 {
		t.Fatalf("%+v", pve[1])
	}
	// rdp: porta di serie; in due gruppi
	if w := roots[2].Servers[0]; w.Port != 3389 || w.Protocol != "rdp" || cnr.Servers[0].Name != "win" {
		t.Fatalf("%+v", roots[2])
	}
	if len(ungrouped) != 2 || ungrouped[1].Name != "solo.lan" || ungrouped[0].Name != "orfano" || ungrouped[1].Port != 22 {
		t.Fatalf("%+v", ungrouped)
	}
}
