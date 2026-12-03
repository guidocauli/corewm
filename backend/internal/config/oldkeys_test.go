// oldkeys_test.go — Guido Cauli <guido.cauli@gmail.com>

package config

import (
	"strings"
	"testing"
)

// Le chiavi italiane delle tabelle (versioni fino alla 0.10.0) devono arrivare
// alle chiavi inglesi attuali.
func TestOldTableKeys(t *testing.T) {
	old := map[string]string{
		"input.tastiera_layout": "input.keyboard_layout", "input.tastiera_variante": "input.keyboard_variant",
		"input.tastiera_opzioni": "input.keyboard_options", "input.tastiera_modello": "input.keyboard_model",
		"input.tastiera_ritardo": "input.keyboard_delay", "input.tastiera_velocita": "input.keyboard_rate",
		"input.bloc_num": "input.num_lock", "input.mouse_velocita": "input.mouse_speed",
		"input.mouse_profilo": "input.mouse_profile", "input.mouse_mancino": "input.mouse_left_handed",
		"input.mouse_naturale": "input.mouse_natural", "input.touchpad_velocita": "input.touchpad_speed",
		"input.touchpad_profilo": "input.touchpad_profile", "input.touchpad_tocco": "input.touchpad_tap",
		"input.touchpad_naturale": "input.touchpad_natural", "input.touchpad_dwt": "input.touchpad_dwt",
		"input.touchpad_clic": "input.touchpad_click", "input.touchpad_trascina": "input.touchpad_drag",
		"input.touchpad_gesti": "input.touchpad_gestures", "input.touchpad_mancino": "input.touchpad_left_handed",
		"input.touchpad_scorrimento": "input.touchpad_scroll",
		"ssh.utente":                 "ssh.user", "ssh.chiave": "ssh.key", "ssh.salto": "ssh.jump", "ssh.opzioni": "ssh.options",
		"ssh.porta": "ssh.port", "ssh.inoltro_agente": "ssh.forward_agent", "ssh.agente": "ssh.agent",
		"servizi.host_controllo": "services.host_check", "servizi.non_disturbare": "services.do_not_disturb",
		"servizi.livello_minimo": "services.min_level", "servizi.registrazioni": "services.recordings",
		"servizi.sessione":      "services.session",
		"alimentazione.attenua": "power.dim", "alimentazione.spegni_schermo": "power.screen_off",
		"alimentazione.sospendi": "power.suspend", "alimentazione.attenua_batteria": "power.dim_battery",
		"alimentazione.spegni_schermo_batteria": "power.screen_off_battery",
		"alimentazione.sospendi_batteria":       "power.suspend_battery", "alimentazione.azione_inattivita": "power.idle_action",
		"alimentazione.batteria_bassa": "power.battery_low", "alimentazione.batteria_critica": "power.battery_critical",
		"alimentazione.azione_critica": "power.critical_action", "alimentazione.coperchio": "power.lid",
		"alimentazione.coperchio_alimentato": "power.lid_ac",
		"file.vista":                         "file.view", "file.icone": "file.icons", "file.nascosti": "file.hidden", "file.ordine": "file.order",
		"file.decrescente": "file.descending", "file.cartelle_prima": "file.folders_first", "file.doppio": "file.dual",
		"file.anteprima": "file.preview", "file.miniature": "file.thumbnails", "file.clic": "file.click",
		"file.conferma": "file.confirm", "file.cestino": "file.trash", "file.data": "file.date", "file.dimensioni": "file.sizes",
		"file.col_dimensione": "file.col_size", "file.col_data": "file.col_date", "file.col_permessi": "file.col_permissions",
		"file.col_proprietario": "file.col_owner", "file.col_tipo": "file.col_type", "file.barra_laterale": "file.sidebar",
		"spazi.tasto_centrale": "workspaces.middle_click", "spazi.2.nome": "workspaces.2.name",
		"spazi.3.disposizione": "workspaces.3.layout",
	}
	var bad []string
	for o, want := range old {
		if got, _ := Schema.Entry(o, "x"); got != want {
			bad = append(bad, o+" → "+got+" (atteso "+want+")")
		}
	}
	if len(bad) > 0 {
		t.Error("\n" + strings.Join(bad, "\n"))
	}
}

// Ogni chiave attuale delle tabelle a chiavi fisse va accettata da ValidateTable.
func TestCurrentTableKeys(t *testing.T) {
	cases := map[string]string{
		"ssh.user": "root", "ssh.key": "~/.ssh/id_ed25519", "ssh.jump": "bastion", "ssh.options": "-4",
		"ssh.port": "22", "ssh.keepalive": "30", "ssh.forward_agent": "true", "ssh.agent": "false", "ssh.multiplex": "true",
		"services.host_check": "60", "services.do_not_disturb": "22:00-07:00", "services.min_level": "notice",
		"services.recordings": "~/Video", "services.session": "restore",
		"power.dim": "5", "power.screen_off": "10", "power.suspend": "0", "power.dim_battery": "2",
		"power.screen_off_battery": "5", "power.suspend_battery": "20", "power.idle_action": "suspend",
		"power.battery_low": "10", "power.battery_critical": "5", "power.critical_action": "hibernate",
		"power.lid": "lock", "power.lid_ac": "inherit",
		"workspaces.monitor": "rows", "workspaces.middle_click": "super", "workspaces.2.name": "Web",
		"workspaces.3.layout": "stack", "workspaces.4.monitor": "DP-1",
		"wallpapers.all": "~/a.jpg|fill", "instances.firefox": "close", "notification_colors.err": "#ff0000",
		"theme_colors.panel": "#102030", "rules.firefox": "workspace=2, maximized",
	}
	for k := range InputKeys {
		v := map[string]string{"text": "it", "bool": "true", "speed": "0.3"}[InputKeys[k]]
		if v != "" {
			cases["input."+k] = v
		}
	}
	for k, allowed := range FileKeys {
		cases["file."+k] = allowed[0]
	}
	for path, v := range cases {
		table, key, _ := strings.Cut(path, ".")
		if _, _, err := ValidateTable(table, key, v); err != nil {
			t.Errorf("%s = %q: %v", path, v, err)
		}
	}
}

func TestEffectiveLock(t *testing.T) {
	for in, want := range map[string]string{"": "corewm", "corewm": "corewm", "programma-che-non-esiste -f": "corewm", "sh -c true": "sh -c true"} {
		if got := EffectiveLock(in); got != want {
			t.Errorf("EffectiveLock(%q) = %q, atteso %q", in, got, want)
		}
	}
}
