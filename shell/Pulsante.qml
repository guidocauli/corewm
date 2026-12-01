// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Pulsante a parallelogramma con testo; "accento" lo rende pieno.
import QtQuick
import QtQuick.Shapes

Item {
    id: pulsante
    property alias testo: t.text
    property bool accento: false
    property color colore: Core.c.accento
    signal premuto()
    implicitHeight: 34
    implicitWidth: misura.advanceWidth + 2 * misura.text.length + 44

    TextMetrics { id: misura; font.family: t.font.family; font.pixelSize: 15; font.weight: Font.Bold; text: t.text }
    activeFocusOnTab: true

    Shape {
        anchors.fill: parent
        layer.enabled: true
        layer.samples: 4
        ShapePath {
            fillColor: Core.forza(pulsante.accento ? pulsante.colore
                     : (area.containsMouse || pulsante.activeFocus ? Core.alfa(pulsante.colore, 0.25) : Core.c.pannello))
            strokeColor: "transparent"
            PathPolyline {
                path: [Qt.point(10, 0), Qt.point(pulsante.width, 0),
                       Qt.point(pulsante.width - 10, pulsante.height), Qt.point(0, pulsante.height),
                       Qt.point(10, 0)]
            }
        }
    }
    Text {
        id: t
        anchors.centerIn: parent
        width: Math.max(0, pulsante.width - 24)
        horizontalAlignment: Text.AlignHCenter
        fontSizeMode: Text.HorizontalFit
        minimumPixelSize: 10
        color: pulsante.accento ? Core.c.fondo : pulsante.colore
        font.family: Core.fontTitoli
        font.pixelSize: 15
        font.weight: Font.Bold
        font.letterSpacing: 2
    }
    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: pulsante.premuto()
    }
    Keys.onReturnPressed: pulsante.premuto()
    Keys.onSpacePressed: pulsante.premuto()
}
