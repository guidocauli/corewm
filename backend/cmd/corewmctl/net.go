// corewmctl — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// La rete, su NetworkManager (internal/rete):
//
//	corewmctl net [status]                  stato e dispositivi con indirizzi
//	corewmctl net wifi [--rescan]           reti Wi‑Fi in vista
//	corewmctl net connect SSID [--hidden] [--password-stdin]
//	corewmctl net connections               connessioni salvate
//	corewmctl net up|down|forget UUID
//	corewmctl net autoconnect UUID on|off
//	corewmctl net device DEV on|off         collega o scollega un dispositivo
//	corewmctl net radio on|off              Wi‑Fi acceso o spento
//	corewmctl net ipv4 UUID                 IPv4 e DNS salvati
//	corewmctl net ipv4-set UUID --method auto|manual [--address CIDR,…] [--gateway IP] [--dns IP,…] [--dns-auto on|off]
//	corewmctl net vpn-import FILE           WireGuard (.conf) o OpenVPN (.ovpn)
//
// La password di --password-stdin si legge dallo standard input (una riga):
// mai sulla riga di comando.
package main

import (
	"bufio"
	"fmt"
	"os"
	"strings"

	"corewm/internal/i18n"
	"corewm/internal/rete"
)

const netForm = "net [status|wifi [--rescan]|connect SSID [--hidden] [--password-stdin]|connections|up|down|forget UUID|autoconnect UUID on|off|device DEV on|off|radio on|off|ipv4 UUID|ipv4-set UUID --method auto|manual …|vpn-import FILE]"

func siNo(v string) (bool, error) {
	switch v {
	case "on", "yes", "true", "1":
		return true, nil
	case "off", "no", "false", "0":
		return false, nil
	}
	return false, i18n.Errorf("expected on or off: %s", v)
}

func cmdNet(args []string) error {
	if len(args) == 0 {
		args = []string{"status"}
	}
	if err := rete.Disponibile(); err != nil {
		if args[0] == "status" && jsonOut {
			return printJSON(map[string]any{"available": false, "error": err.Error()})
		}
		return err
	}
	fatto := func(err error) error {
		if err != nil {
			return err
		}
		if jsonOut {
			return printJSON(map[string]any{"ok": true})
		}
		return nil
	}
	switch args[0] {
	case "status":
		s, err := rete.LeggiStato()
		if err != nil {
			return err
		}
		if jsonOut {
			return printJSON(map[string]any{"available": true, "state": s.Stato, "connectivity": s.Connettivita, "networking": s.Rete,
				"wifi_hw": s.WifiHW, "wifi": s.Wifi, "devices": s.Dispositivi})
		}
		fmt.Printf("%s (%s)  Wi-Fi: %v\n", s.Stato, s.Connettivita, s.Wifi)
		for _, d := range s.Dispositivi {
			fmt.Printf("  %-12s %-10s %-14s %s %s\n", d.Nome, d.Tipo, d.Stato, d.Connessione, strings.Join(d.IPv4, " "))
		}
		return nil
	case "wifi":
		l, err := rete.RetiWifi(len(args) > 1 && args[1] == "--rescan")
		if err != nil {
			return err
		}
		if jsonOut {
			return printJSON(l)
		}
		for _, w := range l {
			m := " "
			if w.InUso {
				m = "*"
			}
			fmt.Printf("%s %3d%%  %-8s %-12s %s\n", m, w.Segnale, w.Banda, w.Sicurezza, w.SSID)
		}
		return nil
	case "connect":
		if err := atLeast(args, 2, netForm); err != nil {
			return err
		}
		ssid, nascosta, pw := args[1], false, ""
		for _, a := range args[2:] {
			switch a {
			case "--hidden":
				nascosta = true
			case "--password-stdin":
				r := bufio.NewReader(os.Stdin)
				l, _ := r.ReadString('\n')
				pw = strings.TrimRight(l, "\r\n")
			default:
				return i18n.Errorf("usage: %s", netForm)
			}
		}
		return fatto(rete.ConnettiWifi(ssid, pw, nascosta))
	case "connections":
		l, err := rete.Connessioni()
		if err != nil {
			return err
		}
		if jsonOut {
			return printJSON(l)
		}
		for _, c := range l {
			a := " "
			if c.Attiva {
				a = "*"
			}
			fmt.Printf("%s %-10s %-36s %s\n", a, c.Tipo, c.UUID, c.Nome)
		}
		return nil
	case "up", "down", "forget":
		if err := atLeast(args, 2, netForm); err != nil {
			return err
		}
		f := map[string]func(string) error{"up": rete.Attiva, "down": rete.Disattiva, "forget": rete.Dimentica}[args[0]]
		return fatto(f(args[1]))
	case "autoconnect", "device":
		if err := atLeast(args, 3, netForm); err != nil {
			return err
		}
		si, err := siNo(args[2])
		if err != nil {
			return err
		}
		if args[0] == "device" {
			return fatto(rete.CollegaDispositivo(args[1], si))
		}
		return fatto(rete.Automatica(args[1], si))
	case "radio":
		if err := atLeast(args, 2, netForm); err != nil {
			return err
		}
		si, err := siNo(args[1])
		if err != nil {
			return err
		}
		return fatto(rete.WifiRadio(si))
	case "ipv4":
		if err := atLeast(args, 2, netForm); err != nil {
			return err
		}
		ip, err := rete.LeggiIPv4(args[1])
		if err != nil {
			return err
		}
		return printJSON(ip)
	case "ipv4-set":
		if err := atLeast(args, 2, netForm); err != nil {
			return err
		}
		ip := rete.IPv4{Metodo: "auto", DNSAuto: true}
		dividi := func(v string) []string {
			var l []string
			for _, x := range strings.Split(v, ",") {
				if x = strings.TrimSpace(x); x != "" {
					l = append(l, x)
				}
			}
			return l
		}
		for i := 2; i < len(args); i++ {
			if i+1 >= len(args) {
				return i18n.Errorf("usage: %s", netForm)
			}
			v := args[i+1]
			switch args[i] {
			case "--method":
				ip.Metodo = v
			case "--address":
				ip.Indirizzi = dividi(v)
			case "--gateway":
				ip.Gateway = strings.TrimSpace(v)
			case "--dns":
				ip.DNS = dividi(v)
			case "--dns-auto":
				si, err := siNo(v)
				if err != nil {
					return err
				}
				ip.DNSAuto = si
			default:
				return i18n.Errorf("usage: %s", netForm)
			}
			i++
		}
		return fatto(rete.ScriviIPv4(args[1], ip))
	case "vpn-import":
		if err := atLeast(args, 2, netForm); err != nil {
			return err
		}
		n, err := rete.ImportaVPN(args[1])
		if err != nil {
			return err
		}
		if jsonOut {
			return printJSON(map[string]any{"ok": true, "name": n})
		}
		fmt.Println(n)
		return nil
	}
	return i18n.Errorf("usage: %s", netForm)
}
