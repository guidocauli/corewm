// Morrigan — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Stato condiviso di Morrigan, l'auditor di sicurezza di Core:WM: tema e
// testi di Core:WM, strumenti disponibili, reti, inventario host, scan in
// corso (corewmctl audit … --follow, una riga JSON per evento), ultimo
// risultato di ogni tipo, storico, dispositivi noti e scan programmati.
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
    readonly property string fontTitoli: tema.fonts.titles
    readonly property string fontMono: tema.fonts.mono
    readonly property int anim: forme.animation_ms
    property var testi: ({})
    property string lingua: "it"
    property var config: ({})
    property string errore: ""

    function alfa(colore, a) { const q = Qt.color(colore); return Qt.rgba(q.r, q.g, q.b, a) }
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
    function tr(chiave) {
        let s = testi[chiave]
        if (s === undefined) s = chiave
        let i = 1
        const args = arguments
        return s.replace(/%[sdq]/g, function () { return i < args.length ? String(args[i++]) : "" })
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

    // colore per gravità
    function coloreGravita(g) {
        return g === "critical" ? c.critical : g === "warning" ? (c.maintenance || "#ffb020")
             : g === "ok" ? "#39ff88" : c.dim_text
    }
    function quando(iso) {
        const d = new Date(iso)
        return Qt.formatDateTime(d, "yyyy-MM-dd hh:mm")
    }
    function durata(s) {
        s = Math.round(s)
        return s < 60 ? s + " s" : Math.floor(s / 60) + " min " + (s % 60) + " s"
    }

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
    property string _tema: ""
    Chiamata { id: procTema; command: [root.ctl, "--json", "theme"]; fatto: d => { if (!d) return; const j = JSON.stringify(d); if (j !== root._tema) { root._tema = j; root.tema = d } } }
    Chiamata { id: procTesti; command: [root.ctl, "--json", "texts"]; fatto: d => { if (d) { root.testi = d.texts; root.lingua = d.language } } }
    Chiamata { id: procConfig; command: [root.ctl, "--json", "config"]; fatto: d => { if (d) root.config = d } }
    Timer {
        interval: 5000; running: true; repeat: true
        onTriggered: { procTema.avvia(); procConfig.avvia() }
    }

    // strumenti installati, reti, host dell'inventario
    property var strumenti: ({})
    property var reti: []
    property var host: []
    Chiamata { id: procStrumenti; command: [root.ctl, "--json", "audit", "tools"]; fatto: d => root.strumenti = d || {} }
    Chiamata { id: procReti; command: [root.ctl, "--json", "audit", "networks"]; fatto: d => root.reti = d || [] }
    Chiamata { id: procHost; command: [root.ctl, "--json", "hosts"]; fatto: d => root.host = d || [] }
    function aggiornaReti() { procReti.avvia() }

    Component.onCompleted: {
        procTesti.avvia(); procTema.avvia(); procConfig.avvia()
        procStrumenti.avvia(); procReti.avvia(); procHost.avvia()
        caricaStorico(); caricaProgrammati(); caricaNoti()
    }

    // --- scan in corso ---------------------------------------------------------
    // uno alla volta: { kind, percent (-1 = senza avanzamento), task }
    property var lavoro: null
    // ultimo risultato per tipo (anche da storico)
    property var risultati: ({ arp: null, ports: null, local: null })
    property string pagina: "arp"
    // bersaglio dato dalla riga di comando (corewm-morrigan --scan HOST)
    property string bersaglioIniziale: ""
    signal finito(var scan)

    function avvia(kind, target, profilo, porte, priv) {
        if (lavoro) return
        errore = ""
        const verbo = kind === "ports" ? "scan" : kind
        let cmd = [ctl, "--json", "audit", verbo]
        if (target) cmd = cmd.concat(kind === "ports" ? target.split(/[\s,]+/).filter(x => x) : [target])
        if (profilo) cmd = cmd.concat(["--profile", profilo])
        if (porte) cmd = cmd.concat(["--ports", porte])
        if (priv) cmd.push("--priv")
        cmd.push("--follow")
        lavoro = { kind: kind, percent: -1, task: "" }
        procScan.command = cmd
        procScan.running = true
    }
    function annulla() { if (procScan.running) procScan.signal(15) }
    // ricerca dei CVE (e analisi delle porte) di uno scan salvato
    function avviaCVE(id, rifai, kind) {
        if (lavoro || !id) return
        errore = ""
        let cmd = [ctl, "--json", "audit", "cve", id, "--follow"]
        if (rifai) cmd.push("--refresh")
        lavoro = { kind: kind || "ports", percent: 0, task: "CVE" }
        procScan.command = cmd
        procScan.running = true
    }
    Process {
        id: procScan
        stdout: SplitParser {
            onRead: riga => {
                let e
                try { e = JSON.parse(riga) } catch (x) { return }
                if (e.event === "progress" && root.lavoro)
                    root.lavoro = { kind: root.lavoro.kind, percent: e.percent, task: e.task }
                else if (e.event === "done") {
                    const r = Object.assign({}, root.risultati)
                    r[e.scan.kind] = e.scan
                    root.risultati = r
                    root.finito(e.scan)
                    root.caricaStorico()
                } else if (e.event === "error") {
                    root.errore = e.error
                    if (e.id) root.caricaStorico()
                }
            }
        }
        stderr: StdioCollector { onStreamFinished: if (text.trim()) root.errore = text.trim().replace(/^corewmctl:\s*/, "") }
        onExited: root.lavoro = null
    }

    // --- note e CVE --------------------------------------------------------------
    function testoNota(n) { return tr.apply(root, ["ui.mr_f_" + n.check].concat((n.args || []).map(a => a || "—"))) }
    function coloreCVE(g) {
        return g === "critical" ? c.critical : g === "high" ? (c.maintenance || "#ffb020")
             : g === "medium" ? c.accent : c.dim_text
    }
    // filtro della pagina CVE (dalla pagina Porte: "host porta/proto")
    property string filtroCVE: ""
    // di quale risultato mostra i CVE la pagina CVE: "ports" o "local"
    property string fonteCVE: "ports"
    function apriURL(u) { if (/^https?:\/\//.test(u)) Quickshell.execDetached([ctl, "open", u]) }
    Process {
        id: procChiave
        stderr: StdioCollector { onStreamFinished: if (text.trim()) root.errore = text.trim().replace(/^corewmctl:\s*/, "") }
        onExited: procStrumenti.avvia()
    }
    function salvaChiaveNVD(k) {
        errore = ""
        procChiave.command = k ? [ctl, "audit", "cve-key", k] : [ctl, "audit", "cve-key", "--remove"]
        procChiave.running = true
    }

    // --- storico ---------------------------------------------------------------
    property var storico: []
    Chiamata { id: procStorico; command: [root.ctl, "--json", "audit", "history"]; fatto: d => root.storico = d || [] }
    function caricaStorico() { procStorico.avvia() }
    // apre uno scan dello storico nella sua pagina
    Chiamata {
        id: procApri
        fatto: d => {
            if (!d) return
            const r = Object.assign({}, root.risultati)
            r[d.kind] = d
            root.risultati = r
            root.pagina = d.kind
        }
    }
    function apri(id) { procApri.command = [ctl, "--json", "audit", "show", id]; procApri.avvia() }
    Chiamata { id: procElimina; fatto: d => root.caricaStorico() }
    function elimina(id) { procElimina.command = [ctl, "audit", "delete", id]; procElimina.avvia() }
    // report: scritto in Documenti/Morrigan, poi aperto con l'app predefinita
    property string ultimoReport: ""
    Chiamata {
        id: procReport
        property bool apri: true
        fatto: d => {
            if (!d || !d.path) return
            root.ultimoReport = d.path
            if (apri) Quickshell.execDetached([root.ctl, "open", d.path])
        }
    }
    function report(id, formato, apri) {
        procReport.apri = apri
        procReport.command = [ctl, "--json", "audit", "report", id, formato === "json" ? "--json-report" : "--html"]
        procReport.avvia()
    }

    // --- dispositivi noti ----------------------------------------------------------
    property var noti: ({})
    Chiamata { id: procNoti; command: [root.ctl, "--json", "audit", "known"]; fatto: d => root.noti = d || {} }
    function caricaNoti() { procNoti.avvia() }
    Chiamata { id: procNoto; fatto: d => root.caricaNoti() }
    function segnaNoto(mac, nome, togli) {
        procNoto.command = [ctl, "audit", "known", mac].concat(togli ? ["--remove"] : (nome ? [nome] : []))
        procNoto.avvia()
        // nell'ultimo scan ARP mostrato il dispositivo cambia subito
        const s = risultati.arp
        if (s && s.devices) {
            const r = Object.assign({}, risultati)
            r.arp = Object.assign({}, s, { devices: s.devices.map(d => d.mac === mac.toLowerCase()
                ? Object.assign({}, d, { known: !togli, name: togli ? "" : (nome || d.name) }) : d) })
            risultati = r
        }
    }

    // --- scan programmati ----------------------------------------------------------
    property var programmati: []
    Chiamata { id: procProg; command: [root.ctl, "--json", "audit", "schedules"]; fatto: d => root.programmati = d || [] }
    function caricaProgrammati() { procProg.avvia() }
    Chiamata { id: procProgCambia; fatto: d => { root.caricaProgrammati() } }
    function aggiungiProgrammato(kind, target, profilo, porte, ogni, notifica) {
        let cmd = [ctl, "--json", "audit", "schedule-add", kind === "ports" ? "scan" : kind]
        if (kind !== "local") cmd = cmd.concat(target.split(/[\s,]+/).filter(x => x))
        cmd = cmd.concat(["--every", String(ogni)])
        if (profilo && kind === "ports") cmd = cmd.concat(["--profile", profilo])
        if (porte && kind === "ports") cmd = cmd.concat(["--ports", porte])
        if (!notifica) cmd.push("--no-notify")
        errore = ""
        procProgCambia.command = cmd
        procProgCambia.avvia()
    }
    function cambiaProgrammato(id, chiave, valore) {
        procProgCambia.command = [ctl, "audit", "schedule-set", id, chiave, valore ? "true" : "false"]
        procProgCambia.avvia()
    }
    function togliProgrammato(id) {
        procProgCambia.command = [ctl, "audit", "schedule-del", id]
        procProgCambia.avvia()
    }
    // esegue subito uno scan programmato (senza privilegi, come gli altri)
    Process {
        id: procOra
        onExited: { root.caricaProgrammati(); root.caricaStorico() }
    }
    property bool programmatoInCorso: procOra.running
    function eseguiOra(id) {
        if (procOra.running) return
        procOra.command = [ctl, "audit", "run-scheduled", id]
        procOra.running = true
    }
}
