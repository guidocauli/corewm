// Core:Edit — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Il confronto fra due schede, affiancate e tutte e due modificabili. Le
// differenze (corewmctl edit diff) si rifanno poco dopo ogni modifica, di
// qua o di là. In mezzo i nastri collegano i blocchi diversi, con le frecce
// per portare un blocco dall'altra parte; scorrendo un testo l'altro lo
// segue, allineato blocco per blocco.
// Colori: aggiunto (c'è solo a destra), tolto (solo a sinistra), cambiato
// (con le parole diverse più accese).
import QtQuick

Item {
    id: cf
    property var edA: null
    property var edB: null
    property string nomeA: ""
    property string nomeB: ""
    property real xMezzo: 0            // la fascia fra i due editor
    readonly property int largoMezzo: 46
    readonly property int altaTesta: Core.alto(32)
    readonly property bool attivo: visible && !!edA && !!edB
    signal scambia()
    signal chiudi()

    property var blocchi: []           // [{ a0, a1, b0, b1, pairs }]
    property bool valido: false
    property int qui: -1               // la differenza corrente
    property string errore: ""
    property int _giro: 0
    property var _proc: null
    property var _poi: null
    property bool _fermo: false        // si sta già allineando

    function avvia(poi) {
        tDiff.stop()
        if (poi) _poi = poi
        _giro++
        if (_proc) { _proc.running = false; _proc = null }
        if (!attivo) { _poi = null; return }
        const g = _giro, a = edA, b = edB
        _proc = Core.confronta({ a: a.campo.text, b: b.campo.text, ignore_space: !!Core.ui.diff_space, ignore_case: !!Core.ui.diff_case, ignore_blank: !!Core.ui.diff_space }, (ok, d) => {
            if (g !== cf._giro) return
            cf._proc = null
            cf.errore = ok ? "" : d.error
            cf.blocchi = ok ? d.blocks : []
            cf.valido = ok
            if (cf.qui >= cf.blocchi.length) cf.qui = cf.blocchi.length - 1
            cf._distribuisci()
            nastri.requestPaint(); cf._visibili()
            const p = cf._poi
            cf._poi = null
            if (p) p()
        })
    }
    function _distribuisci() {
        if (!edA || !edB) return
        const tipo = b => b.b0 === b.b1 ? "tolto" : b.a0 === b.a1 ? "aggiunto" : "cambiato"
        edA.differenze = blocchi.map((b, i) => ({ i: i, da: b.a0, a: b.a1, tipo: tipo(b), pezzi: [].concat(...(b.pairs || []).map(p => p.in_a.map(x => [p.a, x[0], x[1]]))) }))
        edB.differenze = blocchi.map((b, i) => ({ i: i, da: b.b0, a: b.b1, tipo: tipo(b), pezzi: [].concat(...(b.pairs || []).map(p => p.in_b.map(x => [p.b, x[0], x[1]]))) }))
        edA.differenza = qui; edB.differenza = qui
    }
    onQuiChanged: { if (edA) edA.differenza = qui; if (edB) edB.differenza = qui; nastri.requestPaint() }
    // gli editor lasciati tornano puliti
    property var _vecchi: []
    function _cambiati() {
        for (const e of _vecchi) if (e !== edA && e !== edB) { try { e.differenze = []; e.differenza = -1 } catch (x) {} }
        _vecchi = [edA, edB].filter(e => e)
        blocchi = []; valido = false; qui = -1
        if (attivo) avvia(() => { if (cf.blocchi.length && cf.edA && cf.edA.campo.cursorPosition === 0 && cf.edB.campo.cursorPosition === 0) cf.vai(0); else cf.allinea(cf.edA) })
    }
    onEdAChanged: Qt.callLater(_cambiati)
    onEdBChanged: Qt.callLater(_cambiati)
    onVisibleChanged: if (attivo) avvia(); else { for (const e of _vecchi) { try { e.differenze = []; e.differenza = -1 } catch (x) {} } }
    Timer { id: tDiff; interval: cf.edA && cf.edB && cf.edA.campo.length + cf.edB.campo.length > 1000000 ? 600 : 180; onTriggered: cf.avvia() }
    function _toccato() { valido = false; tDiff.restart() }
    Connections { target: cf.edA; function onTestoCambiato() { cf._toccato() } function onScorso() { cf.allinea(cf.edA) } }
    Connections { target: cf.edB; function onTestoCambiato() { cf._toccato() } function onScorso() { cf.allinea(cf.edB) } }
    readonly property string opzioni: String(!!Core.ui.diff_space) + String(!!Core.ui.diff_case)
    onOpzioniChanged: if (attivo) avvia()

    // --- scorrere insieme ----------------------------------------------------------------
    // la riga (con la frazione) dell'altro testo che corrisponde a r
    function corrispondente(r, daA) {
        let x = 0, y = 0
        for (const b of blocchi) {
            const x0 = daA ? b.a0 : b.b0, x1 = daA ? b.a1 : b.b1, y0 = daA ? b.b0 : b.a0, y1 = daA ? b.b1 : b.a1
            if (r < x0) break
            if (r < x1) return y0 + (r - x0) / (x1 - x0) * (y1 - y0)
            x = x1; y = y1
        }
        return y + r - x
    }
    function _y(e, r) { const n = Math.floor(r), a = e.yRiga(n); return a + (r - n) * (e.yRiga(n + 1) - a) }
    function _massimo(e) { return Math.max(0, e.vista.contentHeight - e.vista.height) }
    function allinea(da) {
        if (!attivo || _fermo) return
        _fermo = true
        const verso = da === edA ? edB : edA, m = _massimo(da)
        // in cima si allineano le prime righe, in fondo le ultime
        const f = m > 0 ? Math.max(0, Math.min(1, da.vista.contentY / m)) : 0
        const r = da.rigaAllaY(da.vista.contentY - da.margine + f * da.vista.height)
        verso.vista.contentY = Math.max(0, Math.min(_massimo(verso), _y(verso, Math.min(corrispondente(r, da === edA), verso.quanteRighe())) + verso.margine - f * verso.vista.height))
        verso.vista.contentX = Math.max(0, Math.min(da.vista.contentX, verso.vista.contentWidth - verso.vista.width))
        _fermo = false
        nastri.requestPaint()
        _visibili()
    }

    // --- una differenza alla volta ---------------------------------------------------------
    function vai(i) {
        const b = blocchi[i]
        if (!b) return
        qui = i
        _fermo = true
        const metti = (e, r) => {
            e.campo.cursorPosition = e.posRiga(Math.min(r, e.quanteRighe() - 1))
            e.vista.contentX = 0
            e.vista.contentY = Math.max(0, Math.min(_massimo(e), e.yRiga(r) + e.margine - e.vista.height / 3))
        }
        metti(edA, b.a0); metti(edB, b.b0)
        _fermo = false
        nastri.requestPaint()
        _visibili()
    }
    // la prossima dal cursore dell'editor che si sta usando
    function passo(d, e) {
        const fai = () => {
            const n = blocchi.length
            if (!n) { Core.avviso = Core.tr("ui.ed_d_uguali"); return }
            const a = e !== edB, r = e ? e.rigaDi(e.campo.cursorPosition) : 0
            const da = b => a ? b.a0 : b.b0
            // se il cursore è ancora sulla corrente si va a quella accanto
            if (qui >= 0 && qui < n && Math.min(da(blocchi[qui]), (e || edA).quanteRighe() - 1) === r) { vai((qui + d + n) % n); return }
            let i = d > 0 ? blocchi.findIndex(b => da(b) > r) : -1
            if (d < 0) for (let k = n - 1; k >= 0; k--) if (da(blocchi[k]) < r) { i = k; break }
            vai(i < 0 ? (d > 0 ? 0 : n - 1) : i)
        }
        if (valido) fai(); else avvia(fai)
    }
    // porta un blocco da una parte all'altra
    function porta(i, versoB) {
        const fai = () => {
            const b = blocchi[i]
            if (!b) return
            const da = versoB ? edA : edB, v = versoB ? edB : edA
            const righe = da.righe(versoB ? b.a0 : b.b0, versoB ? b.a1 : b.b1)
            qui = -1
            v.sostituisciRighe(versoB ? b.b0 : b.a0, versoB ? b.b1 : b.a1, righe)
            avvia()
        }
        // l'indice vale solo per l'ultimo confronto
        if (valido) fai()
    }
    function portaQui(versoB) { if (qui >= 0) porta(qui, versoB) }

    // --- in alto: i nomi, quante differenze, le opzioni --------------------------------------
    Rectangle {
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: cf.altaTesta
        color: Core.c.surface
        Rectangle { anchors { left: parent.left; right: parent.right; bottom: parent.bottom } height: 1; color: Core.c.inactive_line }
        Testo {
            anchors { left: parent.left; leftMargin: 12; right: strumenti.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
            elide: Text.ElideMiddle
            textFormat: Text.PlainText
            text: cf.nomeA + "  ⇄  " + cf.nomeB
            color: Core.c.dim_text
        }
        Row {
            id: strumenti
            anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
            spacing: 5
            Testo {
                anchors.verticalCenter: parent.verticalCenter
                rightPadding: 6
                text: cf.errore ? cf.errore : cf.blocchi.length === 0 ? (cf.valido ? Core.tr("ui.ed_d_uguali") : "…") : (cf.qui >= 0 ? (cf.qui + 1) + "/" : "") + cf.blocchi.length
                color: cf.errore ? Core.c.critical : cf.blocchi.length ? Core.c.accent : Core.c.dim_text
            }
            component Bot: Pulsante { property string spiega: ""; dimensione: 12; height: Core.alto(25); implicitWidth: 34; Accessible.name: spiega; onPuntatoChanged: cf.aiuto = puntato ? spiega : "" }
            Bot { testo: "↑"; spiega: Core.tr("ui.ed_d_prima"); onPremuto: cf.passo(-1, cf.finestra ? cf.finestra.ed : cf.edA) }
            Bot { testo: "↓"; spiega: Core.tr("ui.ed_d_dopo"); onPremuto: cf.passo(1, cf.finestra ? cf.finestra.ed : cf.edA) }
            Bot { testo: "␣"; spiega: Core.tr("ui.ed_d_spazi"); accento: !!Core.ui.diff_space; onPremuto: Core.salvaUi("diff_space", !Core.ui.diff_space) }
            Bot { testo: "Aa"; spiega: Core.tr("ui.ed_d_maiuscole"); accento: !!Core.ui.diff_case; onPremuto: Core.salvaUi("diff_case", !Core.ui.diff_case) }
            Bot { testo: "⇄"; spiega: Core.tr("ui.ed_d_scambia"); onPremuto: cf.scambia() }
            Bot { testo: "×"; spiega: Core.tr("ui.ed_d_chiudi"); onPremuto: cf.chiudi() }
        }
    }
    property var finestra: null
    property string aiuto: ""

    // --- in mezzo: i nastri e le frecce ---------------------------------------------------------
    property var visibili: []          // [{ i, y, tipo }]
    function _posti(b) {
        const y = (e, r) => e.yRiga(r) + e.margine - e.vista.contentY
        return [y(edA, b.a0), y(edA, b.a1), y(edB, b.b0), y(edB, b.b1)]
    }
    function _visibili() {
        // la freccia sotto il puntatore rinasce: il suo aiuto non resta
        aiuto = ""
        const out = []
        if (attivo) {
            const h = fascia.height
            for (let i = 0; i < blocchi.length && out.length < 60; i++) {
                const p = _posti(blocchi[i])
                if (Math.max(p[1], p[3]) < 0) continue
                if (Math.min(p[0], p[2]) > h) break
                // il centro della parte che si vede
                const a = Math.max(0, Math.min(p[0], p[2])), z = Math.min(h, Math.max(p[1], p[3]))
                out.push({ i: i, y: Math.round((a + z) / 2), p: p })
            }
        }
        visibili = out
    }
    Rectangle {
        id: fascia
        x: cf.xMezzo; width: cf.largoMezzo
        anchors { top: parent.top; topMargin: cf.altaTesta; bottom: parent.bottom }
        color: Core.c.surface
        clip: true
        onHeightChanged: Qt.callLater(() => { nastri.requestPaint(); cf._visibili() })
        Canvas {
            id: nastri
            anchors.fill: parent
            onPaint: {
                const c = getContext("2d")
                c.reset()
                if (!cf.attivo) return
                for (const v of cf.visibili) {
                    const b = cf.blocchi[v.i]
                    if (!b) continue
                    const p = cf._posti(b), w = width
                    const col = Qt.color(cf.edA.coloreDiff(b.b0 === b.b1 ? "tolto" : b.a0 === b.a1 ? "aggiunto" : "cambiato"))
                    c.fillStyle = Qt.rgba(col.r, col.g, col.b, v.i === cf.qui ? 0.4 : 0.2)
                    c.strokeStyle = Qt.rgba(col.r, col.g, col.b, 0.7)
                    c.beginPath()
                    c.moveTo(0, p[0])
                    c.bezierCurveTo(w / 2, p[0], w / 2, p[2], w, p[2])
                    c.lineTo(w, Math.max(p[3], p[2] + 1))
                    c.bezierCurveTo(w / 2, Math.max(p[3], p[2] + 1), w / 2, Math.max(p[1], p[0] + 1), 0, Math.max(p[1], p[0] + 1))
                    c.closePath()
                    c.fill(); c.stroke()
                }
            }
        }
        Connections { target: cf; function onVisibiliChanged() { nastri.requestPaint() } }
        Repeater {
            model: cf.visibili
            Item {
                id: fr
                required property var modelData
                y: modelData.y - 9; width: cf.largoMezzo; height: 18
                component Freccia: Rectangle {
                    property alias testo: tf.text
                    property string spiega: ""
                    signal premuto()
                    width: 19; height: 18
                    color: af.containsMouse ? Core.c.accent : Core.alfa(Core.c.background, 0.85)
                    border.width: 1; border.color: Core.c.accent
                    Accessible.role: Accessible.Button
                    Accessible.name: spiega
                    Testo { id: tf; anchors.centerIn: parent; corpo: 13; color: af.containsMouse ? Core.c.background : Core.c.accent }
                    MouseArea { id: af; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: parent.premuto(); onContainsMouseChanged: cf.aiuto = containsMouse ? parent.spiega : "" }
                }
                Freccia { x: 3; testo: "‹"; spiega: Core.tr("ui.ed_d_sinistra"); onPremuto: cf.porta(fr.modelData.i, false) }
                Freccia { x: 24; testo: "›"; spiega: Core.tr("ui.ed_d_destra"); onPremuto: cf.porta(fr.modelData.i, true) }
            }
        }
        WheelHandler {
            acceptedDevices: PointerDevice.AllDevices
            onWheel: ev => { const v = cf.edA.vista; v.contentY = Math.max(0, Math.min(cf._massimo(cf.edA), v.contentY - (ev.pixelDelta.y || ev.angleDelta.y / 120 * cf.edA.lh * 3))) }
        }
    }
}
