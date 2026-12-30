// Core:Zettel — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// L'editor Markdown della nota. L'evidenziazione: sotto il campo di testo
// (trasparente) c'è lo stesso testo colorato (rich text, stesso carattere e
// stesso a capo), solo per le righe che si vedono e poche altre intorno: il
// costo di un tasto non dipende dalla lunghezza della nota. Titoli, [[collegamenti]] (rotti
// in un altro colore), #tag, codice, frontmatter.
// Scrivendo [[ o #tag si apre l'elenco dei suggerimenti (frecce, Invio o
// Tab, Esc). Ctrl+clic o Ctrl+Invio su un collegamento lo segue. Invio in
// un elenco continua l'elenco; Tab e Maiusc+Tab rientrano la riga.
// A sinistra i numeri di riga: solo quelli visibili, accanto alla prima
// riga sullo schermo di ogni riga del testo; un clic la seleziona.
// Le occorrenze di Ricerca.qml si evidenziano sotto al testo.
// Il cursore non lampeggia: niente ridisegni con l'editor fermo.
import QtQuick

Item {
    id: ed
    readonly property alias campo: te
    property bool _caricando: false
    // oltre questa misura, fra le righe visibili, niente colori (una riga
    // sola lunghissima): il testo resta veloce
    readonly property int limiteColori: 60000
    readonly property int margine: 22
    signal segui(string bersaglio)
    signal seguiTag(string tag)
    signal esci()                      // Esc senza suggerimenti aperti

    function prendiFuoco() { te.forceActiveFocus() }
    function vaiAllaRiga(n) {
        te.cursorPosition = inizi[Math.max(1, Math.min(inizi.length, Math.floor(n) || 1)) - 1]
        te.forceActiveFocus()
        centraSeFuori()
    }

    // --- righe del testo ------------------------------------------------------------
    property var inizi: [0]            // dove comincia ogni riga
    property string _testo: ""         // il testo a cui si riferisce inizi
    // in cosa comincia ogni riga: "" testo, "-" frontmatter, altrimenti il
    // segno che ha aperto il blocco di codice (``` o ~~~)
    property var _stati: [""]
    readonly property var reRecinto: /^ {0,3}(`{3,}|~{3,})/
    function _contaRighe(t) {
        const l = [], st = []
        let da = 0, s = t.startsWith("---\n") ? "-" : ""
        for (;;) {
            l.push(da); st.push(s)
            let fine = t.indexOf("\n", da)
            const ultima = fine < 0
            if (ultima) fine = t.length
            if (s === "-") {
                if (da > 0 && fine - da === 3) { const r = t.slice(da, fine); if (r === "---" || r === "...") s = "" }
            } else {
                // quasi nessuna riga è un recinto: si guarda il primo carattere
                let k = da
                while (k < da + 3 && t.charCodeAt(k) === 32) k++
                const c = t.charCodeAt(k)
                if (k < fine && (c === 96 || c === 126)) {
                    const m = reRecinto.exec(t.slice(da, fine))
                    if (m && !s) s = m[1]
                    else if (m && m[1][0] === s[0] && m[1].length >= s.length) s = ""
                }
            }
            if (ultima) break
            da = fine + 1
        }
        _testo = t; _stati = st; inizi = l
    }
    // la riga (da 0) della posizione p
    function rigaDi(p) {
        let lo = 0, hi = inizi.length
        while (hi - lo > 1) { const h = (lo + hi) >> 1; if (inizi[h] <= p) lo = h; else hi = h }
        return lo
    }
    function fineRiga(p) { const n = rigaDi(p) + 1; return n < inizi.length ? inizi[n] - 1 : te.length }
    readonly property int riga: rigaDi(te.cursorPosition) + 1
    readonly property int colonna: te.cursorPosition - inizi[Math.min(riga, inizi.length) - 1] + 1

    // --- per Ricerca.qml: gli stessi nomi dell'editor di Core:Edit ---------------------
    property var trovate: []           // [{ s, e }], in ordine
    property int trovata: -1           // quella corrente
    signal testoCambiato()
    signal cursoreSpostato()
    onTrovateChanged: tVista.restart()
    onTrovataChanged: tVista.restart()
    function scegli(da, a) { te.select(Math.min(da, te.length), Math.min(a, te.length)); centraSeFuori() }
    function centraSeFuori() {
        const r = te.cursorRectangle, y = r.y + te.y
        if (y < fl.contentY || y + r.height > fl.contentY + fl.height)
            fl.contentY = Math.max(0, Math.min(fl.contentHeight - fl.height, y - fl.height / 2))
    }
    // scrive al posto della selezione, in un solo passo di Annulla
    function scrivi(t) {
        if (te.cursorSelection !== undefined && te.selectionStart !== te.selectionEnd) { te.cursorSelection.text = t; return }
        if (te.selectionStart !== te.selectionEnd) te.remove(te.selectionStart, te.selectionEnd)
        if (t) te.insert(te.cursorPosition, t)
    }
    // sostituisce [da, a): si tocca solo la parte che cambia
    function sostituisci(da, a, nuovo, selDa, selA) {
        const v = te.getText(da, a), n = Math.min(v.length, nuovo.length)
        let i = 0, j = 0
        while (i < n && v[i] === nuovo[i]) i++
        while (j < n - i && v[v.length - 1 - j] === nuovo[nuovo.length - 1 - j]) j++
        fl.ferma = true
        if (i < v.length - j || i < nuovo.length - j) {
            if (i === v.length - j) te.insert(da + i, nuovo.slice(i, nuovo.length - j))
            else { te.select(da + i, a - j); scrivi(nuovo.slice(i, nuovo.length - j)) }
        }
        if (selDa !== undefined) te.select(selDa, selA)
        else te.cursorPosition = da + nuovo.length
        fl.ferma = false
        fl.assicura(te.cursorRectangle)
    }
    // sostituisce le occorrenze l ([{ s, e, r }], in ordine): quante
    function applica(l) {
        if (!l.length) return 0
        const da = l[0].s, a = l[l.length - 1].e, t = te.getText(da, a), out = []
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

    // --- ciò che si vede: numeri di riga ed evidenze -------------------------------------
    readonly property bool conNumeri: Core.ui.line_numbers !== false
    property var numeri: []            // [{ n, y, h }]
    property var evidenze: []          // [{ x, y, w, h, qui }]
    Timer { id: tVista; interval: 0; onTriggered: ed.aggiornaVista() }
    onVisibleChanged: if (visible) tVista.restart()
    onConNumeriChanged: tVista.restart()
    function aggiornaVista() {
        if (!visible) return
        const y0 = fl.contentY - te.y, y1 = y0 + fl.height
        const p0 = te.positionAt(0, Math.max(0, y0)), p1 = te.positionAt(te.width, Math.max(0, y1))
        const v0 = rigaDi(p0)
        _coloraVista(v0, rigaDi(p1), y0, y1)
        const num = []
        if (conNumeri) {
            for (let i = v0; i < inizi.length && num.length < 400; i++) {
                const r = te.positionToRectangle(Math.min(inizi[i], te.length))
                if (r.y > y1) break
                if (r.y + r.height >= y0) num.push({ n: i + 1, y: r.y, h: r.height })
            }
        }
        numeri = num
        const ev = [], l = trovate
        let lo = 0, hi = l.length
        while (lo < hi) { const h = (lo + hi) >> 1; if (l[h].e < p0) lo = h + 1; else hi = h }
        for (let i = lo; i < l.length && l[i].s <= p1 && ev.length < 600; i++)
            if (l[i].e <= te.length) _rettangoli(ev, l[i].s, l[i].e, i === trovata, p0, p1)
        evidenze = ev
    }
    // i rettangoli di [da, a), uno per riga dello schermo
    function _rettangoli(out, da, a, qui, p0, p1) {
        if (da === a) { const q = te.positionToRectangle(da); out.push({ x: q.x - 1, y: q.y, w: 3, h: q.height, qui: qui }); return }
        let p = Math.max(da, rigaDi(p0) < inizi.length ? inizi[rigaDi(p0)] : 0)
        while (p < a && p <= p1 && out.length < 600) {
            const q = te.positionToRectangle(p), f = Math.min(a, fineRiga(p))
            // l'ultima posizione sulla stessa riga dello schermo
            let lo = p, hi = f
            while (lo < hi) { const h = (lo + hi + 1) >> 1; if (te.positionToRectangle(h).y <= q.y + 1) lo = h; else hi = h - 1 }
            const z = te.positionToRectangle(lo)
            const spezzata = lo < f
            out.push({ x: q.x, y: q.y, w: Math.max(3, z.x - q.x + (spezzata || f < a ? largo.advanceWidth * (spezzata ? 1 : 0.5) : 0)), h: q.height, qui: qui })
            p = spezzata ? lo + 1 : f + 1
        }
    }
    TextMetrics { id: largo; font: te.font; text: "0" }

    Connections {
        target: Core
        function onTestoCaricato() {
            ed._caricando = true
            const vecchia = Core.corrente === ed._nota ? te.cursorPosition : -1
            te.text = Core.testo
            ed._caricando = false
            if (vecchia >= 0) te.cursorPosition = Math.min(vecchia, te.length)
            else {
                // nota nuova: il cursore dopo il titolo, in cima
                ed._nota = Core.corrente
                const m = /^(?:---\n[\s\S]*?\n---\n)?#[ \t][^\n]*\n?\n?/.exec(te.text)
                te.cursorPosition = m ? m[0].length : 0
                fl.contentY = 0
            }
            ed.colora()
            ed.trovate = []; ed.trovata = -1
            sugg.chiudi()
        }
    }
    property string _nota: ""

    // --- evidenziazione -------------------------------------------------------------
    property string html: ""
    function esc(s) { return s.replace(/&/g, "&amp;").replace(/</g, "&lt;").replace(/>/g, "&gt;") }
    function span(col, s) { return s === "" ? "" : '<span style="color:' + col + '">' + esc(s) + '</span>' }
    readonly property color cTitolo: Core.c.accent
    readonly property color cLink: Core.c.accent
    readonly property color cRotto: Core.c.maintenance
    readonly property color cTag: Core.c.production
    readonly property color cCodice: Qt.lighter(Core.c.dim_text, 1.25)
    readonly property color cSegno: Core.c.dim_text
    readonly property color cForte: Qt.lighter(Core.c.text, 1.2)
    // il bersaglio di un [[link]] porta a una nota?
    function esiste(dentro) {
        let b = dentro.split("|")[0]
        const h = b.search(/[#^]/)
        if (h >= 0) b = b.slice(0, h)
        b = b.trim().toLowerCase().replace(/\.md$/, "")
        if (b === "") return true
        if (Core.chiavi[b]) return true
        // percorso: basta la fine
        return b.indexOf("/") >= 0 && !!Core.chiavi[b.split("/").pop()]
    }
    readonly property var reLinea: /(`+)([^`]*?)\1|(!?\[\[)([^\[\]\n]+?)(\]\])|(!?\[)([^\[\]\n]*)(\]\([^()\s]+\))|(^|[\s(,;])(#[A-Za-z0-9_\/\-\u00C0-\u024F\u0370-\u03FF\u0400-\u04FF]*[A-Za-z_\u00C0-\u024F\u0370-\u03FF\u0400-\u04FF][A-Za-z0-9_\/\-\u00C0-\u024F\u0370-\u03FF\u0400-\u04FF]*)|(\*\*|__)([^*_\n]+?)\11|(https?:\/\/[^\s<>()]+)/g
    function inline(s) {
        let out = "", ultimo = 0, m
        const re = reLinea
        re.lastIndex = 0
        while ((m = re.exec(s)) !== null) {
            if (m[0] === "") { re.lastIndex++; continue }
            out += esc(s.slice(ultimo, m.index))
            if (m[1] !== undefined) out += span(cCodice, m[0])
            else if (m[3] !== undefined) {
                const col = esiste(m[4]) ? cLink : cRotto
                out += span(cSegno, m[3]) + span(col, m[4]) + span(cSegno, m[5])
            } else if (m[6] !== undefined) out += span(cSegno, m[6]) + span(cLink, m[7]) + span(cSegno, m[8])
            else if (m[10] !== undefined) out += esc(m[9]) + span(cTag, m[10])
            else if (m[11] !== undefined) out += span(cSegno, m[11]) + span(cForte, m[12]) + span(cSegno, m[11])
            else out += span(cLink, m[0])
            ultimo = m.index + m[0].length
        }
        return out + esc(s.slice(ultimo))
    }
    function coloraRiga(r, stato) {
        if (stato === "-") return span(cSegno, r)
        if (stato || reRecinto.test(r)) return span(cCodice, r)
        let m = /^(#{1,6})([ \t].*)?$/.exec(r)
        if (m) return '<span style="color:' + cTitolo + '">' + esc(m[1]) + inline(m[2] || "") + '</span>'
        m = /^(\s*(?:>\s?)+)(.*)$/.exec(r)
        if (m) return span(cSegno, m[1]) + inline(m[2])
        m = /^(\s*(?:[-*+]|\d+[.)])\s+(?:\[[ xX]\]\s+)?)(.*)$/.exec(r)
        if (m) return span(cSegno, m[1]) + inline(m[2])
        if (/^\s*([-*_])(\s*\1){2,}\s*$/.test(r)) return span(cSegno, r)
        return inline(r)
    }
    property bool colorato: true
    property int _da: 0                // le righe colorate: [_da, _a]
    property int _a: -1
    property real _yDa: 0              // dove comincia la prima, nel campo
    property bool _rifai: true
    // il testo, la larghezza, i colori o i nomi sono cambiati
    function colora() { _rifai = true; tVista.restart() }
    // colora le righe fra v0 e v1 (quelle visibili) e mezzo schermo intorno;
    // scorrendo si rifà solo quando si esce da ciò che è già colorato
    function _coloraVista(v0, v1, y0, y1) {
        if (!_rifai && v0 >= _da && v1 <= _a) return
        const m = fl.height / 2
        const da = Math.min(v0, rigaDi(te.positionAt(0, Math.max(0, y0 - m)))), a = Math.max(v1, rigaDi(te.positionAt(te.width, y1 + m)))
        const fine = a + 1 < inizi.length ? inizi[a + 1] - 1 : _testo.length
        _rifai = false
        _da = da; _a = a
        colorato = fine - inizi[da] <= limiteColori
        if (!colorato) { html = ""; return }
        const out = []
        for (let i = da; i <= a; i++) out.push(coloraRiga(_testo.slice(inizi[i], i + 1 < inizi.length ? inizi[i + 1] - 1 : _testo.length), _stati[i]))
        _yDa = te.positionToRectangle(inizi[da]).y
        html = '<div style="white-space:pre-wrap">' + out.join("<br>") + '</div>'
    }
    // i nomi delle note cambiano: i link rotti/validi si ricolorano
    Connections { target: Core; function onChiaviChanged() { ed.colora() } function onTemaChanged() { ed.colora() } }

    // --- numeri di riga --------------------------------------------------------------
    Rectangle {
        id: bordo
        visible: ed.conNumeri
        width: visible ? Math.ceil(Math.max(3, String(ed.inizi.length).length) * largo.advanceWidth) + 22 : 0
        anchors { left: parent.left; top: parent.top; bottom: parent.bottom }
        color: Core.c.surface
        clip: true
        Accessible.role: Accessible.StaticText
        Accessible.name: Core.tr("ui.zk_numeri_riga")
        Repeater {
            // per numero di righe e non per elenco: scorrendo e scrivendo i
            // testi si riusano
            model: ed.numeri.length
            Text {
                required property int index
                readonly property var v: ed.numeri[index] || null
                x: 0; width: bordo.width - 12
                y: v ? te.y + v.y - fl.contentY : 0
                height: v ? v.h : 0
                horizontalAlignment: Text.AlignRight
                verticalAlignment: Text.AlignVCenter
                textFormat: Text.PlainText
                font: te.font
                text: v ? v.n : ""
                color: v && v.n === ed.riga ? Core.c.accent : Core.alfa(Core.c.dim_text, 0.7)
            }
        }
        Rectangle { anchors { right: parent.right; top: parent.top; bottom: parent.bottom } width: 1; color: Core.c.inactive_line }
        // un clic seleziona la riga; trascinando, più righe
        MouseArea {
            anchors.fill: parent
            preventStealing: true
            property int da: 0
            function rigaA(y) { return ed.rigaDi(te.positionAt(0, Math.max(0, y + fl.contentY - te.y))) }
            onPressed: ev => { da = rigaA(ev.y); segna(da) }
            onPositionChanged: ev => { if (pressed) segna(rigaA(ev.y)) }
            onWheel: ev => ev.accepted = false
            function segna(n) {
                const a = Math.min(da, n), b = Math.max(da, n)
                te.forceActiveFocus()
                te.select(ed.inizi[a], b + 1 < ed.inizi.length ? ed.inizi[b + 1] : te.length)
            }
        }
    }

    // --- testo -------------------------------------------------------------------------
    Flickable {
        BarraScorrimento {}
        id: fl
        anchors { left: bordo.right; right: parent.right; top: parent.top; bottom: parent.bottom }
        property bool ferma: false          // durante una sostituzione la vista non insegue il cursore
        onContentYChanged: tVista.restart()
        onHeightChanged: tVista.restart()
        contentWidth: width
        contentHeight: te.height + ed.margine * 2
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: false          // si scorre con la rotella; trascinare seleziona
        function assicura(r) {
            if (ferma) return
            const y = r.y + te.y
            if (y < contentY + 8) contentY = Math.max(0, y - 8)
            else if (y + r.height > contentY + height - 8) contentY = Math.min(Math.max(0, contentHeight - height), y + r.height - height + 8)
        }
        WheelHandler {
            // sotto Wayland Qt dà anche la rotella del mouse come touchpad
            acceptedDevices: PointerDevice.AllDevices
            onWheel: ev => {
                const d = ev.pixelDelta.y !== 0 ? ev.pixelDelta.y : ev.angleDelta.y / 120 * 60
                fl.contentY = Math.max(0, Math.min(fl.contentHeight - fl.height, fl.contentY - d))
            }
        }
        Repeater {
            model: ed.evidenze.length
            Rectangle {
                required property int index
                readonly property var v: ed.evidenze[index] || null
                x: v ? te.x + v.x : 0; y: v ? te.y + v.y : 0
                width: v ? v.w : 0; height: v ? v.h : 0
                color: Core.alfa(v && v.qui ? Core.c.maintenance : Core.c.accent, v && v.qui ? 0.3 : 0.2)
                border.width: v && v.qui ? 1 : 0
                border.color: Core.c.maintenance
            }
        }
        Text {
            id: colori
            x: te.x; y: te.y + ed._yDa
            width: te.width
            visible: ed.colorato
            textFormat: Text.RichText
            wrapMode: te.wrapMode
            font: te.font
            color: Core.c.text
            text: ed.html
        }
        Rectangle {
            id: cursore
            x: te.x + te.cursorRectangle.x
            y: te.y + te.cursorRectangle.y
            width: 2; height: te.cursorRectangle.height
            color: Core.c.accent
            visible: te.activeFocus && !te.readOnly && te.selectedText === ""
            z: 2
        }
        TextEdit {
            id: te
            x: ed.margine; y: ed.margine
            width: Math.max(100, fl.width - ed.margine * 2)
            height: Math.max(contentHeight, fl.height - ed.margine * 2)
            textFormat: TextEdit.PlainText
            wrapMode: TextEdit.WrapAtWordBoundaryOrAnywhere
            color: !ed.colorato ? Core.c.text : "transparent"
            selectedTextColor: !ed.colorato ? Core.c.background : "transparent"
            selectionColor: Core.alfa(Core.c.accent, 0.35)
            selectByMouse: true
            persistentSelection: true      // resta anche con il fuoco nella barra di ricerca
            onContentHeightChanged: ed.colora()
            onWidthChanged: ed.colora()
            onFontChanged: ed.colora()
            tabStopDistance: 80
            font.family: Core.griglia.nome(Core.fontMono, (Core.ui.font_size || 15)); font.pixelSize: (Core.ui.font_size || 15); font.hintingPreference: Core.griglia.nitido(Core.fontMono, (Core.ui.font_size || 15)); font.letterSpacing: Core.griglia.passo(Core.fontMono, (Core.ui.font_size || 15))
            readOnly: !Core.corrente
            // niente lampeggio (ogni lampeggio ridisegna la finestra): il
            // cursore di Qt resta spento, al suo posto un rettangolo fisso.
            // (Qt riaccende il lampeggio dopo aver avvisato del fuoco: lo si
            // spegne subito dopo)
            cursorVisible: false
            onCursorVisibleChanged: if (cursorVisible) Qt.callLater(() => te.cursorVisible = false)
            cursorDelegate: Item {}
            onCursorRectangleChanged: fl.assicura(cursorRectangle)
            onTextChanged: {
                ed._contaRighe(text)
                // le posizioni trovate non valgono più
                if (ed.trovate.length) { ed.trovate = []; ed.trovata = -1 }
                ed.colora()
                ed.testoCambiato()
                if (ed._caricando) return
                Core.modificato(text)
                sugg.controlla()
            }
            onCursorPositionChanged: { if (sugg.aperto) sugg.controlla(); ed.cursoreSpostato() }
            onSelectionStartChanged: ed.cursoreSpostato()
            onSelectionEndChanged: ed.cursoreSpostato()
            onActiveFocusChanged: if (!activeFocus) sugg.chiudi()
            Keys.onPressed: ev => ed.tasto(ev)
            TapHandler {
                acceptedModifiers: Qt.ControlModifier
                onTapped: (p) => ed.seguiA(te.positionAt(p.position.x, p.position.y))
            }
            HoverHandler { cursorShape: Qt.IBeamCursor }
        }
    }
    // --- seguire un collegamento (Ctrl+clic, Ctrl+Invio) ----------------------------------
    function seguiA(pos) {
        const t = te.text
        const ini = t.lastIndexOf("\n", pos - 1) + 1
        let fine = t.indexOf("\n", pos)
        if (fine < 0) fine = t.length
        const riga = t.slice(ini, fine), p = pos - ini
        let m
        const reW = /!?\[\[([^\[\]\n]+?)\]\]/g
        while ((m = reW.exec(riga)) !== null)
            if (p >= m.index && p <= m.index + m[0].length) { ed.segui(m[1].split("|")[0].trim()); return }
        const reM = /\[[^\[\]\n]*\]\(([^()\s]+)\)/g
        while ((m = reM.exec(riga)) !== null)
            if (p >= m.index && p <= m.index + m[0].length) {
                const h = m[1]
                if (/^[a-z]+:/.test(h)) Qt.openUrlExternally(h)
                else ed.segui(decodeURIComponent(h).replace(/\.md(#.*)?$/, ""))
                return
            }
        const reT = /(^|[\s(,;])#([^\s#,;()\[\]]+)/g
        while ((m = reT.exec(riga)) !== null) {
            const da = m.index + m[1].length
            if (p >= da && p <= m.index + m[0].length) { ed.seguiTag(m[2]); return }
        }
        const reU = /https?:\/\/[^\s<>()]+/g
        while ((m = reU.exec(riga)) !== null)
            if (p >= m.index && p <= m.index + m[0].length) { Qt.openUrlExternally(m[0]); return }
    }

    // --- tasti: suggerimenti, elenchi, rientri ---------------------------------------------
    function tasto(ev) {
        const ctrl = ev.modifiers & Qt.ControlModifier
        if (sugg.aperto) {
            switch (ev.key) {
            case Qt.Key_Down: sugg.scelta = (sugg.scelta + 1) % sugg.voci.length; ev.accepted = true; return
            case Qt.Key_Up: sugg.scelta = (sugg.scelta + sugg.voci.length - 1) % sugg.voci.length; ev.accepted = true; return
            case Qt.Key_Return: case Qt.Key_Enter: case Qt.Key_Tab:
                if (!ctrl) { sugg.inserisci(sugg.voci[sugg.scelta]); ev.accepted = true; return }
                break
            case Qt.Key_Escape: sugg.chiudi(); ev.accepted = true; return
            }
        }
        if (ev.key === Qt.Key_Escape) { ed.esci(); ev.accepted = true; return }
        if (ctrl && (ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter)) { seguiA(te.cursorPosition); ev.accepted = true; return }
        // Ctrl+K: per il testo sarebbe «cancella fino a fine riga»; qui è Vai a…
        if (ctrl && ev.key === Qt.Key_K) { Core.apriVaiA(); ev.accepted = true; return }
        if (ctrl && ev.key === Qt.Key_Space) { sugg.forza(); ev.accepted = true; return }
        if ((ev.key === Qt.Key_Return || ev.key === Qt.Key_Enter) && !(ev.modifiers & Qt.ShiftModifier)) {
            if (continuaElenco()) ev.accepted = true
            return
        }
        if (ev.key === Qt.Key_Tab && !ctrl) { rientra(true); ev.accepted = true; return }
        if (ev.key === Qt.Key_Backtab) { rientra(false); ev.accepted = true; return }
    }
    // Invio su "- voce", "1. voce", "- [ ] voce": la riga dopo comincia uguale;
    // su una voce vuota il segno sparisce
    function continuaElenco() {
        if (te.selectedText) return false
        const t = te.text, pos = te.cursorPosition
        const ini = t.lastIndexOf("\n", pos - 1) + 1
        const prima = t.slice(ini, pos)
        const m = /^(\s*)([-*+]|(\d+)([.)]))(\s+)(\[[ xX]\]\s+)?/.exec(prima)
        if (!m) return false
        if (prima.length === m[0].length && t.slice(pos, (t.indexOf("\n", pos) + 1 || t.length + 1) - 1).trim() === "") {
            te.remove(ini, pos)
            return true
        }
        let segno = m[3] !== undefined ? (Number(m[3]) + 1) + m[4] : m[2]
        const nuovo = "\n" + m[1] + segno + m[5] + (m[6] ? "[ ] " : "")
        te.insert(pos, nuovo)
        te.cursorPosition = pos + nuovo.length
        return true
    }
    function rientra(avanti) {
        const t = te.text
        const s = te.selectionStart, e = te.selectionEnd
        const ini = t.lastIndexOf("\n", s - 1) + 1
        if (avanti && s === e) {
            te.insert(s, "    ")
            return
        }
        let fine = t.indexOf("\n", Math.max(ini, e - 1))
        if (fine < 0) fine = t.length
        const righe = t.slice(ini, fine).split("\n")
        const nuove = righe.map(r => avanti ? "    " + r : r.replace(/^( {1,4}|\t)/, ""))
        const nt = nuove.join("\n")
        sostituisci(ini, fine, nt, ini, ini + nt.length)
    }

    // --- suggerimenti per [[ e #tag ----------------------------------------------------------
    Item {
        id: sugg
        property bool aperto: false
        property string tipo: ""
        property int inizio: 0
        property string query: ""
        property var voci: []
        property int scelta: 0
        z: 20
        visible: aperto && voci.length > 0
        readonly property rect cur: te.cursorRectangle
        x: Math.max(4, Math.min(ed.width - width - 8, fl.x + te.x + cur.x - fl.contentX - 12))
        y: {
            const sotto = te.y + cur.y + cur.height - fl.contentY + 4
            return sotto + height > ed.height - 4 ? Math.max(4, sotto - cur.height - height - 8) : sotto
        }
        width: Math.min(360, ed.width - 12)
        height: Math.min(voci.length, 8) * Core.alto(34) + 10

        function chiudi() { aperto = false; voci = [] }
        function forza() { controlla(true) }
        function controlla(sempre) {
            const t = te.text, pos = te.cursorPosition
            const ini = t.lastIndexOf("\n", pos - 1) + 1
            const prima = t.slice(ini, pos)
            let m = /\[\[([^\[\]|#\n]*)$/.exec(prima)
            if (m) { apri("link", pos - m[1].length, m[1]); return }
            m = /(^|[\s(,;])#([A-Za-z0-9_\/\-\u00C0-\u024F\u0370-\u03FF\u0400-\u04FF]*)$/.exec(prima)
            if (m && (m[2].length > 0 || sempre)) { apri("tag", pos - m[2].length, m[2]); return }
            if (sempre) { apri("link", pos, ""); return }
            chiudi()
        }
        function apri(t, ini, q) {
            tipo = t; inizio = ini; query = q
            const ql = q.toLowerCase()
            let l = []
            if (t === "link") {
                for (const n of Core.note) {
                    if (n.id === Core.corrente) continue
                    const tit = n.title.toLowerCase(), nome = n.id.split("/").pop().toLowerCase()
                    let punti = -1
                    if (!ql) punti = 1
                    else if (tit.startsWith(ql) || nome.startsWith(ql)) punti = 3
                    else if (tit.indexOf(ql) >= 0 || n.id.toLowerCase().indexOf(ql) >= 0) punti = 2
                    else if ((n.aliases || []).some(a => a.toLowerCase().indexOf(ql) >= 0)) punti = 1
                    if (punti >= 0) l.push({ punti: punti, mtime: n.mtime, testo: n.title, dettaglio: n.id, valore: Core.nomeLinkDi(n.id) })
                }
                l.sort((a, b) => (b.punti - a.punti) || (ql ? a.testo.length - b.testo.length : b.mtime - a.mtime))
            } else {
                for (const x of Core.tags) {
                    if (!ql || x.name.indexOf(ql) >= 0)
                        l.push({ punti: x.name.startsWith(ql) ? 2 : 1, testo: "#" + x.name, dettaglio: String(x.count), valore: x.name })
                }
                l.sort((a, b) => (b.punti - a.punti) || a.testo.localeCompare(b.testo))
            }
            voci = l.slice(0, 8)
            scelta = 0
            aperto = voci.length > 0
        }
        function inserisci(v) {
            if (!v) return
            const pos = te.cursorPosition
            const t = te.text
            let ins = v.valore
            let dopo = 0
            if (tipo === "link") {
                // "]]" già scritto dopo il cursore: si salta
                if (t.slice(pos, pos + 2) !== "]]") ins += "]]"
                else dopo = 2
            } else if (!/^\s/.test(t.slice(pos, pos + 1))) ins += " "
            te.remove(inizio, pos)
            te.insert(inizio, ins)
            te.cursorPosition = inizio + ins.length + dopo
            chiudi()
        }

        Smussato {
            anchors.fill: parent
            riempimento: Core.c.panel; linea: Core.c.accent
            smusso: 7
        }
        Column {
            anchors { fill: parent; margins: 5 }
            Repeater {
                model: sugg.voci
                Rectangle {
                    required property var modelData
                    required property int index
                    width: parent.width; height: Core.alto(34)
                    color: index === sugg.scelta ? Core.alfa(Core.c.accent, 0.2) : "transparent"
                    Text {
                        anchors { left: parent.left; leftMargin: 10; right: det.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                        text: modelData.testo; elide: Text.ElideRight
                        color: sugg.tipo === "tag" ? Core.coloreTag(modelData.valore) : Core.c.text
                        font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
                    }
                    Text {
                        id: det
                        anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                        width: Math.min(implicitWidth, 140)
                        text: modelData.dettaglio !== modelData.testo ? modelData.dettaglio : ""
                        elide: Text.ElideLeft
                        color: Core.c.dim_text
                        font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                    }
                    MouseArea {
                        anchors.fill: parent
                        hoverEnabled: true
                        onEntered: sugg.scelta = parent.index
                        onClicked: sugg.inserisci(parent.modelData)
                    }
                }
            }
        }
    }
}
