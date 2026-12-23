// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Scelta dei monitor del tasto Fn dello schermo: estesa, duplicata, solo
// esterno, solo interno. Ogni pressione del tasto passa alla seguente e la
// scelta si applica un secondo e mezzo dopo l'ultima; un clic la applica
// subito. Al centro dello schermo dell'interfaccia.
import QtQuick
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: osd
    readonly property var s: Core.schermiScelta
    visible: s !== null
    implicitWidth: riga.implicitWidth + 32
    implicitHeight: 150
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.None
    WlrLayershell.namespace: "corewm-osd-schermi"

    readonly property var icone: ({ extend: "display-extend", duplicate: "display-duplicate", internal: "display-internal", external: "display-external" })

    Smussato {
        anchors.fill: parent
        riempimento: Core.alfa(Core.c.background, 0.95)
        linea: Core.c.accent
        Row {
            id: riga
            anchors.centerIn: parent
            spacing: 10
            Repeater {
                model: osd.s ? osd.s.modi : []
                Item {
                    id: voce
                    required property string modelData
                    required property int index
                    readonly property bool scelta: osd.s && osd.s.indice === index
                    readonly property bool attuale: osd.s && osd.s.attuale === modelData
                    width: 118; height: 118
                    Rectangle {
                        anchors.fill: parent
                        color: voce.scelta ? Core.alfa(Core.c.accent, 0.18) : zona.containsMouse ? Core.alfa(Core.c.panel, 0.9) : "transparent"
                        border.color: voce.scelta ? Core.c.accent : "transparent"
                        border.width: 1
                    }
                    Icona {
                        anchors.horizontalCenter: parent.horizontalCenter
                        y: 14
                        lato: 52
                        source: Core.icona(osd.icone[voce.modelData] || "")
                        opacity: voce.scelta || zona.containsMouse ? 1 : 0.6
                    }
                    Text {
                        anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 74 }
                        width: parent.width - 8
                        horizontalAlignment: Text.AlignHCenter
                        text: Core.tr("ui.schermi_modo_" + voce.modelData)
                        color: voce.scelta ? Core.c.text : Core.c.dim_text
                        font.family: Core.car(12, "notifications", "titles"); font.pixelSize: Core.px(12, "notifications", "titles"); font.hintingPreference: Core.nitido(12, "notifications", "titles"); font.letterSpacing: Core.passo(12, "notifications", "titles")
                    }
                    Text {
                        visible: voce.attuale
                        anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 94 }
                        text: Core.tr("ui.schermi_modo_attuale")
                        color: Core.c.dim_text
                        font.family: Core.car(10, "notifications", "text"); font.pixelSize: Core.px(10, "notifications", "text"); font.hintingPreference: Core.nitido(10, "notifications", "text"); font.letterSpacing: Core.passo(10, "notifications", "text")
                    }
                    MouseArea {
                        id: zona
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Core.scegliSchermi(voce.index)
                    }
                }
            }
        }
    }
}
