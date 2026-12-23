// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Tunnel SSH salvati ([tunnel] di corewm.toml), in tabella: nome, host,
// tipo (L locale, R remoto, D proxy SOCKS) e porte. Si aprono e chiudono
// dalla linguetta Host; qui si aggiungono e si tolgono.
import QtQuick

Column {
    id: tab
    spacing: 6

    readonly property var voci: Core.tunnel
    readonly property var host: Core.hosts.map(h => ({ id: h.name, text: h.name, dettaglio: h.address }))
    readonly property var tipi: [{ id: "L", text: Core.tr("ui.tunnel_locale") }, { id: "R", text: Core.tr("ui.tunnel_remoto") },
                                 { id: "D", text: Core.tr("ui.tunnel_socks") }]
    readonly property real cNome: 130
    readonly property real cHost: 150
    readonly property real cTipo: 130
    readonly property real cAzioni: 84
    readonly property real cSpec: Math.max(140, width - cNome - cHost - cTipo - cAzioni - 4 * 8)

    Row {
        spacing: 8
        Repeater {
            model: [[tab.cNome, "ui.fonte_nome"], [tab.cHost, "ui.tunnel_host"], [tab.cTipo, "ui.fonte_tipo"], [tab.cSpec, "ui.tunnel_spec"]]
            Text {
                required property var modelData
                width: modelData[0]
                text: Core.tr(modelData[1]).toUpperCase()
                color: Core.c.dim_text
                font.family: Core.car(10, "titles"); font.pixelSize: Core.px(10, "titles"); font.hintingPreference: Core.nitido(10, "titles"); font.letterSpacing: Core.passo(10, "titles", "", 2)
            }
        }
    }
    Rectangle { width: tab.width; height: 1; color: Core.alfa(Core.c.accent, 0.4) }

    Text {
        visible: tab.voci.length === 0
        text: Core.tr("ui.tunnel_nessuno")
        color: Core.c.dim_text
        font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
    }
    Repeater {
        model: tab.voci
        Row {
            required property var modelData
            spacing: 8
            height: Core.alto(30)
            Text { width: tab.cNome; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; text: (modelData.active ? "⇄ " : "") + modelData.name; color: modelData.active ? Core.c.accent : Core.c.text; font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text") }
            Text { width: tab.cHost; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; text: modelData.host; color: Core.c.text; font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text") }
            Text { width: tab.cTipo; anchors.verticalCenter: parent.verticalCenter; text: (tab.tipi.find(t => t.id === modelData.type) || {}).text || modelData.type; color: Core.c.dim_text; font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text") }
            Text { width: tab.cSpec; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; text: modelData.spec; color: Core.c.text; font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text") }
            Pulsante {
                width: tab.cAzioni; implicitHeight: Core.alto(28); dimensione: 11
                anchors.verticalCenter: parent.verticalCenter
                testo: Core.tr("ui.togli")
                onPremuto: { if (modelData.active) Core.alternaTunnel(modelData.name); Core.salvaConfig("tunnel." + modelData.name, "") }
            }
        }
    }
    Rectangle { width: tab.width; height: 1; color: Core.c.inactive_line }
    // riga per aggiungerne uno
    Row {
        id: nuovo
        spacing: 8
        property string hostScelto: ""
        property string tipo: "L"
        Smussato {
            width: tab.cNome; height: Core.alto(34); smusso: 6
            riempimento: Core.c.surface
            linea: nomeIn.activeFocus ? Core.c.accent : Core.c.inactive_line
            TextInput {
                id: nomeIn
                anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                verticalAlignment: TextInput.AlignVCenter
                color: Core.c.text; font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                clip: true; selectByMouse: true
                Text { visible: !parent.text; anchors.verticalCenter: parent.verticalCenter; text: "pve-web"; color: Core.c.dim_text; font: parent.font }
            }
        }
        Tendina { width: tab.cHost; latoIcona: 0; valore: nuovo.hostScelto; voci: tab.host; vuoto: Core.tr("ui.tunnel_host"); onScelto: v => nuovo.hostScelto = v }
        Tendina { width: tab.cTipo; latoIcona: 0; valore: nuovo.tipo; voci: tab.tipi; onScelto: v => nuovo.tipo = v }
        Smussato {
            width: tab.cSpec; height: Core.alto(34); smusso: 6
            riempimento: Core.c.surface
            linea: specIn.activeFocus ? Core.c.accent : Core.c.inactive_line
            TextInput {
                id: specIn
                anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
                verticalAlignment: TextInput.AlignVCenter
                color: Core.c.text; font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                clip: true; selectByMouse: true
                Text { visible: !parent.text; anchors.verticalCenter: parent.verticalCenter; text: nuovo.tipo === "D" ? "1080" : "8006:localhost:8006"; color: Core.c.dim_text; font: parent.font }
            }
        }
        Pulsante {
            width: tab.cAzioni; implicitHeight: Core.alto(34); dimensione: 11
            accento: nomeIn.text.trim() !== "" && nuovo.hostScelto !== "" && specIn.text.trim() !== ""
            testo: Core.tr("ui.fonte_aggiungi")
            onPremuto: {
                const n = nomeIn.text.trim(), s = specIn.text.trim().replace(/\s+/g, "")
                if (!n || !nuovo.hostScelto || !s) return
                Core.salvaConfig("tunnel." + n, nuovo.hostScelto + "|" + nuovo.tipo + "|" + s)
                nomeIn.text = ""; specIn.text = ""
            }
        }
    }
}
