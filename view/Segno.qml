// Core:view — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Un segno sopra un'immagine (o, mentre lo si traccia, sopra una pagina
// PDF), in pixel del genitore:
//   s = { t: freccia|linea|rett|ellisse|penna|evid|testo|oscura|pixel,
//         x1 y1 x2 y2 (forme), p: [[x, y]…] (penna, evidenziatore),
//         c: colore, w: spessore, testo, corpo }
// «pixel» sgrana la parte dell'immagine sotto (ShaderEffectSource della
// base a bassa risoluzione, senza smussatura): niente shader da compilare.
import QtQuick
import QtQuick.Shapes

Item {
    id: sg
    property var s: ({})
    property var sotto: null           // l'immagine sotto (per «pixel»)
    property bool scelto: false
    property real sc: 1                // scala della vista (per il contorno)
    anchors.fill: parent

    readonly property real x0: Math.min(s.x1, s.x2)
    readonly property real y0: Math.min(s.y1, s.y2)
    readonly property real lw: Math.abs(s.x2 - s.x1)
    readonly property real la: Math.abs(s.y2 - s.y1)
    readonly property bool forma: ["freccia", "linea", "rett", "ellisse"].indexOf(s.t) >= 0
    readonly property bool tratto: s.t === "penna" || s.t === "evid"

    // il contorno quando è scelto
    function riquadro() {
        if (tratto && s.p && s.p.length) {
            let a = 1e9, b = 1e9, c = -1e9, d = -1e9
            for (const q of s.p) { a = Math.min(a, q[0]); b = Math.min(b, q[1]); c = Math.max(c, q[0]); d = Math.max(d, q[1]) }
            return Qt.rect(a, b, c - a, d - b)
        }
        if (s.t === "testo") return Qt.rect(s.x1, s.y1, testo.implicitWidth, testo.implicitHeight)
        return Qt.rect(x0, y0, lw, la)
    }

    Shape {
        anchors.fill: parent
        visible: sg.forma || sg.tratto
        preferredRendererType: Shape.CurveRenderer
        opacity: sg.s.t === "evid" ? 0.4 : 1
        ShapePath {
            strokeColor: sg.s.c || "red"
            strokeWidth: sg.s.t === "evid" ? (sg.s.w || 4) * 4 : (sg.s.w || 4)
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathPolyline {
                path: {
                    const s = sg.s
                    if (sg.tratto) return (s.p || []).map(q => Qt.point(q[0], q[1]))
                    if (s.t === "rett") return [Qt.point(sg.x0, sg.y0), Qt.point(sg.x0 + sg.lw, sg.y0), Qt.point(sg.x0 + sg.lw, sg.y0 + sg.la), Qt.point(sg.x0, sg.y0 + sg.la), Qt.point(sg.x0, sg.y0)]
                    if (s.t === "ellisse") {
                        const out = [], cx = sg.x0 + sg.lw / 2, cy = sg.y0 + sg.la / 2
                        for (let i = 0; i <= 72; i++) { const a = i / 72 * 2 * Math.PI; out.push(Qt.point(cx + Math.cos(a) * sg.lw / 2, cy + Math.sin(a) * sg.la / 2)) }
                        return out
                    }
                    if (s.t === "linea" || s.t === "freccia") return [Qt.point(s.x1, s.y1), Qt.point(s.x2, s.y2)]
                    return []
                }
            }
        }
        // la punta della freccia
        ShapePath {
            strokeColor: sg.s.t === "freccia" ? (sg.s.c || "red") : "transparent"
            strokeWidth: sg.s.w || 4
            fillColor: "transparent"
            capStyle: ShapePath.RoundCap
            joinStyle: ShapePath.RoundJoin
            PathPolyline {
                path: {
                    const s = sg.s
                    if (s.t !== "freccia") return []
                    const a = Math.atan2(s.y2 - s.y1, s.x2 - s.x1), l = Math.max(10, (s.w || 4) * 4)
                    return [Qt.point(s.x2 - l * Math.cos(a - 0.45), s.y2 - l * Math.sin(a - 0.45)), Qt.point(s.x2, s.y2),
                            Qt.point(s.x2 - l * Math.cos(a + 0.45), s.y2 - l * Math.sin(a + 0.45))]
                }
            }
        }
    }
    Text {
        id: testo
        visible: sg.s.t === "testo"
        x: sg.s.x1 || 0; y: sg.s.y1 || 0
        text: sg.s.testo || ""
        color: sg.s.c || "red"
        font.pixelSize: sg.s.corpo || 24
        font.family: "Sans"
        font.weight: Font.DemiBold
        style: Text.Outline; styleColor: Qt.rgba(0, 0, 0, 0.35)
    }
    Rectangle {
        visible: sg.s.t === "oscura"
        x: sg.x0; y: sg.y0; width: sg.lw; height: sg.la
        color: "black"
    }
    Item {
        visible: sg.s.t === "pixel"
        x: sg.x0; y: sg.y0; width: sg.lw; height: sg.la
        clip: true
        ShaderEffectSource {
            anchors.fill: parent
            sourceItem: sg.s.t === "pixel" ? sg.sotto : null
            sourceRect: Qt.rect(sg.x0, sg.y0, Math.max(1, sg.lw), Math.max(1, sg.la))
            // blocchi grandi circa 1/40 del lato maggiore dell'immagine
            readonly property real blocco: Math.max(6, sg.sotto ? Math.max(sg.sotto.width, sg.sotto.height) / 90 : 12)
            textureSize: Qt.size(Math.max(1, Math.round(sg.lw / blocco)), Math.max(1, Math.round(sg.la / blocco)))
            smooth: false
            hideSource: false
        }
    }
    // contorno di selezione
    Rectangle {
        visible: sg.scelto
        readonly property rect r: sg.scelto ? sg.riquadro() : Qt.rect(0, 0, 0, 0)
        readonly property real m: 6 / sg.sc
        x: r.x - m; y: r.y - m; width: r.width + 2 * m; height: r.height + 2 * m
        color: "transparent"
        border.color: "#19f0ff"; border.width: 2 / sg.sc
    }
}
