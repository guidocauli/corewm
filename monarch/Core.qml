// Monarch — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Stato condiviso di Monarch: tema e testi di Core:WM, lo stato della
// macchina (corewmctl monarch sys --follow, una riga JSON al secondo) con
// la storia per i grafici, inventario degli host, scenari e monitor.
// Offre ai componenti comuni della shell (Smussato, Pulsante…) gli stessi
// nomi del Core della shell.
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
    function valoreConfig(chiave) {
        const i = chiave.indexOf(".")
        if (i > 0) {
            const t = config[chiave.slice(0, i)]
            if (t && typeof t === "object" && !Array.isArray(t)) return t[chiave.slice(i + 1)]
        }
        return config[chiave]
    }
    function salvaConfig(chiave, valore) {}
    function paginaInScorrimento() { return false }
    function segnaScorrimento() {}

    // --- chiamate a corewmctl ------------------------------------------------
    // Morrigan (programma a sé): il pulsante «Scansiona» c'è se è installato
    property string morrigan: ""
    Process {
        running: true
        // «morrigan» con la parte grafica in lib/morrigan (o accanto); le
        // installazioni vecchie avevano morrigan-gui nel PATH
        command: ["sh", "-c", "m=$(command -v morrigan) && d=$(dirname \"$(readlink -f \"$m\")\") && for g in \"$d/morrigan-gui\" \"$d/../lib/morrigan/morrigan-gui\" \"$d/../libexec/morrigan/morrigan-gui\"; do [ -x \"$g\" ] && echo \"$m\" && exit 0; done; command -v morrigan-gui"]
        stdout: StdioCollector { onStreamFinished: root.morrigan = text.trim().split("\n")[0] }
    }
    function apriMorrigan(argomenti) {
        if (!morrigan) return
        const gui = /morrigan-gui$/.test(morrigan) ? [] : ["gui"]
        Quickshell.execDetached([morrigan].concat(gui).concat(argomenti || []))
    }

    component Chiamata: Process {
        id: p
        property var fatto: function (d) {}
        function avvia() { running = false; running = true }
        stdout: StdioCollector {
            onStreamFinished: { if (!text) return; try { p.fatto(JSON.parse(text)) } catch (e) { p.fatto(null) } }
        }
        stderr: StdioCollector { onStreamFinished: if (text) root.errore = text.trim().replace(/^corewmctl:\s*/, "") }
    }
    property string _tema: ""
    Chiamata { id: procTema; command: [root.ctl, "--json", "theme"]; fatto: d => { if (!d) return; const j = JSON.stringify(d); if (j !== root._tema) { root._tema = j; root.tema = d } } }
    Chiamata { id: procTesti; command: [root.ctl, "--json", "texts"]; fatto: d => { if (d) { root.testi = d.texts; root.lingua = d.language } } }
    Chiamata { id: procConfig; command: [root.ctl, "--json", "config"]; fatto: d => { if (d) root.config = d } }
    Timer {
        interval: 5000; running: true; repeat: true
        onTriggered: { procTema.avvia(); procConfig.avvia() }
    }

    Component.onCompleted: {
        procTesti.avvia(); procTema.avvia(); procConfig.avvia()
        caricaHost(); caricaScenari(); procUscite.avvia()
    }

    // --- formati ---------------------------------------------------------------
    // collegamenti tra le sezioni: Core.naviga("processes", null, { filtro: "sshd" })
    signal naviga(string sezione, var dettaglio, var opzioni)
    function misura(n) {
        n = Number(n) || 0
        const u = ["B", "KiB", "MiB", "GiB", "TiB"]
        let i = 0
        while (n >= 1024 && i < u.length - 1) { n /= 1024; i++ }
        return (i === 0 ? Math.round(n) : n.toFixed(n < 10 ? 1 : 0)) + " " + u[i]
    }
    function velocita(n) { return misura(n) + "/s" }
    function percento(x) { return Math.round(Number(x) || 0) + "%" }
    function durata(s) {
        s = Math.floor(Number(s) || 0)
        const g = Math.floor(s / 86400), h = Math.floor(s % 86400 / 3600), m = Math.floor(s % 3600 / 60)
        return (g ? g + "g " : "") + (g || h ? h + "h " : "") + m + "m"
    }
    // colore per livello d'uso (0-100)
    function coloreUso(p) { return p >= 90 ? c.critical : p >= 70 ? (c.maintenance || "#ffb020") : c.accent }

    // --- la macchina che si guarda: questa ("") o un host via ssh -------------------
    // Sistema, Processi, Servizi e Sensori mostrano quella; sull'host non si
    // installa niente (corewmctl monarch … --host)
    property string host: ""
    readonly property var hostDef: hosts.find(h => h.name === host) || null
    readonly property var argHost: host ? ["--host", host] : []
    readonly property var hostSsh: hosts.filter(h => !h.protocol || h.protocol === "ssh" || h.protocol === "sftp")
    readonly property color coloreHost: {
        const h = hostDef
        if (!h) return c.accent
        if (h.color) return h.color
        if (h.env_color) return h.env_color
        return h.maintenance ? c.maintenance : h.environment === "production" ? c.production : c.accent
    }
    // un host da maneggiare con cura: fermare e riavviare chiede conferma
    readonly property bool delicato: !!hostDef && (hostDef.environment === "production" || !!hostDef.env_confirm)
    property string erroreSys: ""             // la connessione all'host non va
    function scegliHost(n) {
        if (n === host) return
        host = n
        sys = null; erroreSys = ""; errore = ""
        storiaCpu = []; storiaMem = []; storiaRx = []; storiaTx = []; storiaLetti = []; storiaScritti = []; storiaCore = []
        riavvioSys.stop(); riavvioSys.prove = 0
        // se il processo di prima c'è, il nuovo parte quando è uscito (onExited)
        if (procSys.running) procSys.running = false
        else { procSys.per = n; procSys.running = true }
    }

    // --- password di sudo su un host: in memoria, per cinque minuti ------------------
    property var _password: ({})
    Timer { id: scordaPassword; interval: 300000; onTriggered: root._password = ({}) }
    signal passwordServe(string host, bool sbagliata, var fatto, string testo)
    signal confermaServe(string testo, var fatto)
    // un'azione sulla macchina che si guarda; con cura: true chiede conferma
    // sugli host di produzione
    function esegiSuHost(argv, poi, cura) {
        const h = host
        const vai = () => _suHost(h, argv, poi)
        if (cura && delicato) confermaServe(cura, vai); else vai()
    }
    function _suHost(h, argv, poi) {
        const pw = h ? _password[h] || "" : ""
        const cmd = ["monarch"].concat(argv, h ? ["--host", h] : [], pw ? ["--password-stdin"] : [])
        const p = cAzione.createObject(root, { command: [ctl].concat(cmd), dati: pw, poi: function (c) {
            p.destroy()
            if (c === 77 || c === 78) {
                errore = ""
                const m = Object.assign({}, _password); delete m[h]; _password = m
                passwordServe(h, c === 78, x => { const n = Object.assign({}, _password); n[h] = x; _password = n; scordaPassword.restart(); _suHost(h, argv, poi) }, "")
                return
            }
            if (poi) poi(c)
        } })
        p.running = true
    }

    // --- stato della macchina --------------------------------------------------
    property var sys: null
    readonly property int punti: 120          // due minuti di storia
    property var storiaCpu: []
    property var storiaMem: []
    property var storiaRx: []
    property var storiaTx: []
    property var storiaLetti: []
    property var storiaScritti: []
    property var storiaCore: []               // per core
    property int giro: 0
    function aggiungi(l, v) { const x = l.length >= punti ? l.slice(1) : l.slice(); x.push(v); return x }
    Process {
        id: procSys
        property string per: ""               // l'host di questo processo
        property int righe: 0
        command: [root.ctl, "--json", "monarch", "sys", "--follow", "--procs", "--interval", per ? "3" : "1"].concat(per ? ["--host", per] : [])
        running: true
        onStarted: righe = 0
        stdout: SplitParser {
            onRead: riga => {
                let s
                try { s = JSON.parse(riga) } catch (e) { return }
                if (procSys.per !== root.host) return
                procSys.righe++
                root.erroreSys = ""
                riavvioSys.prove = 0
                root.sys = s
                root.storiaCpu = root.aggiungi(root.storiaCpu, s.cpu.total)
                root.storiaMem = root.aggiungi(root.storiaMem, s.memory.total ? 100 * s.memory.used / s.memory.total : 0)
                let rx = 0, tx = 0, rd = 0, wr = 0
                for (const n of s.net || []) { rx += n.rx_rate; tx += n.tx_rate }
                for (const d of s.disks || []) { rd += d.read_rate; wr += d.write_rate }
                root.storiaRx = root.aggiungi(root.storiaRx, rx)
                root.storiaTx = root.aggiungi(root.storiaTx, tx)
                root.storiaLetti = root.aggiungi(root.storiaLetti, rd)
                root.storiaScritti = root.aggiungi(root.storiaScritti, wr)
                const sc = []
                const cores = s.cpu.cores || []
                for (let i = 0; i < cores.length; i++) sc.push(root.aggiungi(root.storiaCore[i] || [], cores[i]))
                root.storiaCore = sc
                root.giro++
            }
        }
        stderr: StdioCollector {
            onStreamFinished: {
                const t = text.trim().replace(/^corewmctl:\s*/, "")
                if (!t) return
                if (procSys.per) { if (procSys.per === root.host) root.erroreSys = t } else root.errore = t
            }
        }
        onExited: {
            // cambiato host nel frattempo: subito quello nuovo
            if (per !== root.host) { per = root.host; Qt.callLater(() => { procSys.running = true }) }
            else riavvioSys.start()
        }
    }
    // un host che non risponde si riprova sempre più di rado
    Timer {
        id: riavvioSys
        property int prove: 0
        interval: procSys.per ? Math.min(60000, 3000 * Math.pow(2, prove)) : 2000
        onTriggered: { prove++; procSys.per = root.host; procSys.running = true }
    }
    function riprovaHost() { riavvioSys.prove = 0; riavvioSys.stop(); procSys.per = host; procSys.running = true }

    // --- comandi con l'esito: errore o niente ------------------------------------
    component Azione: Process {
        id: az
        property var poi: null
        property string dati: ""              // su stdin (la password)
        stdinEnabled: dati !== ""
        onStarted: if (dati) { write(dati + "\n"); dati = "" }
        stderr: StdioCollector {
            onStreamFinished: if (text.trim()) root.errore = text.trim().replace(/^corewmctl:\s*/, "")
        }
        onExited: (codice) => { if (codice === 0) root.errore = ""; if (az.poi) az.poi(codice) }
    }
    function esegui(argv, poi) {
        const p = cAzione.createObject(root, { command: [ctl].concat(argv), poi: function (c) { if (poi) poi(c); p.destroy() } })
        p.running = true
    }
    Component { id: cAzione; Azione {} }

    // --- inventario ----------------------------------------------------------------
    property var hosts: []
    property var statoHost: ({})       // nome → { state, ms }
    Chiamata { id: procHost; command: [root.ctl, "--json", "hosts"]; fatto: d => { root.hosts = d || []; procAmbienti.avvia() } }
    Chiamata {
        id: procStatoHost
        command: [root.ctl, "--json", "hosts-status"]
        fatto: d => { const m = {}; for (const x of (d || [])) m[x.host] = x; root.statoHost = m }
    }
    function caricaHost() { procHost.avvia() }
    function controllaHost() { procStatoHost.avvia() }
    // per l'inventario condiviso con le Impostazioni (shell/InventarioHost.qml)
    property var ambientiDef: []
    Chiamata {
        id: procAmbienti
        command: [root.ctl, "--json", "envs"]
        // solo se cambiano: niente ridisegni
        fatto: d => { const n = d || []; if (JSON.stringify(n) !== JSON.stringify(root.ambientiDef)) root.ambientiDef = n }
    }
    function caricaAmbienti() { procAmbienti.avvia() }
    function invCarica() { procHost.avvia() }
    function invControlla() { procStatoHost.avvia() }
    function invEsegui(argv, poi) { esegui(argv, poi) }
    readonly property var gruppi: {
        const g = {}
        for (const h of hosts) if (h.group) g[h.group] = true
        return Object.keys(g).sort()
    }
    readonly property var ambienti: {
        const g = {}
        for (const h of hosts) if (h.environment) g[h.environment] = true
        return Object.keys(g).sort()
    }

    // --- RexDesk: le sue connessioni ad albero (corewmctl rexdesk) -----------------
    property var rexdesk: ({ installed: false, groups: [], ungrouped: [], total: 0 })
    Chiamata { id: procRex; command: [root.ctl, "--json", "rexdesk"]; fatto: d => { if (d) root.rexdesk = d } }
    function caricaRexDesk() { procRex.avvia() }
    function apriRexDesk() { if (rexdesk.binary) Quickshell.execDetached([rexdesk.binary]) }

    // --- scenari e monitor --------------------------------------------------------
    property var scenari: []
    property var uscite: []
    Chiamata { id: procScenari; command: [root.ctl, "--json", "scenarios"]; fatto: d => root.scenari = d || [] }
    Chiamata { id: procUscite; command: [root.ctl, "--json", "outputs"]; fatto: d => root.uscite = (d && d.list ? d.list.filter(o => o.active) : []) }
    function caricaScenari() { procScenari.avvia() }
    function caricaUscite() { procUscite.avvia() }
    // gli scenari in esecuzione cambiano quando si chiudono le finestre
    Timer { interval: 4000; running: true; repeat: true; onTriggered: procScenari.avvia() }
}
