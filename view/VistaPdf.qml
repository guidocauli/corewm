// Core:view — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Un PDF: pagine una sotto l'altra, disegnate dal motore (poppler) alla
// larghezza che serve, solo quelle vicine alla vista; mentre si ingrandisce
// resta la pagina vecchia finché arriva la nuova. Il testo (parole con le
// posizioni) si carica per pagina quando serve: trascinare seleziona, la
// ricerca evidenzia le corrispondenze, i collegamenti portano a una pagina
// o aprono il browser.
// Rotella: scorre; Maiusc: di lato; Ctrl: ingrandisce.
import QtQuick

Item {
    id: v
    property string file: ""
    property var finestra: null                   // per gli strumenti di modifica
    readonly property bool modifica: !!finestra && finestra.modifica
    readonly property string strumento: modifica ? finestra.strumento : "testo"
    property var info: null                       // { pages: [{w,h,rot}], meta, … }
    readonly property int pagine: info ? info.pages.length : 0
    property real scala: 1                        // pixel per punto
    property string adatta: "larghezza"           // larghezza, pagina, ""
    property real scalaStabile: 1                 // per i disegni (dopo un attimo)
    property int corrente: 1
    property var struttura: ({ outline: [], links: [] })
    property string errore: ""
    signal cambiata()

    readonly property real maxL: { let m = 1; if (info) for (const p of info.pages) m = Math.max(m, p.w); return info ? m : 612 }
    readonly property real maxA: { let m = 1; if (info) for (const p of info.pages) m = Math.max(m, p.h); return info ? m : 792 }
    readonly property real scalaLarghezza: Math.max(0.1, (lv.width - 40) / maxL)
    readonly property real scalaPagina: Math.max(0.05, Math.min(scalaLarghezza, (lv.height - 24) / maxA))
    readonly property real scalaVista: adatta === "larghezza" ? scalaLarghezza : adatta === "pagina" ? scalaPagina : scala
    onScalaVistaChanged: tStabile.restart()
    Timer { id: tStabile; interval: 220; onTriggered: v.scalaStabile = v.scalaVista }

    onFileChanged: carica()
    // un'altra versione dello stesso documento (modifica): resta la vista
    property bool _tieni: false
    function sostituisci(p) { _tieni = true; if (file === p) carica(); else file = p }
    function carica() {
        const tieni = _tieni
        _tieni = false
        const c = corrente, cy = lv.contentY
        if (!tieni) { info = null; corrente = 1; adatta = "larghezza"; risultati = []; indiceRis = -1; cercato = "" }
        errore = ""; parole = ({}); selezione = null
        struttura = ({ outline: [], links: [] })
        if (!file) { info = null; return }
        const f = file
        Core.chiedi(["info", f], (ok, d) => {
            if (f !== v.file) return
            if (!ok) { errore = d.error; info = null; return }
            if (d.pages.length === 0) { errore = Core.tr(d.encrypted ? "ui.vw_cifrato" : "ui.vw_pdf_vuoto"); return }
            info = d
            if (!tieni) scalaStabile = scalaVista
            else Qt.callLater(() => { lv.contentY = cy; corrente = Math.min(c, pagine) })
            if (cercato && tieni) { const q = cercato; cercato = ""; cerca(q) }
            Core.chiedi(["outline", f], (ok2, s) => { if (ok2 && f === v.file) struttura = s })
        })
    }

    // --- spostarsi ----------------------------------------------------------------------
    function vai(p, y) {
        if (!info) return
        p = Math.max(1, Math.min(pagine, p))
        // (positionViewAtIndex sposta anche di lato, verso la pagina: no)
        const cx = lv.contentX
        lv.positionViewAtIndex(p - 1, ListView.Beginning)
        lv.contentX = cx
        if (y !== undefined && y > 0) {
            const it = lv.itemAtIndex(p - 1)
            if (it) lv.contentY = Math.min(lv.contentHeight - lv.height + lv.originY, it.y + y * it.height - 40)
        }
        corrente = p
    }
    function avanti(n) { vai(corrente + n) }
    function aggiornaCorrente() {
        const i = lv.indexAt(1, lv.contentY + lv.height / 3)
        if (i >= 0) corrente = i + 1
    }

    // ingrandire tenendo il punto della pagina corrente al centro
    function zoom(f) {
        const it = lv.itemAtIndex(corrente - 1)
        const fr = it ? (lv.contentY + lv.height / 2 - it.y) / it.height : 0
        // anche di lato: resta al centro ciò che era al centro
        const fx = (lv.contentX - lv.originX + lv.width / 2) / Math.max(1, lv.contentWidth)
        const vecchia = scalaVista
        scala = Math.max(0.1, Math.min(8, vecchia * f))
        adatta = ""
        Qt.callLater(() => {
            vai(corrente, fr - (lv.height / 2 - 40) / Math.max(1, it ? it.height * scala / vecchia : 1))
            lv.contentX = lv.originX + Math.max(0, Math.min(lv.contentWidth - lv.width, fx * lv.contentWidth - lv.width / 2))
            cambiata()
        })
    }
    function imposta(modo) { const c = corrente; adatta = modo; Qt.callLater(() => { vai(c); cambiata() }) }

    // --- testo --------------------------------------------------------------------------
    property var parole: ({})                     // pagina (da 1) → [parole]
    property var selezione: null                  // { p, da, a } indici di parole
    function caricaParole(p, poi) {
        if (parole[p]) { if (poi) poi(parole[p]); return }
        const f = file
        Core.chiedi(["text", f, String(p)], (ok, d) => {
            if (f !== v.file || !ok) return
            const n = Object.assign({}, parole)
            n[p] = d
            parole = n
            if (poi) poi(d)
        })
    }
    // la parola sotto un punto (frazioni della pagina), o la più vicina
    function parolaA(ws, x, y) {
        let meglio = -1, dist = 1e9
        for (let i = 0; i < ws.length; i++) {
            const w = ws[i]
            const dx = x < w.x0 ? w.x0 - x : x > w.x1 ? x - w.x1 : 0
            const dy = y < w.y0 ? w.y0 - y : y > w.y1 ? y - w.y1 : 0
            const d = dx + dy * 6
            if (d < dist) { dist = d; meglio = i; if (d === 0) break }
        }
        return meglio
    }
    function testoSelezionato() {
        const s = selezione
        if (!s || !parole[s.p]) return ""
        const ws = parole[s.p]
        let t = ""
        for (let i = Math.min(s.da, s.a); i <= Math.max(s.da, s.a); i++) {
            t += ws[i].t
            if (i < Math.max(s.da, s.a)) t += ws[i].e === 2 ? "\n\n" : ws[i].e === 1 ? "\n" : " "
        }
        return t
    }
    function selezionaPagina() {
        const p = corrente
        caricaParole(p, ws => { if (ws.length) selezione = { p: p, da: 0, a: ws.length - 1 } })
    }
    // i rettangoli della selezione, uno per riga
    function rettangoli(ws, da, a) {
        const out = []
        let r = null
        for (let i = Math.min(da, a); i <= Math.max(da, a) && i < ws.length; i++) {
            const w = ws[i]
            if (!r) r = { x0: w.x0, y0: w.y0, x1: w.x1, y1: w.y1 }
            else { r.x0 = Math.min(r.x0, w.x0); r.y0 = Math.min(r.y0, w.y0); r.x1 = Math.max(r.x1, w.x1); r.y1 = Math.max(r.y1, w.y1) }
            if (w.e) { out.push(r); r = null }
        }
        if (r) out.push(r)
        return out
    }

    // spessore dei segni nei PDF, in punti
    function spessore() { return [1, 2, 4][Math.max(0, Math.min(2, (finestra ? finestra.livello : 2) - 1))] }

    // --- ricerca ------------------------------------------------------------------------
    property var risultati: []
    property int indiceRis: -1
    property bool cercando: false
    property string cercato: ""
    function cerca(q) {
        q = q.trim()
        if (q === cercato && risultati.length) { prossimo(1); return }
        cercato = q; risultati = []; indiceRis = -1
        if (!q || !info) return
        cercando = true
        const f = file
        Core.chiedi(["search", f, q], (ok, d) => {
            if (f !== v.file || q !== cercato) return
            cercando = false
            if (!ok) { errore = d.error; return }
            risultati = d
            // la prima dalla pagina corrente in poi
            let i = d.findIndex(r => r.page >= corrente)
            if (i < 0 && d.length) i = 0
            mostraRis(i)
        })
    }
    function prossimo(n) { if (risultati.length) mostraRis((indiceRis + n + risultati.length) % risultati.length) }
    function mostraRis(i) {
        indiceRis = i
        if (i < 0) return
        const r = risultati[i]
        const it = lv.itemAtIndex(r.page - 1)
        // si sposta solo se la corrispondenza non si vede
        if (it) {
            const y = it.y + r.rects[0][1] * it.height
            if (y > lv.contentY + 30 && y < lv.contentY + lv.height - 40) return
        }
        vai(r.page, Math.max(0, r.rects[0][1] - 0.15))
    }
    function azzeraRicerca() { cercato = ""; risultati = []; indiceRis = -1 }

    // --- pagine ---------------------------------------------------------------------------
    ListView {
        id: lv
        anchors { fill: parent; rightMargin: 10 }
        clip: true
        interactive: false
        spacing: 14
        topMargin: 14; bottomMargin: 14
        cacheBuffer: 600
        model: v.info ? v.pagine : 0
        contentWidth: Math.max(width, v.maxL * v.scalaVista + 40)
        flickableDirection: Flickable.HorizontalAndVerticalFlick
        boundsBehavior: Flickable.StopAtBounds
        onContentYChanged: v.aggiornaCorrente()
        // la finestra si allarga o il documento cambia: niente pagine a metà
        function rientra() { contentX = originX + Math.max(0, Math.min(contentWidth - width, contentX - originX)) }
        onContentWidthChanged: Qt.callLater(rientra)
        onWidthChanged: Qt.callLater(rientra)
        delegate: Item {
            id: pg
            required property int index
            readonly property var dim: v.info.pages[index]
            readonly property int numero: index + 1
            width: dim.w * v.scalaVista; height: dim.h * v.scalaVista
            // al centro con una traslazione: ListView riporta x a 0
            x: 0
            transform: Translate { x: Math.max(20, (lv.contentWidth - pg.width) / 2) }
            readonly property int larghezza: Math.round(dim.w * v.scalaStabile * Screen.devicePixelRatio)
            property string pronta: ""
            property string richiesta: ""
            onLarghezzaChanged: tChiedi.restart()
            Component.onCompleted: tChiedi.restart()
            Timer {
                id: tChiedi
                interval: 30
                onTriggered: {
                    const f = v.file, l = pg.larghezza
                    Core.chiedi(["page", f, String(pg.numero), String(l)], (ok, d) => {
                        if (f === v.file && ok) pg.richiesta = Core.urlDi(d.path)
                    })
                }
            }
            Rectangle { anchors.fill: parent; anchors.margins: -1; color: Core.c.inactive_line }
            Rectangle { anchors.fill: parent; color: "white" }
            Image {
                anchors.fill: parent
                source: pg.pronta
                asynchronous: true; smooth: true; mipmap: true
            }
            // la nuova versione, sopra, compare quando è pronta
            Image {
                anchors.fill: parent
                source: pg.richiesta
                asynchronous: true; smooth: true; mipmap: true
                visible: status === Image.Ready
                onStatusChanged: if (status === Image.Ready) pg.pronta = source
            }
            Text {
                anchors.centerIn: parent
                visible: pg.pronta === "" && pg.richiesta === ""
                text: pg.numero; color: "#9aa4ad"; font.pixelSize: 24
            }
            // risultati della ricerca (quello attuale più marcato)
            Repeater {
                model: {
                    const out = []
                    v.risultati.forEach((r, i) => { if (r.page === pg.numero) for (const q of r.rects) out.push({ q: q, att: i === v.indiceRis }) })
                    return out
                }
                Rectangle {
                    required property var modelData
                    readonly property var q: modelData.q
                    x: q[0] * pg.width - 1; y: q[1] * pg.height - 1
                    width: (q[2] - q[0]) * pg.width + 2; height: (q[3] - q[1]) * pg.height + 2
                    color: Core.alfa(Core.c.maintenance, modelData.att ? 0.55 : 0.25)
                    border.width: modelData.att ? 1 : 0; border.color: Core.c.maintenance
                }
            }
            // selezione
            Repeater {
                model: v.selezione && v.selezione.p === pg.numero && v.parole[pg.numero] ? v.rettangoli(v.parole[pg.numero], v.selezione.da, v.selezione.a) : []
                Rectangle {
                    required property var modelData
                    x: modelData.x0 * pg.width - 1; y: modelData.y0 * pg.height - 1
                    width: (modelData.x1 - modelData.x0) * pg.width + 2; height: (modelData.y1 - modelData.y0) * pg.height + 2
                    color: Core.alfa(Core.c.accent, 0.3)
                }
            }
            // il segno che si traccia (in pixel della pagina)
            Segno { id: traccia; s: ({}); visible: !!s.t }
            MouseArea {
                anchors.fill: parent
                readonly property bool disegno: ["freccia", "linea", "rett", "ellisse", "penna", "scrivi"].indexOf(v.strumento) >= 0
                cursorShape: v.strumento === "testo" ? Qt.IBeamCursor : v.strumento === "gomma" ? Qt.ArrowCursor : Qt.CrossCursor
                property int inizio: -1
                function frazioni(m) { return [m.x / pg.width, m.y / pg.height] }
                onPressed: m => {
                    v.forceActiveFocus()
                    if (v.modifica && v.strumento !== "testo") {
                        if (disegno) {
                            const s = { t: v.strumento === "scrivi" ? "rett" : v.strumento, c: String(v.finestra.colore), w: v.spessore() * v.scalaVista }
                            if (s.t === "penna") s.p = [[m.x, m.y]]
                            else { s.x1 = m.x; s.y1 = m.y; s.x2 = m.x; s.y2 = m.y }
                            traccia.s = s
                        }
                        return
                    }
                    const [x, y] = frazioni(m)
                    inizio = -1
                    v.selezione = null
                    v.caricaParole(pg.numero, ws => { if (ws.length) { inizio = v.parolaA(ws, x, y); } })
                }
                onPositionChanged: m => {
                    if (!pressed) return
                    if (traccia.s.t) {
                        const s = Object.assign({}, traccia.s)
                        const x = Math.max(0, Math.min(pg.width, m.x)), y = Math.max(0, Math.min(pg.height, m.y))
                        if (s.p) s.p = s.p.concat([[x, y]]); else { s.x2 = x; s.y2 = y }
                        traccia.s = s
                        return
                    }
                    const ws = v.parole[pg.numero]
                    if (!ws || inizio < 0) return
                    const [x, y] = frazioni(m)
                    v.selezione = { p: pg.numero, da: inizio, a: v.parolaA(ws, x, y) }
                }
                onReleased: m => {
                    const s = traccia.s
                    traccia.s = ({})
                    if (!v.modifica) return
                    const W = pg.width, H = pg.height, n = pg.numero
                    if (s.t) {
                        if (s.p ? s.p.length < 2 : Math.hypot(s.x2 - s.x1, s.y2 - s.y1) < 4) return
                        v.finestra.segnoPdf(v.strumento, n, s, W, H)
                        return
                    }
                    if (v.strumento === "nota") v.finestra.notaPdf(n, m.x / W, m.y / H)
                    else if (v.strumento === "firma") v.finestra.firmaPdf(n, m.x / W, m.y / H, W / H)
                }
                onDoubleClicked: m => {
                    if (v.modifica && v.strumento !== "testo") return
                    const [x, y] = frazioni(m)
                    v.caricaParole(pg.numero, ws => { const i = v.parolaA(ws, x, y); if (i >= 0) v.selezione = { p: pg.numero, da: i, a: i } })
                }
            }
            // gomma: le annotazioni che si possono togliere
            Repeater {
                model: v.modifica && v.strumento === "gomma" ? v.finestra.annotazioni.filter(a => a.page === pg.numero) : []
                Rectangle {
                    required property var modelData
                    x: modelData.rect[0] * pg.width - 3; y: modelData.rect[1] * pg.height - 3
                    width: Math.max(10, (modelData.rect[2] - modelData.rect[0]) * pg.width + 6); height: Math.max(10, (modelData.rect[3] - modelData.rect[1]) * pg.height + 6)
                    color: sopraG.hovered ? Core.alfa(Core.c.critical, 0.25) : "transparent"
                    border.color: Core.c.critical; border.width: sopraG.hovered ? 2 : 1
                    HoverHandler { id: sopraG; cursorShape: Qt.PointingHandCursor }
                    TapHandler { onTapped: v.finestra.togliAnnotazione(modelData.object) }
                }
            }
            // moduli: i campi sulla pagina
            Repeater {
                model: v.modifica && v.strumento === "compila" ? v.finestra.campi.filter(c => c.page === pg.numero && c.type !== "button" && c.type !== "signature") : []
                Campo { required property var modelData; c: modelData; pagina: pg; vista: v }
            }
            // collegamenti
            Repeater {
                model: v.modifica ? [] : v.struttura.links.filter(l => l.page === pg.numero)
                MouseArea {
                    required property var modelData
                    x: modelData.rect[0] * pg.width; y: modelData.rect[1] * pg.height
                    width: (modelData.rect[2] - modelData.rect[0]) * pg.width; height: (modelData.rect[3] - modelData.rect[1]) * pg.height
                    cursorShape: Qt.PointingHandCursor
                    hoverEnabled: true
                    onClicked: modelData.uri ? Qt.openUrlExternally(modelData.uri) : v.vai(modelData.to, modelData.y)
                    Rectangle { anchors.fill: parent; color: "transparent"; border.width: parent.containsMouse ? 1 : 0; border.color: Core.c.accent }
                }
            }
        }
        WheelHandler {
            // sotto Wayland Qt dà anche la rotella del mouse come touchpad
            acceptedDevices: PointerDevice.AllDevices
            onWheel: ev => {
                const dy = ev.pixelDelta.y !== 0 ? ev.pixelDelta.y : ev.angleDelta.y / 120 * 80
                const dx = ev.pixelDelta.x !== 0 ? ev.pixelDelta.x : ev.angleDelta.x / 120 * 80
                if (ev.modifiers & Qt.ControlModifier) { v.zoom(dy > 0 ? 1.12 : 1 / 1.12); return }
                if (ev.modifiers & Qt.ShiftModifier) { lv.contentX = Math.max(lv.originX, Math.min(lv.contentWidth - lv.width + lv.originX, lv.contentX - dy)); return }
                if (dx !== 0) lv.contentX = Math.max(lv.originX, Math.min(lv.contentWidth - lv.width + lv.originX, lv.contentX - dx))
                lv.contentY = Math.max(lv.originY - lv.topMargin, Math.min(lv.contentHeight - lv.height + lv.originY + lv.bottomMargin, lv.contentY - dy))
            }
        }
    }
    // barra di scorrimento
    Item {
        id: barra
        width: 10
        anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
        readonly property real tot: lv.contentHeight + lv.topMargin + lv.bottomMargin
        readonly property real quota: tot > lv.height ? lv.height / tot : 1
        readonly property real pos: tot > lv.height ? (lv.contentY - lv.originY + lv.topMargin) / (tot - lv.height) : 0
        Rectangle {
            id: pomello
            x: 2; width: 6; radius: 3
            visible: barra.quota < 1
            height: Math.max(24, barra.height * barra.quota)
            y: (barra.height - height) * Math.max(0, Math.min(1, barra.pos))
            color: tira.active || sopra.hovered ? Core.c.accent : Core.alfa(Core.c.dim_text, 0.5)
            DragHandler {
                id: tira
                target: null
                property real y0: 0
                onActiveChanged: y0 = pomello.y
                onTranslationChanged: {
                    const h = barra.height - pomello.height
                    if (h > 0) lv.contentY = lv.originY - lv.topMargin + Math.max(0, Math.min(1, (y0 + translation.y) / h)) * (barra.tot - lv.height)
                }
            }
            HoverHandler { id: sopra }
        }
    }

    Text {
        anchors.centerIn: parent
        visible: v.errore !== "" || (!v.info && v.file !== "")
        width: Math.min(implicitWidth, v.width - 40); wrapMode: Text.Wrap; horizontalAlignment: Text.AlignHCenter
        text: v.errore || Core.tr("ui.vw_carico")
        color: v.errore ? Core.c.critical : Core.c.dim_text
        font.family: Core.fontTitoli; font.pixelSize: 14
    }
}
