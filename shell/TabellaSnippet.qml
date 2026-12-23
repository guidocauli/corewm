// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Snippet ([snippet] di corewm.toml): nome e comando ricorrente, in tabella.
// Si usano dalla ricerca dell'anello ("!" davanti per vederli tutti).
import QtQuick

Column {
    id: tab
    spacing: 6

    readonly property var voci: {
        const m = Core.config.snippet || {}
        return Object.keys(m).sort().map(k => ({ name: k, command: String(m[k]) }))
    }
    readonly property real cNome: 160
    readonly property real cAzioni: 84
    readonly property real cCmd: Math.max(200, width - cNome - cAzioni - 2 * 8)

    component Campo: Smussato {
        id: campo
        property alias testo: inp.text
        property alias input: inp
        property string suggerimento: ""
        signal invio()
        height: Core.alto(34); smusso: 6
        riempimento: Core.c.surface
        linea: inp.activeFocus ? Core.c.accent : Core.c.inactive_line
        TextInput {
            id: inp
            anchors { fill: parent; leftMargin: 10; rightMargin: 10 }
            verticalAlignment: TextInput.AlignVCenter
            color: Core.c.text; font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            clip: true; selectByMouse: true
            Keys.onReturnPressed: campo.invio()
            Keys.onEnterPressed: campo.invio()
            Text { visible: !parent.text; anchors.verticalCenter: parent.verticalCenter; text: campo.suggerimento; color: Core.c.dim_text; font: parent.font }
        }
    }

    Row {
        spacing: 8
        Repeater {
            model: [[tab.cNome, "ui.fonte_nome"], [tab.cCmd, "ui.snippet_comando"]]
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
        text: Core.tr("ui.snippet_nessuno")
        color: Core.c.dim_text
        font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
    }
    Repeater {
        model: tab.voci
        Row {
            id: riga
            required property var modelData
            spacing: 8
            Text { width: tab.cNome; anchors.verticalCenter: parent.verticalCenter; elide: Text.ElideRight; text: riga.modelData.name; color: Core.c.text; font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text") }
            // il comando si corregge sul posto (Invio salva)
            Campo {
                id: cmdRiga
                width: tab.cCmd
                testo: riga.modelData.command
                onInvio: if (testo.trim()) Core.salvaConfig("snippet." + riga.modelData.name, testo.trim())
            }
            Pulsante {
                width: tab.cAzioni; implicitHeight: Core.alto(34); dimensione: 11
                anchors.verticalCenter: parent.verticalCenter
                testo: Core.tr("ui.togli")
                onPremuto: Core.salvaConfig("snippet." + riga.modelData.name, "")
            }
        }
    }
    Rectangle { width: tab.width; height: 1; color: Core.c.inactive_line }
    Row {
        spacing: 8
        Campo { id: nomeNuovo; width: tab.cNome; suggerimento: "log-nginx"; onInvio: cmdNuovo.input.forceActiveFocus() }
        Campo { id: cmdNuovo; width: tab.cCmd; suggerimento: "journalctl -u nginx -f"; onInvio: aggiungi.premuto() }
        Pulsante {
            id: aggiungi
            width: tab.cAzioni; implicitHeight: Core.alto(34); dimensione: 11
            accento: /^[A-Za-z0-9][A-Za-z0-9_.-]*$/.test(nomeNuovo.testo.trim()) && cmdNuovo.testo.trim() !== ""
            testo: Core.tr("ui.fonte_aggiungi")
            onPremuto: {
                if (!accento) return
                Core.salvaConfig("snippet." + nomeNuovo.testo.trim(), cmdNuovo.testo.trim())
                nomeNuovo.testo = ""; cmdNuovo.testo = ""
            }
        }
    }
}
