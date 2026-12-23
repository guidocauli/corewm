// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Una voce dei menu contestuali: riga sul fondo del menu, accesa al
// passaggio del mouse (fondo tinto e barretta a sinistra), testo a sinistra.
import QtQuick

Item {
    id: v
    property string testo: ""
    property color colore: Core.c.accent
    property bool pericolo: false
    // spazio a sinistra del testo (per un segno disegnato dal menu, es. il pallino)
    property int rientro: 0
    signal premuto()
    implicitHeight: Core.alto(28, "menu")
    opacity: enabled ? 1 : 0.45

    Rectangle {
        anchors.fill: parent
        color: !v.enabled ? "transparent"
             : zona.pressed ? Core.alfa(v.colore, 0.32)
             : zona.containsMouse ? Core.alfa(v.colore, 0.16) : "transparent"
        Rectangle {
            visible: zona.containsMouse && v.enabled
            width: 2; height: parent.height
            color: v.colore
        }
    }
    Text {
        anchors { left: parent.left; leftMargin: 12 + v.rientro; right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
        elide: Text.ElideRight
        text: v.testo
        color: v.pericolo ? Core.c.critical : (zona.containsMouse && v.enabled ? v.colore : Core.c.text)
        font.family: Core.car(13, "menu", "titles"); font.pixelSize: Core.px(13, "menu", "titles"); font.hintingPreference: Core.nitido(13, "menu", "titles"); font.letterSpacing: Core.passo(13, "menu", "titles")
    }
    MouseArea {
        id: zona
        anchors.fill: parent
        hoverEnabled: true
        enabled: v.enabled
        cursorShape: Qt.PointingHandCursor
        onClicked: v.premuto()
    }
}
