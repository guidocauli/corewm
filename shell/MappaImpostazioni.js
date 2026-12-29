.pragma library
// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// La mappa delle Impostazioni: gruppi del menu, sezioni, schede. Un luogo è
// "sezione" o "sezione/scheda". Una scheda può stare in un file suo.
// tests/impostazioni_test.js controlla che file, schede e testi ci siano.
var gruppi = [
    { id: "desktop", key: "ui.imp_gr_desktop", sezioni: [
        { id: "appearance", key: "ui.sez_aspetto", file: "ImpAspetto.qml", schede: [
            { id: "theme", key: "ui.sch_tema" }, { id: "colors", key: "ui.sch_colori" }, { id: "fonts", key: "ui.sch_caratteri" },
            { id: "wallpapers", key: "ui.sch_sfondi", file: "ImpSchermi.qml" }, { id: "effects", key: "ui.sch_effetti" }] },
        { id: "windows", key: "ui.sez_finestre", file: "ImpFinestre.qml", schede: [
            { id: "layout", key: "ui.sch_disposizione" }, { id: "behavior", key: "ui.sch_comportamento" }, { id: "session", key: "ui.sch_sessione" }] },
        { id: "bar", key: "ui.sez_barra", file: "ImpBarra.qml", schede: [
            { id: "components", key: "ui.sch_componenti" }, { id: "tasks", key: "ui.sch_task" }, { id: "options", key: "ui.sch_posizione" }] },
        { id: "workspaces", key: "ui.sez_spazi", file: "ImpSpazi.qml", schede: [
            { id: "spaces", key: "ui.sch_spazi" }, { id: "nest", key: "ui.sch_nido" }, { id: "rules", key: "ui.sch_regole" },
            { id: "scenarios", key: "ui.sch_scenari", file: "ImpScenari.qml" }] },
        { id: "app", key: "ui.sez_applicazioni", file: "ImpPreferite.qml", schede: [
            { id: "favorites", key: "ui.sch_preferite" }, { id: "defaults", key: "ui.sch_default", file: "ImpPredefinite.qml" }] },
        { id: "notifications", key: "ui.sez_notifiche", file: "ImpNotifiche.qml", schede: [
            { id: "general", key: "ui.sch_non_disturbare" }, { id: "sources", key: "ui.sch_fonti" }, { id: "colors", key: "ui.sch_colori" }] }] },
    { id: "devices", key: "ui.imp_gr_dispositivi", sezioni: [
        { id: "schermi", key: "ui.sez_schermi", file: "ImpSchermi.qml", schede: [
            { id: "monitor", key: "ui.sch_monitor" }, { id: "general", key: "ui.sch_scala_regole" }] },
        { id: "input", key: "ui.sez_input", file: "ImpInput.qml", schede: [
            { id: "keyboard", key: "ui.sch_tastiera" }, { id: "mouse", key: "ui.sch_mouse" }, { id: "touchpad", key: "ui.sch_touchpad" },
            { id: "shortcuts", key: "ui.sch_scorciatoie", file: "ImpScorciatoie.qml" }] },
        { id: "audio", key: "ui.sez_audio", file: "ImpAudio.qml" },
        { id: "bluetooth", key: "ui.sez_bluetooth", file: "ImpBluetooth.qml" },
        { id: "printers", key: "ui.sez_stampanti", file: "ImpStampanti.qml", schede: [
            { id: "printers", key: "ui.sch_stampanti" }, { id: "scanner", key: "ui.sch_scanner" }] },
        { id: "power", key: "ui.sez_alimentazione", file: "ImpAlimentazione.qml", schede: [
            { id: "idle", key: "ui.sch_inattivita" }, { id: "battery", key: "ui.sch_batteria" }, { id: "lid", key: "ui.sch_coperchio" }] }] },
    { id: "network", key: "ui.imp_gr_rete", sezioni: [
        { id: "network", key: "ui.sez_rete", file: "ImpRete.qml", schede: [
            { id: "status", key: "ui.sch_stato_wifi" }, { id: "saved", key: "ui.sch_salvate_vpn" }, { id: "proxy", key: "ui.sch_proxy" }] },
        { id: "host", key: "ui.sez_host", file: "ImpHost.qml", schede: [
            { id: "inventory", key: "ui.sch_inventario" }, { id: "environments", key: "ui.sch_ambienti", file: "ImpAmbienti.qml" },
            { id: "check", key: "ui.sch_controllo", file: "ImpHostControllo.qml" }] },
        { id: "ssh", key: "ui.sez_ssh", file: "ImpSsh.qml", schede: [
            { id: "keys", key: "ui.sch_chiavi_agente" }, { id: "connections", key: "ui.sch_connessioni" },
            { id: "tunnels", key: "ui.sch_tunnel" }, { id: "snippets", key: "ui.sch_snippet" }] }] },
    { id: "system", key: "ui.imp_gr_sistema", sezioni: [
        { id: "system", key: "ui.sez_ora_lingua_utenti", file: "ImpSistema.qml", schede: [
            { id: "time", key: "ui.sch_ora" }, { id: "language", key: "ui.sch_lingua" }, { id: "users", key: "ui.sch_utenti" }] },
        { id: "updates", key: "ui.sez_aggiornamenti", file: "ImpAggiornamenti.qml", schede: [
            { id: "updates", key: "ui.sch_aggiornamenti" }, { id: "packages", key: "ui.sch_pacchetti" }] },
        { id: "keyring", key: "ui.sez_portachiavi", file: "ImpPortachiavi.qml", schede: [
            { id: "passwords", key: "ui.sch_password" }, { id: "keys", key: "ui.sch_chiavi_gpg" }, { id: "secrets", key: "ui.sch_segreti" }] },
        { id: "backup", key: "ui.sez_backup", file: "ImpBackup.qml" },
        { id: "accessibility", key: "ui.sez_accessibilita", file: "ImpAccessibilita.qml", schede: [
            { id: "vision", key: "ui.sch_vista" }, { id: "keyboard", key: "ui.sch_tastiera" }, { id: "hearing", key: "ui.sch_ascolto" }] }] }
]

