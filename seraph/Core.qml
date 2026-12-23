// Seraph — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Stato del greeter di Core:WM: tema e testi (i default di Core:WM, senza
// configurazione dell'utente), utenti, sessioni e ultima scelta da
// corewmctl seraph-info. Offre ai componenti comuni della shell (Smussato,
// Pulsante…) gli stessi nomi del Core della shell.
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
    function valoreConfig(chiave) { return undefined }
    function salvaConfig(chiave, valore) {}
    function paginaInScorrimento() { return false }
    function segnaScorrimento() {}

    // --- dal sistema -----------------------------------------------------------
    property var info: ({ hostname: "", users: [], sessions: [], last: { user: "", session: "" },
                          config: { hide_users: false, default_session: "", power_buttons: true, fail_delay: 2 } })
    property bool pronto: false

    // --- chiamate a corewmctl ------------------------------------------------
    component Chiamata: Process {
        id: p
        property var fatto: function (d) {}
        function avvia() { running = false; running = true }
        stdout: StdioCollector {
            onStreamFinished: { if (!text) return; try { p.fatto(JSON.parse(text)) } catch (e) { p.fatto(null) } }
        }
        stderr: StdioCollector { onStreamFinished: if (text) root.errore = text.trim().replace(/^corewmctl:\s*/, "") }
    }
    Chiamata { id: procTema; command: [root.ctl, "--json", "theme"]; fatto: d => { if (d && d.colors) root.tema = d } }
    Chiamata { id: procTesti; command: [root.ctl, "--json", "texts"]; fatto: d => { if (d) { root.testi = d.texts; root.lingua = d.language } } }
    Chiamata { id: procInfo; command: [root.ctl, "--json", "seraph-info"]; fatto: d => { if (d) root.info = d; root.pronto = true } }

    // ultima scelta: solo nome utente e sessione, mai altro
    function ricorda(utente, sessione) {
        Quickshell.execDetached([ctl, "seraph-remember", utente, sessione])
    }
    // spegnimento, riavvio, sospensione: logind (polkit li concede alla
    // sessione attiva del greeter)
    function energia(azione) {
        if (["poweroff", "reboot", "suspend"].indexOf(azione) < 0) return
        Quickshell.execDetached(["systemctl", azione])
    }

    // il carattere di Core:WM dalla cartella del greeter: nessuna installazione
    // nei font di sistema
    FontLoader { source: Qt.resolvedUrl("CoreHackMono.ttf") }
    FontLoader { source: Qt.resolvedUrl("CoreHackMono-Bold.ttf") }

    Component.onCompleted: { procTesti.avvia(); procTema.avvia(); procInfo.avvia() }
}
