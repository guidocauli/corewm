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
        id: forma
        readonly property color pieno: Core.forza(hex.riempimento)
        // gradiente chiaro-scuro come i pulsanti (gradiente_pulsanti)
        fillGradient: LinearGradient {
            x1: 0; y1: 0; x2: 0; y2: hex.height
            GradientStop { position: 0; color: Core.piuChiaro(forma.pieno, Core.gradientePulsanti) }
            GradientStop { position: 1; color: Core.piuScuro(forma.pieno, Core.gradientePulsanti) }
        }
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