// nomi di prima (menu, `qs ipc call settings open …`, collegamenti salvati)
var vecchi = { general: "windows", generale: "windows", apps: "app", hosts: "host", monitors: "schermi", displays: "schermi",
    keyboard: "input/keyboard", mouse: "input/mouse", shortcuts: "input/shortcuts", defaults: "app/defaults",
    environments: "host/environments", scenarios: "workspaces/scenarios", wallpapers: "appearance/wallpapers", language: "system/language" }

var sezioni = []
for (var g = 0; g < gruppi.length; g++)
    for (var i = 0; i < gruppi[g].sezioni.length; i++) {
        gruppi[g].sezioni[i].gruppo = gruppi[g].id
        sezioni.push(gruppi[g].sezioni[i])
    }

function sezione(id) {
    for (var i = 0; i < sezioni.length; i++) if (sezioni[i].id === id) return sezioni[i]
    return null
}
// { sezione, scheda } di un luogo, anche con un nome di prima; null se non c'è
function luogo(l) {
    l = vecchi[l] || l || ""
    var p = String(l).split("/"), s = sezione(p[0])
    if (!s) return null
    var t = (s.schede || []).filter(function (x) { return x.id === p[1] })
    return { sezione: s.id, scheda: t.length ? t[0].id : "" }
}
function file(sez, sch) {
    var s = sezione(sez)
    if (!s) return ""
    var t = (s.schede || []).filter(function (x) { return x.id === sch })
    return (t.length && t[0].file) || s.file
}

