// Core:Edit — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Stato condiviso di Core:Edit, l'editor di testo di Core:WM: tema, testi e
// opzioni (da corewmctl), le schede aperte, le preferenze della finestra
// (~/.config/corewm/edit-ui.json: corpo del testo, tabulazione, file
// recenti) e la lettura e scrittura dei file con «corewmctl edit», in
// locale o su un host via ssh.
// Offre ai componenti comuni della shell gli stessi nomi del Core della shell.
pragma Singleton

import QtQuick
import Quickshell
import Quickshell.Io
import "Sintassi.js" as Sintassi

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

    // colori della sintassi, dal tema
    readonly property var colori: ({
        commento: c.dim_text, stringa: c.maintenance, parola: c.accent, tipo: c.production,
        costante: "#b48cff", numero: "#3ddc84", chiave: Qt.lighter(c.accent, 1.35).toString(),
        sezione: c.production, var: "#ff8c5a", tag: c.accent, segno: c.dim_text,
        piu: "#3ddc84", meno: c.critical
    })

    // --- preferenze della finestra -------------------------------------------
    readonly property var uiSerie: ({ font_size: 15, tab_width: 4, spaces: true, recent: [], whitespace: false,
                                      highlight_word: true, restore_session: true, session: [], session_current: 0,
                                      wrap: false, md_view: "edit", split: 0.5, diff_space: false, diff_case: false,
                                      search_case: false, search_word: false, search_regex: false, search_extended: false,
                                      last_host: "", width: 1180, height: 780 })
    property var ui: uiSerie
    readonly property string dirConfig: (Quickshell.env("XDG_CONFIG_HOME") || (home + "/.config")) + "/corewm"
    property bool uiPronta: false
    FileView {
        id: fileUi
        path: root.dirConfig + "/edit-ui.json"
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
    // le preferenze ancora da scrivere, e si esce: le scrive un processo a
    // sé, senza far aspettare la chiusura
    function scriviEsci() {
        if (tUi.running || procDirUi.running) {
            tUi.stop()
            Quickshell.execDetached(["sh", "-c", 'mkdir -p "$1" && printf "%s\\n" "$2" > "$1/edit-ui.json.tmp" && mv -f "$1/edit-ui.json.tmp" "$1/edit-ui.json"', "sh", dirConfig, JSON.stringify(ui, null, 2)])
        }
        Qt.quit()
    }
    // i recenti: { host, path }, dal più recente, al massimo 20
    function recente(host, percorso) {
        const r = (ui.recent || []).filter(x => !(x.host === host && x.path === percorso))
        r.unshift({ host: host, path: percorso })
        salvaUi("recent", r.slice(0, 20))
    }

    // --- file: corewmctl edit ------------------------------------------------------
    // ogni operazione è un processo suo (più file insieme, letture e
    // scritture che si sovrappongono)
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
                if (!d) d = { error: (err.text || "").trim().replace(/^corewmctl:\s*/, "") || root.tr("ui.ed_err_avvio"), code: codice === 126 || codice === 127 ? "cancelled" : "other" }
                const f = op.poi
                op.poi = null
                if (f) f(!d.error, d)
                op.destroy()
            }
        }
    }
    function _op(argv, dati, poi) {
        const p = compOp.createObject(root, { command: argv, poi: poi, conDati: dati !== null, dati: dati === null ? "" : dati })
        p.running = true
        return p
    }
    // cerca in un testo (corewmctl edit find); restituisce il processo, che
    // si può fermare se intanto la richiesta è cambiata
    function cerca(richiesta, poi) { return _op([root.ctl, "edit", "find"], JSON.stringify(richiesta), poi) }
    // sostituisce nei file (richiesta.apply): poi riceve le righe della risposta
    function applicaNeiFile(richiesta, poi) {
        const p = compRighe.createObject(root, { command: [root.ctl, "edit", "search"], poi: poi, dati: JSON.stringify(richiesta) })
        p.running = true
    }
    Component {
        id: compRighe
        Process {
            id: pr
            property var poi: null
            property string dati: ""
            stdinEnabled: true
            onStarted: { write(dati); dati = ""; stdinEnabled = false }
            stdout: StdioCollector { id: uscitaR }
            onExited: {
                let l = []
                try { l = uscitaR.text.trim().split("\n").map(x => JSON.parse(x)) }
                catch (e) { try { l = [JSON.parse(uscitaR.text)] } catch (e2) { l = [{ error: root.tr("ui.ed_err_avvio") }] } }
                pr.poi(l)
                pr.destroy()
            }
        }
    }
    // le differenze fra due testi (corewmctl edit diff)
    function confronta(richiesta, poi) { return _op([root.ctl, "edit", "diff"], JSON.stringify(richiesta), poi) }
    function _base(admin) { return admin ? ["pkexec", root.ctl] : [root.ctl] }
    function leggi(host, percorso, admin, poi) {
        _op(_base(admin).concat(["edit", "read"], host ? ["--host", host] : [], [percorso]), null, poi)
    }
    // o: { prima, eol, encoding, admin }
    function scrivi(host, percorso, testo, o, poi) {
        const a = _base(o.admin).concat(["edit", "write", "--eol", o.eol || "lf", "--encoding", o.encoding || "utf-8"],
                                        host ? ["--host", host] : [], o.prima ? ["--if-hash", o.prima] : [], [percorso])
        _op(a, testo, poi)
    }
    function impronta(percorso, poi) { _op([root.ctl, "edit", "hash", percorso], null, poi) }
    function statoFile(percorso, poi) { _op([root.ctl, "edit", "stat", percorso], null, poi) }

    // testo in una riga per le anteprime: a capo e tab si vedono
    function inRiga(s, max) {
        s = String(s)
        if (max && s.length > max) s = s.slice(0, max) + "…"
        return s.replace(/\n/g, "↵").replace(/\t/g, "→")
    }
    function esc(s) { return Sintassi.esc(s).replace(/ /g, "&nbsp;") }
    // i tasti come si scrivono nella lingua («Ctrl+Maiusc+S»)
    function tasti(s) { return s ? s.replace(/Shift/g, tr("ui.ed_t_maiusc")).replace(/PgDown/g, tr("ui.ed_t_pggiu")).replace(/PgUp/g, tr("ui.ed_t_pgsu")).replace(/Up/, "↑").replace(/Down/, "↓").replace(/Right/, "→").replace(/Left/, "←") : "" }

    // gli host di Core:WM (per aprire file via ssh)
    property var host: []
    Chiamata { id: procHost; command: [root.ctl, "--json", "hosts"]; fatto: d => root.host = (d || []).filter(h => !h.protocol || h.protocol === "ssh" || h.protocol === "sftp") }
    function aggiornaHost() { procHost.avvia() }

    // nome da mostrare: host:percorso per i file remoti, ~ per la home
    function mostra(host, percorso) {
        if (host) return host + ":" + percorso
        return percorso.indexOf(home + "/") === 0 ? "~" + percorso.slice(home.length) : percorso
    }
    function nomeBase(p) { return p.slice(p.lastIndexOf("/") + 1) || p }

    // rientro di un testo: tab o spazi (quanti), dalle righe rientrate
    function rientro(testo) {
        let tab = 0, spazi = 0
        const conta = {}
        const righe = testo.split("\n", 2000)
        for (const r of righe) {
            if (r[0] === "\t") tab++
            else if (r[0] === " ") {
                const m = /^ +/.exec(r)[0].length
                if (m >= 2 && /\S/.test(r)) { spazi++; conta[m] = (conta[m] || 0) + 1 }
            }
        }
        if (tab > spazi) return { spaces: false, width: ui.tab_width || 4 }
        if (spazi === 0) return null
        // la larghezza: la più piccola che divide quasi tutte
        for (const w of [8, 4, 3, 2]) {
            let ok = 0
            for (const k in conta) if (k % w === 0) ok += conta[k]
            if (ok >= spazi * 0.9) return { spaces: true, width: w }
        }
        return { spaces: true, width: ui.tab_width || 4 }
    }
    function linguaggi() { return Sintassi.elenco() }

    Component.onCompleted: { procTesti.avvia(); procTema.avvia(); procConfig.avvia(); procHost.avvia() }
}
