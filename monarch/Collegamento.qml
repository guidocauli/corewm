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
    font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
    font.underline: area.containsMouse
    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: l.premuto()
    }
}
