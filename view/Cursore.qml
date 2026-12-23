// Core:view — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Un cursore orizzontale: da, a, valore; mosso(v) mentre si trascina,
// doppio clic torna a «zero» (se c'è).
import QtQuick

Item {
    id: c
    property real da: 0
    property real a: 1
    property real valore: 0
    property real zero: NaN
    signal mosso(real v)
    height: Core.alto(22)
    readonly property real fr: (valore - da) / (a - da)
    Rectangle { anchors.verticalCenter: parent.verticalCenter; width: parent.width; height: 4; radius: 2; color: Core.c.inactive_line }
    Rectangle {
        anchors.verticalCenter: parent.verticalCenter
        x: isNaN(c.zero) ? 0 : Math.min(c.fr, (c.zero - c.da) / (c.a - c.da)) * c.width
        width: isNaN(c.zero) ? c.fr * c.width : Math.abs(c.fr - (c.zero - c.da) / (c.a - c.da)) * c.width
        height: 4; radius: 2; color: Core.c.accent
    }
    Rectangle {
        x: c.fr * (c.width - width); anchors.verticalCenter: parent.verticalCenter
        width: 14; height: 14; radius: 7
        color: area.pressed ? Core.c.accent : Core.c.text
    }
    MouseArea {
        id: area
        anchors.fill: parent
        function imposta(x) { c.mosso(c.da + Math.max(0, Math.min(1, x / c.width)) * (c.a - c.da)) }
        onPressed: m => imposta(m.x)
        onPositionChanged: m => { if (pressed) imposta(m.x) }
        onDoubleClicked: if (!isNaN(c.zero)) c.mosso(c.zero)
    }
}
