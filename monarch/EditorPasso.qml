// Monarch — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Il passo scelto di uno scenario: cosa apre (app, host dell'inventario o
// gruppo, comando, pausa), dove (spazio, monitor), come (tessera,
// fluttuante con posizione e misura, massimizzata, larghezza) e cosa
// aspetta prima del passo dopo.
import QtQuick
import Quickshell

Column {
    id: ed
    property var pagina
    readonly property int i: pagina.passo
    readonly property var s: pagina.bozza && i >= 0 && i < pagina.bozza.steps.length ? pagina.bozza.steps[i] : ({})
    readonly property string tipo: pagina.tipo(s)
    readonly property var q: pagina.scomponi(s.placement)
    spacing: 10
    topPadding: 6

    function cambia(campi) { pagina.cambiaPasso(i, campi) }
    function cambiaPosto(campi) { pagina.cambiaPosto(i, campi) }
    function pct(x) { return x >= 0 && x !== undefined ? String(Math.round(x * 100)) : "" }
    function daPct(t) { const n = parseFloat(t); return isNaN(n) ? -1 : Math.max(0, Math.min(100, n)) / 100 }

    readonly property var appVoci: {
        const l = DesktopEntries.applications.values.filter(e => !e.noDisplay).map(e => ({
            id: String(e.id).replace(/\.desktop$/, ""), text: e.name, icon: e.icon, dettaglio: String(e.id).replace(/\.desktop$/, "") }))
        return l.sort((a, b) => a.text.localeCompare(b.text))
    }
    readonly property var hostVoci: Core.hosts.map(h => ({ id: h.name, text: h.name, dettaglio: h.group || h.address }))
        .concat(Core.gruppi.map(g => ({ id: "group:" + g, text: Core.tr("ui.mo_sc_gruppo", g) })))
        .concat(Core.ambienti.map(a => ({ id: "env:" + a, text: Core.tr("ui.mo_sc_ambiente", a) })))

    Titoletto { width: ed.width; testo: Core.tr("ui.mo_sc_passo_n", ed.i + 1) }

    // --- cosa ---
    Row {
        spacing: 6
        Repeater {
            model: ["app", "host", "command", "pause"]
            Pulsante {
                required property string modelData
                implicitHeight: Core.alto(28); dimensione: 11
                accento: ed.tipo === modelData
                testo: Core.tr("ui.mo_sc_tipo_" + (modelData === "pause" ? "pausa" : modelData === "command" ? "comando" : modelData))
                onPremuto: {
                    if (modelData === ed.tipo) return
                    if (modelData === "pause") ed.cambia({ exec: "", app: "", host: "", wait: "seconds", seconds: ed.s.seconds || 2, placement: "", workspace: "" })
                    else if (modelData === "host") ed.cambia({ exec: "", app: "", host: Core.hosts.length ? Core.hosts[0].name : "", wait: ed.s.wait === "seconds" ? "" : ed.s.wait })
                    else if (modelData === "app") ed.cambia({ exec: "corewmctl launch ", host: "", wait: "window" })
                    else ed.cambia({ exec: ed.s.exec && !/launch\s/.test(ed.s.exec) ? ed.s.exec : "", host: "", wait: ed.s.wait === "seconds" ? "" : ed.s.wait })
                }
            }
        }
    }
    Column {
        visible: ed.tipo === "app"
        spacing: 5
        Text { text: Core.tr("ui.mo_sc_app"); color: Core.c.dim_text; font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2) }
        Tendina {
            width: 420
            valore: ed.pagina.appDi(ed.s)
            vuoto: Core.tr("ui.mo_sc_scegli_app")
            voci: ed.appVoci
            onScelto: v => {
                const e = ed.pagina.voceApp(v)
                // app_id per il posto: quello della finestra (StartupWMClass), di serie l'id
                ed.cambia({ exec: "corewmctl launch " + v, app: (e && e.startupClass) || v })
            }
        }
    }
    Column {
        visible: ed.tipo === "host"
        spacing: 5
        Text { text: Core.tr("ui.mo_sc_host"); color: Core.c.dim_text; font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2) }
        Tendina {
            width: 420; latoIcona: 0
            valore: ed.s.host || ""
            voci: ed.hostVoci
            onScelto: v => ed.cambia({ host: v })
        }
        Text {
            width: ed.width; wrapMode: Text.Wrap
            text: Core.tr("ui.mo_sc_host_aiuto")
            color: Core.c.dim_text
            font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
        }
    }
    Row {
        visible: ed.tipo === "command" || ed.tipo === "app"
        spacing: 10
        CampoTesto {
            width: 420; etichetta: Core.tr("ui.mo_sc_comando")
            readonly property string v: ed.s.exec || ""
            onVChanged: if (testo !== v) testo = v
            onModificato: if (testo !== (ed.s.exec || "")) ed.cambia({ exec: testo })
        }
        CampoTesto {
            width: 220; etichetta: Core.tr("ui.mo_sc_app_id")
            readonly property string v: ed.s.app || ""
            onVChanged: if (testo !== v) testo = v
            onModificato: if (testo !== (ed.s.app || "")) ed.cambia({ app: testo })
        }
    }

    // --- dove e come ---
    Row {
        visible: ed.tipo !== "pause"
        spacing: 12
        Column {
            spacing: 5
            Text { text: Core.tr("ui.mo_sc_spazio"); color: Core.c.dim_text; font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2) }
            Tendina {
                width: 140; latoIcona: 0
                valore: ed.s.workspace || ""
                voci: [{ id: "", text: Core.tr("ui.mo_sc_sp_attuale") }].concat([1, 2, 3, 4, 5, 6, 7].map(n => ({ id: String(n), text: String(n) })))
                onScelto: v => { ed.cambia({ workspace: v }); if (v) ed.pagina.spazio = parseInt(v) }
            }
        }
        Column {
            spacing: 5
            Text { text: Core.tr("ui.mo_sc_monitor"); color: Core.c.dim_text; font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2) }
            Tendina {
                width: 200; latoIcona: 0
                valore: ed.q.monitor
                voci: [{ id: "", text: Core.tr("ui.mo_sc_monitor_attuale") }].concat(Core.uscite.map(o => ({ id: o.name, text: o.name })))
                onScelto: v => ed.cambiaPosto({ monitor: v })
            }
        }
        Column {
            spacing: 5
            Text { text: Core.tr("ui.mo_sc_modo"); color: Core.c.dim_text; font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2) }
            Row {
                spacing: 6
                Repeater {
                    model: ["tile", "floating", "maximized"]
                    Pulsante {
                        required property string modelData
                        implicitHeight: Core.alto(34); dimensione: 11
                        accento: ed.q.modo === modelData
                        testo: Core.tr("ui.mo_sc_modo_" + modelData)
                        onPremuto: ed.cambiaPosto(modelData === "floating" && ed.q.modo !== "floating"
                            ? { modo: modelData, larghezza: 0.5, altezza: 0.5, x: 0.25, y: 0.25 } : { modo: modelData })
                    }
                }
            }
        }
        Column {
            visible: ed.q.modo !== "floating"
            spacing: 5
            Text { text: Core.tr("ui.mo_sc_larghezza"); color: Core.c.dim_text; font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2) }
            Tendina {
                width: 140; latoIcona: 0
                valore: ed.q.larghezza ? String(Math.round(ed.q.larghezza * 1000) / 1000) : ""
                voci: [{ id: "", text: Core.tr("ui.mo_sc_di_serie") }, { id: "0.333", text: "1/3" }, { id: "0.5", text: "1/2" },
                       { id: "0.667", text: "2/3" }, { id: "1", text: "1" }]
                onScelto: v => ed.cambiaPosto({ larghezza: v ? parseFloat(v) : 0 })
            }
        }
    }
    // fluttuante: posizione e misura in percentuale dell'area del monitor
    Row {
        visible: ed.tipo !== "pause" && ed.q.modo === "floating"
        spacing: 10
        Repeater {
            model: [["x", "ui.mo_sc_x"], ["y", "ui.mo_sc_y"], ["larghezza", "ui.mo_sc_w"], ["altezza", "ui.mo_sc_h"]]
            CampoTesto {
                required property var modelData
                width: 100
                etichetta: Core.tr(modelData[1])
                readonly property string v: ed.pct(ed.q[modelData[0]])
                onVChanged: if (testo !== v) testo = v
                onInvio: { const c = {}; c[modelData[0]] = ed.daPct(testo); ed.cambiaPosto(c) }
                id: cp
                // all'uscita dal campo come con Invio
                Connections {
                    target: cp.input
                    function onActiveFocusChanged() {
                        if (!cp.input.activeFocus && cp.testo !== cp.v) { const c = {}; c[cp.modelData[0]] = ed.daPct(cp.testo); ed.cambiaPosto(c) }
                    }
                }
            }
        }
        Text {
            anchors.bottom: parent.bottom; anchors.bottomMargin: 8
            text: Core.tr("ui.mo_sc_percento")
            color: Core.c.dim_text
            font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
        }
    }

    // --- attesa ---
    Row {
        spacing: 12
        Column {
            spacing: 5
            visible: ed.tipo !== "pause"
            Text { text: Core.tr("ui.mo_sc_attesa"); color: Core.c.dim_text; font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2) }
            Row {
                spacing: 6
                Repeater {
                    model: ed.tipo === "host" ? ["", "window", "host", "seconds"] : ["", "window", "seconds"]
                    Pulsante {
                        required property string modelData
                        implicitHeight: Core.alto(30); dimensione: 11
                        accento: (ed.s.wait || "") === modelData
                        testo: Core.tr("ui.mo_sc_att_" + (modelData || "nessuna"))
                        onPremuto: ed.cambia({ wait: modelData })
                    }
                }
            }
        }
        CampoTesto {
            width: 120
            visible: !!ed.s.wait
            etichetta: Core.tr(ed.s.wait === "seconds" ? "ui.mo_sc_secondi" : "ui.mo_sc_massimo")
            readonly property string v: ed.s.seconds ? String(ed.s.seconds) : ""
            onVChanged: if (testo !== v) testo = v
            onModificato: { const n = parseFloat(testo); if (String(n || "") !== v) ed.cambia({ seconds: n > 0 ? n : 0 }) }
        }
    }
    Text {
        width: ed.width; wrapMode: Text.Wrap
        text: Core.tr("ui.mo_sc_attesa_aiuto")
        color: Core.c.dim_text
        font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
    }
}
