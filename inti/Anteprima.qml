// Inti — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Anteprima di un tema: barra, finestra attiva e inattiva con la fessura
// del tema, pulsanti, notifica critica e i colori di stato. Disegnata solo
// con i valori di t (non con il tema attivo): si ridisegna quando t cambia,
// senza animazioni.
import QtQuick

Rectangle {
    id: ap
    property var t: null
    // compatta: le schede dell'elenco (senza testi lunghi)
    property bool compatta: false
    readonly property var k: t ? t.colors : Core.c
    readonly property var f: t ? t.shapes : Core.forme
    readonly property string fTitoli: t && t.fonts ? t.fonts.titles : Core.fontTitoli
    readonly property string fMono: t && t.fonts ? t.fonts.mono : Core.fontMono
    readonly property real scala: compatta ? 0.5 : 1
    readonly property real fessura: Math.max(2, f.gap * scala)
    readonly property real smusso: f.bevel * scala
    readonly property real linea: Math.max(1, f.line)
    readonly property real opacita: 1 - (f.transparency || 0)
    function alfa(c, a) { const q = Qt.color(c); return Qt.rgba(q.r, q.g, q.b, a) }

    color: k.background
    clip: true

    // barra in alto
    Rectangle {
        id: barra
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: ap.compatta ? 14 : 30
        color: ap.k.panel
        Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: ap.k.inactive_line }
        Row {
            anchors { left: parent.left; leftMargin: ap.compatta ? 6 : 12; verticalCenter: parent.verticalCenter }
            spacing: ap.compatta ? 3 : 6
            Repeater {
                model: 4
                Rectangle {
                    required property int index
                    width: ap.compatta ? 7 : 14; height: width
                    color: index === 0 ? ap.k.accent : "transparent"
                    border.color: index === 0 ? ap.k.accent : ap.k.inactive_line
                    border.width: 1
                }
            }
        }
        Text {
            visible: !ap.compatta
            anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
            text: "12:34"
            color: ap.k.text
            font.family: ap.fMono; font.pixelSize: 13
        }
    }

    // finestra attiva
    Smussato {
        id: attiva
        clip: true
        x: ap.fessura; y: barra.height + ap.fessura
        width: (ap.width - 3 * ap.fessura) * 0.62
        height: ap.height - barra.height - 2 * ap.fessura
        riempimento: ap.alfa(ap.k.surface, ap.opacita)
        linea: ap.k.accent
        spessore: ap.linea
        smusso: ap.smusso
        Text {
            id: titoloAttiva
            x: Math.max(ap.smusso, 8 * ap.scala) + 4; y: 6 * ap.scala + 2
            text: ap.compatta ? "" : Core.tr("ui.in_pv_attiva")
            color: ap.k.accent
            font.family: ap.fTitoli; font.pixelSize: 14; font.weight: Font.Bold; font.letterSpacing: 2
        }
        Rectangle {
            x: ap.linea; y: ap.compatta ? 10 : 30
            width: parent.width - 2 * ap.linea; height: 1
            color: ap.k.inactive_line
        }
        Column {
            visible: !ap.compatta
            x: 14; y: 42
            width: parent.width - 28
            spacing: 6
            Text { text: Core.tr("ui.in_pv_testo"); color: ap.k.text; font.family: ap.fMono; font.pixelSize: 13 }
            Text { text: Core.tr("ui.in_pv_secondario"); color: ap.k.dim_text; font.family: ap.fMono; font.pixelSize: 12 }
            Row {
                spacing: 8
                topPadding: 4
                Rectangle {
                    width: 96; height: Core.alto(28); color: ap.k.accent
                    Text { anchors.centerIn: parent; text: Core.tr("ui.in_pv_pulsante"); color: ap.k.background; font.family: ap.fTitoli; font.pixelSize: 12; font.weight: Font.Bold }
                }
                Rectangle {
                    width: 96; height: Core.alto(28); color: "transparent"; border.color: ap.k.accent; border.width: ap.linea
                    Text { anchors.centerIn: parent; text: Core.tr("ui.in_pv_pulsante"); color: ap.k.accent; font.family: ap.fTitoli; font.pixelSize: 12 }
                }
            }
            // selezione e voce di menu evidenziata
            Rectangle {
                width: parent.width; height: Core.alto(24)
                color: ap.alfa(ap.k.accent, 0.2)
                Text { x: 8; anchors.verticalCenter: parent.verticalCenter; text: Core.tr("ui.in_pv_voce"); color: ap.k.text; font.family: ap.fMono; font.pixelSize: 12 }
            }
            Flow {
                width: parent.width
                spacing: 6
                topPadding: 4
                Repeater {
                    model: [["test", "ui.in_c_test"], ["production", "ui.in_c_production"], ["maintenance", "ui.in_c_maintenance"]]
                    Rectangle {
                        required property var modelData
                        width: chip.implicitWidth + 16; height: Core.alto(22)
                        color: "transparent"
                        border.color: ap.k[modelData[0]]; border.width: 1
                        Text { id: chip; anchors.centerIn: parent; text: Core.tr(parent.modelData[1]); color: ap.k[parent.modelData[0]]; font.family: ap.fMono; font.pixelSize: 11 }
                    }
                }
            }
        }
        // nella scheda compatta: righe di testo finto
        Column {
            visible: ap.compatta
            x: 6; y: 15
            spacing: 4
            Rectangle { width: attiva.width * 0.6; height: 3; color: ap.k.text }
            Rectangle { width: attiva.width * 0.45; height: 3; color: ap.k.dim_text }
            Rectangle { width: attiva.width * 0.3; height: 6; color: ap.k.accent }
        }
    }

    // finestra inattiva
    Smussato {
        id: inattiva
        x: attiva.x + attiva.width + ap.fessura; y: attiva.y
        width: ap.width - x - ap.fessura
        height: (attiva.height - ap.fessura) * 0.55
        riempimento: ap.alfa(ap.k.surface, ap.opacita)
        linea: ap.k.inactive_line
        spessore: ap.linea
        smusso: ap.smusso
        Text {
            visible: !ap.compatta
            x: Math.max(ap.smusso, 8) + 4; y: 8
            width: parent.width - x - 8
            elide: Text.ElideRight
            text: Core.tr("ui.in_pv_inattiva")
            color: ap.k.dim_text
            font.family: ap.fTitoli; font.pixelSize: 13; font.letterSpacing: 2
        }
    }

    // notifica critica
    Smussato {
        x: inattiva.x; y: inattiva.y + inattiva.height + ap.fessura
        width: inattiva.width
        height: attiva.y + attiva.height - y
        riempimento: ap.k.panel
        linea: ap.k.critical
        spessore: ap.linea
        smusso: ap.smusso
        Column {
            visible: !ap.compatta
            x: Math.max(ap.smusso, 8) + 4; y: 8
            width: parent.width - x - 8
            spacing: 4
            Text { width: parent.width; elide: Text.ElideRight; text: Core.tr("ui.in_pv_notifica"); color: ap.k.critical; font.family: ap.fTitoli; font.pixelSize: 13; font.weight: Font.Bold }
            Text { width: parent.width; wrapMode: Text.WordWrap; maximumLineCount: 3; elide: Text.ElideRight; text: Core.tr("ui.in_pv_notifica_testo"); color: ap.k.text; font.family: ap.fMono; font.pixelSize: 11 }
        }
    }
}
