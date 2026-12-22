// Core:Edit — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Il testo di una scheda. Niente a capo automatico: le righe vanno avanti a
// destra (si scorre con Maiusc+rotella), così ogni riga è alta uguale e i
// colori si fanno solo per le righe che si vedono:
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
// Ctrl+Maiusc+K cancella la riga, Alt+↑ Alt+↓ spostano le righe.
import QtQuick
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
    readonly property int limiteColori: 2 << 20
    // colori della sintassi; senza (testo semplice o file grande) il testo
    // si disegna lo stesso sopra, senza colori: il campo resta sempre
    // trasparente (cambiargli colore lascia la prima riga col colore vecchio)
    readonly property bool colori: te.length <= limiteColori && lingua !== "testo"
    readonly property int margine: 10
    readonly property int corpo: Core.ui.font_size || 15
    signal cursoreSpostato()

    function prendiFuoco() { te.forceActiveFocus() }
    // nuovo testo (aprire, ricaricare): il cursore resta dov'era se si può
    function carica(testo, tieni) {
        const pos = te.cursorPosition, y = fl.contentY
        _caricando = true
        te.text = testo
        salvato = testo
        _modificato = false
        _caricando = false
        _righe = []
        _stati = [""]
        _cache = {}
        _nCache = 0
        aggiorna()
        if (tieni) { te.cursorPosition = Math.min(pos, te.length); fl.contentY = Math.min(y, Math.max(0, fl.contentHeight - fl.height)) }
        else { te.cursorPosition = 0; fl.contentY = 0; fl.contentX = 0 }
    }
    function segnaSalvato(testo) { salvato = testo; _modificato = te.text !== salvato }
    function vaiAllaRiga(n, col) {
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
        te.forceActiveFocus()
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
        _riga = Math.round(te.cursorRectangle.y / lh) + 1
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
        if (!colori) { _righe = []; _stati = [""]; disegna(); return }
        const nuove = te.text.split("\n")
        const vecchie = _righe
        let d = 0
        const n = Math.min(nuove.length, vecchie.length)
        while (d < n && nuove[d] === vecchie[d]) d++
        _righe = nuove
        if (_stati.length > d + 1) _stati.length = d + 1
        disegna()
    }
    // l'HTML delle righe visibili
    function disegna() {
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
    // senza colori: solo le righe visibili, prese dal campo
    function semplice() {
        if (te.lineCount === 0) { html = ""; return }
        const da = Math.min(prima, te.lineCount - 1), a = Math.min(ultima, te.lineCount - 1)
        const p0 = te.positionAt(0, da * lh + lh / 2), p1 = te.positionAt(1e9, a * lh + lh / 2)
        const righe = te.getText(p0, p1).split("\n")
        htmlDa = da
        html = '<div style="white-space:pre">' + righe.map(r => Sintassi.esc(Sintassi.espandi(r, tab))).join("<br>") + "</div>"
    }
    onPrimaChanged: tDis.restart()
    onUltimaChanged: tDis.restart()
    onLinguaChanged: { _cache = {}; _nCache = 0; _stati = [""]; _righe = []; tAgg.restart() }
    onTabChanged: { _cache = {}; _nCache = 0; tDis.restart() }
    onColoriChanged: tAgg.restart()
    Connections { target: Core; function onColoriChanged() { ed._cache = {}; ed._nCache = 0; tDis.restart() } }

    // --- numeri di riga -------------------------------------------------------------------
    Rectangle {
        id: bordo
        width: Math.max(3, String(te.lineCount).length) * ed.cw + 22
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
                const a = []
                for (let i = ed.prima; i <= ed.ultima; i++) a.push(i + 1)
                return a.join("\n")
            }
        }
        // la riga del cursore
        Text {
            x: 0; width: parent.width - 12
            y: te.y + te.cursorRectangle.y - fl.contentY
            horizontalAlignment: Text.AlignRight
            font: te.font
            color: Core.c.accent
            text: ed.riga
            Rectangle { anchors.fill: parent; anchors.rightMargin: -12; color: Core.c.surface; z: -1 }
        }
        Rectangle { anchors { right: parent.right; top: parent.top; bottom: parent.bottom } width: 1; color: Core.c.inactive_line }
        // clic sui numeri: seleziona la riga
        MouseArea {
            anchors.fill: parent
            onPressed: ev => {
                const n = Math.floor((ev.y + fl.contentY - te.y) / ed.lh)
                const a = te.positionAt(0, n * ed.lh + 1)
                const b = te.positionAt(1e7, n * ed.lh + 1)
                te.select(a, Math.min(te.length, b + 1))
                te.forceActiveFocus()
            }
        }
    }

    // --- testo ---------------------------------------------------------------------------
    Flickable {
        id: fl
        anchors { left: bordo.right; right: barra.left; top: parent.top; bottom: parent.bottom }
        contentWidth: Math.max(width, te.contentWidth + ed.margine * 2 + ed.cw * 4)
        // in fondo mezza pagina libera (l'ultima riga non resta incollata al bordo)
        contentHeight: te.contentHeight + ed.margine * 2 <= height ? height : te.contentHeight + ed.margine + height / 2
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: false
        function assicura(r) {
            const y = r.y + te.y
            if (y < contentY + 4) contentY = Math.max(0, y - 4)
            else if (y + r.height > contentY + height - 4) contentY = Math.min(Math.max(0, contentHeight - height), y + r.height - height + 4)
            const x = r.x + te.x
            if (x < contentX + ed.cw * 2) contentX = Math.max(0, x - ed.cw * 6)
            else if (x > contentX + width - ed.cw * 3) contentX = Math.min(Math.max(0, contentWidth - width), x - width + ed.cw * 8)
        }
        WheelHandler {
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
        // la riga del cursore
        Rectangle {
            x: 0; width: fl.contentWidth
            y: te.y + te.cursorRectangle.y
            height: ed.lh
            color: Core.alfa(Core.c.accent, 0.05)
            visible: te.selectedText === ""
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
            width: Math.max(contentWidth, fl.width - ed.margine * 2)
            // fino in fondo alla vista: un clic sotto il testo va all'ultima riga
            height: Math.max(contentHeight, fl.height - ed.margine)
            textFormat: TextEdit.PlainText
            wrapMode: TextEdit.NoWrap
            color: "transparent"
            selectedTextColor: "transparent"
            selectionColor: Core.alfa(Core.c.accent, 0.32)
            selectByMouse: true
            persistentSelection: true
            readOnly: ed.sola
            tabStopDistance: ed.cw * ed.tab
            font.family: Core.fontMono; font.pixelSize: ed.corpo
            cursorVisible: false
            onCursorVisibleChanged: if (cursorVisible) Qt.callLater(() => te.cursorVisible = false)
            cursorDelegate: Item {}
            onCursorRectangleChanged: { fl.assicura(cursorRectangle); tPos.restart() }
            onCursorPositionChanged: tPos.restart()
            onTextChanged: {
                if (ed._caricando) return
                tAgg.restart()
                tMod.restart()
            }
            Keys.onPressed: ev => ed.tasto(ev)
        }
    }
    // modificato: confronto con il salvato, poco dopo (undo fino al
    // salvataggio torna «non modificato»)
    Timer { id: tMod; interval: 150; onTriggered: ed._modificato = te.text !== ed.salvato }

    // barra di scorrimento verticale
    Item {
        id: barra
        width: 10
        anchors { right: parent.right; top: parent.top; bottom: parent.bottom }
        readonly property real quota: fl.contentHeight > fl.height ? fl.height / fl.contentHeight : 1
        Rectangle {
            id: pomello
            x: 2; width: 6; radius: 3
            visible: barra.quota < 1
            height: Math.max(24, barra.height * barra.quota)
            y: fl.contentHeight > fl.height ? (barra.height - height) * fl.contentY / (fl.contentHeight - fl.height) : 0
            color: tira.active || sopra.hovered ? Core.c.accent : Core.alfa(Core.c.dim_text, 0.5)
            DragHandler {
                id: tira
                target: null
                property real y0: 0
                onActiveChanged: y0 = pomello.y
                onTranslationChanged: {
                    const h = barra.height - pomello.height
                    if (h > 0) fl.contentY = Math.max(0, Math.min(1, (y0 + translation.y) / h)) * (fl.contentHeight - fl.height)
                }
            }
            HoverHandler { id: sopra }
        }
        TapHandler {
            onTapped: ev => {
                const p = ev.position.y
                if (p < pomello.y) fl.contentY = Math.max(0, fl.contentY - fl.height)
                else if (p > pomello.y + pomello.height) fl.contentY = Math.min(fl.contentHeight - fl.height, fl.contentY + fl.height)
            }
        }
    }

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
    // sostituisce un pezzo e riseleziona
    function sostituisci(da, a, nuovo, selDa, selA) {
        te.remove(da, a)
        te.insert(da, nuovo)
        if (selDa !== undefined) te.select(selDa, selA)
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
        if (te.selectedText !== "") te.remove(te.selectionStart, te.selectionEnd)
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
        const dopo = te.getText(p, p + 1)
        if ((ultimo === "{" && dopo === "}") || (ultimo === "[" && dopo === "]") || (ultimo === "(" && dopo === ")")) {
            const base = /^[ \t]*/.exec(riga)[0]
            te.insert(p, "\n" + r + "\n" + base)
            te.cursorPosition = p + 1 + r.length
            return
        }
        te.insert(te.cursorPosition, "\n" + r)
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
        if (ed.sola) return
        if (ev.key === Qt.Key_Tab && !ctrl) {
            if (te.selectedText.indexOf("\n") >= 0) rientra(true)
            else if (spazi) {
                const p = te.selectionStart
                const col = colonnaDi(inizioRiga(p), p)
                if (te.selectedText !== "") te.remove(te.selectionStart, te.selectionEnd)
                te.insert(te.cursorPosition, " ".repeat(tab - col % tab))
            } else {
                if (te.selectedText !== "") te.remove(te.selectionStart, te.selectionEnd)
                te.insert(te.cursorPosition, "\t")
            }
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
        }
    }

    // --- ricerca --------------------------------------------------------------------------
    // o: { testo, regex, maiuscole, parola }; restituisce l'espressione o null
    function espressione(o, globale) {
        if (!o.testo) return null
        let s = o.regex ? o.testo : o.testo.replace(/[.*+?^${}()|[\]\\]/g, "\\$&")
        if (o.parola) s = "\\b" + s + "\\b"
        try { return new RegExp(s, (globale ? "g" : "") + (o.maiuscole ? "" : "i") + "m") } catch (e) { return null }
    }
    // la prossima occorrenza dal cursore (avanti o indietro), selezionata
    function trova(o, avanti) {
        const re = espressione(o, true)
        if (!re) return false
        const t = te.text
        const da = avanti ? te.selectionEnd : te.selectionStart
        let m, primo = null, ultimoPrima = null, trovato = null
        re.lastIndex = 0
        while ((m = re.exec(t)) !== null) {
            if (m[0] === "") { re.lastIndex++; continue }
            if (!primo) primo = m
            if (avanti && m.index >= da && !(m.index === te.selectionStart && m.index + m[0].length === te.selectionEnd)) { trovato = m; break }
            if (!avanti && m.index + m[0].length <= da && m.index < da) ultimoPrima = m
            if (!avanti && m.index >= da) break
        }
        if (!avanti) trovato = ultimoPrima
        if (!trovato) {
            // si ricomincia dall'altra parte
            if (avanti) trovato = primo
            else { let u = null; re.lastIndex = 0; while ((m = re.exec(t)) !== null) { if (m[0] === "") { re.lastIndex++; continue } u = m } trovato = u }
        }
        if (!trovato) return false
        te.select(trovato.index, trovato.index + trovato[0].length)
        centraSeFuori()
        return true
    }
    function centraSeFuori() {
        const r = te.cursorRectangle
        const y = r.y + te.y
        if (y < fl.contentY || y + r.height > fl.contentY + fl.height) centra()
    }
    // quante e quale (la selezione): [n, indice da 1 o 0]
    function conta(o) {
        const re = espressione(o, true)
        if (!re) return [0, 0]
        const t = te.text
        let n = 0, qui = 0, m
        while ((m = re.exec(t)) !== null) {
            if (m[0] === "") { re.lastIndex++; continue }
            n++
            if (m.index === te.selectionStart && m.index + m[0].length === te.selectionEnd) qui = n
            if (n > 99999) break
        }
        return [n, qui]
    }
    // la selezione è un'occorrenza? allora la si sostituisce; poi la prossima
    function sostituisciUna(o, con) {
        const re = espressione(o, false)
        if (!re) return
        const s = te.selectedText
        const m = re.exec(s)
        if (s !== "" && m && m.index === 0 && m[0].length === s.length) {
            const da = te.selectionStart
            const nuovo = o.regex ? s.replace(re, con) : con
            sostituisci(da, te.selectionEnd, nuovo)
            te.cursorPosition = da + nuovo.length
        }
        trova(o, true)
    }
    function sostituisciTutte(o, con, soloSelezione) {
        const re = espressione(o, true)
        if (!re) return 0
        let da = 0, a = te.length
        if (soloSelezione && te.selectedText !== "") { da = te.selectionStart; a = te.selectionEnd }
        const pezzo = te.text.slice(da, a)
        let n = 0
        // $1… $& $$ nel testo con le espressioni; testo semplice altrimenti
        const nuovo = pezzo.replace(re, function () {
            n++
            if (!o.regex) return con
            const tutto = arguments[0]
            const gruppi = Array.prototype.slice.call(arguments, 1, typeof arguments[arguments.length - 1] === "object" ? -3 : -2)
            return con.replace(/\$(\d{1,2}|&|\$)/g, (m, k) => k === "$" ? "$" : k === "&" ? tutto : (gruppi[Number(k) - 1] !== undefined ? gruppi[Number(k) - 1] : ""))
        })
        if (n > 0) {
            const pos = te.cursorPosition
            sostituisci(da, a, nuovo)
            te.cursorPosition = Math.min(pos, te.length)
        }
        return n
    }
}
