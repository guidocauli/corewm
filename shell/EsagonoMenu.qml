// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Il pulsante del menu nella barra: un esagono vuoto con il bordo spesso e il
// prompt al centro. Bordo e prompt sono forme piene (non tratti), così
// prendono il gradiente dei pulsanti (button_gradient) come Hex.
import QtQuick
import QtQuick.Shapes

Shape {
    id: es
    property color bordo: Core.c.critical
    property color segno: Core.c.accent
    // un'icona propria al posto del prompt
    property bool conSegno: true
    property real spessore: 3.5
    // antialiasing senza framebuffer MSAA: leggero anche senza GPU
    preferredRendererType: Shape.CurveRenderer

    // l'esagono con il lato piatto in alto, i pixel più dentro
    function vertici(i) {
        const w = width, h = height, dx = w / 4, dy = h / 2, l = Math.hypot(dx, dy)
        const px = i * l / dy, ax = i * (l - dx) / dy
        return [Qt.point(dx + ax, i), Qt.point(w - dx - ax, i), Qt.point(w - px, dy),
                Qt.point(w - dx - ax, h - i), Qt.point(dx + ax, h - i), Qt.point(px, dy), Qt.point(dx + ax, i)]
    }
    component Gradiente: LinearGradient {
        id: g
        property color pieno
        property real su: 0
        property real giu: es.height
        x1: 0; y1: su; x2: 0; y2: giu
        GradientStop { position: 0; color: Core.piuChiaro(g.pieno, Core.gradientePulsanti) }
        GradientStop { position: 1; color: Core.piuScuro(g.pieno, Core.gradientePulsanti) }
    }
    ShapePath {
        fillRule: ShapePath.OddEvenFill
        fillGradient: Gradiente { pieno: Core.forza(es.bordo) }
        strokeColor: "transparent"; strokeWidth: 0
        PathMultiline { paths: [es.vertici(0), es.vertici(es.spessore)] }
    }
    ShapePath {
        id: prompt
        // un riquadro di 15 × 12 al centro
        readonly property real x0: es.width / 2 - 7.5
        readonly property real y0: es.height / 2 - 6
        function pt(x, y) { return Qt.point(x0 + x, y0 + y) }
        fillGradient: Gradiente { pieno: es.conSegno ? Core.forza(es.segno) : "transparent"; su: prompt.y0; giu: prompt.y0 + 12 }
        strokeColor: "transparent"; strokeWidth: 0
        PathMultiline {
            paths: !es.conSegno ? [] : [
                [prompt.pt(0, 1.7), prompt.pt(1.7, 0), prompt.pt(7.7, 6), prompt.pt(1.7, 12), prompt.pt(0, 10.3), prompt.pt(4.3, 6), prompt.pt(0, 1.7)],
                [prompt.pt(8, 9.6), prompt.pt(15, 9.6), prompt.pt(15, 12), prompt.pt(8, 12), prompt.pt(8, 9.6)]]
        }
    }
}
