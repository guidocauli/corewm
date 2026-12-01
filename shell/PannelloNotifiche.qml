// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Notifiche ricevute dal servizio freedesktop di Core:WM.
import QtQuick
import Quickshell.Services.Notifications

Item {
    ListView {
        id: elenco
        anchors.fill: parent
        spacing: 8
        clip: true
        model: Core.notifiche
        delegate: Smussato {
            id: voce
            required property var modelData
            readonly property bool critica: modelData.urgency === NotificationUrgency.Critical
            width: elenco.width
            height: corpo.implicitHeight + 20
            smusso: 7
            riempimento: Core.c.superficie
            linea: critica ? Core.c.critico : Core.c.lineaInattiva

            Column {
                id: corpo
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 10; rightMargin: 34 }
                spacing: 4
                Text {
                    text: (voce.modelData.appName || "").toUpperCase()
                    color: voce.critica ? Core.c.critico : Core.c.accento
                    font.family: Core.fontTitoli; font.pixelSize: 12; font.weight: Font.Bold; font.letterSpacing: 2
                }
                Text {
                    width: parent.width; wrapMode: Text.WordWrap
                    text: voce.modelData.summary
                    color: Core.c.testo
                    font.family: Core.fontTitoli; font.pixelSize: 16; font.weight: Font.Bold
                }
                Text {
                    width: parent.width; wrapMode: Text.WordWrap
                    visible: text !== ""
                    text: voce.modelData.body
                    textFormat: Text.PlainText
                    color: Core.c.testoTenue
                    font.family: Core.fontMono; font.pixelSize: 12
                }
            }
            Pulsante {
                anchors { right: parent.right; top: parent.top; margins: 8 }
                implicitWidth: 28; implicitHeight: 18
                testo: "×"
                onPremuto: voce.modelData.dismiss()
            }
        }
    }
    Text {
        visible: elenco.count === 0
        anchors.centerIn: parent
        text: Core.tr("ui.notifiche_vuoto")
        color: Core.c.testoTenue
        font.family: Core.fontMono; font.pixelSize: 12
    }
}
