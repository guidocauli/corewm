// Core:handy — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Stato di Core:handy: tema e testi da corewmctl (come le altre app), la
// configurazione dei gesti (~/.config/corewm/handy.toml, letta e scritta
// qui), lo stato del motore (corewm-handy status e il file di stato che il
// motore scrive), le webcam e la preparazione dell'ambiente.
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property string ctl: Quickshell.env("COREWM_CTL") || "corewmctl"

    // --- tema e testi (come la shell) ---------------------------------------
    property var tema: ({
        name: "next",
        colors: {
            background: "#06080e", surface: "#0a1018", panel: "#0f2a36",
            inactive_line: "#1f3242", text: "#d8f6ff", dim_text: "#7f97ab",
            accent: "#19f0ff", critical: "#ff2bd6", maintenance: "#ffb020",
            production: "#ff2bd6", test: "#19f0ff"
        },
        shapes: { gap: 8, line: 1, bevel: 9, animation_ms: 120, transparency: 0, particles: true },
        fonts: { titles: "CoreHack Mono", mono: "CoreHack Mono" }
    })
    readonly property var c: tema.colors
    readonly property var forme: tema.shapes
    // i caratteri scelti per zona (Impostazioni → Aspetto → Caratteri,
    // [fonts] di corewm.toml): {zona: {family, size}}; assente = la zona di base
    readonly property var zone: tema.zones || ({})
    readonly property string fontTitoli: fam("titles", "")
    readonly property string fontMono: fam("text", "")
    function fam(z, base) {
        const f = (zone[z] && zone[z].family) || (base && zone[base] && zone[base].family)
        return f || ((base || z) === "text" ? tema.fonts.mono : tema.fonts.titles)
    }
    // quanto la zona è più grande o più piccola del corpo di partenza (12)
    function fattore(z, base) {
        const n = (zone[z] && zone[z].size) || (base && zone[base] && zone[base].size) || 12
        return Math.max(9, Math.min(18, n)) / 12
    }
    // un corpo pensato per 12, nella zona
    function px(n, z, base) { return Math.max(7, Math.round(n * fattore(z || "titles", base || ""))) }
    // CoreHack Mono sulla griglia dei pixel (Griglia.qml): famiglia, hinting e
    // spaziatura di un testo di corpo n nella zona
    function car(n, z, base) { return griglia.nome(fam(z, base), px(n, z, base)) }
    function nitido(n, z, base) { return griglia.nitido(fam(z, base), px(n, z, base)) }
    function passo(n, z, base, e) { return griglia.passo(fam(z, base), px(n, z, base), e) }
    readonly property Griglia griglia: Griglia { dati: root.tema.grid || null }
    // una colonna fissa di etichette: cresce con il testo, fino a metà in più
    function largo(n) { return Math.round(n * Math.max(1, Math.min(1.5, fattore("titles", "")))) }
    // l'altezza di una riga con testo: cresce con il testo, non si riduce
    function alto(n, z) {
        return Math.round(n * Math.max(1, z ? Math.max(fattore(z, "titles"), fattore(z, "text")) : Math.max(fattore("titles", ""), fattore("text", ""))))
    }
    readonly property int anim: forme.animation_ms
    property var testi: ({})
    // corewmctl più vecchio di Core:handy: i testi nuovi mancano (si vedrebbero
    // le chiavi); l'avviso non può stare tra i testi, quindi è qui
    readonly property bool testiVecchi: Object.keys(testi).length > 0 && (testi["ui.hd_tray_icona"] === undefined || testi["ui.hd_reg_passo"] !== undefined)
    readonly property string avvisoTesti: lingua === "it"
        ? "corewmctl è più vecchio di Core:handy: mancano i testi dei gesti nuovi. Ricompila e reinstalla anche corewmctl (make build, poi make install)."
        : "corewmctl is older than Core:handy: the texts of the new gestures are missing. Rebuild and reinstall corewmctl too (make build, then make install)."
    property string lingua: "it"
    property var config: ({})
    property string errore: ""

    function alfa(colore, a) { const q = Qt.color(colore); return Qt.rgba(q.r, q.g, q.b, a) }
    // icona del tema per nome (Tendina della shell; le icone originali dei
    // programmi le conosce solo la shell)
    function iconaPerNome(n) { return n ? Quickshell.iconPath(n, true) : "" }
    readonly property real gradiente: (config.gradient === undefined || config.gradient === null ? 100 : Number(config.gradient)) / 100
    // gradiente dei pulsanti: in proporzione al generale (-1 o assente = uguale)
    readonly property real gradientePulsanti: (config.button_gradient === undefined || config.button_gradient === null
        || Number(config.button_gradient) < 0) ? gradiente : Math.min(2, gradiente * Number(config.button_gradient) / 100)
    function piuChiaro(c, k) { return Qt.lighter(c, 1 + 0.14 * (k === undefined ? gradiente : k)) }
    function piuScuro(c, k) { return Qt.darker(c, 1 + 0.25 * (k === undefined ? gradiente : k)) }
    property int giroForme: 0
    function forza(colore) {
        const q = Qt.color(colore)
        return Qt.rgba(q.r, q.g, q.b, Math.max(0, q.a - (giroForme % 2) * 0.002))
    }
    function risincronizza() { giri.volte = 0; giri.restart() }
    Timer {
        id: giri
        interval: 90; repeat: true; running: true
        property int volte: 0
        onTriggered: { root.giroForme++; if (++volte >= 4) stop() }
    }
    // Ctrl+K anche dai campi di testo (che per sé lo userebbero per cancellare
    // fino a fine riga): la finestra dell'app apre Vai a…
    signal vaiAChiesto()
    function apriVaiA() { vaiAChiesto() }
    function tr(chiave) {
        let s = testi[chiave]
        if (s === undefined) s = chiave
        let i = 1
        const args = arguments
        return s.replace(/%[sdq%]/g, function (m) { return m === "%%" ? "%" : i < args.length ? String(args[i++]) : "" })
    }
    function valoreConfig(chiave) { return config[chiave] }
    function salvaConfig(chiave, valore) {}
    function paginaInScorrimento() { return false }
    function segnaScorrimento() {}

    // --- chiamate a corewmctl ------------------------------------------------
    component Chiamata: Process {
        id: p
        property var fatto: function (d) {}
        function avvia() { running = false; running = true }
        stdout: StdioCollector {
            onStreamFinished: { if (!text) return; try { p.fatto(JSON.parse(text)) } catch (e) { p.fatto(null) } }
        }
    }
    Chiamata { id: procTema; command: [root.ctl, "--json", "theme"]; fatto: d => { if (d && d.colors) root.tema = d } }
    Chiamata { id: procConfig; command: [root.ctl, "--json", "config"]; fatto: d => { if (d) root.config = d } }
    Chiamata { id: procTesti; command: [root.ctl, "--json", "texts"]; fatto: d => { if (d) { root.testi = d.texts; root.lingua = d.language } } }

    // il carattere di Core:WM dalla cartella dell'app
    FontLoader { source: Qt.resolvedUrl("CoreHackMono.ttf") }
    FontLoader { source: Qt.resolvedUrl("CoreHackMono-Bold.ttf") }

    Component.onCompleted: { procTesti.avvia(); procTema.avvia(); procConfig.avvia(); aggiornaStato(); cercaWebcam(); procTray.running = true }

    // --- Core:handy -----------------------------------------------------------
    readonly property string bin: Quickshell.env("COREWM_HANDY_BIN") || "corewm-handy"
    readonly property string runtime: Quickshell.env("XDG_RUNTIME_DIR") || "/tmp"
    readonly property string fileConfig: (Quickshell.env("XDG_CONFIG_HOME") || (Quickshell.env("HOME") + "/.config")) + "/corewm/handy.toml"
    property string sezione: ["status", "gestures", "tuning", "calibration"].indexOf(Quickshell.env("COREWM_HANDY_SEZIONE")) >= 0
        ? Quickshell.env("COREWM_HANDY_SEZIONE") : "status"

    // i gesti, nell'ordine dell'interfaccia; ripetibile: si può ripetere tenendolo
    readonly property var gesti: [
        { id: "Thumb_Up", key: "ui.hd_g_pollice_su", ripetibile: true },
        { id: "Thumb_Down", key: "ui.hd_g_pollice_giu", ripetibile: true },
        { id: "Victory", key: "ui.hd_g_vittoria", ripetibile: true },
        { id: "Closed_Fist", key: "ui.hd_g_pugno", ripetibile: true },
        { id: "ILoveYou", key: "ui.hd_g_corna", ripetibile: true },
        { id: "point_left", key: "ui.hd_g_punta_sinistra", ripetibile: true },
        { id: "point_right", key: "ui.hd_g_punta_destra", ripetibile: true },
        { id: "point_up", key: "ui.hd_g_punta_su", ripetibile: true },
        { id: "point_down", key: "ui.hd_g_punta_giu", ripetibile: true },
        { id: "swipe_left", key: "ui.hd_g_sinistra", ripetibile: false },
        { id: "swipe_right", key: "ui.hd_g_destra", ripetibile: false },
        { id: "swipe_up", key: "ui.hd_g_su", ripetibile: false },
        { id: "swipe_down", key: "ui.hd_g_giu", ripetibile: false },
        { id: "victory_left", key: "ui.hd_g_due_sinistra", ripetibile: false },
        { id: "victory_right", key: "ui.hd_g_due_destra", ripetibile: false },
        { id: "victory_up", key: "ui.hd_g_due_su", ripetibile: false },
        { id: "victory_down", key: "ui.hd_g_due_giu", ripetibile: false },
        { id: "palm_near", key: "ui.hd_g_avvicina", ripetibile: false },
        { id: "palm_far", key: "ui.hd_g_allontana", ripetibile: false }
    ]
    function nomeGesto(id) {
        if (id === "Open_Palm") return tr("ui.hd_g_palmo")
        const g = gesti.find(x => x.id === id)
        return g ? tr(g.key) : id
    }
    // le azioni da scegliere (le azioni di ION, come nelle scorciatoie)
    readonly property var azioni: [
        { id: "action:volume-up", key: "ui.hd_a_volume_su" }, { id: "action:volume-down", key: "ui.hd_a_volume_giu" },
        { id: "action:mute", key: "ui.hd_a_muto" }, { id: "action:mic-mute", key: "ui.hd_a_microfono" },
        { id: "action:play-pause", key: "ui.hd_a_play" }, { id: "action:media-next", key: "ui.hd_a_succ" },
        { id: "action:media-previous", key: "ui.hd_a_prec" }, { id: "action:media-stop", key: "ui.hd_a_stop" },
        { id: "action:focus-left", key: "ui.hd_a_colonna_sx" }, { id: "action:focus-right", key: "ui.hd_a_colonna_dx" },
        { id: "action:focus-up", key: "ui.hd_a_riga_su" }, { id: "action:focus-down", key: "ui.hd_a_riga_giu" },
        { id: "action:move-left", key: "ui.hd_a_sposta_sx" }, { id: "action:move-right", key: "ui.hd_a_sposta_dx" },
        { id: "action:move-up", key: "ui.hd_a_sposta_su" }, { id: "action:move-down", key: "ui.hd_a_sposta_giu" },
        { id: "workspace:-1", key: "ui.hd_a_spazio_prec" }, { id: "workspace:+1", key: "ui.hd_a_spazio_succ" },
        { id: "action:expose", key: "ui.hd_a_expose" }, { id: "action:expose-select", key: "ui.hd_a_expose_scegli" },
        { id: "action:expose-close", key: "ui.hd_a_expose_chiudi" }, { id: "action:nest", key: "ui.hd_a_nido" },
        { id: "action:launcher", key: "ui.hd_a_lanciatore" }, { id: "action:notifications", key: "ui.hd_a_notifiche" },
        { id: "action:brightness-up", key: "ui.hd_a_luce_su" }, { id: "action:brightness-down", key: "ui.hd_a_luce_giu" },
        { id: "action:maximize", key: "ui.hd_a_massimizza" }, { id: "action:fullscreen", key: "ui.hd_a_schermo_intero" },
        { id: "action:minimize", key: "ui.hd_a_minimizza" }, { id: "action:close", key: "ui.hd_a_chiudi" },
        { id: "action:lock", key: "ui.hd_a_blocca" }, { id: "custom", key: "ui.hd_a_comando" }
    ]
    // l'azione come voce dell'elenco: vuota, una delle azioni o un comando
    function tipoAzione(a) { return !a ? "" : azioni.some(x => x.id === a) ? a : "custom" }

    // --- configurazione (gli stessi valori di serie del motore) ----------------
    readonly property var predefinita: ({
        gesti: { camera: "0", fps: 20, fps_riposo: 6, attivazione: 0.4, ascolto: 3.0, tenuta: 0.2, mano_vicina: true, movimenti_liberi: true, ripeti: 0.45,
                 soglia: 0.5, sempre_in_ascolto: false, accendi_webcam: true, avvisi: true, anteprima: true, ripetibili: ["Thumb_Up", "Thumb_Down", "point_left", "point_right", "point_up", "point_down"] },
        azioni: { Thumb_Up: "action:volume-up", Thumb_Down: "action:volume-down", Victory: "action:play-pause",
                  Closed_Fist: "action:mute", ILoveYou: "action:expose",
                  point_left: "action:focus-left", point_right: "action:focus-right",
                  point_up: "action:focus-up", point_down: "action:focus-down",
                  swipe_left: "action:focus-left", swipe_right: "action:focus-right",
                  swipe_up: "workspace:-1", swipe_down: "workspace:+1",
                  victory_left: "action:move-left", victory_right: "action:move-right",
                  victory_up: "action:move-up", victory_down: "action:move-down",
                  palm_near: "action:maximize", palm_far: "action:expose" },
        taratura: { v_quiete: 0.25, fermo: 0.06, v_sfoglia: 0.6, d_sfoglia: 0.15, punta_estensione: 0.55, punta_piega: 1.05 },
        abilitati: { Thumb_Up: true, Thumb_Down: true, Victory: true, Closed_Fist: true, ILoveYou: true,
                     point_left: true, point_right: true, point_up: true, point_down: true, swipe_left: true, swipe_right: true, swipe_up: true, swipe_down: true,
                     victory_left: true, victory_right: true, victory_up: true, victory_down: true,
                     palm_near: true, palm_far: true }
    })
    property var conf: JSON.parse(JSON.stringify(predefinita))
    property bool confLetta: false

    // TOML semplice (quello che scriviamo noi): [sezione], chiave = valore
    // con stringhe, numeri, true/false e liste di stringhe
    function leggiToml(testo) {
        const r = {}
        let sez = r
        for (let riga of testo.split("\n")) {
            riga = riga.trim()
            if (!riga || riga[0] === "#") continue
            const m = riga.match(/^\[([A-Za-z0-9_]+)\]$/)
            if (m) { sez = r[m[1]] = r[m[1]] || {}; continue }
            const i = riga.indexOf("=")
            if (i < 0) continue
            const k = riga.slice(0, i).trim().replace(/^"|"$/g, "")
            let v = riga.slice(i + 1).trim()
            // commento dopo il valore (fuori dalle virgolette)
            const c = v.match(/^("(?:[^"\\]|\\.)*"|\[[^\]]*\]|[^#]*?)\s*(#.*)?$/)
            if (c) v = c[1].trim()
            try {
                if (v === "true" || v === "false") sez[k] = v === "true"
                else if (v[0] === "\"" || v[0] === "[") sez[k] = JSON.parse(v)
                else if (v !== "" && !isNaN(Number(v))) sez[k] = Number(v)
            } catch (e) {}
        }
        return r
    }
    function scriviToml(c) {
        let s = "# Core:handy — Guido Cauli <guido.cauli@gmail.com>\n# scritto da Core:handy; si può modificare anche a mano\n"
        for (const sez of ["gesti", "azioni", "abilitati", "taratura"]) {
            s += "\n[" + sez + "]\n"
            for (const k in c[sez]) s += k + " = " + JSON.stringify(c[sez][k]) + "\n"
        }
        return s
    }
    FileView {
        id: fileConf
        path: root.fileConfig
        blockLoading: true
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: {
            const u = root.leggiToml(text())
            const c = JSON.parse(JSON.stringify(root.predefinita))
            for (const sez of ["gesti", "azioni", "abilitati", "taratura"])
                if (u[sez]) for (const k in u[sez]) c[sez][k] = u[sez][k]
            // da una versione senza gli spostamenti in alto e in basso: di
            // lato si cambiava spazio di lavoro, ora si cambia colonna
            if (u.azioni && u.azioni.swipe_up === undefined && u.azioni.swipe_left === "workspace:-1" && u.azioni.swipe_right === "workspace:+1") {
                c.azioni.swipe_left = "action:focus-left"; c.azioni.swipe_right = "action:focus-right"
            }
            // da una versione senza l'indice che punta: si ripete tenendolo
            if (u.azioni && u.azioni.point_left === undefined)
                c.gesti.ripetibili = (c.gesti.ripetibili || []).concat(
                    ["point_left", "point_right", "point_up", "point_down"].filter(x => (c.gesti.ripetibili || []).indexOf(x) < 0))
            root.conf = c
            root.confLetta = true
        }
        onLoadFailed: root.confLetta = true
    }
    // cambia un valore e salva (raccolti: un salvataggio ogni mezzo secondo)
    function imposta(sez, k, v) {
        const c = JSON.parse(JSON.stringify(conf))
        c[sez][k] = v
        conf = c
        salva.restart()
        // un'altra webcam: il motore acceso riparte (la apre all'avvio)
        if (sez === "gesti" && k === "camera" && acceso) riavvio.restart()
    }
    Timer { id: riavvio; interval: 900; onTriggered: { procComando.command = ["sh", "-c", '"$0" stop; sleep 1; "$0" start', root.bin]; procComando.running = true } }
    function ripetibile(id) { return (conf.gesti.ripetibili || []).indexOf(id) >= 0 }
    function impostaRipetibile(id, si) {
        let l = (conf.gesti.ripetibili || []).filter(x => x !== id)
        if (si) l.push(id)
        imposta("gesti", "ripetibili", l)
    }
    function ripristina() { conf = JSON.parse(JSON.stringify(predefinita)); salva.restart() }
    Timer {
        id: salva
        interval: 500
        onTriggered: {
            const d = root.fileConfig.replace(/\/[^\/]*$/, "")
            procCartella.command = ["mkdir", "-p", d]
            procCartella.running = true
        }
    }
    Process { id: procCartella; onExited: fileConf.setText(root.scriviToml(root.conf)) }

    // --- motore -----------------------------------------------------------------
    property bool acceso: false
    property bool pronto: false
    property string cartellaDati: ""
    property var vivo: ({})          // l'ultimo stato scritto dal motore
    // spento da solo (webcam occupata, errore): l'ultima riga del suo registro
    property bool fermatoQui: false
    property real avviatoAlle: 0
    Chiamata {
        id: procStato
        command: [root.bin, "status", "--json"]
        fatto: d => {
            if (!d) return
            // appena acceso il motore scrive il PID solo dopo aver aperto la
            // webcam: per qualche secondo «spento» vuol dire «sta partendo»
            if (root.acceso && !d.on && Date.now() - root.avviatoAlle < 5000) { ritardoStato.restart(); return }
            if (root.acceso && !d.on && !root.fermatoQui && !riavvio.running) procRegistro.running = true
            if (d.on) root.fermatoQui = false
            root.acceso = d.on
            root.pronto = d.ready
            root.cartellaDati = d.data
        }
    }
    Process {
        id: procRegistro
        command: ["sh", "-c", 'grep -v "^\\(INFO\\|W0000\\|I0000\\|WARNING\\)" "$0" 2>/dev/null | tail -n 1', root.runtime + "/corewm-handy.log"]
        stdout: StdioCollector { onStreamFinished: if (text.trim()) root.errore = root.tr("ui.hd_fermato", text.trim()) }
    }
    function aggiornaStato() { procStato.avvia() }
    Timer { interval: 2000; running: true; repeat: true; onTriggered: root.aggiornaStato() }
    Process { id: procComando; onExited: { root.aggiornaStato(); ritardoStato.restart() } }
    Timer { id: ritardoStato; interval: 1500; onTriggered: root.aggiornaStato() }

    // --- l'icona nell'area di notifica (corewm-handy tray) ----------------------
    // acceso: parte con la sessione; accenderlo la apre anche subito
    property bool trayAvvio: false
    Process {
        id: procTray
        command: [root.bin, "tray", "--status"]
        stdout: StdioCollector { onStreamFinished: root.trayAvvio = text.trim() === "on" }
    }
    Process { id: procTrayImposta; onExited: { procTray.running = false; procTray.running = true } }
    function impostaTray(si) {
        trayAvvio = si
        procTrayImposta.command = ["sh", "-c", si
            ? '"$0" tray --autostart on && { setsid "$0" tray >/dev/null 2>&1 & }'
            : '"$0" tray --autostart off; "$0" tray --quit', root.bin]
        procTrayImposta.running = true
    }
    function accendi(si) {
        fermatoQui = !si
        if (si) { errore = ""; avviatoAlle = Date.now() }
        procComando.command = [root.bin, si ? "start" : "stop"]
        procComando.running = true
        acceso = si
        // il motore può accendere (o rispegnere) la webcam integrata
        ritardoWebcam.restart()
    }
    Timer { id: ritardoWebcam; interval: 4000; onTriggered: root.cercaWebcam() }
    FileView {
        id: fileVivo
        path: root.runtime + "/corewm-handy.json"
        printErrors: false
        watchChanges: true
        onFileChanged: reload()
        onLoaded: { try { root.vivo = JSON.parse(text()) } catch (e) {} }
        onLoadFailed: root.vivo = ({})
    }
    // l'anteprima: il motore la scrive solo mentre l'interfaccia la chiede
    property bool guarda: false
    readonly property string fileAnteprima: root.runtime + "/corewm-handy.jpg"
    property int giroAnteprima: 0
    FileView { id: fileGuarda; path: root.runtime + "/corewm-handy.watch"; printErrors: false }
    Timer {
        interval: 2000; running: root.guarda && root.acceso; repeat: true; triggeredOnStart: true
        onTriggered: fileGuarda.setText(String(Date.now()))
    }
    // al ritmo del motore (al più 12 volte al secondo), solo con la pagina aperta
    Timer {
        interval: Math.max(83, Math.round(1000 / Math.max(1, root.conf.gesti.fps)))
        running: root.guarda && root.acceso && root.conf.gesti.anteprima; repeat: true
        onTriggered: root.giroAnteprima++
    }

    // --- webcam --------------------------------------------------------------
    property var webcam: []          // [{ id: "0", text: "0 · Integrated Camera", status }]
    property var consigliWebcam: []   // perm, ipu, nodev, nocapture (corewm-handy cameras)
    Chiamata {
        id: procWebcam
        command: [root.bin, "cameras", "--json"]
        fatto: d => {
            if (!d) return
            root.webcam = (d.cameras || []).map(w => ({ id: w.id, status: w.status,
                text: w.id + " · " + (w.name || "") + (w.status === "ok" ? "" : "  (" + root.tr("ui.hd_cam_" + w.status) + ")") }))
            root.consigliWebcam = d.hints || []
        }
    }
    function cercaWebcam() { procWebcam.avvia(); procPotenza.avvia() }

    // --- taratura: i passi registrati uno per uno, poi le soglie ---------------
    // (corewm-handy record --pause: i gesti intanto non fanno azioni)
    readonly property var passiTaratura: [
        { id: "ferma", key: "ui.hd_tara_ferma", sec: 3 },
        { id: "punta_right", key: "ui.hd_tara_punta_destra", sec: 3 },
        { id: "punta_left", key: "ui.hd_tara_punta_sinistra", sec: 3 },
        { id: "punta_up", key: "ui.hd_tara_punta_su", sec: 3 },
        { id: "punta_down", key: "ui.hd_tara_punta_giu", sec: 3 },
        { id: "sfoglia_right", key: "ui.hd_tara_sfoglia_destra", sec: 7 },
        { id: "sfoglia_left", key: "ui.hd_tara_sfoglia_sinistra", sec: 7 },
        { id: "pugno", key: "ui.hd_tara_pugno", sec: 2 },
        { id: "pollice", key: "ui.hd_tara_pollice", sec: 2 },
        { id: "vittoria", key: "ui.hd_tara_vittoria", sec: 2 }
    ]
    readonly property string cartellaTaratura: root.runtime + "/corewm-handy-tara"
    // per tutta la taratura i gesti non fanno azioni: il motore guarda questo file
    FileView { id: filePausa; path: root.runtime + "/corewm-handy.pause"; printErrors: false }
    Timer {
        interval: 1500; repeat: true; triggeredOnStart: true
        running: root.faseTaratura === "prepara" || root.faseTaratura === "registra"
        onTriggered: filePausa.setText(String(Date.now()))
    }
    property int passoTaratura: -1      // -1: ferma
    property string faseTaratura: ""    // "", prepara, registra, calcola, fatto, errore
    property int contoTaratura: 0
    property var esitoTaratura: null
    function iniziaTaratura() {
        if (faseTaratura === "prepara" || faseTaratura === "registra" || faseTaratura === "calcola") return
        esitoTaratura = null
        passoTaratura = 0
        prepara_(0)
    }
    function annullaTaratura() {
        timerTaratura.stop()
        procTara.running = false
        passoTaratura = -1
        faseTaratura = ""
    }
    function prepara_(i) {
        passoTaratura = i
        faseTaratura = "prepara"
        contoTaratura = 3
        timerTaratura.restart()
    }
    // il conto alla rovescia: 3 s per prepararsi, poi la registrazione
    Timer {
        id: timerTaratura
        interval: 1000; repeat: true
        onTriggered: {
            if (--root.contoTaratura > 0) return
            stop()
            if (root.faseTaratura === "prepara") {
                const p = root.passiTaratura[root.passoTaratura]
                root.faseTaratura = "registra"
                root.contoTaratura = p.sec
                procTara.command = ["sh", "-c", 'mkdir -p "$1" && exec "$0" record "$2" --out "$1/tara-$3.jsonl" --label "$3" --pause',
                                    root.bin, root.cartellaTaratura, String(p.sec), p.id]
                procTara.running = true
                restart()
            }
        }
    }
    Process {
        id: procTara
        onExited: (codice) => {
            if (root.faseTaratura !== "registra") return
            if (codice !== 0) { root.faseTaratura = "errore"; return }
            if (root.passoTaratura + 1 < root.passiTaratura.length) root.prepara_(root.passoTaratura + 1)
            else { root.faseTaratura = "calcola"; procCalibra.avvia() }
        }
    }
    Chiamata {
        id: procCalibra
        command: [root.bin, "calibrate", root.cartellaTaratura, "--json"]
        fatto: d => {
            if (!d) { root.faseTaratura = "errore"; return }
            root.esitoTaratura = d
            root.faseTaratura = "fatto"
        }
    }
    // le soglie misurate nella configurazione (il motore la rilegge da sé)
    function applicaTaratura() {
        if (!esitoTaratura) return
        const c = JSON.parse(JSON.stringify(conf))
        c.taratura = esitoTaratura.taratura
        for (const k in esitoTaratura.gesti) c.gesti[k] = esitoTaratura.gesti[k]
        conf = c
        salva.restart()
        faseTaratura = ""
        passoTaratura = -1
    }
    function ripristinaTaratura() {
        const c = JSON.parse(JSON.stringify(conf))
        c.taratura = JSON.parse(JSON.stringify(predefinita.taratura))
        c.gesti.soglia = predefinita.gesti.soglia
        conf = c
        salva.restart()
    }

    // --- registrazione per la diagnosi (corewm-handy record) --------------------
    property bool registrando: false
    property string fileRegistrazione: ""
    Process {
        id: procRegistra
        property string out: ""
        property string err: ""
        stdout: SplitParser { onRead: r => procRegistra.out = r }
        stderr: SplitParser { onRead: r => procRegistra.err = r }
        onExited: (codice) => {
            root.registrando = false
            root.faseRegistra = ""
            timerRegistra.stop()
            root.fileRegistrazione = codice === 0 ? procRegistra.out : ""
            if (codice !== 0) root.erroreWebcam = procRegistra.err
        }
    }
    // con il conto alla rovescia: 3 s per prepararsi, poi i secondi che restano
    property string faseRegistra: ""     // "", prepara, registra
    property int contoRegistra: 0
    property int secRegistra: 15
    function registra(sec) {
        if (registrando) return
        procRegistra.out = ""; procRegistra.err = ""
        fileRegistrazione = ""
        registrando = true
        secRegistra = sec
        faseRegistra = "prepara"
        contoRegistra = 3
        timerRegistra.restart()
    }
    Timer {
        id: timerRegistra
        interval: 1000; repeat: true
        onTriggered: {
            if (--root.contoRegistra > 0) return
            if (root.faseRegistra === "prepara") {
                root.faseRegistra = "registra"
                root.contoRegistra = root.secRegistra
                procRegistra.command = [root.bin, "record", String(root.secRegistra)]
                procRegistra.running = true
            } else stop()
        }
    }

    // --- webcam integrata accesa o spenta dal firmware (MSI, Lenovo IdeaPad) ---
    property var potenza: ({})       // { backend, model, on, writable, module }
    property string erroreWebcam: ""
    Chiamata { id: procPotenza; command: [root.bin, "power", "--json"]; fatto: d => { if (d) root.potenza = d } }
    Process {
        id: procAccendi
        property string err: ""
        stderr: SplitParser { onRead: r => procAccendi.err += r + " " }
        onExited: (codice) => { root.erroreWebcam = codice === 0 ? "" : procAccendi.err.trim(); root.cercaWebcam() }
    }
    function webcamIntegrata(on) {
        if (procAccendi.running) return
        procAccendi.err = ""
        procAccendi.command = [root.bin, "power", on ? "on" : "off"].concat(on ? ["--wait"] : [])
        procAccendi.running = true
    }
    // una volta sola: la regola udev (con pkexec, l'agente polkit della shell)
    function permessoWebcam() {
        if (procAccendi.running) return
        procAccendi.err = ""
        procAccendi.command = ["pkexec", root.bin, "power", "rule"]
        procAccendi.running = true
    }

    // --- preparazione (corewm-handy setup) -------------------------------------
    property bool inPreparazione: false
    property string registroPreparazione: ""
    Process {
        id: procSetup
        command: [root.bin, "setup"]
        stdout: SplitParser { onRead: r => root.registroPreparazione += r + "\n" }
        stderr: SplitParser { onRead: r => root.registroPreparazione += r + "\n" }
        onExited: (codice) => {
            root.inPreparazione = false
            root.registroPreparazione += codice === 0 ? "" : root.tr("ui.hd_setup_fallito", codice) + "\n"
            root.aggiornaStato()
        }
    }
    function prepara() {
        if (inPreparazione) return
        registroPreparazione = ""
        inPreparazione = true
        procSetup.running = true
    }
}
