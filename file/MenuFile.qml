// Core:File — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Menu contestuale dentro la finestra. Voci:
//   { testo, tasti, azione, accento, pericolo, disattivo, icona }
//   { separatore: true, titolo }            (riga, con titolo facoltativo)
//   { spunta: true, active: () => bool, resta: true, azione }
// Si usa con mouse e tastiera (frecce, Invio, Esc).
import QtQuick
import Quickshell

Item {
    id: m
    property var finestra
    property var voci: []
    property bool aperto: false
    property int scelta: -1
    property int giro: 0       // ridisegna le spunte dopo un'azione che resta
    signal chiuso()
    visible: aperto
    z: 50

    TextMetrics { id: metro; font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text") }
    TextMetrics { id: metroTasti; font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text") }
    // titoli delle sezioni: maiuscolo, spaziatura 2 px per lettera
    TextMetrics { id: metroTitolo; font.family: Core.car(9, "titles"); font.pixelSize: Core.px(9, "titles"); font.hintingPreference: Core.nitido(9, "titles"); font.letterSpacing: Core.passo(9, "titles") }
    property real larghezza: 220
    property real altezza: 40
    function apri(v, x, y) {
        // niente separatori in testa, in coda o doppi (quelli con titolo restano)
        v = v.filter((e, i) => !e.separatore || e.title || (i > 0 && i < v.length - 1 && !v[i - 1].separatore))
        while (v.length && v[v.length - 1].separatore && !v[v.length - 1].title) v = v.slice(0, -1)
        let w = 160, h = 12
        for (const e of v) {
            if (e.separatore) {
                h += e.title ? 24 : 9
                if (e.title) {
                    metroTitolo.text = e.title.toUpperCase()
                    w = Math.max(w, metroTitolo.advanceWidth + 2 * e.title.length + 24)
                }
                continue
            }
            h += 28
            metro.text = e.text || ""
            metroTasti.text = e.tasti || ""
            w = Math.max(w, metro.advanceWidth + metroTasti.advanceWidth + (e.icon ? 24 : 0) + (e.spunta ? 20 : 0) + 64)
        }
        larghezza = Math.min(460, w, m.width - 8)
        altezza = h
        voci = v
        scelta = -1
        aperto = true
        Core.risincronizza()
        // dentro la finestra
        const hv = Math.min(altezza, m.height - 8)
        scatola.x = Math.max(4, Math.min(x, m.width - larghezza - 4))
        scatola.y = y + hv > m.height - 4 ? Math.max(4, Math.min(y - hv, m.height - hv - 4)) : y
        tasti.forceActiveFocus()
    }
    function chiudi() { if (!aperto) return; aperto = false; chiuso() }
    function esegui(i) {
        const v = voci[i]
        if (!v || v.separatore || v.disattivo) return
        if (v.resta) { if (v.azione) v.azione(); giro++; return }
        chiudi()
        if (v.azione) v.azione()
    }
    function passo(d) {
        let i = scelta
        for (let n = 0; n < voci.length; n++) {
            i = (i + d + voci.length) % voci.length
            if (!voci[i].separatore && !voci[i].disattivo) { scelta = i; return }
        }
    }

    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.AllButtons
        onPressed: m.chiudi()
        onWheel: w => w.accepted = true
    }
    Item {
        id: tasti
        focus: true
        Keys.onPressed: e => {
            if (e.key === Qt.Key_Escape) m.chiudi()
            else if (e.key === Qt.Key_Down) m.passo(1)
            else if (e.key === Qt.Key_Up) m.passo(-1)
            else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter || e.key === Qt.Key_Space) m.esegui(m.scelta)
            e.accepted = true
        }
    }
    Smussato {
        id: scatola
        width: m.larghezza
        height: Math.min(m.altezza, m.height - 8)
        smusso: 8
        riempimento: Core.alfa(Core.c.surface, 0.98)
        linea: Core.alfa(Core.c.accent, 0.7)
        Flickable {
            BarraScorrimento {}
            anchors { fill: parent; margins: 6 }
            contentHeight: m.altezza - 12
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: colonna
                width: scatola.width - 12
                Repeater {
                    model: m.voci
                    Item {
                        id: riga
                        required property var modelData
                        required property int index
                        width: colonna.width
                        height: modelData.separatore ? (modelData.title ? 24 : 9) : 28
                        Rectangle {
                            visible: !!riga.modelData.separatore
                            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; bottomMargin: 4; leftMargin: 6; rightMargin: 6 }
                            height: 1
                            color: Core.c.inactive_line
                        }
                        Text {
                            visible: !!riga.modelData.title
                            x: 8; y: 2
                            text: (riga.modelData.title || "").toUpperCase()
                            color: Core.c.dim_text
                            font.family: Core.car(9, "titles"); font.pixelSize: Core.px(9, "titles"); font.hintingPreference: Core.nitido(9, "titles"); font.letterSpacing: Core.passo(9, "titles", "", 2)
                        }
                        Rectangle {
                            visible: !riga.modelData.separatore
                            anchors.fill: parent
                            color: (m.scelta === riga.index || area.containsMouse) && !riga.modelData.disattivo
                                   ? Core.alfa(riga.modelData.pericolo ? Core.c.critical : Core.c.accent, 0.2) : "transparent"
                        }
                        Row {
                            visible: !riga.modelData.separatore
                            x: 8; spacing: 8
                            anchors.verticalCenter: parent.verticalCenter
                            Text {
                                visible: !!riga.modelData.spunta
                                text: (m.giro >= 0 && riga.modelData.active && riga.modelData.active()) ? "■" : "□"
                                color: Core.c.accent
                                font.pixelSize: Core.px(12, "titles")
                            }
                            Icona {
                                visible: !!riga.modelData.icon
                                lato: 16
                                source: riga.modelData.icon ? (riga.modelData.icon.indexOf("/") === 0 ? "file://" + riga.modelData.icon : Quickshell.iconPath(riga.modelData.icon, true)) : ""
                            }
                            Text {
                                text: riga.modelData.text || ""
                                color: riga.modelData.disattivo ? Core.c.inactive_line
                                     : riga.modelData.pericolo ? Core.c.critical
                                     : riga.modelData.accent ? Core.c.accent : Core.c.text
                                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                                font.bold: !!riga.modelData.accent
                            }
                        }
                        Text {
                            visible: !riga.modelData.separatore && !!riga.modelData.tasti
                            anchors { right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                            text: riga.modelData.tasti || ""
                            color: Core.c.dim_text
                            font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
                        }
                        MouseArea {
                            id: area
                            anchors.fill: parent
                            enabled: !riga.modelData.separatore
                            hoverEnabled: true
                            onEntered: m.scelta = riga.index
                            onClicked: m.esegui(riga.index)
                        }
                    }
                }
            }
        }
    }
}
