// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Pulsante rettangolare con gli angoli in basso a sinistra e in alto a
// destra smussati; "accento" lo rende pieno.
import QtQuick
import QtQuick.Shapes

Item {
    id: pulsante
    property alias testo: t.text
    property bool accento: false
    property color colore: Core.c.accento
    // dimensione del taglio sugli angoli smussati
    readonly property real taglio: Math.max(3, Math.min(9, height / 3))
    // dimensione del testo; i pulsanti piccoli (icone) la riducono
    property int dimensione: 15
    signal premuto()
    implicitHeight: 34
    implicitWidth: misura.advanceWidth + 2 * misura.text.length + 44

    TextMetrics { id: misura; font.family: t.font.family; font.pixelSize: 15; font.weight: Font.Bold; text: t.text }
    activeFocusOnTab: true

    Shape {
        anchors.fill: parent
        // antialiasing senza framebuffer MSAA: leggero anche senza GPU
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            fillColor: Core.forza(pulsante.accento ? pulsante.colore
                     : (area.containsMouse || pulsante.activeFocus ? Core.alfa(pulsante.colore, 0.25) : Core.c.pannello))
            strokeColor: "transparent"
            PathPolyline {
                // angoli smussati: in alto a destra e in basso a sinistra
                path: [Qt.point(0, 0), Qt.point(pulsante.width - pulsante.taglio, 0),
                       Qt.point(pulsante.width, pulsante.taglio), Qt.point(pulsante.width, pulsante.height),
                       Qt.point(pulsante.taglio, pulsante.height), Qt.point(0, pulsante.height - pulsante.taglio),
                       Qt.point(0, 0)]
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
        font.pixelSize: pulsante.dimensione
        font.weight: Font.Bold
        font.letterSpacing: pulsante.dimensione >= 14 ? 2 : 0
    }
    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        cursorShape: Qt.PointingHandCursor
        onClicked: mouse => { mouse.accepted = true; pulsante.premuto() }
    }
    Keys.onReturnPressed: pulsante.premuto()
    Keys.onSpacePressed: pulsante.premuto()
}