// le singole voci, per la ricerca: luogo → testi delle etichette
var voci = {
    "appearance/theme": ["ui.opt_schema", "ui.opt_tema"],
    "appearance/colors": ["ui.opt_colori_tema", "ui.colore_primario", "ui.colore_secondario", "ui.tavolozza_tutti", "ui.tema_salva_titolo"],
    "appearance/effects": ["ui.opt_gradiente", "ui.opt_gradiente_pulsanti", "ui.opt_gradiente_finestre", "ui.opt_icone_app", "ui.opt_adwaita"],
    "windows/layout": ["ui.opt_disposizione", "ui.opt_larghezza", "ui.opt_fessura", "ui.opt_margine"],
    "windows/behavior": ["ui.opt_dialoghi", "ui.opt_decorazioni", "ui.opt_animazioni"],
    "windows/session": ["ui.opt_sessione", "ui.opt_pty"],
    "bar/components": ["ui.lanciatori_aggiungi"],
    "bar/tasks": ["ui.opt_raggruppa", "ui.opt_stile_task", "ui.opt_sottobarra", "ui.opt_ritardo_sottobarra", "ui.opt_anteprime", "ui.opt_ritardo_anteprime", "ui.opt_parole_avviso", "ui.opt_cassetti"],
    "bar/options": ["ui.opt_posizione_barra", "ui.opt_clic_anello"],
    "workspaces/spaces": ["ui.spazi_monitor"],
    "workspaces/nest": ["ui.spazi_tasto"],
    "app/defaults": ["ui.programmi_corewm", "ui.opt_terminale", "ui.opt_monitor", "ui.opt_file_manager", "ui.mime_titolo", "ui.mime_other"],
    "notifications/general": ["ui.non_disturbare_orario", "ui.livello_minimo"],
    "schermi/general": ["ui.opt_scala", "ui.schermi_regole"],
    "input/keyboard": ["ui.input_layout", "ui.input_variante", "ui.input_opzioni", "ui.input_ritardo", "ui.input_velocita_tasti"],
    "input/mouse": ["ui.input_velocita", "ui.input_profilo", "ui.input_naturale", "ui.input_mancino"],
    "input/touchpad": ["ui.input_tocco", "ui.input_naturale", "ui.input_velocita", "ui.input_profilo", "ui.input_dwt", "ui.input_mouse_esterno", "ui.input_clic", "ui.input_trascina", "ui.input_scorrimento", "ui.input_mancino", "ui.input_gesti"],
    "input/shortcuts": ["ui.opt_tasto_anello", "ui.sc_personali", "ui.sc_serie"],
    "audio": ["ui.audio_server", "ui.audio_volume", "ui.audio_passo", "ui.audio_massimo", "ui.audio_osd"],
    "bluetooth": ["ui.bt_adattatore", "ui.bt_abbinati", "ui.bt_vicini"],
    "printers/printers": ["ui.st_stampanti", "ui.st_coda"],
    "power/idle": ["ui.alim_stato", "ui.alim_inattivita", "ui.alim_attenua", "ui.opt_blocco_dopo", "ui.opt_blocco", "ui.alim_spegni_schermo_dopo", "ui.alim_sospendi_dopo", "ui.alim_azione_inattivita"],
    "power/battery": ["ui.alim_a_batteria", "ui.alim_attenua", "ui.alim_spegni_schermo_dopo", "ui.alim_sospendi_dopo", "ui.alim_livelli", "ui.alim_batteria_bassa", "ui.alim_batteria_critica", "ui.alim_azione_critica"],
    "power/lid": ["ui.alim_coperchio_batteria", "ui.alim_coperchio_alimentato"],
    "network/status": ["ui.rete_stato", "ui.rete_wifi"],
    "network/saved": ["ui.rete_salvate", "ui.rete_vpn"],
    "network/proxy": ["ui.rete_proxy_pac", "ui.rete_proxy_esclusi"],
    "host/environments": ["ui.amb_nuovo"],
    "host/check": ["ui.opt_host_controllo"],
    "ssh/keys": ["ui.ssh_agente", "ui.ssh_opt_agente", "ui.ssh_chiavi", "ui.ssh_nuova"],
    "ssh/connections": ["ui.ssh_opt_utente", "ui.ssh_opt_porta", "ui.ssh_opt_chiave", "ui.ssh_opt_salto", "ui.ssh_opt_keepalive", "ui.ssh_opt_opzioni", "ui.ssh_opt_inoltro", "ui.ssh_opt_multiplex", "ui.ssh_importa_titolo"],
    "system/time": ["ui.sis_ora_mano"],
    "system/language": ["ui.sis_lingua_interfaccia", "ui.sis_lingua", "ui.sis_tastiera_login"],
    "updates/packages": ["ui.agg_cerca"],
    "keyring/keys": ["ui.pc_cerca_chiave", "ui.pc_importa_file"],
    "accessibility/vision": ["ui.ac_lente", "ui.ac_passo", "ui.ac_filtro", "ui.ac_cursore", "ui.ac_testo", "ui.ac_interfaccia", "ui.ac_contrasto", "ui.ac_animazioni"],
    "accessibility/keyboard": ["ui.ac_permanenti", "ui.ac_lenti", "ui.ac_antirimbalzo", "ui.ac_tastiera_schermo"],
    "accessibility/hearing": ["ui.ac_avviso", "ui.ac_lettore"]
}
