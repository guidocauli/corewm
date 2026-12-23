// Core:File — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Una riga delle opzioni: etichetta (ed eventuale aiuto) a sinistra, il
// controllo (interruttore, elenco a tendina, cursore…) a destra.
import QtQuick

Item {
    id: v
    property string etichetta: ""
    property string aiuto: ""
    property int largControllo: 250
    default property alias controllo: posto.data
    implicitHeight: Math.max(testi.implicitHeight, posto.childrenRect.height) + 14

    Rectangle {
        anchors.fill: parent
        color: zona.containsMouse ? Core.alfa(Core.c.accent, 0.04) : "transparent"
    }
    HoverHandler { id: zona }
    Column {
        id: testi
        x: 10; y: 7
        width: v.width - v.largControllo - 34
        spacing: 3
        Text {
            width: parent.width
            wrapMode: Text.Wrap
            text: Core.tr(v.etichetta)
            color: Core.c.text
            font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
        }
        Text {
            visible: v.aiuto !== ""
            width: parent.width
            wrapMode: Text.Wrap
            text: v.aiuto ? Core.tr(v.aiuto) : ""
            color: Core.c.dim_text
            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
        }
    }
    Item {
        id: posto
        anchors { right: parent.right; rightMargin: 10 }
        y: 7
        width: v.largControllo
        height: childrenRect.height
    }
    Rectangle {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: 1
        color: Core.alfa(Core.c.inactive_line, 0.6)
    }
}
