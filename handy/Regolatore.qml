// Core:handy — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Cursore numerico dell'editor: etichetta, traccia e valore. Il valore
// cambia trascinando, con un clic sulla traccia, con la rotella o con le
// frecce quando ha il fuoco; cambiato(v) a ogni passo.
import QtQuick

Item {
    id: r
    property string etichetta: ""
    property real valore: 0
    property real minimo: 0
    property real massimo: 100
    property real passo: 1
    property int decimali: 0
    property real fattore: 1
    property string unita: ""
    signal cambiato(real v)
    implicitHeight: Core.alto(46)
    activeFocusOnTab: true

    function imposta(v) {
        v = Math.round(v / passo) * passo
        v = Math.max(minimo, Math.min(massimo, v))
        v = Number(v.toFixed(Math.max(decimali, 2)))
        if (v !== valore) cambiato(v)
    }
    Keys.onLeftPressed: imposta(valore - passo)
    Keys.onRightPressed: imposta(valore + passo)

    Text {
        id: nome
        text: r.etichetta
        color: r.activeFocus ? Core.c.accent : Core.c.dim_text
        font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 1)
    }
    Text {
        anchors { right: parent.right; baseline: nome.baseline }
        text: (r.valore * r.fattore).toFixed(r.decimali) + r.unita
        color: Core.c.text
        font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
    }
    Item {
        id: traccia
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom }
        height: Core.alto(22)
        readonly property real frazione: r.massimo > r.minimo ? (r.valore - r.minimo) / (r.massimo - r.minimo) : 0
        Rectangle {
            anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter }
            height: 4
            color: Core.c.inactive_line
        }
        Rectangle {
            anchors { left: parent.left; verticalCenter: parent.verticalCenter }
            width: traccia.frazione * (traccia.width - maniglia.width) + maniglia.width / 2
            height: 4
            color: Core.c.accent
        }
        Rectangle {
            id: maniglia
            width: 12; height: Core.alto(18)
            anchors.verticalCenter: parent.verticalCenter
            x: traccia.frazione * (traccia.width - width)
            color: area.pressed || r.activeFocus ? Core.c.accent : Core.c.text
        }
        MouseArea {
            id: area
            anchors.fill: parent
            cursorShape: Qt.PointingHandCursor
            function da(x) { return r.minimo + Math.max(0, Math.min(1, (x - maniglia.width / 2) / (traccia.width - maniglia.width))) * (r.massimo - r.minimo) }
            onPressed: (m) => { r.forceActiveFocus(); r.imposta(da(m.x)) }
            onPositionChanged: (m) => { if (pressed) r.imposta(da(m.x)) }
            onWheel: (w) => r.imposta(r.valore + (w.angleDelta.y > 0 ? r.passo : -r.passo))
        }
    }
}
