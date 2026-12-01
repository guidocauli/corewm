// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Pannello con angoli smussati e linea sottile: la forma delle tessere.
import QtQuick
import QtQuick.Shapes

Item {
    id: pannello
    property color riempimento: Core.c.superficie
    property color linea: Core.c.lineaInattiva
    property real spessore: Core.forme.linea
    property real smusso: Core.forme.smusso
    default property alias contenuto: interno.data

    // Il renderer a curve di Qt non disegna in modo affidabile le forme molto
    // alte: si usa quello normale con multisampling per l'antialiasing.
    Shape {
        anchors.fill: parent
        // antialiasing senza framebuffer MSAA: leggero anche senza GPU
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            id: sp
            fillColor: Core.forza(pannello.riempimento)
            strokeColor: Core.forza(pannello.linea)
            strokeWidth: pannello.spessore
            joinStyle: ShapePath.MiterJoin
            readonly property real w: pannello.width - pannello.spessore
            readonly property real h: pannello.height - pannello.spessore
            readonly property real s: pannello.smusso
            readonly property real o: pannello.spessore / 2
            PathPolyline {
                path: [
                    Qt.point(sp.o + sp.s, sp.o), Qt.point(sp.o + sp.w - sp.s, sp.o),
                    Qt.point(sp.o + sp.w, sp.o + sp.s), Qt.point(sp.o + sp.w, sp.o + sp.h - sp.s),
                    Qt.point(sp.o + sp.w - sp.s, sp.o + sp.h), Qt.point(sp.o + sp.s, sp.o + sp.h),
                    Qt.point(sp.o, sp.o + sp.h - sp.s), Qt.point(sp.o, sp.o + sp.s),
                    Qt.point(sp.o + sp.s, sp.o)
                ]
            }
        }
    }

    Item { id: interno; anchors.fill: parent }
}
