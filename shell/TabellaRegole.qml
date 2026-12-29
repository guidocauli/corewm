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
        const m = Core.config.rules || {}
        return Object.keys(m).sort().map(k => Object.assign({ app: k }, tab.leggi(String(m[k]))))
    }
    // "spazio=3, monitor=DP-1, fluttuante, larghezza=0.5" → campi
    function leggi(v) {
        const r = { workspace: "", monitor: "", mode: "", larghezza: "" }
        for (let p of v.split(",")) {
            p = p.trim()
            const i = p.indexOf("=")
            const k = i >= 0 ? p.slice(0, i).trim() : p, x = i >= 0 ? p.slice(i + 1).trim() : ""
            if (k === "workspace") r.workspace = x
            else if (k === "monitor") r.monitor = x
            else if (k === "width") r.larghezza = x
            else if (k === "floating" || k === "tile" || k === "maximized") r.mode = k
        }
        return r
    }
    function scrivi(r) {
        const l = []
        if (r.workspace) l.push("spazio=" + r.workspace)
        if (r.monitor) l.push("monitor=" + r.monitor)
        if (r.mode) l.push(r.mode)
        if (r.larghezza) l.push("larghezza=" + r.larghezza)
        return l.join(", ")
    }

    readonly property var app: {
        const l = []
        for (const e of DesktopEntries.applications.values) {
            if (e.noDisplay) continue
            const id = String(e.id || "").replace(/\.desktop$/, "")
            if (id) l.push({ id: id, text: e.name, icon: Core.iconaApp(e), dettaglio: id })
        }
        return l.sort((a, b) => a.text.localeCompare(b.text))
    }
    readonly property var spazi: [{ id: "", text: Core.tr("ui.regola_come_sempre") }]
        .concat([1, 2, 3, 4, 5, 6, 7].map(n => ({ id: String(n), text: n + ((Core.config.workspaces || {})[n + ".name"] ? " · " + Core.config.workspaces[n + ".name"] : "") })))
    readonly property var modi: [{ id: "", text: Core.tr("ui.regola_come_sempre") }, { id: "tile", text: Core.tr("ui.regola_tessera") },
        { id: "floating", text: Core.tr("ui.regola_fluttuante") }, { id: "maximized", text: Core.tr("ui.regola_massimizzata") }]
    readonly property var larghezze: [{ id: "", text: Core.tr("ui.regola_come_sempre") }, { id: "0.33", text: "1/3" },
        { id: "0.5", text: "1/2" }, { id: "0.67", text: "2/3" }, { id: "1", text: Core.tr("ui.larghezza_piena") }]
    readonly property var monitorVoci: [{ id: "", text: Core.tr("ui.regola_come_sempre") }]
        .concat(tab.monitor.filter(m => m.id !== "").map(m => ({ id: m.id, text: m.id, icon: "video-display" })))

    readonly property real cApp: Math.max(160, (width - 4 * cCampo - cAzioni - 5 * 8))
    readonly property real cCampo: Math.max(84, Math.min(112, (width - 160 - cAzioni - 5 * 8) / 4))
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
                color: Core.c.dim_text
                elide: Text.ElideRight
                font.family: Core.car(10, "titles"); font.pixelSize: Core.px(10, "titles"); font.hintingPreference: Core.nitido(10, "titles"); font.letterSpacing: Core.passo(10, "titles", "", 2)
            }
        }
    }
    Rectangle { width: tab.width; height: 1; color: Core.alfa(Core.c.accent, 0.4) }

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
            Core.salvaConfig("rules." + app, tab.scrivi(riga) || "")
        }
        Tendina {
            width: tab.cApp
            enabled: riga.nuova
            valore: riga.app
            voci: riga.nuova ? tab.app : tab.app.concat(tab.app.some(a => a.id === riga.app) ? [] : [{ id: riga.app, text: riga.app }])
            vuoto: Core.tr("ui.regola_scegli_app")
            onScelto: v => riga.app = v
        }
        Tendina { width: tab.cCampo; latoIcona: 0; valore: riga.spazio; voci: tab.spazi; onScelto: v => { riga.spazio = v; riga.salva() } }
        Tendina { width: tab.cCampo; valore: riga.monitor; voci: tab.monitorVoci; onScelto: v => { riga.monitor = v; riga.salva() } }
        Tendina { width: tab.cCampo; latoIcona: 0; valore: riga.modo; voci: tab.modi; onScelto: v => { riga.modo = v; riga.salva() } }
        Tendina { width: tab.cCampo; latoIcona: 0; valore: riga.larghezza; voci: tab.larghezze; onScelto: v => { riga.larghezza = v; riga.salva() } }
        Pulsante {
            width: tab.cAzioni; implicitHeight: Core.alto(34); dimensione: 11
            anchors.verticalCenter: parent.verticalCenter
            testo: Core.tr(riga.nuova ? "ui.fonte_aggiungi" : "ui.togli")
            accento: riga.nuova && riga.app !== "" && tab.scrivi(riga) !== ""
            onPremuto: {
                if (!riga.nuova) { Core.salvaConfig("rules." + riga.app, ""); return }
                const v = tab.scrivi(riga)
                if (!riga.app || !v) return
                Core.salvaConfig("rules." + riga.app, v)
                riga.app = ""; riga.spazio = ""; riga.monitor = ""; riga.modo = ""; riga.larghezza = ""
            }
        }
    }

    Text {
        visible: tab.regole.length === 0
        text: Core.tr("ui.regole_nessuna")
        color: Core.c.dim_text
        font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
    }
    Repeater {
        model: tab.regole
        Riga {
            required property var modelData
            app: modelData.app; spazio: modelData.workspace; monitor: modelData.monitor
            modo: modelData.mode; larghezza: modelData.larghezza
        }
    }
    Rectangle { width: tab.width; height: 1; color: Core.c.inactive_line }
    Riga { nuova: true }
}
