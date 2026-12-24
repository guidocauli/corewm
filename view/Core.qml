// Core:view — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Stato condiviso di Core:view, il visualizzatore di Core:WM: tema, testi e
// opzioni (da corewmctl), preferenze della finestra
// (~/.config/corewm/view-ui.json) e le chiamate al motore
// («corewmctl view …», in JSON, un processo per richiesta).
// Offre ai componenti comuni della shell gli stessi nomi del Core della shell.
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io

Singleton {
    id: root

    readonly property string ctl: Quickshell.env("COREWM_CTL") || "corewmctl"
    readonly property string home: Quickshell.env("HOME") || "/"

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
    property string avviso: ""

    FontLoader { source: Qt.resolvedUrl("CoreHackMono.ttf") }
    FontLoader { source: Qt.resolvedUrl("CoreHackMono-Bold.ttf") }

    function alfa(colore, a) { const q = Qt.color(colore); return Qt.rgba(q.r, q.g, q.b, a) }
    function iconaPerNome(n) { return n ? Quickshell.iconPath(n, true) : "" }
    readonly property real gradiente: (config.gradient === undefined || config.gradient === null ? 100 : Number(config.gradient)) / 100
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
    onConfigChanged: risincronizza()
    Timer {
        id: giri
        interval: 90; repeat: true; running: true
        property int volte: 0
        onTriggered: { root.giroForme++; if (++volte >= 4) stop() }
    }
    signal vaiAChiesto()
    function apriVaiA() { vaiAChiesto() }
    function tr(chiave) {
        let s = testi[chiave]
        if (s === undefined) s = chiave
        let i = 1
        const args = arguments
        return s.replace(/%[sdq%]/g, function (m) { return m === "%%" ? "%" : i < args.length ? String(args[i++]) : "" })
    }
    function valoreConfig(chiave) {
        const i = chiave.indexOf(".")
        if (i > 0) {
            const t = config[chiave.slice(0, i)]
            if (t && typeof t === "object" && !Array.isArray(t)) return t[chiave.slice(i + 1)]
        }
        return config[chiave]
    }
    function salvaConfig(chiave, valore) {}

    component Chiamata: Process {
        id: p
        property var fatto: function (d) {}
        function avvia() { running = false; running = true }
        stdout: StdioCollector {
            onStreamFinished: { if (!text) return; try { p.fatto(JSON.parse(text)) } catch (e) {} }
        }
    }
    property string _tema: ""
    property string _config: ""
    Chiamata { id: procTema; command: [root.ctl, "--json", "theme"]; fatto: d => { const j = JSON.stringify(d); if (j !== root._tema) { root._tema = j; root.tema = d } } }
    Chiamata { id: procTesti; command: [root.ctl, "--json", "texts"]; fatto: d => { root.testi = d.texts; root.lingua = d.language } }
    Chiamata { id: procConfig; command: [root.ctl, "--json", "config"]; fatto: d => { const j = JSON.stringify(d); if (j !== root._config) { root._config = j; root.config = d } } }
    Timer { interval: 5000; running: true; repeat: true; onTriggered: { procTema.avvia(); procConfig.avvia() } }

    // --- preferenze della finestra -------------------------------------------
    readonly property var uiSerie: ({ sidebar: true, inspector: false, sidebar_width: 190, slideshow_s: 5,
                                      pdf_mode: "continuous", recent: [], width: 1180, height: 780 })
    property var ui: uiSerie
    readonly property string dirConfig: (Quickshell.env("XDG_CONFIG_HOME") || (home + "/.config")) + "/corewm"
    property bool uiPronta: false
    FileView {
        id: fileUi
        path: root.dirConfig + "/view-ui.json"
        printErrors: false
        onLoaded: { try { root.ui = Object.assign({}, root.uiSerie, JSON.parse(text())) } catch (e) {} root.uiPronta = true }
        onLoadFailed: root.uiPronta = true
    }
    function salvaUi(k, v) {
        if (ui[k] === v) return
        const u = Object.assign({}, ui)
        u[k] = v
        ui = u
        tUi.restart()
    }
    Timer { id: tUi; interval: 600; onTriggered: { procDirUi.running = false; procDirUi.running = true } }
    Process {
        id: procDirUi
        command: ["mkdir", "-p", root.dirConfig]
        onExited: fileUi.setText(JSON.stringify(root.ui, null, 2) + "\n")
    }
    // i recenti, dal più recente, al massimo 20
    function recente(percorso) {
        const r = (ui.recent || []).map(espandi).filter(x => x !== percorso)
        r.unshift(percorso)
        salvaUi("recent", r.slice(0, 20))
    }

    // --- il motore: corewmctl view -------------------------------------------------
    // ogni richiesta è un processo suo (pagine diverse si disegnano insieme)
    Component {
        id: compOp
        Process {
            id: op
            property var poi: null
            property string dati: ""
            property bool conDati: false
            stdinEnabled: conDati
            onStarted: if (conDati) { write(dati); dati = ""; stdinEnabled = false }
            stdout: StdioCollector { id: out }
            stderr: StdioCollector { id: err }
            onExited: (codice, st) => {
                let d = null
                try { d = JSON.parse(out.text) } catch (e) {}
                if (d === null) d = { error: (err.text || "").trim().replace(/^corewmctl:\s*/, "") || root.tr("ui.vw_err_avvio") }
                const f = op.poi
                op.poi = null
                if (f) f(!(d && d.error), d)
                op.destroy()
            }
        }
    }
    function chiedi(args, poi) {
        const p = compOp.createObject(root, { command: [root.ctl, "view"].concat(args), poi: poi })
        p.running = true
    }
    // con dati su stdin (JSON delle modifiche, password: mai sulla riga di comando)
    function chiediCon(args, dati, poi) {
        const p = compOp.createObject(root, { command: [root.ctl, "view"].concat(args), poi: poi, conDati: true, dati: dati })
        p.running = true
    }
    // un comando qualsiasi (JSON o no), per spostare nel cestino e simili
    function esegui(argv, poi) {
        const p = compOp.createObject(root, { command: argv, poi: poi })
        p.running = true
    }

    readonly property var estImmagini: ["png", "jpg", "jpeg", "jpe", "jfif", "webp", "gif", "bmp", "tif", "tiff", "svg", "svgz",
        "ico", "tga", "wbmp", "xpm", "xbm", "pbm", "pgm", "ppm", "pnm", "heic", "heif", "hif", "avif", "jxl",
        "cr2", "cr3", "nef", "nrw", "arw", "srf", "sr2", "dng", "orf", "rw2", "raf", "pef", "srw", "x3f", "erf", "kdc", "mrw", "3fr", "iiq"]
    function estensione(p) { const b = nomeBase(p); const i = b.lastIndexOf("."); return i > 0 ? b.slice(i + 1).toLowerCase() : "" }
    function tipoDi(p) { const e = estensione(p); return e === "pdf" ? "pdf" : estImmagini.indexOf(e) >= 0 ? "immagine" : "" }
    // un percorso scelto o ricordato: il selettore abbrevia la home in ~
    function espandi(p) { p = String(p || ""); return p === "~" ? home : p.indexOf("~/") === 0 ? home + p.slice(1) : p }
    // l'indirizzo file:// di un percorso (#, ? e % compresi) e il contrario
    function urlDi(p) { return "file://" + encodeURI(p).replace(/#/g, "%23").replace(/\?/g, "%3F") }
    // FolderListModel legge l'indirizzo due volte: #, ? e % vanno protetti due volte
    function urlCartella(p) { return /[#?%]/.test(p) ? urlDi(encodeURI(p).replace(/#/g, "%23").replace(/\?/g, "%3F")) : urlDi(p) }
    function daUrl(u) {
        u = String(u).replace(/^file:\/\/(localhost(?=\/))?/, "")
        try { return decodeURIComponent(u) } catch (e) { return u }
    }
    function nomeBase(p) { return p.slice(p.lastIndexOf("/") + 1) || p }
    function cartellaDi(p) { const i = p.lastIndexOf("/"); return i > 0 ? p.slice(0, i) : "/" }
    function mostra(p) { return p.indexOf(home + "/") === 0 ? "~" + p.slice(home.length) : p }
    function misura(b) {
        if (b < 1024) return b + " B"
        const u = ["KiB", "MiB", "GiB"]
        let i = -1
        do { b /= 1024; i++ } while (b >= 1024 && i < 2)
        return b.toFixed(b < 10 ? 1 : 0) + " " + u[i]
    }

    Component.onCompleted: { procTesti.avvia(); procTema.avvia(); procConfig.avvia() }
}
