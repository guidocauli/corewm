// Core:Cal — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Interruttore acceso/spento con etichetta: un clic (o Spazio) chiede il
// cambio con cambiato(); lo stato lo decide chi lo usa (acceso resta legato
// al suo valore anche dopo i clic).
import QtQuick

Item {
    id: i
    property bool acceso: false
    property string testo: ""
    property bool attivo: true
    signal cambiato(bool valore)
    implicitWidth: riga.implicitWidth
    implicitHeight: Core.alto(24)
    opacity: attivo ? 1 : 0.45
    activeFocusOnTab: true
    Keys.onSpacePressed: alterna()
    function alterna() { if (attivo) cambiato(!acceso) }

    Row {
        id: riga
        anchors.verticalCenter: parent.verticalCenter
        spacing: 8
        Item {
            width: 44; height: Core.alto(22)
            Rectangle {
                anchors.fill: parent
                radius: height / 2
                color: i.acceso ? Core.alfa(Core.c.accent, 0.25) : Core.c.background
                border.width: 1
                border.color: i.acceso || i.activeFocus ? Core.c.accent : Core.c.inactive_line
            }
            Rectangle {
                width: parent.height - 8; height: width
                radius: width / 2
                anchors.verticalCenter: parent.verticalCenter
                x: i.acceso ? parent.width - width - 4 : 4
                color: i.acceso ? Core.c.accent : Core.c.dim_text
                Behavior on x { NumberAnimation { duration: Core.anim } }
            }
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            text: i.testo
            color: Core.c.text
            font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
        }
    }
    MouseArea {
        anchors.fill: parent
        cursorShape: i.attivo ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: i.alterna()
    }
}
