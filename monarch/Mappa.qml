// Monarch — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Mappa di uno scenario: i monitor attivi in scala e, nello spazio scelto,
// le finestre dei passi. In tessera stanno in fila nell'ordine dei passi
// (trascinate a destra o a sinistra cambiano ordine); fluttuanti si spostano
// e si ridimensionano dall'angolo; trascinate su un altro monitor ci vanno.
import QtQuick

Item {
    id: m
    property var pagina
    readonly property var uscite: Core.uscite.length ? Core.uscite : [{ name: "", position: [0, 0], logical: [1920, 1080] }]
    readonly property string principale: uscite[0].name
    // scala: tutti i monitor dentro la mappa
    readonly property var box: {
        let x0 = 1e9, y0 = 1e9, x1 = -1e9, y1 = -1e9
        for (const o of uscite) {
            x0 = Math.min(x0, o.position[0]); y0 = Math.min(y0, o.position[1])
            x1 = Math.max(x1, o.position[0] + o.logical[0]); y1 = Math.max(y1, o.position[1] + o.logical[1])
        }
        return { x: x0, y: y0, w: Math.max(1, x1 - x0), h: Math.max(1, y1 - y0) }
    }
    readonly property real scala: Math.min((width - 20) / box.w, (height - 20) / box.h)
    function rettangolo(o) {
        return { x: 10 + (o.position[0] - box.x) * scala, y: 10 + (o.position[1] - box.y) * scala, w: o.logical[0] * scala, h: o.logical[1] * scala, nome: o.name }
    }
    readonly property var rettangoli: uscite.map(o => rettangolo(o))
    function rettDi(nome) { return rettangoli.find(r => r.nome === nome) || rettangoli[0] }
    function monitorIn(px, py) {
        for (const r of rettangoli) if (px >= r.x && px <= r.x + r.w && py >= r.y && py <= r.y + r.h) return r.nome
        return ""
    }
    // larghezza delle colonne di serie (column_width delle Impostazioni)
    readonly property real larghezzaSerie: ({ full: 1, half: 0.5, third: 1 / 3, two_thirds: 2 / 3, quarter: 0.25 })[Core.config.column_width] || 1

    // le finestre dello spazio scelto, con il loro rettangolo nella mappa
    readonly property var finestre: {
        const b = pagina.bozza
        if (!b) return []
        const out = []
        const file = {}
        b.steps.forEach((s, i) => {
            const t = pagina.tipo(s)
            if (t === "pause") return
            const w = parseInt(s.workspace)
            if (w > 0 && w !== pagina.spazio) return
            const q = pagina.scomponi(s.placement)
            const mon = q.monitor && rettangoli.some(r => r.nome === q.monitor) ? q.monitor : principale
            const r = rettDi(mon)
            // un host per gruppo diventa più finestre: se ne mostra una sola
            const v = { indice: i, passo: s, q: q, monitor: mon, attuale: !(w > 0), titolo: pagina.titolo(s) }
            if (q.modo === "floating") {
                const fw = q.larghezza || 0.5, fh = q.altezza || 0.5
                v.x = r.x + r.w * (q.x >= 0 ? q.x : (1 - fw) / 2); v.y = r.y + r.h * (q.y >= 0 ? q.y : (1 - fh) / 2)
                v.w = r.w * fw; v.h = r.h * fh
            } else if (q.modo === "maximized") {
                v.x = r.x + 2; v.y = r.y + 2; v.w = r.w - 4; v.h = r.h - 4
            } else {
                (file[mon] = file[mon] || []).push(v)
            }
            out.push(v)
        })
        // tessere in fila; se non ci stanno si stringono (ION le farebbe scorrere)
        for (const mon in file) {
            const r = rettDi(mon), l = file[mon]
            const tot = l.reduce((a, v) => a + (v.q.larghezza || larghezzaSerie), 0)
            const k = tot > 1 ? 1 / tot : 1
            let x = r.x
            for (const v of l) {
                const w = r.w * (v.q.larghezza || larghezzaSerie) * k
                v.x = x + 2; v.y = r.y + 2; v.w = w - 4; v.h = r.h - 4
                x += w
            }
        }
        return out
    }

    Rectangle { anchors.fill: parent; color: Core.alfa(Core.c.surface, 0.5); border.width: 1; border.color: Core.c.inactive_line }
    Repeater {
        model: m.rettangoli
        Rectangle {
            required property var modelData
            x: modelData.x; y: modelData.y; width: modelData.w; height: modelData.h
            color: Core.alfa(Core.c.background, 0.8)
            border.width: 1
            border.color: Core.alfa(Core.c.accent, 0.5)
            Text {
                anchors { right: parent.right; bottom: parent.bottom; margins: 4 }
                text: parent.modelData.nome
                color: Core.c.dim_text
                font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
            }
        }
    }
    Text {
        anchors.centerIn: parent
        visible: m.finestre.length === 0 && !!m.pagina.bozza
        text: Core.tr("ui.mo_sc_mappa_vuota", m.pagina.spazio)
        color: Core.c.dim_text
        font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
    }
    Repeater {
        model: m.finestre
        Rectangle {
            id: fin
            required property var modelData
            readonly property bool scelta: m.pagina.passo === modelData.indice
            readonly property bool fluttuante: modelData.q.modo === "floating"
            x: modelData.x; y: modelData.y; width: Math.max(16, modelData.w); height: Math.max(12, modelData.h)
            z: fluttuante ? 3 : modelData.q.modo === "maximized" ? 1 : 2
            color: Core.alfa(scelta ? Core.c.accent : Core.c.panel, scelta ? 0.35 : 0.85)
            border.width: scelta ? 2 : 1
            border.color: scelta ? Core.c.accent : Core.alfa(Core.c.accent, 0.4)
            opacity: modelData.attuale ? 0.7 : 1
            Text {
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 4 }
                elide: Text.ElideRight
                text: (fin.modelData.indice + 1) + " " + fin.modelData.titolo
                color: Core.c.text
                font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
            }
            Text {
                anchors { left: parent.left; bottom: parent.bottom; margins: 4 }
                text: Core.tr("ui.mo_sc_modo_" + fin.modelData.q.modo) + (fin.modelData.attuale ? " · " + Core.tr("ui.mo_sc_sp_attuale") : "")
                color: Core.c.dim_text
                font.family: Core.car(9, "text"); font.pixelSize: Core.px(9, "text"); font.hintingPreference: Core.nitido(9, "text"); font.letterSpacing: Core.passo(9, "text")
            }
            MouseArea {
                id: area
                anchors.fill: parent
                drag.target: fin
                drag.threshold: 4
                cursorShape: drag.active ? Qt.ClosedHandCursor : Qt.OpenHandCursor
                onPressed: m.pagina.passo = fin.modelData.indice
                onReleased: {
                    if (!drag.active && Math.abs(fin.x - fin.modelData.x) < 2 && Math.abs(fin.y - fin.modelData.y) < 2) return
                    const cx = fin.x + fin.width / 2, cy = fin.y + fin.height / 2
                    const mon = m.monitorIn(cx, cy) || fin.modelData.monitor
                    const r = m.rettDi(mon)
                    const i = fin.modelData.indice
                    const campi = { monitor: mon === m.principale && !fin.modelData.q.monitor ? "" : mon }
                    if (fin.fluttuante) {
                        campi.x = Math.max(0, Math.min(1, (fin.x - r.x) / r.w))
                        campi.y = Math.max(0, Math.min(1, (fin.y - r.y) / r.h))
                        m.pagina.cambiaPosto(i, campi)
                        return
                    }
                    if (mon !== fin.modelData.monitor) { m.pagina.cambiaPosto(i, campi); return }
                    // tessera: nuovo posto nella fila secondo dove la si lascia
                    const fila = m.finestre.filter(v => v.monitor === mon && v.q.modo === "tile" && v.indice !== i)
                    const dopo = fila.find(v => v.x + v.w / 2 > cx)
                    const passi = m.pagina.bozza.steps.slice()
                    const [s] = passi.splice(i, 1)
                    let dove = dopo ? dopo.indice : (fila.length ? fila[fila.length - 1].indice + 1 : i)
                    if (dove > i) dove--
                    passi.splice(dove, 0, s)
                    // prima la scelta: cambiando i passi questo riquadro si ricrea
                    const pg = m.pagina
                    pg.passo = dove
                    pg.cambia("steps", passi)
                }
            }
            // angolo per ridimensionare le fluttuanti
            Rectangle {
                visible: fin.fluttuante
                anchors { right: parent.right; bottom: parent.bottom }
                width: 12; height: 12
                color: Core.c.accent
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.SizeFDiagCursor
                    property point inizio
                    property size misura
                    onPressed: ev => { inizio = mapToItem(m, ev.x, ev.y); misura = Qt.size(fin.width, fin.height); m.pagina.passo = fin.modelData.indice }
                    onPositionChanged: ev => {
                        const p = mapToItem(m, ev.x, ev.y)
                        fin.width = Math.max(24, misura.width + p.x - inizio.x)
                        fin.height = Math.max(18, misura.height + p.y - inizio.y)
                    }
                    onReleased: {
                        const r = m.rettDi(fin.modelData.monitor)
                        m.pagina.cambiaPosto(fin.modelData.indice, {
                            larghezza: Math.max(0.06, Math.min(1, fin.width / r.w)), altezza: Math.max(0.06, Math.min(1, fin.height / r.h)),
                            x: Math.max(0, (fin.x - r.x) / r.w), y: Math.max(0, (fin.y - r.y) / r.h) })
                    }
                }
            }
        }
    }
}
