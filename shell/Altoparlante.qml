// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Altoparlante disegnato, per quando il tema non ha le icone del volume:
// cono, onde secondo il livello (0-3) e una croce se è muto. Con
// microfono: true disegna un microfono.
import QtQuick
import QtQuick.Shapes

Item {
    id: a
    property real lato: 16
    property int livello: 2          // 0 nessuna onda … 3 tre onde
    property bool muto: false
    property bool microfono: false
    property color colore: Core.c.accent
    implicitWidth: lato; implicitHeight: lato
    readonly property real u: lato / 16

    Shape {
        anchors.fill: parent
        visible: !a.microfono
        preferredRendererType: Shape.CurveRenderer
        // cono
        ShapePath {
            strokeWidth: 0; strokeColor: "transparent"
            fillColor: a.colore
            startX: 1 * a.u; startY: 6 * a.u
            PathLine { x: 4 * a.u; y: 6 * a.u }
            PathLine { x: 8 * a.u; y: 2.5 * a.u }
            PathLine { x: 8 * a.u; y: 13.5 * a.u }
            PathLine { x: 4 * a.u; y: 10 * a.u }
            PathLine { x: 1 * a.u; y: 10 * a.u }
            PathLine { x: 1 * a.u; y: 6 * a.u }
        }
        // onde
        ShapePath {
            strokeWidth: Math.max(1, 1.4 * a.u); strokeColor: a.muto || a.livello < 1 ? "transparent" : a.colore
            fillColor: "transparent"; capStyle: ShapePath.RoundCap
            PathAngleArc { centerX: 8 * a.u; centerY: 8 * a.u; radiusX: 2.6 * a.u; radiusY: 2.6 * a.u; startAngle: -45; sweepAngle: 90 }
        }
        ShapePath {
            strokeWidth: Math.max(1, 1.4 * a.u); strokeColor: a.muto || a.livello < 2 ? "transparent" : a.colore
            fillColor: "transparent"; capStyle: ShapePath.RoundCap
            PathAngleArc { centerX: 8 * a.u; centerY: 8 * a.u; radiusX: 4.8 * a.u; radiusY: 4.8 * a.u; startAngle: -50; sweepAngle: 100 }
        }
        ShapePath {
            strokeWidth: Math.max(1, 1.4 * a.u); strokeColor: a.muto || a.livello < 3 ? "transparent" : a.colore
            fillColor: "transparent"; capStyle: ShapePath.RoundCap
            PathAngleArc { centerX: 8 * a.u; centerY: 8 * a.u; radiusX: 7 * a.u; radiusY: 7 * a.u; startAngle: -50; sweepAngle: 100 }
        }
    }
    Shape {
        anchors.fill: parent
        visible: a.microfono
        preferredRendererType: Shape.CurveRenderer
        // capsula
        ShapePath {
            strokeWidth: 0; strokeColor: "transparent"
            fillColor: a.colore
            startX: 5.5 * a.u; startY: 4 * a.u
            PathArc { x: 10.5 * a.u; y: 4 * a.u; radiusX: 2.5 * a.u; radiusY: 2.5 * a.u }
            PathLine { x: 10.5 * a.u; y: 8 * a.u }
            PathArc { x: 5.5 * a.u; y: 8 * a.u; radiusX: 2.5 * a.u; radiusY: 2.5 * a.u }
            PathLine { x: 5.5 * a.u; y: 4 * a.u }
        }
        // supporto
        ShapePath {
            strokeWidth: Math.max(1, 1.3 * a.u); strokeColor: a.colore
            fillColor: "transparent"; capStyle: ShapePath.RoundCap
            startX: 3.5 * a.u; startY: 7.5 * a.u
            PathArc { x: 12.5 * a.u; y: 7.5 * a.u; radiusX: 4.5 * a.u; radiusY: 4.5 * a.u; direction: PathArc.Counterclockwise }
            PathMove { x: 8 * a.u; y: 12 * a.u }
            PathLine { x: 8 * a.u; y: 14.5 * a.u }
        }
    }
    // croce del muto
    Shape {
        anchors.fill: parent
        visible: a.muto
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeWidth: Math.max(1, 1.6 * a.u); strokeColor: Core.c.critical
            fillColor: "transparent"; capStyle: ShapePath.RoundCap
            startX: a.microfono ? 2.5 * a.u : 10 * a.u; startY: a.microfono ? 2.5 * a.u : 5.5 * a.u
            PathLine { x: a.microfono ? 13.5 * a.u : 15 * a.u; y: a.microfono ? 13.5 * a.u : 10.5 * a.u }
            PathMove { x: a.microfono ? 13.5 * a.u : 15 * a.u; y: a.microfono ? 2.5 * a.u : 5.5 * a.u }
            PathLine { x: a.microfono ? 2.5 * a.u : 10 * a.u; y: a.microfono ? 13.5 * a.u : 10.5 * a.u }
        }
    }
}
