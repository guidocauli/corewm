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
    // contorno sottile come i pulsanti delle barre del titolo delle finestre
    property bool contorno: false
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
            strokeColor: pulsante.contorno ? Core.forza(pulsante.colore) : "transparent"
            strokeWidth: 1
            joinStyle: ShapePath.MiterJoin
            PathPolyline {
                // angoli smussati: in alto a destra e in basso a sinistra; col
                // contorno la linea sta a mezzo pixel dentro, nitida
                readonly property real o: pulsante.contorno ? 0.5 : 0
                readonly property real r: pulsante.width - o
                readonly property real b: pulsante.height - o
                path: [Qt.point(o, o), Qt.point(r - pulsante.taglio, o),
                       Qt.point(r, o + pulsante.taglio), Qt.point(r, b),
                       Qt.point(o + pulsante.taglio, b), Qt.point(o, b - pulsante.taglio),
                       Qt.point(o, o)]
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
