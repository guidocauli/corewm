// Core:File — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Avviso breve in basso (errori delle operazioni), che sparisce da solo.
import QtQuick

Smussato {
    id: a
    property string testo: ""
    property bool buono: false
    function mostra(t, b) { testo = t; buono = !!b; visible = true; via.restart(); Core.risincronizza() }
    visible: false
    z: 70
    width: Math.min(640, Math.max(240, t.implicitWidth + 40))
    height: t.implicitHeight + 20
    smusso: 7
    riempimento: Core.alfa(Core.c.surface, 0.97)
    linea: buono ? Core.c.accent : Core.c.critical
    Text {
        id: t
        anchors.centerIn: parent
        width: Math.min(600, implicitWidth)
        wrapMode: Text.Wrap
        text: a.testo
        color: Core.c.text
        font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
    }
    Timer { id: via; interval: 6000; onTriggered: a.visible = false }
    MouseArea { anchors.fill: parent; onClicked: a.visible = false }
}
