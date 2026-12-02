// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Regole per app ([regole] di corewm.toml), in tabella: per ogni app lo
// spazio, il monitor, come si apre (fluttuante, in tessera, massimizzata) e la
// larghezza della colonna. L'ultima riga aggiunge una regola.
import QtQuick
import Quickshell

Column {
    id: tab
    spacing: 6
    property var monitor: []

    readonly property var regole: {
        const m = Core.config.regole || {}
        return Object.keys(m).sort().map(k => Object.assign({ app: k }, tab.leggi(String(m[k]))))
    }
    // "spazio=3, monitor=DP-1, fluttuante, larghezza=0.5" → campi
    function leggi(v) {
        const r = { spazio: "", monitor: "", modo: "", larghezza: "" }
        for (let p of v.split(",")) {
            p = p.trim()
            const i = p.indexOf("=")
            const k = i >= 0 ? p.slice(0, i).trim() : p, x = i >= 0 ? p.slice(i + 1).trim() : ""
            if (k === "spazio") r.spazio = x
            else if (k === "monitor") r.monitor = x
            else if (k === "larghezza") r.larghezza = x
            else if (k === "fluttuante" || k === "tessera" || k === "massimizzata") r.modo = k
        }
        return r
    }
    function scrivi(r) {
        const l = []
        if (r.spazio) l.push("spazio=" + r.spazio)
        if (r.monitor) l.push("monitor=" + r.monitor)
        if (r.modo) l.push(r.modo)
        if (r.larghezza) l.push("larghezza=" + r.larghezza)
        return l.join(", ")
    }

    readonly property var app: {
        const l = []
        for (const e of DesktopEntries.applications.values) {
            if (e.noDisplay) continue
            const id = String(e.id || "").replace(/\.desktop$/, "")
            if (id) l.push({ id: id, testo: e.name, icona: Core.iconaApp(e), dettaglio: id })
        }
        return l.sort((a, b) => a.testo.localeCompare(b.testo))
    }
    readonly property var spazi: [{ id: "", testo: Core.tr("ui.regola_come_sempre") }]
        .concat([1, 2, 3, 4, 5, 6, 7].map(n => ({ id: String(n), testo: n + ((Core.config.spazi || {})[n + ".nome"] ? " · " + Core.config.spazi[n + ".nome"] : "") })))
    readonly property var modi: [{ id: "", testo: Core.tr("ui.regola_come_sempre") }, { id: "tessera", testo: Core.tr("ui.regola_tessera") },
        { id: "fluttuante", testo: Core.tr("ui.regola_fluttuante") }, { id: "massimizzata", testo: Core.tr("ui.regola_massimizzata") }]
    readonly property var larghezze: [{ id: "", testo: Core.tr("ui.regola_come_sempre") }, { id: "0.33", testo: "1/3" },
        { id: "0.5", testo: "1/2" }, { id: "0.67", testo: "2/3" }, { id: "1", testo: Core.tr("ui.larghezza_piena") }]
    readonly property var monitorVoci: [{ id: "", testo: Core.tr("ui.regola_come_sempre") }]
        .concat(tab.monitor.filter(m => m.id !== "").map(m => ({ id: m.id, testo: m.id, icona: "video-display" })))

    readonly property real cApp: Math.max(160, (width - 4 * cCampo - cAzioni - 5 * 8))
    readonly property real cCampo: 112
    readonly property real cAzioni: 84

    Row {
        spacing: 8
        Repeater {
            model: [[tab.cApp, "ui.regola_app"], [tab.cCampo, "ui.spazio_colonna"], [tab.cCampo, "ui.spazio_monitor"],
                    [tab.cCampo, "ui.regola_modo"], [tab.cCampo, "ui.regola_larghezza"]]
            Text {
                required property var modelData
                width: modelData[0]
                text: Core.tr(modelData[1]).toUpperCase()
                color: Core.c.testoTenue
                elide: Text.ElideRight
                font.family: Core.fontTitoli; font.pixelSize: 10; font.letterSpacing: 2
            }
        }
    }
    Rectangle { width: tab.width; height: 1; color: Core.alfa(Core.c.accento, 0.4) }

    component Riga: Row {
        id: riga
        property bool nuova: false
        property string app: ""
        property string spazio: ""
        property string monitor: ""
        property string modo: ""
        property string larghezza: ""
        spacing: 8
        function salva() {
            if (nuova) return
            Core.salvaConfig("regole." + app, tab.scrivi(riga) || "")
        }
        Tendina {
            width: tab.cApp
            enabled: riga.nuova
            valore: riga.app
            voci: riga.nuova ? tab.app : tab.app.concat(tab.app.some(a => a.id === riga.app) ? [] : [{ id: riga.app, testo: riga.app }])
            vuoto: Core.tr("ui.regola_scegli_app")
            onScelto: v => riga.app = v
        }
        Tendina { width: tab.cCampo; latoIcona: 0; valore: riga.spazio; voci: tab.spazi; onScelto: v => { riga.spazio = v; riga.salva() } }
        Tendina { width: tab.cCampo; valore: riga.monitor; voci: tab.monitorVoci; onScelto: v => { riga.monitor = v; riga.salva() } }
        Tendina { width: tab.cCampo; latoIcona: 0; valore: riga.modo; voci: tab.modi; onScelto: v => { riga.modo = v; riga.salva() } }
        Tendina { width: tab.cCampo; latoIcona: 0; valore: riga.larghezza; voci: tab.larghezze; onScelto: v => { riga.larghezza = v; riga.salva() } }
        Pulsante {
            width: tab.cAzioni; implicitHeight: 34; dimensione: 11
            anchors.verticalCenter: parent.verticalCenter
            testo: Core.tr(riga.nuova ? "ui.fonte_aggiungi" : "ui.togli")
            accento: riga.nuova && riga.app !== "" && tab.scrivi(riga) !== ""
            onPremuto: {
                if (!riga.nuova) { Core.salvaConfig("regole." + riga.app, ""); return }
                const v = tab.scrivi(riga)
                if (!riga.app || !v) return
                Core.salvaConfig("regole." + riga.app, v)
                riga.app = ""; riga.spazio = ""; riga.monitor = ""; riga.modo = ""; riga.larghezza = ""
            }
        }
    }

    Text {
        visible: tab.regole.length === 0
        text: Core.tr("ui.regole_nessuna")
        color: Core.c.testoTenue
        font.family: Core.fontMono; font.pixelSize: 12
    }
    Repeater {
        model: tab.regole
        Riga {
            required property var modelData
            app: modelData.app; spazio: modelData.spazio; monitor: modelData.monitor
            modo: modelData.modo; larghezza: modelData.larghezza
        }
    }
    Rectangle { width: tab.width; height: 1; color: Core.c.lineaInattiva }
    Riga { nuova: true }
}
