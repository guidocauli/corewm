// Core:Edit — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Il testo di una scheda. Tutte le righe sullo schermo sono alte uguale e i
// colori si fanno solo per quelle che si vedono:
//  - sotto il campo di testo (trasparente) c'è un Text con le sole righe
//    visibili colorate, spostato alla prima di esse;
//  - lo stato fra una riga e l'altra (commenti a blocco, stringhe su più
//    righe) si tiene per ogni riga e si ricalcola solo dalla prima riga
//    cambiata, fino all'ultima visibile;
//  - l'HTML delle righe resta in memoria (stato + testo della riga).
// Oltre i 2 MB niente colori. A sinistra i numeri di riga, anche loro solo
// quelli visibili. Il cursore non lampeggia: niente ridisegni a editor fermo.
// Tasti: Tab e Maiusc+Tab rientrano (anche più righe), Invio mantiene il
// rientro, Home va al primo carattere, Ctrl+/ commenta, Ctrl+D duplica,
// Ctrl+Maiusc+K cancella la riga, Alt+↑ Alt+↓ spostano le righe (gli altri
// in tasto()).
// Con l'a capo automatico (Core.ui.wrap) una riga del testo sono più righe
// sullo schermo: dove si spezza lo decide il campo di testo, e i pezzi
// colorati si tagliano lì (visive()). Una «riga» è sempre quella del testo;
// posRiga, yRiga e rigaDi passano da una all'altra. Oltre i 2 MB non va a
// capo.
// Sopra al testo, sempre solo per le righe visibili: le occorrenze trovate
// (da Ricerca), le altre occorrenze della parola selezionata, la parentesi
// corrispondente, gli spazi e i tab; a sinistra i segnalibri.
// Ogni modifica è un solo passo di Annulla.
import QtQuick
import Quickshell
import "Sintassi.js" as Sintassi

