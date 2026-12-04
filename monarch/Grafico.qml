// Monarch — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Grafico a linee della storia di uno o due valori (es. ricevuti e inviati),
// con il riempimento sotto la prima linea e la griglia.
import QtQuick

Item {
    id: g
    property var valori: []
    property var valori2: []
    property real massimo: 0           // 0 = dal più grande dei valori
    property int punti: Core.punti
    property color colore: Core.c.accent
    property color colore2: Core.c.critical
    readonly property real tetto: {
        if (massimo > 0) return massimo
        let m = 1
        for (const v of valori) m = Math.max(m, v)
        for (const v of valori2) m = Math.max(m, v)
        return m * 1.15
    }
    onValoriChanged: tela.requestPaint()
    onValori2Changed: tela.requestPaint()
    onWidthChanged: tela.requestPaint()
    onHeightChanged: tela.requestPaint()

    Rectangle { anchors.fill: parent; color: Core.alfa(Core.c.surface, 0.6); border.width: 1; border.color: Core.c.inactive_line }
    Canvas {
        id: tela
        anchors.fill: parent
        anchors.margins: 1
        onPaint: {
            const x = getContext("2d")
            x.reset()
            const w = width, h = height
            x.strokeStyle = Core.alfa(Core.c.inactive_line, 0.6)
            x.lineWidth = 1
            for (let i = 1; i < 4; i++) {
                x.beginPath(); x.moveTo(0, Math.round(h * i / 4) + 0.5); x.lineTo(w, Math.round(h * i / 4) + 0.5); x.stroke()
            }
            const linea = (l, col, riempi) => {
                if (!l || l.length < 2) return
                const passo = w / (g.punti - 1)
                const x0 = w - (l.length - 1) * passo
                x.beginPath()
                for (let i = 0; i < l.length; i++) {
                    const px = x0 + i * passo, py = h - h * Math.min(1, l[i] / g.tetto)
                    if (i === 0) x.moveTo(px, py); else x.lineTo(px, py)
                }
                x.strokeStyle = col
                x.lineWidth = 1.5
                x.stroke()
                if (riempi) {
                    x.lineTo(w, h); x.lineTo(x0, h); x.closePath()
                    x.fillStyle = Core.alfa(col, 0.15)
                    x.fill()
                }
            }
            linea(g.valori, g.colore, true)
            linea(g.valori2, g.colore2, false)
        }
    }
}
