// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Le schede di una sezione delle Impostazioni, in fila sopra la pagina; se
// non ci stanno vanno a capo. Con il fuoco: ← → passano dall'una all'altra.
import QtQuick

Flow {
    id: barra
    property var voci: []              // [{ id, key }]
    property string scelta: ""
    signal scelto(string id)
    spacing: 4
    activeFocusOnTab: visible
    function passa(d) {
        const i = voci.findIndex(v => v.id === scelta)
        if (voci.length > 1) scelto(voci[(i + d + voci.length) % voci.length].id)
    }
    Keys.onLeftPressed: passa(-1)
    Keys.onRightPressed: passa(1)
    Repeater {
        model: barra.voci
        Item {
            id: voce
            required property var modelData
            readonly property bool attiva: barra.scelta === modelData.id
            width: testo.implicitWidth + 24; height: Core.alto(32)
            Rectangle {
                anchors.fill: parent
                color: voce.attiva ? Core.alfa(Core.c.accent, 0.14) : area.containsMouse ? Core.alfa(Core.c.accent, 0.07) : "transparent"
                border.width: barra.activeFocus && voce.attiva ? 1 : 0
                border.color: Core.c.accent
            }
            Rectangle {
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
                height: voce.attiva ? 2 : 1
                color: voce.attiva ? Core.c.accent : Core.c.inactive_line
            }
            Text {
                id: testo
                anchors.centerIn: parent
                text: Core.tr(voce.modelData.key)
                color: voce.attiva ? Core.c.accent : area.containsMouse ? Core.c.text : Core.c.dim_text
                font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
            }
            MouseArea {
                id: area
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: barra.scelto(voce.modelData.id)
            }
        }
    }
}