Item {
    id: ed
    readonly property alias campo: te
    property string lingua: "testo"
    property int tab: 4
    property bool spazi: true
    property bool sola: false
    property string salvato: ""        // il testo dell'ultimo salvataggio
    readonly property bool modificato: _modificato
    property bool _modificato: false
    property bool _caricando: false
    property string _visto: ""         // il testo all'ultimo cambio
    readonly property int limiteColori: 2 << 20
    // colori della sintassi; senza (testo semplice o file grande) il testo
    // si disegna lo stesso sopra, senza colori: il campo resta sempre
    // trasparente (cambiargli colore lascia la prima riga col colore vecchio)
    readonly property bool colori: te.length <= limiteColori && lingua !== "testo"
    readonly property int margine: 10
    // --- a capo automatico: righe del testo e righe sullo schermo ----------------------
    readonly property bool avvolgi: !!Core.ui.wrap && te.length <= limiteColori
    onAvvolgiChanged: { _cache = {}; _nCache = 0; tAgg.restart(); Qt.callLater(centraSeFuori) }
    // dove comincia ogni riga (null: da rifare); in un oggetto, perché chi
    // le legge in un binding non deve dipendere dalla memoria
    readonly property var _memo: ({ inizi: null })
    function inizi() {
        if (_memo.inizi) return _memo.inizi
        const t = te.text, l = [0]
        for (let i = t.indexOf("\n"); i >= 0; i = t.indexOf("\n", i + 1)) l.push(i + 1)
        return _memo.inizi = l
    }
    // quante righe ha il testo
    function quanteRighe() { return avvolgi ? inizi().length : te.lineCount }
    property int nRighe: 1
    // la posizione in cui comincia la riga n (da 0)
    function posRiga(n) { return avvolgi ? inizi()[Math.max(0, Math.min(n, inizi().length - 1))] : te.positionAt(0, n * lh + lh / 2) }
    // la riga (da 0) di una posizione
    function rigaDi(p) {
        if (!avvolgi) return Math.round(te.positionToRectangle(p).y / lh)
        const l = inizi()
        let lo = 0, hi = l.length
        while (lo < hi) { const h = (lo + hi) >> 1; if (l[h] <= p) lo = h + 1; else hi = h }
        return lo - 1
    }
    // dove sta la riga n, nelle coordinate del campo (n = quante: la fine)
    function yRiga(n) {
        if (!avvolgi) return n * lh
        return n >= inizi().length ? te.contentHeight : te.positionToRectangle(inizi()[Math.max(0, n)]).y
    }
    // la riga a una y, con la frazione
    function rigaAllaY(y) {
        if (!avvolgi) return Math.max(0, Math.min(te.lineCount, y / lh))
        if (y >= te.contentHeight) return inizi().length
        const n = rigaDi(te.positionAt(0, Math.max(0, y))), a = yRiga(n), b = yRiga(n + 1)
        return n + Math.max(0, Math.min(1, (y - a) / Math.max(1, b - a)))
    }
    // le righe sullo schermo: riga del testo n, colonne [c0, c1) di quella
    function visive() {
        const I = inizi(), out = [], tot = te.lineCount
        for (let k = Math.min(prima, tot - 1); k <= Math.min(ultima, tot - 1); k++) {
            const p = te.positionAt(0, k * lh + lh / 2), n = rigaDi(p)
            const dopo = k + 1 < tot ? te.positionAt(0, (k + 1) * lh + lh / 2) : te.length
            const fine = n + 1 < I.length ? I[n + 1] - 1 : te.length
            out.push({ n: n, da: I[n], c0: p - I[n], c1: Math.max(p, Math.min(dopo, fine)) - I[n], fine: fine })
        }
        return out
    }
    property string numeri: ""         // i numeri di riga con l'a capo
    // la larghezza segue la finestra solo se la scheda si vede: rifare gli a
    // capo di tutte le schede a ogni passo del ridimensionamento costa
    property real _larga: 100
    function _allarga() { if (visible && fl.width > 0) _larga = fl.width - margine * 2 }
    readonly property int corpo: Core.ui.font_size || 15
    signal cursoreSpostato()
    signal preso()                     // il fuoco è arrivato qui
    signal scorso()                    // la vista si è mossa
    readonly property alias vista: fl
    readonly property real alto: fl.height
    signal testoCambiato()
    signal menuChiesto(real x, real y)
    // le occorrenze trovate: [{ s, e }], in ordine, e quella corrente
    property var trovate: []
    property int trovata: -1
    onTrovateChanged: tEvid.restart()
    onTrovataChanged: tEvid.restart()

    function prendiFuoco() { te.forceActiveFocus() }
    // nuovo testo (aprire, ricaricare): il cursore resta dov'era se si può
    function carica(testo, tieni) {
        const pos = te.cursorPosition, y = fl.contentY
        _caricando = true
        te.text = testo
        salvato = testo
        _visto = te.text
        _modificato = false
        _caricando = false
        _righe = []
        _stati = [""]
        _cache = {}
        _nCache = 0
        _memo.inizi = null
        _allarga()
        aggiorna()
        if (tieni) { te.cursorPosition = Math.min(pos, te.length); fl.contentY = Math.min(y, Math.max(0, fl.contentHeight - fl.height)) }
        else { te.cursorPosition = 0; fl.contentY = 0; fl.contentX = 0 }
        // ricerca, confronto e anteprima lo rileggono
        if (trovate.length) { trovate = []; trovata = -1 }
        testoCambiato()
    }
    function segnaSalvato(testo) { salvato = testo; _modificato = te.text !== salvato }
    // cambiati fine riga o codifica: c'è da salvare anche con lo stesso testo
    function segnaDaSalvare() { salvato = "\u0000"; _modificato = true }
    function vaiAllaRiga(n, col, senzaFuoco) {
        const r = te.text.split("\n", n)
        let p = 0
        for (let i = 0; i < n - 1 && i < r.length; i++) p += r[i].length + 1
        p = Math.min(p, te.length)
        if (col > 1) {
            const fine = te.text.indexOf("\n", p)
            p = Math.min(p + col - 1, fine < 0 ? te.length : fine)
        }
        te.cursorPosition = p
        centra()
        if (!senzaFuoco) te.forceActiveFocus()
    }
    function centra() {
        const r = te.cursorRectangle
        fl.contentY = Math.max(0, Math.min(fl.contentHeight - fl.height, r.y + te.y - fl.height / 3))
    }
    // riga e colonna del cursore (da 1)
    readonly property int riga: _riga
    readonly property int colonna: _colonna
    property int _riga: 1
    property int _colonna: 1
    // senza te.text (che copierebbe tutto il testo): posizioni dal layout,
    // le righe non vanno mai a capo
    function inizioRiga(p) {
        for (let n = 512; ; n *= 8) {
            const da = Math.max(0, p - n)
            const i = te.getText(da, p).lastIndexOf("\n")
            if (i >= 0) return da + i + 1
            if (da === 0) return 0
        }
    }
    function fineRiga(p) {
        for (let n = 512; ; n *= 8) {
            const a = Math.min(te.length, p + n)
            const i = te.getText(p, a).indexOf("\n")
            if (i >= 0) return p + i
            if (a === te.length) return a
        }
    }
    function colonnaDi(da, p) {
        const s = te.getText(da, p)
        let col = 0
        for (let i = 0; i < s.length; i++) col = s[i] === "\t" ? col + tab - col % tab : col + 1
        return col
    }
    function _posizione() {
        const p = te.cursorPosition
        _riga = rigaDi(p) + 1
        _colonna = colonnaDi(inizioRiga(p), p) + 1
        cursoreSpostato()
    }

    // --- misure ---------------------------------------------------------------------
    FontMetrics { id: fm; font: te.font }
    readonly property real lh: te.lineCount > 0 && te.contentHeight > 0 ? te.contentHeight / te.lineCount : fm.height
    // la larghezza di un carattere come la disegna il testo (FontMetrics a
    // volte risolve un altro carattere)
    readonly property real cw: misura.implicitWidth > 0 ? misura.implicitWidth / 20 : fm.averageCharacterWidth
    Text { id: misura; visible: false; font: te.font; textFormat: Text.PlainText; text: "MMMMMMMMMMMMMMMMMMMM" }
    readonly property int prima: Math.max(0, Math.floor((fl.contentY - te.y) / lh))
    readonly property int ultima: Math.min(te.lineCount - 1, Math.ceil((fl.contentY - te.y + fl.height) / lh))

    // --- colori -------------------------------------------------------------------------
    property var _righe: []
    property var _stati: [""]          // stato all'inizio di ogni riga calcolata
    property var _cache: ({})
    property int _nCache: 0
    property string html: ""
    property int htmlDa: 0
    // il testo è cambiato: righe nuove e stati validi fino alla prima riga diversa
    function aggiorna() {
        tEvid.restart()
        nRighe = quanteRighe()
        if (te.length > limiteColori) { _righe = []; _stati = [""]; disegna(); return }
        const nuove = te.text.split("\n")
        const vecchie = _righe
        let d = 0
        const n = Math.min(nuove.length, vecchie.length)
        while (d < n && nuove[d] === vecchie[d]) d++
        if (segnalibri.length && vecchie.length && nuove.length !== vecchie.length) {
            // i segnalibri seguono le loro righe: quelli sotto la modifica
            // scorrono, quelli delle righe tolte spariscono
            const delta = nuove.length - vecchie.length
            let coda = 0
            while (coda < n - d && nuove[nuove.length - 1 - coda] === vecchie[vecchie.length - 1 - coda]) coda++
            const inizioCoda = vecchie.length - coda, l = []
            for (const x of segnalibri) {
                const y = x - 1 >= inizioCoda ? x + delta : x - 1 <= d ? x : Math.min(x, inizioCoda + delta)
                if (y >= 1 && y <= nuove.length && l.indexOf(y) < 0 && (x - 1 >= inizioCoda || x - 1 <= d || delta >= 0)) l.push(y)
            }
            segnalibri = l
        }
        _righe = nuove
        if (_stati.length > d + 1) _stati.length = d + 1
        disegna()
    }
    // l'HTML delle righe visibili
    function disegna() {
        if (avvolgi) { avvolto(); return }
        if (!colori) { semplice(); return }
        const righe = _righe
        if (righe.length === 0) return
        const da = Math.min(prima, righe.length - 1), a = Math.min(ultima, righe.length - 1)
        const st = _stati
        for (let i = st.length - 1; i < da; i++) st.push(Sintassi.statoDopo(lingua, righe[i], st[i]))
        const out = []
        let s = st[da]
        for (let i = da; i <= a; i++) {
            const r = Sintassi.espandi(righe[i], tab)
            const k = lingua + "\u0001" + s + "\u0001" + r
            let h = _cache[k]
            if (h === undefined) {
                h = Sintassi.html(lingua, r, s, Core.colori)
                if (++_nCache > 4000) { _cache = {}; _nCache = 0 }
                _cache[k] = h
            }
            out.push(h.html)
            s = h.stato
            if (i + 1 === st.length) st.push(s)
        }
        htmlDa = da
        html = '<div style="white-space:pre">' + out.join("<br>") + "</div>"
    }
    // a fine evento (più cambi insieme = un solo ricalcolo); Timer e non
    // Qt.callLater: muoiono con la scheda
    Timer { id: tPos; interval: 0; onTriggered: ed._posizione() }
    Timer { id: tAgg; interval: 0; onTriggered: ed.aggiorna() }
    Timer { id: tDis; interval: 0; onTriggered: ed.disegna() }
    // con l'a capo: ogni riga dello schermo è una fetta di una riga del testo
    function avvolto() {
        if (te.lineCount === 0) { html = ""; numeri = ""; return }
        const righe = visive(), out = [], num = [], st = _stati
        let n = -1, pz = null
        for (const v of righe) {
            if (v.n !== n) {
                n = v.n
                const r = te.getText(v.da, v.fine)
                let s = ""
                if (colori) {
                    for (let i = st.length - 1; i < n && i < _righe.length; i++) st.push(Sintassi.statoDopo(lingua, _righe[i], st[i]))
                    s = st[n] || ""
                }
                const k = lingua + "\u0001" + s + "\u0001" + r
                pz = _cache[k]
                if (pz === undefined) {
                    pz = colori ? Sintassi.pezzi(lingua, r, Sintassi.daStr(s)).pezzi : [["", r]]
                    if (++_nCache > 4000) { _cache = {}; _nCache = 0 }
                    _cache[k] = pz
                }
            }
            out.push(Sintassi.fetta(pz, v.c0, v.c1, tab, Core.colori))
            num.push(v.c0 === 0 ? v.n + 1 : "")
        }
        htmlDa = Math.min(prima, te.lineCount - 1)
        html = '<div style="white-space:pre">' + out.join("<br>") + "</div>"
        numeri = num.join("\n")
    }
    // senza colori: solo le righe visibili, prese dal campo (la fine
    // dell'ultima non con positionAt e una x enorme: Qt va fuori dai numeri e
    // dà l'inizio, e l'ultima riga del testo non si vedeva)
    function semplice() {
        if (te.lineCount === 0) { html = ""; return }
        const da = Math.min(prima, te.lineCount - 1), a = Math.min(ultima, te.lineCount - 1)
        const p0 = te.positionAt(0, da * lh + lh / 2), p1 = fineRiga(te.positionAt(0, a * lh + lh / 2))
        const righe = te.getText(p0, p1).split("\n")
        htmlDa = da
        html = '<div style="white-space:pre">' + righe.map(r => Sintassi.esc(Sintassi.espandi(r, tab))).join("<br>") + "</div>"
    }
    onPrimaChanged: { tDis.restart(); tEvid.restart() }
    onUltimaChanged: { tDis.restart(); tEvid.restart() }
    onVisibleChanged: if (visible) { _allarga(); tDis.restart(); tEvid.restart() }
    onLinguaChanged: { _cache = {}; _nCache = 0; _stati = [""]; _righe = []; tAgg.restart() }
    onTabChanged: { _cache = {}; _nCache = 0; tDis.restart() }
    onColoriChanged: tAgg.restart()
    Connections { target: Core; function onColoriChanged() { ed._cache = {}; ed._nCache = 0; tDis.restart() } }

    // --- evidenze: occorrenze, parola selezionata, parentesi, spazi -----------------------
    property var differenze: []        // dal confronto: [{ i, da, a, tipo, pezzi: [[riga, c0, c1]] }], righe da 0, [da, a)
    property int differenza: -1        // quella corrente
    onDifferenzeChanged: tEvid.restart()
    onDifferenzaChanged: tEvid.restart()
    property var fasce: []             // le differenze visibili: [{ y, h, tipo }]
    property int rigaA: 0              // prima e ultima riga del testo sullo schermo
    property int rigaB: 0
    function coloreDiff(t) { return t === "aggiunto" ? "#3ddc84" : t === "tolto" ? Core.c.critical : Core.c.accent }
    property var evidenze: []          // [{ x, y, w, tipo }] tipo: trovata, qui, parola, parentesi
    property string segni: ""          // spazi e tab visibili, una riga per riga
    property int segniDa: 0
    readonly property bool conSegni: !!Core.ui.whitespace
    readonly property bool conParole: Core.ui.highlight_word !== false
    onConSegniChanged: tEvid.restart()
    onConParoleChanged: tEvid.restart()
    Timer { id: tEvid; interval: 0; onTriggered: ed.evidenzia() }
    // i rettangoli di un pezzo di testo, uno per riga
    function _rettangoli(out, da, a, tipo, p0, p1) {
        if (da === a) { const q = te.positionToRectangle(da); out.push({ x: q.x - 1, y: q.y, w: 3, tipo: tipo }); return }
        let p = Math.max(da, p0)
        while (p < a && p <= p1) {
            const q = te.positionToRectangle(p)
            let f = Math.min(a, fineRiga(p))
            if (avvolgi && q.y + lh * 1.5 < te.contentHeight) {
                // la riga sullo schermo finisce prima
                const dopo = te.positionAt(0, q.y + lh * 1.5)
                if (dopo > p && dopo < f) {
                    const u = te.positionToRectangle(dopo - 1)
                    out.push({ x: q.x, y: q.y, w: Math.max(3, u.x + cw - q.x), tipo: tipo })
                    p = dopo
                    continue
                }
            }
            const z = te.positionToRectangle(f)
            out.push({ x: q.x, y: q.y, w: Math.max(3, z.x - q.x + (f < a ? cw / 2 : 0)), tipo: tipo })
            p = f + 1
        }
    }
    function evidenzia() {
        if (!visible) return
        const out = []
        if (te.lineCount === 0 || te.length === 0 && !differenze.length) { evidenze = out; fasce = []; segni = ""; return }
        const da = Math.min(prima, te.lineCount - 1), a = Math.min(ultima, te.lineCount - 1)
        const p0 = te.positionAt(0, da * lh + lh / 2), p1 = avvolgi ? (a + 1 < te.lineCount ? te.positionAt(0, (a + 1) * lh + lh / 2) : te.length) : fineRiga(te.positionAt(0, a * lh + lh / 2))
        const n0 = rigaDi(p0), n1 = rigaDi(p1)
        rigaA = n0; rigaB = n1
        // le differenze con l'altro testo
        const fs = []
        for (const d of differenze) {
            if (d.da > n1 + 1) break
            if (d.a < n0) continue
            const y = yRiga(d.da)
            fs.push({ y: y, h: yRiga(d.a) - y, tipo: d.tipo, qui: d.i === differenza })
            for (const c of d.pezzi) if (c[0] >= n0 && c[0] <= n1) {
                const q = posRiga(c[0])
                if (q + c[2] <= te.length) _rettangoli(out, q + c[1], q + c[2], d.tipo === "cambiato" ? "diff" : d.tipo, p0, p1)
            }
        }
        fasce = fs
        const l = trovate
        if (l.length) {
            let lo = 0, hi = l.length
            while (lo < hi) { const h = (lo + hi) >> 1; if (l[h].e < p0) lo = h + 1; else hi = h }
            for (let i = lo; i < l.length && l[i].s <= p1 && out.length < 600; i++)
                if (l[i].e <= te.length) _rettangoli(out, l[i].s, l[i].e, i === trovata ? "qui" : "trovata", p0, p1)
        } else if (conParole && te.selectionEnd - te.selectionStart > 1 && te.selectionEnd - te.selectionStart < 100) {
            const w = te.getText(te.selectionStart, te.selectionEnd), parola = /^[\w\u00c0-\uffff]+$/
            if (parola.test(w)) {
                const t = te.getText(p0, p1)
                for (let i = t.indexOf(w); i >= 0 && out.length < 300; i = t.indexOf(w, i + w.length)) {
                    if (p0 + i === te.selectionStart) continue
                    if (i > 0 && parola.test(t[i - 1]) || i + w.length < t.length && parola.test(t[i + w.length])) continue
                    _rettangoli(out, p0 + i, p0 + i + w.length, "parola", p0, p1)
                }
            }
        }
        const par = te.selectionStart === te.selectionEnd ? parentesi() : null
        if (par) for (const x of par) if (x >= p0 && x <= p1) _rettangoli(out, x, x + 1, "parentesi", p0, p1)
        evidenze = out
        if (conSegni) {
            segniDa = da
            segni = (avvolgi ? visive().map(v => te.getText(v.da + v.c0, v.da + v.c1)) : te.getText(p0, p1).split("\n")).map(r => {
                let o = ""
                for (const c of r) {
                    if (c === "\t") { const n = tab - o.length % tab; o += "→" + " ".repeat(n - 1) }
                    else o += c === " " ? "·" : " "
                }
                return o
            }).join("\n")
        } else if (segni) segni = ""
    }
    // la parentesi accanto al cursore e la sua corrispondente: [p, q] o null
    function parentesi() {
        const p = te.cursorPosition, qui = te.getText(Math.max(0, p - 1), Math.min(te.length, p + 1))
        const coppie = "()[]{}"
        let c = -1
        // prima quella dopo il cursore, poi quella prima
        for (const q of p > 0 ? [p, p - 1] : [p]) {
            const ch = qui[q - Math.max(0, p - 1)]
            if (ch && coppie.indexOf(ch) >= 0) { c = q; break }
        }
        if (c < 0) return null
        const ch = te.getText(c, c + 1), k = coppie.indexOf(ch), altra = coppie[k ^ 1], avanti = k % 2 === 0
        const max = 100000
        let n = 0
        if (avanti) {
            const t = te.getText(c, Math.min(te.length, c + max))
            for (let i = 0; i < t.length; i++) { if (t[i] === ch) n++; else if (t[i] === altra && --n === 0) return [c, c + i] }
        } else {
            const da = Math.max(0, c + 1 - max), t = te.getText(da, c + 1)
            for (let i = t.length - 1; i >= 0; i--) { if (t[i] === ch) n++; else if (t[i] === altra && --n === 0) return [c, da + i] }
        }
        return null
    }
    function vaiParentesi() { const p = parentesi(); if (p) { te.cursorPosition = p[1]; centraSeFuori() } }

    // --- segnalibri (righe da 1) ------------------------------------------------------------
    property var segnalibri: []
    function segna(r) { segnalibri = segnalibri.indexOf(r) >= 0 ? segnalibri.filter(x => x !== r) : segnalibri.concat([r]).sort((a, b) => a - b) }
    function vaiSegnalibro(avanti) {
        const l = segnalibri
        if (!l.length) return
        const r = avanti ? l.find(x => x > riga) : l.slice().reverse().find(x => x < riga)
        vaiAllaRiga(r || (avanti ? l[0] : l[l.length - 1]))
    }

    // --- numeri di riga -------------------------------------------------------------------
    Rectangle {
        id: bordo
        width: Math.max(3, String(ed.nRighe).length) * ed.cw + 22
        anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
        color: Core.c.surface
        clip: true
        Text {
            x: 0; width: parent.width - 12
            y: te.y + ed.prima * ed.lh - fl.contentY
            horizontalAlignment: Text.AlignRight
            textFormat: Text.PlainText
            font: te.font
            color: Core.alfa(Core.c.dim_text, 0.7)
            text: {
                if (ed.avvolgi) return ed.numeri
                const a = []
                for (let i = ed.prima; i <= ed.ultima; i++) a.push(i + 1)
                return a.join("\n")
            }
        }
        // la riga del cursore
        Text {
            x: 0; width: parent.width - 12
            y: te.y + rigaCorrente.y0 - fl.contentY
            horizontalAlignment: Text.AlignRight
            font: te.font
            color: Core.c.accent
            text: ed.riga
            Rectangle { anchors.fill: parent; anchors.rightMargin: -12; color: Core.c.surface; z: -1 }
        }
        Rectangle { anchors { right: parent.right; top: parent.top; bottom: parent.bottom } width: 1; color: Core.c.inactive_line }
        // i segnalibri
        Repeater {
            model: ed.segnalibri.filter(r => r - 1 >= ed.rigaA && r - 1 <= ed.rigaB)
            Rectangle {
                required property int modelData
                x: 2; width: 4; height: ed.lh - 4
                y: { ed.evidenze; return te.y + ed.yRiga(modelData - 1) - fl.contentY + 2 }
                color: Core.c.production
            }
        }
        // clic sui numeri: seleziona la riga; Ctrl+clic mette o toglie il
        // segnalibro
        MouseArea {
            anchors.fill: parent
            onPressed: ev => {
                const n = Math.max(0, Math.min(ed.quanteRighe() - 1, Math.floor(ed.rigaAllaY(ev.y + fl.contentY - te.y))))
                if (ev.modifiers & Qt.ControlModifier) { ed.segna(n + 1); return }
                const a = ed.posRiga(n)
                const b = ed.fineRiga(a)
                te.select(a, Math.min(te.length, b + 1))
                te.forceActiveFocus()
            }
        }
    }

    // le differenze lungo tutta l'altezza, accanto alla barra di scorrimento
    Repeater {
        model: ed.differenze.length <= 400 ? ed.differenze : []
        Rectangle {
            required property var modelData
            z: 40
            x: ed.width - 10; width: 9
            y: fl.height * modelData.da / Math.max(1, ed.nRighe)
            height: Math.max(2, fl.height * (modelData.a - modelData.da) / Math.max(1, ed.nRighe))
            color: Core.alfa(ed.coloreDiff(modelData.tipo), 0.6)
        }
    }

    // --- testo ---------------------------------------------------------------------------
    Flickable {
        BarraScorrimento { fuori: 1 }
        BarraScorrimento { orizzontale: true }
        id: fl
        anchors { left: bordo.right; right: parent.right; rightMargin: 11; top: parent.top; bottom: parent.bottom }
        onWidthChanged: ed._allarga()
        contentWidth: ed.avvolgi ? width : te.contentWidth + ed.margine * 2 <= width ? width : te.contentWidth + ed.margine * 2 + ed.cw * 4
        // in fondo mezza pagina libera (l'ultima riga non resta incollata al bordo)
        contentHeight: te.contentHeight + ed.margine * 2 <= height ? height : te.contentHeight + ed.margine + height / 2
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: false
        onContentYChanged: ed.scorso()
        // si apre un pannello: l'occorrenza trovata resta in vista
        onHeightChanged: if (ed.trovata >= 0) Qt.callLater(ed.centraSeFuori)
        property bool ferma: false     // durante una modifica: niente salti
        function assicura(r) {
            if (ferma) return
            const y = r.y + te.y
            if (y < contentY + 4) contentY = Math.max(0, y - 4)
            else if (y + r.height > contentY + height - 4) contentY = Math.min(Math.max(0, contentHeight - height), y + r.height - height + 4)
            const x = r.x + te.x
            if (x < contentX + ed.cw * 2) contentX = Math.max(0, x - ed.cw * 6)
            else if (x > contentX + width - ed.cw * 3) contentX = Math.min(Math.max(0, contentWidth - width), x - width + ed.cw * 8)
        }
        WheelHandler {
            // sotto Wayland Qt dà anche la rotella del mouse come touchpad
            acceptedDevices: PointerDevice.AllDevices
            onWheel: ev => {
                const dx = ev.pixelDelta.x !== 0 ? ev.pixelDelta.x : ev.angleDelta.x / 120 * 60
                let dy = ev.pixelDelta.y !== 0 ? ev.pixelDelta.y : ev.angleDelta.y / 120 * ed.lh * 3
                if (ev.modifiers & Qt.ControlModifier) {
                    Core.salvaUi("font_size", Math.max(8, Math.min(40, ed.corpo + (dy > 0 ? 1 : -1))))
                    return
                }
                if (ev.modifiers & Qt.ShiftModifier) { fl.contentX = Math.max(0, Math.min(fl.contentWidth - fl.width, fl.contentX - dy)); return }
                if (dx !== 0) fl.contentX = Math.max(0, Math.min(fl.contentWidth - fl.width, fl.contentX - dx))
                fl.contentY = Math.max(0, Math.min(fl.contentHeight - fl.height, fl.contentY - dy))
            }
        }
        // le righe diverse dall'altro testo; un filo dove di qua non c'è niente
        Repeater {
            model: ed.fasce
            Rectangle {
                required property var modelData
                x: 0; width: fl.contentWidth
                y: te.y + modelData.y - (modelData.h ? 0 : 1); height: Math.max(2, modelData.h)
                color: Core.alfa(ed.coloreDiff(modelData.tipo), modelData.h ? (modelData.qui ? 0.22 : 0.12) : 0.8)
            }
        }
        // la riga del cursore (con l'a capo, tutta)
        Rectangle {
            id: rigaCorrente
            readonly property real y0: { te.cursorRectangle; ed.nRighe; return ed.avvolgi ? ed.yRiga(ed.riga - 1) : te.cursorRectangle.y }
            x: 0; width: fl.contentWidth
            y: te.y + y0
            height: { y0; te.contentHeight; return ed.avvolgi ? Math.max(ed.lh, ed.yRiga(ed.riga) - y0) : ed.lh }
            color: Core.alfa(Core.c.accent, 0.05)
            visible: te.selectedText === ""
        }
        Repeater {
            model: ed.evidenze
            Rectangle {
                required property var modelData
                readonly property bool contorno: modelData.tipo === "qui" || modelData.tipo === "parentesi"
                x: te.x + modelData.x; y: te.y + modelData.y
                width: modelData.w; height: ed.lh
                color: modelData.tipo === "diff" || modelData.tipo === "aggiunto" || modelData.tipo === "tolto" ? Core.alfa(ed.coloreDiff(modelData.tipo), 0.35)
                     : modelData.tipo === "parola" ? Core.alfa(Core.c.accent, 0.16) : modelData.tipo === "parentesi" ? Core.alfa(Core.c.accent, 0.12)
                     : Core.alfa(Core.c.maintenance, modelData.tipo === "qui" ? 0.5 : 0.24)
                border.width: contorno ? 1 : 0
                border.color: modelData.tipo === "qui" ? Core.c.maintenance : Core.c.accent
            }
        }
        Text {
            visible: ed.conSegni && ed.segni !== ""
            x: te.x
            y: te.y + ed.segniDa * ed.lh
            textFormat: Text.PlainText
            font: te.font
            color: Core.alfa(Core.c.dim_text, 0.5)
            text: ed.segni
        }
        Text {
            id: coloriTesto
            x: te.x
            y: te.y + ed.htmlDa * ed.lh
            textFormat: Text.RichText
            font: te.font
            color: Core.c.text
            text: ed.html
        }
        Rectangle {
            x: te.x + te.cursorRectangle.x
            y: te.y + te.cursorRectangle.y
            width: 2; height: te.cursorRectangle.height
            color: Core.c.accent
            visible: te.activeFocus && te.selectedText === ""
            z: 2
        }
        TextEdit {
            id: te
            x: ed.margine; y: ed.margine
            // a passi: a ogni cambio di larghezza Qt rifà tutto il testo, e
            // scrivendo sulla riga più lunga cambierebbe a ogni tasto
            width: ed.avvolgi ? ed._larga : Math.max(Math.ceil(contentWidth / 2000) * 2000, fl.width - ed.margine * 2)
            onContentHeightChanged: if (ed.avvolgi) { tDis.restart(); tEvid.restart() }
            // fino in fondo alla vista: un clic sotto il testo va all'ultima riga
            height: Math.max(contentHeight, fl.height - ed.margine)
            textFormat: TextEdit.PlainText
            wrapMode: ed.avvolgi ? TextEdit.Wrap : TextEdit.NoWrap
            color: "transparent"
            selectedTextColor: "transparent"
            selectionColor: Core.alfa(Core.c.accent, 0.32)
            selectByMouse: true
            persistentSelection: true
            readOnly: ed.sola
            tabStopDistance: ed.cw * ed.tab
            font.family: Core.griglia.nome(Core.fontMono, ed.corpo); font.pixelSize: ed.corpo; font.hintingPreference: Core.griglia.nitido(Core.fontMono, ed.corpo); font.letterSpacing: Core.griglia.passo(Core.fontMono, ed.corpo)
            cursorVisible: false
            onCursorVisibleChanged: if (cursorVisible) Qt.callLater(() => te.cursorVisible = false)
            cursorDelegate: Item {}
            onActiveFocusChanged: if (activeFocus) ed.preso()
            onCursorRectangleChanged: { fl.assicura(cursorRectangle); tPos.restart() }
            onCursorPositionChanged: { tPos.restart(); tEvid.restart() }
            onSelectedTextChanged: tEvid.restart()
            onTextChanged: {
                ed._memo.inizi = null
                if (ed._caricando) return
                // TextEdit lo emette anche quando cambia solo la selezione
                const t = te.text
                if (t === ed._visto) return
                ed._visto = t
                tAgg.restart()
                tMod.restart()
                // le posizioni trovate non valgono più
                if (ed.trovate.length) { ed.trovate = []; ed.trovata = -1 }
                ed.testoCambiato()
            }
            TapHandler {
                acceptedButtons: Qt.RightButton
                onTapped: p => {
                    te.forceActiveFocus()
                    const q = te.positionAt(p.position.x, p.position.y)
                    // fuori dalla selezione: il cursore va lì
                    if (te.selectedText === "" || q < te.selectionStart || q > te.selectionEnd) te.cursorPosition = q
                    const w = te.mapToItem(ed, p.position.x, p.position.y)
                    ed.menuChiesto(w.x, w.y)
                }
            }
            Keys.onPressed: ev => ed.tasto(ev)
        }
    }
    // modificato: confronto con il salvato, poco dopo (undo fino al
    // salvataggio torna «non modificato»)
    Timer { id: tMod; interval: 150; onTriggered: ed._modificato = te.text !== ed.salvato }

    // --- modifiche con la tastiera ------------------------------------------------------
    readonly property string unRientro: spazi ? " ".repeat(tab) : "\t"
    // inizio e fine (esclusa) delle righe toccate dalla selezione
    function righeSelezione() {
        const t = te.text
        let a = te.selectionStart, b = te.selectionEnd
        if (b > a && t[b - 1] === "\n") b--
        const da = t.lastIndexOf("\n", a - 1) + 1
        let a2 = t.indexOf("\n", b)
        if (a2 < 0) a2 = t.length
        return [da, a2]
    }
    // scrive al posto della selezione, in un solo passo di Annulla (togliere
    // e inserire sarebbero due)
    function scrivi(t) {
        if (te.cursorSelection !== undefined && te.selectionStart !== te.selectionEnd) { te.cursorSelection.text = t; return }
        if (te.selectionStart !== te.selectionEnd) te.remove(te.selectionStart, te.selectionEnd)
        if (t) te.insert(te.cursorPosition, t)
    }
    // sostituisce un pezzo e riseleziona; la vista non si muove
    function sostituisci(da, a, nuovo, selDa, selA) {
        // solo la parte che cambia
        const v = te.getText(da, a)
        let i = 0, j = 0
        const n = Math.min(v.length, nuovo.length)
        while (i < n && v[i] === nuovo[i]) i++
        while (j < n - i && v[v.length - 1 - j] === nuovo[nuovo.length - 1 - j]) j++
        fl.ferma = true
        const y = fl.contentY, x = fl.contentX
        if (i < v.length - j || i < nuovo.length - j) {
            if (i === v.length - j) te.insert(da + i, nuovo.slice(i, nuovo.length - j))
            else { te.select(da + i, a - j); scrivi(nuovo.slice(i, nuovo.length - j)) }
        }
        if (selDa !== undefined) te.select(selDa, selA)
        else te.cursorPosition = da + nuovo.length
        fl.ferma = false
        fl.contentY = Math.max(0, Math.min(y, fl.contentHeight - fl.height)); fl.contentX = x
        fl.assicura(te.cursorRectangle)
    }
    // un pezzo cambiato in un altro, con la selezione (o il cursore) dov'era
    function cambia(da, a, nuovo) {
        const v = te.getText(da, a)
        if (nuovo === v) return false
        if (te.selectedText !== "") sostituisci(da, a, nuovo, da, da + nuovo.length)
        else {
            const r = rigaDi(te.cursorPosition), c = te.cursorPosition - inizioRiga(te.cursorPosition)
            sostituisci(da, a, nuovo)
            // la stessa riga, se c'è ancora
            const i = posRiga(Math.min(r, quanteRighe() - 1))
            te.cursorPosition = Math.min(i + c, fineRiga(i))
        }
        return true
    }
    // le righe selezionate, o tutte se non c'è selezione, passano per fn
    function suRighe(fn) {
        const [da, a] = te.selectedText === "" ? [0, te.length] : righeSelezione()
        const righe = te.getText(da, a).split("\n")
        // l'a capo in fondo al file resta in fondo
        const coda = te.selectedText === "" && righe.length > 1 && righe[righe.length - 1] === ""
        if (coda) righe.pop()
        const out = fn(righe)
        return cambia(da, a, out.join("\n") + (coda ? "\n" : ""))
    }
    function ordina(come) {
        suRighe(l => {
            const num = x => { const m = /-?\d+(?:[.,]\d+)?/.exec(x); return m ? Number(m[0].replace(",", ".")) : Infinity }
            const f = come === "numeri" ? (a, b) => { const x = num(a[0]), y = num(b[0]); return x === y ? a[1] - b[1] : x < y ? -1 : 1 }
                    : (a, b) => (a[0].localeCompare(b[0]) || a[1] - b[1]) * (come === "indietro" ? -1 : 1)
            return l.map((x, i) => [x, i]).sort(f).map(x => x[0])
        })
    }
    function inverti() { suRighe(l => l.reverse()) }
    function togliDoppie() { suRighe(l => { const v = new Set(); return l.filter(x => v.has(x) ? false : (v.add(x), true)) }) }
    function togliVuote() { suRighe(l => l.filter(x => /\S/.test(x))) }
    function togliSpaziFine() { suRighe(l => l.map(x => x.replace(/[ \t]+$/, ""))) }
    function tabInSpazi() { suRighe(l => l.map(x => Sintassi.espandi(x, tab))) }
    function spaziInTab() {
        suRighe(l => l.map(x => {
            const r = /^[ \t]*/.exec(x)[0], n = Sintassi.espandi(r, tab).length
            return "\t".repeat(Math.floor(n / tab)) + " ".repeat(n % tab) + x.slice(r.length)
        }))
    }
    function unisciRighe() {
        let [da, a] = righeSelezione()
        // una riga sola: con quella dopo
        if (te.getText(da, a).indexOf("\n") < 0) { if (a >= te.length) return; a = fineRiga(a + 1) }
        const l = te.getText(da, a).split("\n")
        const nuovo = l.map((x, i) => i ? x.replace(/^\s+/, "") : x.replace(/\s+$/, "")).filter((x, i) => i === 0 || x !== "").join(" ")
        sostituisci(da, a, nuovo, da + nuovo.length, da + nuovo.length)
    }
    // la selezione, o la parola sotto il cursore
    function maiuscole(come) {
        if (te.selectedText === "") te.selectWord()
        const da = te.selectionStart, a = te.selectionEnd
        if (da === a) return
        const v = te.getText(da, a)
        const nuovo = come === "su" ? v.toUpperCase() : come === "giu" ? v.toLowerCase()
            : come === "inverti" ? Array.from(v).map(c => c === c.toUpperCase() ? c.toLowerCase() : c.toUpperCase()).join("")
            : v.toLowerCase().replace(/(^|[^a-z0-9\u00c0-\u024f'’])([a-z\u00df-\u024f])/g, (m, p, c) => p + c.toUpperCase())
        sostituisci(da, a, nuovo, da, da + nuovo.length)
    }
    // editor di colonna: lo stesso testo, o numeri che crescono, alla colonna
    // del cursore in tutte le righe selezionate
    function colonnaTesto(o) {
        const [da, a] = righeSelezione()
        const col = colonnaDi(inizioRiga(te.selectionStart), te.selectionStart)
        const righe = te.getText(da, a).split("\n")
        const ultimo = o.numeri ? o.da + o.passo * (righe.length - 1) : 0
        const cifre = o.zeri ? Math.max(String(Math.abs(o.da)).length, String(Math.abs(ultimo)).length) : 0
        const out = righe.map((r, i) => {
            const n = o.da + o.passo * i
            const t = o.numeri ? (n < 0 ? "-" : "") + String(Math.abs(n)).padStart(cifre, "0") : o.testo
            let c = 0, k = 0
            while (k < r.length && c < col) { c = r[k] === "\t" ? c + tab - c % tab : c + 1; k++ }
            return r.slice(0, k) + " ".repeat(Math.max(0, col - c)) + t + r.slice(k)
        }).join("\n")
        sostituisci(da, a, out, da, da + out.length)
    }
    function rientra(avanti) {
        const [da, a] = righeSelezione()
        const righe = te.text.slice(da, a).split("\n")
        const out = righe.map(r => {
            if (avanti) return r === "" && righe.length > 1 ? r : ed.unRientro + r
            if (r[0] === "\t") return r.slice(1)
            const m = /^ */.exec(r)[0].length
            return r.slice(Math.min(m, ed.tab))
        })
        const nuovo = out.join("\n")
        if (nuovo !== te.text.slice(da, a)) sostituisci(da, a, nuovo, da, da + nuovo.length)
    }
    function commenta() {
        const c = Sintassi.commento(lingua)
        if (!c) return
        const [da, a] = righeSelezione()
        const righe = te.text.slice(da, a).split("\n")
        const piene = righe.filter(r => /\S/.test(r))
        const tutte = piene.length > 0 && piene.every(r => r.replace(/^\s+/, "").startsWith(c))
        // rientro comune: il commento va lì
        let min = 1e9
        for (const r of piene) min = Math.min(min, /^[ \t]*/.exec(r)[0].length)
        const out = righe.map(r => {
            if (!/\S/.test(r)) return r
            if (tutte) {
                const i = r.indexOf(c)
                return r.slice(0, i) + r.slice(i + c.length + (r[i + c.length] === " " ? 1 : 0))
            }
            return r.slice(0, min) + c + " " + r.slice(min)
        })
        const nuovo = out.join("\n")
        sostituisci(da, a, nuovo, da, da + nuovo.length)
    }
    function duplica() {
        if (te.selectedText !== "") {
            const s = te.selectedText, b = te.selectionEnd
            te.insert(b, s)
            te.select(b, b + s.length)
            return
        }
        const [da, a] = righeSelezione()
        const r = te.text.slice(da, a)
        const col = te.cursorPosition - da
        te.insert(a, "\n" + r)
        te.cursorPosition = a + 1 + col
    }
    // --- per il confronto: righe intere, da 0, [da, a)
    function righe(da, a) {
        if (a <= da) return []
        const p = posRiga(da)
        return te.getText(p, a >= quanteRighe() ? te.length : posRiga(a) - 1).split("\n")
    }
    function sostituisciRighe(da, a, nuove) {
        const n = quanteRighe(), t = nuove.join("\n")
        if (a > da) {
            const p = posRiga(da), f = a >= n ? te.length : posRiga(a) - 1
            if (nuove.length) sostituisci(p, f, t)
            // via le righe: con un a capo
            else if (a < n) sostituisci(p, f + 1, "")
            else sostituisci(Math.max(0, p - 1), f, "")
        } else if (nuove.length) {
            if (da < n) sostituisci(posRiga(da), posRiga(da), t + "\n")
            else sostituisci(te.length, te.length, "\n" + t)
        }
        te.cursorPosition = posRiga(Math.min(da, quanteRighe() - 1))
    }
    // copia e taglia: senza selezione, tutta la riga
    function copia() { if (te.selectedText !== "") te.copy(); else Quickshell.clipboardText = _rigaIntera()[2] }
    function taglia() {
        if (ed.sola) return
        if (te.selectedText !== "") { te.cut(); return }
        const [da, a, t] = _rigaIntera()
        Quickshell.clipboardText = t
        // l'ultima riga: con l'a capo che la precede
        sostituisci(a === te.length && da > 0 && t[t.length - 1] !== "\n" ? da - 1 : da, a, "")
    }
    function incolla() { if (!ed.sola) te.paste() }
    function _rigaIntera() {
        const da = inizioRiga(te.cursorPosition), f = fineRiga(te.cursorPosition), a = Math.min(te.length, f + 1)
        const t = te.getText(da, a)
        return [da, a, t || "\n"]
    }
    function cancellaRiga() {
        const [da, a] = righeSelezione()
        const fine = a < te.length ? a + 1 : a
        const inizio = fine === a && da > 0 ? da - 1 : da
        te.remove(inizio, fine)
        te.cursorPosition = Math.min(inizio === da ? da : inizio + 1, te.length)
    }
    function spostaRighe(su) {
        const [da, a] = righeSelezione()
        const t = te.text
        if (su && da === 0) return
        if (!su && a >= t.length) return
        const blocco = t.slice(da, a)
        const sel = [te.selectionStart - da, te.selectionEnd - da, te.cursorPosition - da]
        if (su) {
            const pda = t.lastIndexOf("\n", da - 2) + 1
            const sopra = t.slice(pda, da - 1)
            sostituisci(pda, a, blocco + "\n" + sopra)
            te.select(pda + sel[0], pda + sel[1])
        } else {
            let pa = t.indexOf("\n", a + 1)
            if (pa < 0) pa = t.length
            const sotto = t.slice(a + 1, pa)
            sostituisci(da, pa, sotto + "\n" + blocco)
            const nda = da + sotto.length + 1
            te.select(nda + sel[0], nda + sel[1])
        }
    }
    function aCapo() {
        const p = te.selectionStart
        const da = inizioRiga(p)
        const riga = te.getText(da, p)
        let r = /^[ \t]*/.exec(riga)[0]
        // se il cursore è dentro il rientro, il rientro è solo fino al cursore
        const prima = riga.replace(/\s+$/, "")
        const ultimo = prima[prima.length - 1]
        if (ultimo === "{" || ultimo === "[" || ultimo === "(" ||
            (ultimo === ":" && (lingua === "python" || lingua === "yaml")) ||
            (lingua === "sh" && /\b(then|do|else)$/.test(prima)))
            r += ed.unRientro
        // tra parentesi aperta e chiusa: la chiusa scende di una riga
        const dopo = te.getText(te.selectionEnd, te.selectionEnd + 1)
        if ((ultimo === "{" && dopo === "}") || (ultimo === "[" && dopo === "]") || (ultimo === "(" && dopo === ")")) {
            const base = /^[ \t]*/.exec(riga)[0]
            scrivi("\n" + r + "\n" + base)
            te.cursorPosition = p + 1 + r.length
            return
        }
        scrivi("\n" + r)
    }
    function home(shift) {
        const p = te.cursorPosition
        const da = inizioRiga(p)
        const primo = da + /^[ \t]*/.exec(te.getText(da, fineRiga(p)))[0].length
        const dove = p === primo ? da : primo
        if (shift) te.moveCursorSelection(dove, TextEdit.SelectCharacters)
        else te.cursorPosition = dove
    }
    function tasto(ev) {
        const ctrl = ev.modifiers & Qt.ControlModifier, shift = ev.modifiers & Qt.ShiftModifier, alt = ev.modifiers & Qt.AltModifier
        // i tasti di TextEdit che qui fanno altro (Ctrl+D, Ctrl+U…) vanno
        // presi prima di lui: per questo stanno qui e non fra le scorciatoie
        if (ctrl && !shift && !alt && ev.key === Qt.Key_B) { vaiParentesi(); ev.accepted = true; return }
        if (ctrl && !shift && !alt && (ev.key === Qt.Key_C || ev.key === Qt.Key_Insert)) { copia(); ev.accepted = true; return }
        if (ed.sola) return
        if (ctrl && !shift && !alt && ev.key === Qt.Key_X) { taglia(); ev.accepted = true; return }
        if (ev.key === Qt.Key_Tab && !ctrl) {
            if (te.selectedText.indexOf("\n") >= 0) rientra(true)
            else if (spazi) {
                const p = te.selectionStart
                const col = colonnaDi(inizioRiga(p), p)
                scrivi(" ".repeat(tab - col % tab))
            } else scrivi("\t")
            ev.accepted = true
        } else if (ev.key === Qt.Key_Backtab) {
            rientra(false); ev.accepted = true
        } else if ((ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) && !ctrl && !alt) {
            aCapo(); ev.accepted = true
        } else if (ev.key === Qt.Key_Backspace && !ctrl && spazi && te.selectedText === "") {
            // nel rientro di spazi: indietro fino alla tabulazione
            const p = te.cursorPosition
            const prima = te.getText(inizioRiga(p), p)
            if (prima.length > 0 && /^ +$/.test(prima)) {
                const n = (prima.length - 1) % tab + 1
                te.remove(p - n, p)
                ev.accepted = true
            }
        } else if (ev.key === Qt.Key_Home && !ctrl) {
            home(shift); ev.accepted = true
        } else if (ctrl && (ev.key === Qt.Key_Slash || ev.key === Qt.Key_Colon && shift)) {
            commenta(); ev.accepted = true
        } else if (ctrl && !shift && ev.key === Qt.Key_D) {
            duplica(); ev.accepted = true
        } else if (ctrl && shift && ev.key === Qt.Key_K) {
            cancellaRiga(); ev.accepted = true
        } else if (alt && (ev.key === Qt.Key_Up || ev.key === Qt.Key_Down)) {
            spostaRighe(ev.key === Qt.Key_Up); ev.accepted = true
        } else if (ctrl && !alt && ev.key === Qt.Key_U) {
            maiuscole(shift ? "su" : "giu"); ev.accepted = true
        } else if (ctrl && !alt && !shift && ev.key === Qt.Key_J) {
            unisciRighe(); ev.accepted = true
        } else if (ctrl && !alt && !shift && ev.key === Qt.Key_Y) {
            te.redo(); ev.accepted = true
        }
    }

    // --- per la ricerca (Ricerca.qml) --------------------------------------------------------
    function scegli(da, a) {
        te.select(Math.min(da, te.length), Math.min(a, te.length))
        centraSeFuori()
    }
    function centraSeFuori() {
        const r = te.cursorRectangle
        const y = r.y + te.y
        if (y < fl.contentY || y + r.height > fl.contentY + fl.height) centra()
    }
    // sostituisce le occorrenze l ([{ s, e, r }], in ordine): quante
    function applica(l) {
        if (!l.length) return 0
        const da = l[0].s, a = l[l.length - 1].e, t = te.getText(da, a)
        const out = []
        let q = da, pos = te.cursorPosition, sposta = 0
        for (const x of l) {
            out.push(t.slice(q - da, x.s - da), x.r)
            if (x.e <= pos) sposta += x.r.length - (x.e - x.s)
            else if (x.s < pos) sposta += x.s - pos
            q = x.e
        }
        sostituisci(da, a, out.join(""))
        te.cursorPosition = Math.max(0, Math.min(pos + sposta, te.length))
        return l.length
    }
}
