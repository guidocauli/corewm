// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Etichetta a trapezio (lato destro obliquo), come le testate delle tessere.
import QtQuick
import QtQuick.Shapes

Item {
    id: etichetta
    property alias testo: t.text
    property color fondo: Core.c.accent
    property color colore: Core.c.background
    property int dimensione: 15
    // angolo in alto a sinistra tagliato, per stare a filo dello smusso di un pannello
    property real taglio: 0
    implicitHeight: Core.alto(26)
    implicitWidth: misura.advanceWidth + t.font.letterSpacing * t.text.length + 48

    TextMetrics { id: misura; font: t.font; text: t.text }

    Shape {
        anchors.fill: parent
        // antialiasing senza framebuffer MSAA: leggero anche senza GPU
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            // leggero gradiente dello stesso colore, come le barre delle finestre
            fillGradient: LinearGradient {
                x1: 0; y1: 0; x2: 0; y2: etichetta.height
                GradientStop { position: 0; color: Core.piuChiaro(Core.forza(etichetta.fondo)) }
                GradientStop { position: 1; color: Core.piuScuro(Core.forza(etichetta.fondo)) }
            }
            strokeColor: "transparent"
            PathPolyline {
                path: [Qt.point(etichetta.taglio, 0), Qt.point(etichetta.width, 0),
                       Qt.point(etichetta.width - 16, etichetta.height), Qt.point(0, etichetta.height),
                       Qt.point(0, etichetta.taglio), Qt.point(etichetta.taglio, 0)]
            }
        }
    }
    Text {
        id: t
        anchors.verticalCenter: parent.verticalCenter
        x: 16
        width: Math.max(0, etichetta.width - 34)
        elide: Text.ElideRight
        color: etichetta.colore
        font.family: Core.car(etichetta.dimensione, "titles")
        font.pixelSize: Core.px(etichetta.dimensione, "titles")
        font.hintingPreference: Core.nitido(etichetta.dimensione, "titles")
        font.letterSpacing: Core.passo(etichetta.dimensione, "titles", "", 2)
        font.weight: Font.Bold
    }
}
