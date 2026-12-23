// Monarch — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Collegamento a un'altra sezione o a un dettaglio: testo d'accento,
// sottolineato al passaggio del mouse.
import QtQuick

Text {
    id: l
    property string testo: ""
    signal premuto()
    text: testo + " ›"
    color: Core.c.accent
    font.family: Core.fontMono; font.pixelSize: Core.px(11, "text")
    font.underline: area.containsMouse
    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: l.premuto()
    }
}
