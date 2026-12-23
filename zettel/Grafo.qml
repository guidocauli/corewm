// Core:Zettel — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Il grafo dei collegamenti. Le posizioni arrivano già calcolate da
// corewm-zk: qui si disegna soltanto, e solo quando serve (dati nuovi,
// puntatore su un altro nodo, fine di uno spostamento o di uno zoom).
// Trascinando si sposta l'immagine già disegnata (nessun ridisegno a ogni
// movimento); la rotella ingrandisce attorno al puntatore con un'animazione
// breve dell'immagine (solo trasformazioni, niente ridisegni) e il disegno
// vero arriva quando la rotella si ferma: l'immagine torna al suo posto solo
// dopo che il disegno nuovo è pronto, così non salta. Clic su un nodo:
// apre la nota; doppio clic sullo sfondo: rimette tutto in vista.
//   centro: "" = tutto il vault; un ID = le note attorno (profondità)
import QtQuick

Item {
    id: g
    property string centro: ""
    property int profondita: 1
    property bool orfane: false
    property string tag: ""
    property bool compatto: false              // grafo locale nel pannello
    property var dati: ({ nodes: [], edges: [] })
    property real scala: 1
    property real scalaTutto: 1                // la scala con tutto in vista
    property real ox: 0                        // traslazione (pixel)
    property real oy: 0
    property int sopra: -1                     // nodo sotto il puntatore
    property var vicini: ({})                  // indice → [indici]
    property var perGrado: []                  // indici dal più collegato
    signal apri(string id)
    clip: true

    // quando i dati vanno riletti: indice cambiato, centro diverso, visibile
    property bool _daRileggere: true
    function rileggi() {
        if (!visible || (compatto && !centro)) { _daRileggere = true; if (compatto && !centro) dati = ({ nodes: [], edges: [] }); return }
        _daRileggere = false
        const c = centro, p = profondita, o = orfane, t = tag
        Core.chiedi("graph", { center: c, depth: p, orphans: o, tag: t }, (ok, d) => {
            if (!ok || !d || c !== centro || p !== profondita || o !== orfane || t !== tag) return
            const primo = dati.nodes.length === 0
            dati = d
            const v = {}
            for (let i = 0; i < d.nodes.length; i++) v[i] = []
            for (const e of d.edges) { v[e[0]].push(e[1]); v[e[1]].push(e[0]) }
            vicini = v
            perGrado = d.nodes.map((x, i) => i).sort((a, b) => d.nodes[b].degree - d.nodes[a].degree)
            sopra = -1
            if (primo || compatto) adatta()
            else tela.requestPaint()
        })
    }
    Timer { id: tRileggi; interval: 300; onTriggered: g.rileggi() }
    Connections { target: Core; function onCambiato() { g._daRileggere = true; tRileggi.restart() } }
    onVisibleChanged: if (visible && _daRileggere) rileggi()
    onCentroChanged: { _daRileggere = true; tRileggi.restart() }
    onProfonditaChanged: rileggi()
    onOrfaneChanged: rileggi()
    onTagChanged: rileggi()
    Component.onCompleted: rileggi()
    onWidthChanged: tAdatta.restart()
    onHeightChanged: tAdatta.restart()
    Timer { id: tAdatta; interval: 120; onTriggered: if (g.compatto) g.adatta(); else tela.requestPaint() }

    // tutto in vista
    function adatta() {
        const n = dati.nodes
        if (n.length === 0) { tela.requestPaint(); return }
        let x0 = 1e9, x1 = -1e9, y0 = 1e9, y1 = -1e9
        for (const p of n) { x0 = Math.min(x0, p.x); x1 = Math.max(x1, p.x); y0 = Math.min(y0, p.y); y1 = Math.max(y1, p.y) }
        const m = compatto ? 24 : 60
        const s = Math.min((width - 2 * m) / Math.max(1, x1 - x0), (height - 2 * m) / Math.max(1, y1 - y0))
        scala = Math.max(0.05, Math.min(compatto ? 1.4 : 2, s))
        scalaTutto = scala
        ox = width / 2 - (x0 + x1) / 2 * scala
        oy = height / 2 - (y0 + y1) / 2 * scala
        azzeraVista()
    }
    // scala e traslazione dell'ultimo disegno: la vista mostra quel disegno
    // come apparirebbe con scala e traslazione di adesso (nessun accumulo)
    property real sD: 1
    property real oxD: 0
    property real oyD: 0
    property var _inDisegno: [1, 0, 0]
    function aggiornaVista(animata) {
        const ts = scala / sD
        vista.metti(ox - oxD * ts, oy - oyD * ts, ts, animata)
    }
    // il disegno vero; la vista torna all'identità quando è pronto
    function azzeraVista() {
        tZoom.stop()
        tela.requestPaint()
    }
    function raggio(n) { return (compatto ? 3 : 3.5) + Math.min(9, Math.sqrt(n.degree) * 1.6) }
    // il nodo sotto un punto della vista
    function nodoA(px, py) {
        const n = dati.nodes
        let migliore = -1, d2 = 1e18
        for (let i = 0; i < n.length; i++) {
            const dx = n[i].x * scala + ox - px, dy = n[i].y * scala + oy - py
            const d = dx * dx + dy * dy
            const r = Math.max(7, raggio(n[i]) * Math.max(0.6, Math.min(1.6, scala)) + 3)
            if (d < r * r && d < d2) { d2 = d; migliore = i }
        }
        return migliore
    }

    // l'immagine disegnata, che si sposta e si ingrandisce senza ridisegni
    Item {
        id: vista
        width: g.width; height: g.height
        transformOrigin: Item.TopLeft
        property bool anima: false
        // x, y e scala con la stessa curva: il punto sotto il puntatore resta fermo
        Behavior on x { enabled: vista.anima; NumberAnimation { duration: 110; easing.type: Easing.OutQuad } }
        Behavior on y { enabled: vista.anima; NumberAnimation { duration: 110; easing.type: Easing.OutQuad } }
        Behavior on scale { enabled: vista.anima; NumberAnimation { duration: 110; easing.type: Easing.OutQuad } }
        function metti(nx, ny, ns, animata) {
            anima = animata
            x = nx; y = ny; scale = ns
        }
    Canvas {
        id: tela
        anchors.fill: parent
        renderTarget: Canvas.Image
        renderStrategy: Canvas.Cooperative
        onPainted: {
            g.sD = g._inDisegno[0]; g.oxD = g._inDisegno[1]; g.oyD = g._inDisegno[2]
            g.aggiornaVista(false)
        }
        onPaint: {
            g._inDisegno = [g.scala, g.ox, g.oy]
            const ctx = getContext("2d")
            ctx.reset()
            ctx.clearRect(0, 0, width, height)
            const n = g.dati.nodes, e = g.dati.edges
            if (!n.length) return
            const s = g.scala, ox = g.ox, oy = g.oy
            const evid = g.sopra >= 0 ? g.sopra : -1
            const vic = evid >= 0 ? g.vicini[evid] || [] : []
            const inVic = {}
            for (const v of vic) inVic[v] = true
            const corrente = Core.corrente
            // archi
            ctx.lineWidth = 1
            ctx.strokeStyle = Core.alfa(Core.c.dim_text, evid >= 0 ? 0.15 : 0.35)
            ctx.beginPath()
            for (const a of e) {
                if (evid >= 0 && (a[0] === evid || a[1] === evid)) continue
                const p = n[a[0]], q = n[a[1]]
                ctx.moveTo(p.x * s + ox, p.y * s + oy)
                ctx.lineTo(q.x * s + ox, q.y * s + oy)
            }
            ctx.stroke()
            if (evid >= 0) {
                ctx.strokeStyle = Core.alfa(Core.c.accent, 0.9)
                ctx.lineWidth = 1.5
                ctx.beginPath()
                for (const v of vic) {
                    ctx.moveTo(n[evid].x * s + ox, n[evid].y * s + oy)
                    ctx.lineTo(n[v].x * s + ox, n[v].y * s + oy)
                }
                ctx.stroke()
            }
            // nodi
            const k = Math.max(0.6, Math.min(1.6, s))
            for (let i = 0; i < n.length; i++) {
                const p = n[i]
                const x = p.x * s + ox, y = p.y * s + oy
                if (x < -20 || y < -20 || x > width + 20 || y > height + 20) continue
                const r = g.raggio(p) * k
                const spento = evid >= 0 && i !== evid && !inVic[i]
                ctx.globalAlpha = spento ? 0.3 : 1
                ctx.fillStyle = p.tag ? Core.coloreTag(p.tag) : Core.c.text
                ctx.beginPath()
                ctx.arc(x, y, r, 0, 2 * Math.PI)
                ctx.fill()
                if (p.id === corrente || p.center) {
                    ctx.strokeStyle = Core.c.accent
                    ctx.lineWidth = 2
                    ctx.beginPath()
                    ctx.arc(x, y, r + 4, 0, 2 * Math.PI)
                    ctx.stroke()
                }
            }
            ctx.globalAlpha = 1
            // nomi: prima quelli che contano (puntato, vicini, nota aperta),
            // poi per numero di collegamenti; uno solo per zona, così non si
            // sovrappongono (una griglia di celle occupate)
            ctx.font = Core.px(g.compatto ? 11 : 12, "titles") + "px '" + Core.fontTitoli + "'"
            ctx.textAlign = "center"
            ctx.textBaseline = "top"
            const occupate = {}
            const cw = 40, ch = 16
            const libera = (x0, y0, x1, y1) => {
                for (let cx = Math.floor(x0 / cw); cx <= Math.floor(x1 / cw); cx++)
                    for (let cy = Math.floor(y0 / ch); cy <= Math.floor(y1 / ch); cy++)
                        if (occupate[cx + "," + cy]) return false
                return true
            }
            const occupa = (x0, y0, x1, y1) => {
                for (let cx = Math.floor(x0 / cw); cx <= Math.floor(x1 / cw); cx++)
                    for (let cy = Math.floor(y0 / ch); cy <= Math.floor(y1 / ch); cy++)
                        occupate[cx + "," + cy] = true
            }
            const prima = []
            if (evid >= 0) prima.push(evid)
            for (let i = 0; i < n.length; i++) if (n[i].id === corrente || n[i].center) prima.push(i)
            for (const v of vic) prima.push(v)
            const visti = {}
            let messi = 0
            const massimo = g.compatto ? 60 : Math.max(20, Math.round(width * height / 7000))
            const ordine = prima.map(i => [i, true]).concat(g.perGrado.map(i => [i, false]))
            for (const [i, obbligato] of ordine) {
                if (visti[i]) continue
                visti[i] = true
                if (!obbligato && (messi >= massimo || evid >= 0 && !inVic[i])) continue
                const p = n[i]
                if (!p) continue
                const x = p.x * s + ox, y = p.y * s + oy + g.raggio(p) * k + 3
                if (x < -100 || y < -20 || x > width + 100 || y > height + 20) continue
                let t = p.title
                if (t.length > 32) t = t.slice(0, 31) + "…"
                const w = ctx.measureText(t).width
                const r0 = [x - w / 2 - 3, y - 1, x + w / 2 + 3, y + 14]
                if (!obbligato && !libera(r0[0], r0[1], r0[2], r0[3])) continue
                occupa(r0[0], r0[1], r0[2], r0[3])
                messi++
                ctx.fillStyle = Core.alfa(Core.c.background, 0.75)
                ctx.fillRect(r0[0], r0[1], w + 6, 15)
                ctx.fillStyle = i === evid ? Core.c.accent : Core.c.text
                ctx.fillText(t, x, y)
            }
        }
    }
    }
    Connections { target: Core; function onCorrenteChanged() { if (g.visible) tela.requestPaint() } }

    MouseArea {
        id: ma
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton
        cursorShape: g.sopra >= 0 ? Qt.PointingHandCursor : (pressed ? Qt.ClosedHandCursor : Qt.ArrowCursor)
        property real px: 0
        property real py: 0
        property real ox0: 0
        property real oy0: 0
        property bool mosso: false
        onPressed: m => {
            // uno zoom ancora da ridisegnare: prima si chiude quello
            if (tZoom.running) g.azzeraVista()
            px = m.x; py = m.y; ox0 = g.ox; oy0 = g.oy; mosso = false
        }
        onPositionChanged: m => {
            if (pressed) {
                if (!mosso && Math.abs(m.x - px) + Math.abs(m.y - py) < 4) return
                mosso = true
                // si sposta l'immagine; il ridisegno alla fine
                g.ox = ox0 + m.x - px
                g.oy = oy0 + m.y - py
                g.aggiornaVista(false)
                return
            }
            const i = g.nodoA(m.x, m.y)
            if (i !== g.sopra) { g.sopra = i; tela.requestPaint() }
        }
        onReleased: m => {
            if (mosso) g.azzeraVista()
        }
        onClicked: m => {
            if (mosso) return
            const i = g.nodoA(m.x, m.y)
            if (i >= 0) g.apri(g.dati.nodes[i].id)
        }
        onDoubleClicked: m => { if (g.nodoA(m.x, m.y) < 0) g.adatta() }
        onExited: if (g.sopra >= 0) { g.sopra = -1; tela.requestPaint() }
        onWheel: w => {
            if (pressed) return
            // un passo della rotella (120) = ×1.24; i touchpad a piccoli passi
            const d = w.angleDelta.y || w.pixelDelta.y * 2
            if (!d) return
            const f = Math.pow(1.0018, Math.max(-360, Math.min(360, d)))
            // non più piccolo di un quarto della vista con tutto il grafo
            const ns = Math.max(Math.min(g.scala, Math.max(0.03, g.scalaTutto / 4)), Math.min(6, g.scala * f))
            const k = ns / g.scala
            if (Math.abs(k - 1) < 1e-4) return
            // ingrandimento attorno al puntatore: le coordinate del disegno
            // subito, l'immagine con un'animazione breve
            g.ox = w.x - (w.x - g.ox) * k
            g.oy = w.y - (w.y - g.oy) * k
            g.scala = ns
            g.aggiornaVista(true)
            // l'immagine non si ingrandisce troppo (sgranata) né rimpicciolisce
            // troppo (bordi vuoti): oltre, un disegno intermedio
            const ts = ns / g.sD
            if (ts > 3 || ts < 0.35) g.azzeraVista()
            else tZoom.restart()
        }
    }
    Timer {
        id: tZoom
        interval: 160
        onTriggered: g.azzeraVista()
    }
    Text {
        anchors.centerIn: parent
        visible: g.dati.nodes.length === 0
        width: parent.width - 40
        horizontalAlignment: Text.AlignHCenter
        wrapMode: Text.Wrap
        text: g.compatto ? Core.tr("ui.zk_grafo_nessun_link") : Core.tr("ui.zk_grafo_vuoto")
        color: Core.c.dim_text
        font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles")
    }
}
