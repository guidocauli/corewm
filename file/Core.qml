// Core:File — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Stato condiviso di Core:File, il file manager di Core:WM: tema e testi di
// Core:WM (da corewmctl), opzioni ([file] di corewm.toml), il motore
// (corewmctl fm-serve, a righe JSON), appunti e lavori in corso. Offre ai
// componenti comuni della shell (Smussato, Pulsante…) gli stessi nomi del
// Core della shell.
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
        nome: "next",
        colori: {
            fondo: "#06080e", superficie: "#0a1018", pannello: "#0f2a36",
            lineaInattiva: "#1f3242", testo: "#d8f6ff", testoTenue: "#7f97ab",
            accento: "#19f0ff", critico: "#ff2bd6", manutenzione: "#ffb020",
            produzione: "#ff2bd6", test: "#19f0ff"
        },
        forme: { fessura: 8, linea: 1, smusso: 9, animazioneMs: 120, trasparenza: 0, particelle: true },
        caratteri: { titoli: "CoreHack Mono", mono: "CoreHack Mono" }
    })
    readonly property var c: tema.colori
    readonly property var forme: tema.forme
    readonly property string fontTitoli: tema.caratteri.titoli
    readonly property string fontMono: tema.caratteri.mono
    readonly property int anim: forme.animazioneMs
    property var testi: ({})
    property string lingua: "it"
    property var config: ({ file: {} })
    property string errore: ""

    function alfa(colore, a) { const q = Qt.color(colore); return Qt.rgba(q.r, q.g, q.b, a) }
    // gradiente chiaro-scuro, come nella shell (gradiente, gradiente_pulsanti)
    readonly property real gradiente: (config.gradiente === undefined || config.gradiente === null ? 100 : Number(config.gradiente)) / 100
    readonly property real gradientePulsanti: (config.gradiente_pulsanti === undefined || config.gradiente_pulsanti === null
        || Number(config.gradiente_pulsanti) < 0) ? gradiente : Number(config.gradiente_pulsanti) / 100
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
    function tr(chiave) {
        let s = testi[chiave]
        if (s === undefined) s = chiave
        let i = 1
        const args = arguments
        return s.replace(/%[sdq]/g, function () { return i < args.length ? String(args[i++]) : "" })
    }
    // come tr, ma con la forma singolare (chiave_1) quando n è 1
    function trN(chiave, n) {
        const k = n === 1 && testi[chiave + "_1"] !== undefined ? chiave + "_1" : chiave
        return tr(k, n)
    }
    function valoreConfig(chiave) {
        const i = chiave.indexOf(".")
        if (i > 0) {
            const t = config[chiave.slice(0, i)]
            if (t && typeof t === "object" && !Array.isArray(t)) return t[chiave.slice(i + 1)]
        }
        return config[chiave]
    }
    function salvaConfig(chiave, valore) {
        procConfigSet.command = [ctl, "--json", "config-set", chiave].concat(valore ? [valore] : [])
        procConfigSet.avvia()
    }
    // opzioni di Core:File con i valori di serie
    readonly property var serie: ({ vista: "lista", icone: "32", nascosti: "false", ordine: "nome", decrescente: "false",
        cartelle_prima: "true", doppio: "false", anteprima: "false", miniature: "true", clic: "doppio", conferma: "true",
        cestino: "true", data: "relativa", dimensioni: "leggibili", col_dimensione: "true", col_data: "true",
        col_permessi: "true", col_proprietario: "false", col_tipo: "false", barra_laterale: "true" })
    function opz(k) { const v = (config.file || {})[k]; return (v === undefined || v === "") ? serie[k] : v }
    function opzSi(k) { return opz(k) === "true" }

    component Chiamata: Process {
        id: p
        property var fatto: function (d) {}
        function avvia() { running = false; running = true }
        stdout: StdioCollector {
            onStreamFinished: { if (!text) return; try { p.fatto(JSON.parse(text)) } catch (e) {} }
        }
        stderr: StdioCollector { onStreamFinished: if (text) root.errore = text.trim().replace(/^corewmctl:\s*/, "") }
    }
    // si riassegna solo se cambia: ogni nuova assegnazione ricalcola gli elenchi
    property string _tema: ""
    property string _config: ""
    function nuovaConfig(d) {
        if (!d.file) d.file = {}
        const j = JSON.stringify(d)
        if (j !== _config) { _config = j; config = d }
    }
    Chiamata { id: procTema; command: [root.ctl, "--json", "theme"]; fatto: d => { const j = JSON.stringify(d); if (j !== root._tema) { root._tema = j; root.tema = d } } }
    Chiamata { id: procTesti; command: [root.ctl, "--json", "texts"]; fatto: d => { root.testi = d.testi; root.lingua = d.lingua } }
    Chiamata { id: procConfig; command: [root.ctl, "--json", "config"]; fatto: d => root.nuovaConfig(d) }
    Chiamata { id: procConfigSet; fatto: d => { root.nuovaConfig(d); root.errore = "" } }
    // il tema e le opzioni possono cambiare dalla shell: si rileggono
    Timer {
        interval: 3000; running: true; repeat: true
        onTriggered: { procTema.avvia(); procConfig.avvia() }
    }
    Component.onCompleted: { procTesti.avvia(); procTema.avvia(); procConfig.avvia() }

    // --- icone ---------------------------------------------------------------
    function iconaDi(v, lato) {
        if (!v) return ""
        if (v.dir) {
            const n = v.nome
            if (v.percorso === home) return Quickshell.iconPath("user-home", true) || Quickshell.iconPath("folder", true)
            if (v.tipo === "link") return Quickshell.iconPath("folder-remote", true) || Quickshell.iconPath("folder", true)
            return Quickshell.iconPath("folder", true)
        }
        let p = Quickshell.iconPath(v.icona, true)
        if (p) return p
        const m = v.mime || ""
        const gen = m.indexOf("image/") === 0 ? "image-x-generic" : m.indexOf("video/") === 0 ? "video-x-generic"
            : m.indexOf("audio/") === 0 ? "audio-x-generic"
            : /zip|tar|compress|rar|7z|xz|bzip|zstd/.test(m) ? "package-x-generic"
            : (v.eseguibile || /executable|shellscript/.test(m)) ? "application-x-executable"
            : "text-x-generic"
        return Quickshell.iconPath(gen, true) || Quickshell.iconPath("text-x-generic", true)
    }

    // ordine naturale: "file2" prima di "file10", senza badare alle maiuscole
    function naturale(a, b) {
        const x = a.toLowerCase().match(/\d+|\D+/g) || [], y = b.toLowerCase().match(/\d+|\D+/g) || []
        for (let i = 0; i < Math.min(x.length, y.length); i++) {
            const p = x[i], q = y[i]
            const np = p.charCodeAt(0) >= 48 && p.charCodeAt(0) <= 57, nq = q.charCodeAt(0) >= 48 && q.charCodeAt(0) <= 57
            if (np && nq) {
                const d = Number(p) - Number(q)
                if (d !== 0) return d
                if (p.length !== q.length) return p.length - q.length
            } else if (p !== q) return p < q ? -1 : 1
        }
        return x.length - y.length || (a < b ? -1 : a > b ? 1 : 0)
    }

    // --- formati ---------------------------------------------------------------
    function misura(n) {
        if (opz("dimensioni") === "byte") return Number(n).toLocaleString(Qt.locale(), "f", 0)
        const u = ["B", "KB", "MB", "GB", "TB"]
        let i = 0, x = Number(n)
        while (x >= 1024 && i < u.length - 1) { x /= 1024; i++ }
        return (i === 0 ? x.toFixed(0) : x.toFixed(x < 10 ? 1 : 0)) + " " + u[i]
    }
    function data(sec) {
        const d = new Date(sec * 1000)
        const f = opz("data")
        if (f === "iso") return Qt.formatDateTime(d, "yyyy-MM-dd hh:mm")
        if (f === "completa") return Qt.formatDateTime(d, "d MMM yyyy hh:mm")
        const ora = new Date()
        const giorni = Math.floor((ora - d) / 86400000)
        if (d.toDateString() === ora.toDateString()) return tr("ui.fm_oggi") + " " + Qt.formatTime(d, "hh:mm")
        if (giorni < 2 && ora.getDate() - d.getDate() === 1) return tr("ui.fm_ieri") + " " + Qt.formatTime(d, "hh:mm")
        if (giorni < 7) return Qt.formatDateTime(d, "ddd hh:mm")
        if (d.getFullYear() === ora.getFullYear()) return Qt.formatDate(d, "d MMM")
        return Qt.formatDate(d, "d MMM yyyy")
    }

    // --- motore --------------------------------------------------------------
    // richiesta(op, campi, fatto(dati), errore(msg))
    property int prossimo: 1
    property var attese: ({})
    signal cambiato(string luogo, string percorso)
    signal trovato(int id, var voce)
    property var lavori: []          // lavori in corso e finiti da poco
    function richiesta(op, campi, fatto, sbagliato) {
        const id = prossimo++
        const r = Object.assign({ id: id, op: op }, campi || {})
        attese[id] = { fatto: fatto, sbagliato: sbagliato }
        // prima che il motore parta le righe andrebbero perse: si tengono
        if (motoreVivo) motore.write(JSON.stringify(r) + "\n")
        else inCoda.push(JSON.stringify(r))
        return id
    }
    property bool motoreVivo: false
    property var inCoda: []
    function annullaLavoro(id) { richiesta("annulla", { lavoro: id }) }
    function togliLavoro(id) { lavori = lavori.filter(l => l.id !== id) }
    Process {
        id: motore
        command: [root.ctl, "fm-serve"]
        running: true
        stdinEnabled: true
        stdout: SplitParser {
            onRead: riga => {
                let m
                try { m = JSON.parse(riga) } catch (e) { return }
                if (m.evento === "cambiato") { root.cambiato(m.luogo, m.percorso); return }
                if (m.evento === "trovato") { root.trovato(m.id, m.voce); return }
                if (m.evento === "lavoro") {
                    const l = m.lavoro
                    const altri = root.lavori.filter(x => x.id !== l.id)
                    root.lavori = altri.concat([l])
                    if (l.stato === "fatto" || l.stato === "annullato") pulisci.restart()
                    return
                }
                const a = root.attese[m.id]
                if (!a) return
                delete root.attese[m.id]
                if (m.ok) { if (a.fatto) a.fatto(m.dati) }
                else if (a.sbagliato) a.sbagliato(m.errore)
                else root.errore = m.errore
            }
        }
        stderr: SplitParser { onRead: riga => console.warn("corewm-fm:", riga) }
        onStarted: {
            root.motoreVivo = true
            const q = root.inCoda
            root.inCoda = []
            for (const r of q) motore.write(r + "\n")
        }
        onExited: {
            root.motoreVivo = false
            // le richieste in attesa non avranno risposta
            const a = root.attese
            root.attese = {}
            for (const k in a) if (a[k].sbagliato) a[k].sbagliato(root.tr("ui.fm_motore_caduto"))
            root.lavori = root.lavori.map(l => l.stato === "corso" ? Object.assign({}, l, { stato: "errore", errore: root.tr("ui.fm_motore_caduto") }) : l)
            riavvio.start()
        }
    }
    Timer { id: riavvio; interval: 1500; onTriggered: motore.running = true }
    // i lavori finiti spariscono dopo un po' (gli errori restano)
    Timer {
        id: pulisci
        interval: 4000
        onTriggered: root.lavori = root.lavori.filter(l => l.stato === "corso" || l.stato === "errore")
    }

    // --- appunti -------------------------------------------------------------
    // { op: "copia"|"taglia", luogo, percorsi }
    property var appunti: null
    function metti(op, luogo, percorsi) {
        appunti = { op: op, luogo: luogo, percorsi: percorsi }
        // anche negli appunti di sistema (per le altre app), se sono file locali
        if (luogo === "") {
            const uri = percorsi.map(p => "file://" + encodeURI(p)).join("\n")
            Quickshell.execDetached(["wl-copy", "-t", "text/uri-list", uri])
        }
    }
    function copiaTesto(t) { Quickshell.execDetached(["wl-copy", t]) }
}
