// Core:view — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Il ritocco di un'immagine, come in Anteprima: niente si scrive finché non
// si salva o si esporta. Lo stato (rotazione, specchio, ritaglio,
// regolazioni, segni) sta in un oggetto, con annulla e ripeti.
//   tela   l'immagine ruotata e specchiata, con le regolazioni (MultiEffect)
//          e sopra i segni, in pixel dell'immagine;
//   taglio la parte ritagliata della tela: è ciò che si salva
//          (grabToImage alla misura voluta).
// Strumenti: sposta (scegli, trascina, Canc), ritaglia (maniglie, Invio
// applica), freccia, linea, rettangolo, ellisse, penna, evidenziatore,
// testo, oscura, pixella.
import QtQuick
import QtQuick.Effects

Item {
    id: ed
    property string sorgente: ""
    property size naturale: Qt.size(0, 0)
    property string strumento: "sposta"
    property color colore: "#ff2b4d"
    property int livello: 2                     // spessore 1, 2, 3
    signal cambiato()
    signal strumentoFinito()             // dopo il ritaglio si torna a «sposta»

    // --- stato ------------------------------------------------------------------------
    readonly property var vuoto: ({ rot: 0, spec: false, taglio: null, reg: { luce: 0, contrasto: 0, saturazione: 0 }, segni: [] })
    property var st: vuoto
    property var storia: []
    property var futuro: []
    property string salvato: JSON.stringify(vuoto)
    readonly property bool modificato: JSON.stringify(st) !== salvato
    property int scelto: -1

    function azzera() { st = JSON.parse(JSON.stringify(vuoto)); storia = []; futuro = []; salvato = JSON.stringify(st); scelto = -1; proposta = null }
    // ogni modifica passa da qui (con la storia per annullare)
    function cambia(f) {
        storia = storia.concat([JSON.stringify(st)]).slice(-100)
        futuro = []
        const n = JSON.parse(JSON.stringify(st))
        f(n)
        st = n
        cambiato()
    }
    function annulla() { if (!storia.length) return; futuro = futuro.concat([JSON.stringify(st)]); st = JSON.parse(storia[storia.length - 1]); storia = storia.slice(0, -1); scelto = -1 }
    function ripeti() { if (!futuro.length) return; storia = storia.concat([JSON.stringify(st)]); st = JSON.parse(futuro[futuro.length - 1]); futuro = futuro.slice(0, -1); scelto = -1 }
    function segnaSalvato() { salvato = JSON.stringify(st) }

    readonly property bool girata: st.rot % 180 !== 0
    readonly property real lw: girata ? naturale.height : naturale.width
    readonly property real la: girata ? naturale.width : naturale.height
    readonly property var taglioAttuale: st.taglio || { x: 0, y: 0, w: lw, h: la }
    readonly property real spessore: Math.max(2, Math.round(Math.min(lw, la) / 400)) * [1, 2, 4][Math.max(0, Math.min(2, livello - 1))]

    // rotazione e specchio cambiano anche segni e ritaglio
    function trasforma(n, f) {
        const pt = (x, y) => f(x, y)
        for (const s of n.segni) {
            if (s.p) s.p = s.p.map(q => pt(q[0], q[1]))
            if (s.x1 !== undefined) {
                const a = pt(s.x1, s.y1), b = pt(s.x2 !== undefined ? s.x2 : s.x1, s.y2 !== undefined ? s.y2 : s.y1)
                s.x1 = a[0]; s.y1 = a[1]
                if (s.x2 !== undefined) { s.x2 = b[0]; s.y2 = b[1] }
                if (s.t === "testo") { s.x1 = Math.min(a[0], b[0]); s.y1 = Math.min(a[1], b[1]) }
            }
        }
        if (n.taglio) {
            const a = pt(n.taglio.x, n.taglio.y), b = pt(n.taglio.x + n.taglio.w, n.taglio.y + n.taglio.h)
            n.taglio = { x: Math.min(a[0], b[0]), y: Math.min(a[1], b[1]), w: Math.abs(b[0] - a[0]), h: Math.abs(b[1] - a[1]) }
        }
    }
    function ruota(d) {
        const W = lw, H = la
        cambia(n => {
            // specchiata, la rotazione salvata va al contrario (sullo
            // schermo: prima ruota, poi specchia)
            n.rot = (n.rot + (n.spec ? -d : d) + 360) % 360
            // orario: (x, y) → (H - y, x); antiorario: (x, y) → (y, W - x)
            trasforma(n, d > 0 ? (x, y) => [H - y, x] : (x, y) => [y, W - x])
        })
    }
    function specchia() {
        const W = lw
        cambia(n => { n.spec = !n.spec; trasforma(n, (x, y) => [W - x, y]) })
    }
    function regola(k, v) {
        // una sola voce di storia per un trascinamento del cursore
        if (!tRegola.running) storia = storia.concat([JSON.stringify(st)]).slice(-100)
        tRegola.restart()
        const n = JSON.parse(JSON.stringify(st))
        n.reg[k] = v
        st = n
    }
    Timer { id: tRegola; interval: 600 }
    function eliminaScelto() { if (scelto < 0) return; const i = scelto; scelto = -1; cambia(n => n.segni.splice(i, 1)) }

    // --- vista --------------------------------------------------------------------------
    property real scala: 1
    property bool adatta: true
    readonly property bool ritaglio: strumento === "ritaglia"
    // mentre si ritaglia si vede tutta l'immagine
    readonly property var visto: ritaglio ? { x: 0, y: 0, w: lw, h: la } : taglioAttuale
    readonly property real scalaAdatta: visto.w > 0 ? Math.max(0.02, Math.min(1, (fl.width - 40) / visto.w, (fl.height - 40) / visto.h)) : 1
    readonly property real sc: adatta ? scalaAdatta : scala
    function zoom(f) { scala = Math.max(0.02, Math.min(16, sc * f)); adatta = false }
    function adattaVista() { adatta = true }

    Flickable {
        BarraScorrimento {}
        BarraScorrimento { orizzontale: true }
        id: fl
        anchors.fill: parent
        clip: true
        interactive: false
        contentWidth: Math.max(width, ed.visto.w * ed.sc + 40)
        contentHeight: Math.max(height, ed.visto.h * ed.sc + 40)
        boundsBehavior: Flickable.StopAtBounds
        WheelHandler {
            // sotto Wayland Qt dà anche la rotella del mouse come touchpad
            acceptedDevices: PointerDevice.AllDevices
            onWheel: ev => {
                const d = ev.angleDelta.y !== 0 ? ev.angleDelta.y : ev.pixelDelta.y
                if (ev.modifiers & Qt.ControlModifier) { ed.zoom(d > 0 ? 1.15 : 1 / 1.15); return }
                if (ev.modifiers & Qt.ShiftModifier) fl.contentX = Math.max(0, Math.min(fl.contentWidth - fl.width, fl.contentX - d))
                else fl.contentY = Math.max(0, Math.min(fl.contentHeight - fl.height, fl.contentY - d))
            }
        }
        // ciò che si vede, in scala
        Item {
            id: schermo
            width: ed.visto.w; height: ed.visto.h
            x: (fl.contentWidth - width * ed.sc) / 2; y: (fl.contentHeight - height * ed.sc) / 2
            scale: ed.sc
            transformOrigin: Item.TopLeft
            // il foglio da fotografare: grande quanto il ritaglio, tranne che in uscita
            Item { id: foglio
            property real extraL: 0
            property real extraA: 0
            width: taglio.width + extraL; height: taglio.height + extraA
            Item {
                id: taglio
                width: ed.visto.w; height: ed.visto.h
                clip: true
                Item {
                    id: tela
                    x: -ed.visto.x; y: -ed.visto.y
                    width: ed.lw; height: ed.la
                    // la base: l'immagine girata, con le regolazioni
                    Item {
                        id: base
                        anchors.fill: parent
                        // ruotata sul centro, poi specchiata in orizzontale
                        // (le trasformazioni si applicano dopo la rotazione)
                        Item {
                            id: giro
                            anchors.centerIn: parent
                            width: ed.naturale.width; height: ed.naturale.height
                            rotation: ed.st.rot
                            transform: Scale { origin.x: giro.width / 2; origin.y: giro.height / 2; xScale: ed.st.spec ? -1 : 1 }
                            Image {
                                id: img
                                anchors.fill: parent
                                source: ed.sorgente
                                asynchronous: true; autoTransform: true; cache: true
                                smooth: true; mipmap: true
                                visible: !effetto.visible
                            }
                            MultiEffect {
                                id: effetto
                                anchors.fill: parent
                                visible: ed.st.reg.luce !== 0 || ed.st.reg.contrasto !== 0 || ed.st.reg.saturazione !== 0
                                source: visible ? img : null
                                brightness: ed.st.reg.luce
                                contrast: ed.st.reg.contrasto
                                saturation: ed.st.reg.saturazione
                            }
                        }
                    }
                    Repeater {
                        model: ed.st.segni
                        Segno { required property var modelData; required property int index; s: modelData; sotto: base; scelto: index === ed.scelto; sc: ed.sc }
                    }
                    // il segno che si sta tracciando
                    Segno { id: inCorso; sotto: base; s: ({}); visible: !!s.t; sc: ed.sc }

                    // --- il mouse sulla tela (coordinate della tela) ---
                    MouseArea {
                        anchors.fill: parent
                        enabled: !ed.ritaglio
                        cursorShape: ed.strumento === "sposta" ? Qt.ArrowCursor : ed.strumento === "testo" ? Qt.IBeamCursor : Qt.CrossCursor
                        property real px: 0
                        property real py: 0
                        property bool spostando: false
                        onPressed: m => {
                            px = m.x; py = m.y
                            spostando = false
                            const t = ed.strumento
                            if (t === "sposta") {
                                ed.scelto = ed.segnoA(m.x, m.y)
                                if (ed.scelto >= 0) { spostando = true; ed.storia = ed.storia.concat([JSON.stringify(ed.st)]); ed.futuro = [] }
                                return
                            }
                            if (t === "testo") { ed.nuovoTesto(m.x, m.y); return }
                            ed.scelto = -1
                            const s = { t: t, c: String(ed.colore), w: ed.spessore }
                            if (t === "penna" || t === "evid") s.p = [[m.x, m.y]]
                            else { s.x1 = m.x; s.y1 = m.y; s.x2 = m.x; s.y2 = m.y }
                            inCorso.s = s
                        }
                        onPositionChanged: m => {
                            if (!pressed) return
                            if (spostando && ed.scelto >= 0) {
                                const dx = m.x - px, dy = m.y - py
                                px = m.x; py = m.y
                                const n = JSON.parse(JSON.stringify(ed.st))
                                const s = n.segni[ed.scelto]
                                if (s.p) s.p = s.p.map(q => [q[0] + dx, q[1] + dy])
                                if (s.x1 !== undefined) { s.x1 += dx; s.y1 += dy }
                                if (s.x2 !== undefined) { s.x2 += dx; s.y2 += dy }
                                ed.st = n
                                return
                            }
                            const s = Object.assign({}, inCorso.s)
                            if (!s.t) return
                            if (s.p) s.p = s.p.concat([[m.x, m.y]])
                            else {
                                let x = m.x, y = m.y
                                // Maiusc: quadrato, cerchio, linea a 45°
                                if (m.modifiers & Qt.ShiftModifier) {
                                    if (s.t === "linea" || s.t === "freccia") {
                                        const a = Math.round(Math.atan2(y - s.y1, x - s.x1) / (Math.PI / 4)) * Math.PI / 4, l = Math.hypot(x - s.x1, y - s.y1)
                                        x = s.x1 + Math.cos(a) * l; y = s.y1 + Math.sin(a) * l
                                    } else {
                                        const l = Math.max(Math.abs(x - s.x1), Math.abs(y - s.y1))
                                        x = s.x1 + Math.sign(x - s.x1) * l; y = s.y1 + Math.sign(y - s.y1) * l
                                    }
                                }
                                s.x2 = x; s.y2 = y
                            }
                            inCorso.s = s
                        }
                        onReleased: {
                            spostando = false
                            const s = inCorso.s
                            inCorso.s = ({})
                            if (!s.t) return
                            // troppo piccolo: niente
                            if (s.p ? s.p.length < 2 : Math.hypot(s.x2 - s.x1, s.y2 - s.y1) < 3 / ed.sc) return
                            ed.cambia(n => n.segni.push(s))
                        }
                        onDoubleClicked: m => {
                            const i = ed.segnoA(m.x, m.y)
                            if (i >= 0 && ed.st.segni[i].t === "testo") ed.modificaTesto(i)
                        }
                    }
                }
            }
            }
            // --- ritaglio: l'area scelta, il resto scurito, le maniglie ---
            Item {
                id: zonaTaglio
                anchors.fill: parent
                visible: ed.ritaglio
                readonly property var r: ed.proposta || ed.taglioAttuale
                Rectangle { x: 0; y: 0; width: parent.width; height: zonaTaglio.r.y; color: "#99000000" }
                Rectangle { x: 0; y: zonaTaglio.r.y + zonaTaglio.r.h; width: parent.width; height: parent.height - y; color: "#99000000" }
                Rectangle { x: 0; y: zonaTaglio.r.y; width: zonaTaglio.r.x; height: zonaTaglio.r.h; color: "#99000000" }
                Rectangle { x: zonaTaglio.r.x + zonaTaglio.r.w; y: zonaTaglio.r.y; width: parent.width - x; height: zonaTaglio.r.h; color: "#99000000" }
                Rectangle {
                    x: zonaTaglio.r.x; y: zonaTaglio.r.y; width: zonaTaglio.r.w; height: zonaTaglio.r.h
                    color: "transparent"; border.color: Core.c.accent; border.width: 2 / ed.sc
                    // terzi
                    Repeater {
                        model: 4
                        Rectangle {
                            required property int index
                            readonly property bool vert: index < 2
                            x: vert ? parent.width * (index + 1) / 3 : 0; y: vert ? 0 : parent.height * (index - 1) / 3
                            width: vert ? 1 / ed.sc : parent.width; height: vert ? parent.height : 1 / ed.sc
                            color: Core.alfa(Core.c.accent, 0.5)
                        }
                    }
                }
                Repeater {
                    model: 8
                    Rectangle {
                        required property int index
                        readonly property var r: zonaTaglio.r
                        readonly property real fx: [0, 0.5, 1, 1, 1, 0.5, 0, 0][index]
                        readonly property real fy: [0, 0, 0, 0.5, 1, 1, 1, 0.5][index]
                        width: 14 / ed.sc; height: width
                        x: r.x + r.w * fx - width / 2; y: r.y + r.h * fy - width / 2
                        color: Core.c.accent
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.CrossCursor
                    property var inizio: null
                    property string modo: ""
                    property real px: 0
                    property real py: 0
                    onPressed: m => {
                        const r = zonaTaglio.r, t = 14 / ed.sc
                        px = m.x; py = m.y
                        inizio = Object.assign({}, r)
                        const vicinoX0 = Math.abs(m.x - r.x) < t, vicinoX1 = Math.abs(m.x - r.x - r.w) < t
                        const vicinoY0 = Math.abs(m.y - r.y) < t, vicinoY1 = Math.abs(m.y - r.y - r.h) < t
                        const dentroX = m.x > r.x - t && m.x < r.x + r.w + t, dentroY = m.y > r.y - t && m.y < r.y + r.h + t
                        modo = (vicinoY0 && dentroX ? "n" : vicinoY1 && dentroX ? "s" : "") + (vicinoX0 && dentroY ? "o" : vicinoX1 && dentroY ? "e" : "")
                        if (!modo) modo = m.x > r.x && m.x < r.x + r.w && m.y > r.y && m.y < r.y + r.h ? "sposta" : "nuovo"
                    }
                    onPositionChanged: m => {
                        if (!pressed || !inizio) return
                        const W = ed.lw, H = ed.la
                        let r = Object.assign({}, inizio)
                        const dx = m.x - px, dy = m.y - py
                        if (modo === "sposta") {
                            r.x = Math.max(0, Math.min(W - r.w, r.x + dx)); r.y = Math.max(0, Math.min(H - r.h, r.y + dy))
                        } else if (modo === "nuovo") {
                            const x0 = Math.max(0, Math.min(px, m.x)), y0 = Math.max(0, Math.min(py, m.y))
                            r = { x: x0, y: y0, w: Math.min(W, Math.max(px, m.x)) - x0, h: Math.min(H, Math.max(py, m.y)) - y0 }
                        } else {
                            let x0 = r.x, y0 = r.y, x1 = r.x + r.w, y1 = r.y + r.h
                            if (modo.indexOf("o") >= 0) x0 = Math.max(0, Math.min(x1 - 8, x0 + dx))
                            if (modo.indexOf("e") >= 0) x1 = Math.min(W, Math.max(x0 + 8, x1 + dx))
                            if (modo.indexOf("n") >= 0) y0 = Math.max(0, Math.min(y1 - 8, y0 + dy))
                            if (modo.indexOf("s") >= 0) y1 = Math.min(H, Math.max(y0 + 8, y1 + dy))
                            r = { x: x0, y: y0, w: x1 - x0, h: y1 - y0 }
                        }
                        ed.proposta = r
                    }
                }
            }
        }
    }

    // --- ritaglio --------------------------------------------------------------------
    property var proposta: null
    function applicaRitaglio() {
        const r = proposta
        proposta = null
        if (r && r.w >= 4 && r.h >= 4) {
            const t = { x: Math.round(r.x), y: Math.round(r.y), w: Math.round(r.w), h: Math.round(r.h) }
            const pieno = t.x <= 0 && t.y <= 0 && t.w >= lw && t.h >= la
            cambia(n => n.taglio = pieno ? null : t)
        }
        strumentoFinito()
    }
    function annullaRitaglio() { proposta = null; strumentoFinito() }
    function togliRitaglio() { proposta = null; if (st.taglio) cambia(n => n.taglio = null) }

    // --- segni ----------------------------------------------------------------------
    // il segno sotto un punto (l'ultimo disegnato vince)
    function segnoA(x, y) {
        const tol = 10 / sc
        for (let i = st.segni.length - 1; i >= 0; i--) {
            const s = st.segni[i]
            let r
            if (s.p) {
                for (const q of s.p) if (Math.hypot(q[0] - x, q[1] - y) < tol + (s.w || 4) * (s.t === "evid" ? 2 : 1)) return i
                continue
            }
            if (s.t === "testo") r = Qt.rect(s.x1, s.y1, (s.testo || "").length * (s.corpo || 24) * 0.6 + 4, (s.corpo || 24) * 1.3)
            else if (s.t === "linea" || s.t === "freccia") {
                // distanza dal segmento
                const vx = s.x2 - s.x1, vy = s.y2 - s.y1, l2 = vx * vx + vy * vy
                const k = l2 > 0 ? Math.max(0, Math.min(1, ((x - s.x1) * vx + (y - s.y1) * vy) / l2)) : 0
                if (Math.hypot(x - s.x1 - k * vx, y - s.y1 - k * vy) < tol + (s.w || 4)) return i
                continue
            } else r = Qt.rect(Math.min(s.x1, s.x2), Math.min(s.y1, s.y2), Math.abs(s.x2 - s.x1), Math.abs(s.y2 - s.y1))
            if (x >= r.x - tol && x <= r.x + r.width + tol && y >= r.y - tol && y <= r.y + r.height + tol) return i
        }
        return -1
    }
    // testo: un campo dove si fa clic, Invio conferma, Esc annulla
    property int testoIndice: -1
    function nuovoTesto(x, y) {
        const corpo = Math.max(14, Math.round(Math.min(lw, la) / 28)) * [0.7, 1, 1.5][livello - 1]
        campoTesto.apri({ t: "testo", x1: x, y1: y, c: String(colore), corpo: corpo, testo: "" }, -1)
    }
    function modificaTesto(i) { campoTesto.apri(st.segni[i], i) }
    TextInput {
        id: campoTesto
        property var s: null
        property int indice: -1
        visible: s !== null
        parent: tela
        x: s ? s.x1 : 0; y: s ? s.y1 : 0
        width: Math.max(60 / ed.sc, contentWidth + 20)
        color: s ? s.c : "red"
        font.pixelSize: s ? s.corpo : 24
        font.family: "Sans"; font.weight: Font.DemiBold
        selectByMouse: true
        cursorDelegate: Rectangle { width: 2 / ed.sc; color: Core.c.accent }
        Rectangle { anchors.fill: parent; anchors.margins: -4 / ed.sc; color: "transparent"; border.color: Core.c.accent; border.width: 1 / ed.sc; z: -1 }
        function apri(s_, i) { s = s_; indice = i; text = s_.testo || ""; Qt.callLater(() => { forceActiveFocus(); selectAll() }) }
        function chiudi(salva) {
            if (!s) return
            const t = text, s_ = s, i = indice
            s = null
            if (!salva) return
            if (i < 0) { if (t.trim()) ed.cambia(n => { s_.testo = t; n.segni.push(s_) }) }
            else ed.cambia(n => { if (t.trim()) n.segni[i].testo = t; else n.segni.splice(i, 1) })
            ed.forceActiveFocus()
        }
        Keys.onReturnPressed: chiudi(true)
        Keys.onEnterPressed: chiudi(true)
        Keys.onEscapePressed: chiudi(false)
        onActiveFocusChanged: if (!activeFocus && s) chiudi(true)
    }

    // --- uscita ------------------------------------------------------------------------
    // misura del risultato (il ritaglio)
    readonly property size misuraFinale: Qt.size(Math.round(taglioAttuale.w), Math.round(taglioAttuale.h))
    // Disegna il risultato in un file (misura: Qt.size, vuota = 1:1) e poi
    // poi(percorso). Qt moltiplica la misura chiesta per la scala dello schermo:
    // su uno schermo a 1,5× uscirebbe ingrandita. Si chiede quindi la misura
    // divisa per la scala; quando non è intera, in PNG si fotografa un foglio un
    // po' più grande, dove a un pixel dell'immagine ne corrisponde uno del file,
    // e il motore taglia il bordo. (Gli altri formati li scrive Qt: ±1 pixel.)
    function disegna(percorso, misura, poi) {
        if (ritaglio) { proposta = null; strumentoFinito() }
        scelto = -1
        const m = misura && misura.width > 0 ? misura : misuraFinale
        Qt.callLater(() => /\.png$/i.test(percorso) ? _esatto(percorso, m, Core.griglia.finestra || Screen.devicePixelRatio, true, poi)
                                                    : _foto(percorso, Qt.size(Math.max(1, Math.round(m.width / (Core.griglia.finestra || Screen.devicePixelRatio))),
                                                                              Math.max(1, Math.round(m.height / (Core.griglia.finestra || Screen.devicePixelRatio)))), poi))
    }
    function _foto(percorso, s, poi) {
        const ok = foglio.grabToImage(r => { foglio.extraL = foglio.extraA = 0; poi(r.saveToFile(percorso) ? percorso : "") }, s)
        if (!ok) { foglio.extraL = foglio.extraA = 0; poi("") }
    }
    // la misura da chiedere perché, per la scala, dia un numero intero di pixel
    function _intero(n, scala) {
        let s = Math.max(1, Math.ceil(n / scala - 0.001))
        for (let i = 0; i < 240; i++, s++) if (Math.abs(s * scala - Math.round(s * scala)) < 0.002) return s
        return Math.ceil(n / scala)
    }
    function _esatto(percorso, m, scala, ancora, poi) {
        const s = Qt.size(_intero(m.width, scala), _intero(m.height, scala))
        const pl = Math.round(s.width * scala), pa = Math.round(s.height * scala)
        // il foglio in unità dell'immagine
        foglio.extraL = pl * misuraFinale.width / m.width - taglio.width
        foglio.extraA = pa * misuraFinale.height / m.height - taglio.height
        _foto(percorso, s, p => {
            if (!p) { poi(""); return }
            Core.chiedi(["crop", p, String(m.width), String(m.height), String(pl)], (ok, d) => {
                if (!ok) { poi(""); return }
                // una versione di Qt che conta diversamente: si rifà con la sua scala
                if (!d.done && ancora) { _esatto(percorso, m, d.width / s.width, false, poi); return }
                poi(d.done ? p : "")
            })
        })
    }
}
