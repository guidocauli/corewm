// Core:handy — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Casella di controllo con etichetta: un clic (o Spazio) la cambia.
import QtQuick

Item {
    id: k
    property bool scelta: false
    property string testo: ""
    property bool attivo: true
    signal cambiata(bool valore)
    implicitWidth: riga.implicitWidth
    implicitHeight: Core.alto(24)
    opacity: attivo ? 1 : 0.45
    activeFocusOnTab: true
    Keys.onSpacePressed: alterna()
    function alterna() { if (attivo) { scelta = !scelta; cambiata(scelta) } }
    Row {
        id: riga
        anchors.verticalCenter: parent.verticalCenter
        spacing: 8
        Rectangle {
            width: 18; height: 18
            anchors.verticalCenter: parent.verticalCenter
            color: k.scelta ? Core.alfa(Core.c.accent, 0.25) : Core.c.background
            border.width: 1
            border.color: k.scelta || k.activeFocus ? Core.c.accent : Core.c.inactive_line
            Text {
                anchors.centerIn: parent
                visible: k.scelta
                text: "✓"
                color: Core.c.accent
                font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text"); font.bold: true
            }
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            visible: k.testo !== ""
            text: k.testo
            color: Core.c.text
            font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
        }
    }
    MouseArea {
        anchors.fill: parent
        cursorShape: k.attivo ? Qt.PointingHandCursor : Qt.ArrowCursor
        onClicked: k.alterna()
    }
}
