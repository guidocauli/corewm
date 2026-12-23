// Monarch — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Barra orizzontale d'uso (0-100) con l'etichetta e il valore.
import QtQuick

Item {
    id: b
    property real valore: 0
    property string etichetta: ""
    property string testo: ""
    property color colore: Core.coloreUso(valore)
    implicitHeight: Core.alto(34)
    Testo {
        id: et
        anchors { left: parent.left; top: parent.top }
        width: Math.max(0, b.width - val.implicitWidth - 12)
        elide: Text.ElideRight
        text: b.etichetta
        color: Core.c.dim_text
        font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles", "", 1)
    }
    Testo {
        id: val
        anchors { right: parent.right; top: parent.top }
        text: b.testo
        color: Core.c.text
        font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
    }
    Rectangle {
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: 8
        color: Core.alfa(Core.c.inactive_line, 0.6)
        Rectangle {
            width: parent.width * Math.max(0, Math.min(100, b.valore)) / 100
            height: parent.height
            color: b.colore
            // niente animazione: il valore cambia ogni secondo e ogni
            // animazione costerebbe una ventina di ridisegni al secondo
        }
    }
}
