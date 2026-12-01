// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Esagono con lato piatto in alto, grande quanto l'elemento.
import QtQuick
import QtQuick.Shapes

Shape {
    id: hex
    property color riempimento: "transparent"
    property color tratto: "transparent"
    property real spessore: 0
    // antialiasing senza framebuffer MSAA: leggero anche senza GPU
    preferredRendererType: Shape.CurveRenderer

    ShapePath {
        fillColor: Core.forza(hex.riempimento)
        strokeColor: Core.forza(hex.tratto)
        strokeWidth: hex.spessore
        joinStyle: ShapePath.MiterJoin
        PathPolyline {
            path: [
                Qt.point(hex.width * 0.25, 0), Qt.point(hex.width * 0.75, 0),
                Qt.point(hex.width, hex.height / 2), Qt.point(hex.width * 0.75, hex.height),
                Qt.point(hex.width * 0.25, hex.height), Qt.point(0, hex.height / 2),
                Qt.point(hex.width * 0.25, 0)
            ]
        }
    }
}
