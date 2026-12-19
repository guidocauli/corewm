// Core:Zettel — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// L'editor Markdown della nota. L'evidenziazione: sotto il campo di testo
// (trasparente) c'è lo stesso testo colorato (rich text, stesso carattere e
// stesso a capo), rifatto a ogni modifica: titoli, [[collegamenti]] (rotti
// in un altro colore), #tag, codice, frontmatter.
// Scrivendo [[ o #tag si apre l'elenco dei suggerimenti (frecce, Invio o
// Tab, Esc). Ctrl+clic o Ctrl+Invio su un collegamento lo segue. Invio in
// un elenco continua l'elenco; Tab e Maiusc+Tab rientrano la riga.
// Il cursore non lampeggia: niente ridisegni con l'editor fermo.
import QtQuick

Item {
    id: ed
    readonly property alias campo: te
    property bool _caricando: false
    // oltre questa misura niente colori (il testo resta veloce)
    readonly property int limiteColori: 120000
    readonly property int margine: 22
    signal segui(string bersaglio)
    signal seguiTag(string tag)

    function prendiFuoco() { te.forceActiveFocus() }
    function vaiAllaRiga(n) {
        let p = 0
        for (let i = 1; i < n && p >= 0; i++) p = te.text.indexOf("\n", p) + 1
        if (p < 0) p = 0
        te.cursorPosition = p
        te.forceActiveFocus()
    }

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
    function evidenzia(t) {
        const righe = t.split("\n")
        const out = []
        let fm = righe.length > 1 && righe[0] === "---"
        let recinto = ""
        for (let i = 0; i < righe.length; i++) {
            const r = righe[i]
            if (fm) {
                out.push(span(cSegno, r))
                if (i > 0 && (r === "---" || r === "...")) fm = false
                continue
            }
            const f = /^\s{0,3}(`{3,}|~{3,})/.exec(r)
            if (recinto) {
                out.push(span(cCodice, r))
                if (f && f[1][0] === recinto[0] && f[1].length >= recinto.length) recinto = ""
                continue
            }
            if (f) { recinto = f[1]; out.push(span(cCodice, r)); continue }
            let m = /^(#{1,6})([ \t].*)?$/.exec(r)
            if (m) { out.push('<span style="color:' + cTitolo + '">' + esc(m[1]) + inline(m[2] || "") + '</span>'); continue }
            m = /^(\s*(?:>\s?)+)(.*)$/.exec(r)
            if (m) { out.push(span(cSegno, m[1]) + inline(m[2])); continue }
            m = /^(\s*(?:[-*+]|\d+[.)])\s+(?:\[[ xX]\]\s+)?)(.*)$/.exec(r)
            if (m) { out.push(span(cSegno, m[1]) + inline(m[2])); continue }
            if (/^\s*([-*_])(\s*\1){2,}\s*$/.test(r)) { out.push(span(cSegno, r)); continue }
            out.push(inline(r))
        }
        return '<div style="white-space:pre-wrap">' + out.join("<br>") + '</div>'
    }
    function colora() { html = te.length > limiteColori ? "" : evidenzia(te.text) }
    // i nomi delle note cambiano: i link rotti/validi si ricolorano
    Connections { target: Core; function onChiaviChanged() { ed.colora() } }

    // --- testo -------------------------------------------------------------------------
    Flickable {
        id: fl
        anchors.fill: parent
        contentWidth: width
        contentHeight: te.height + ed.margine * 2
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        interactive: false          // si scorre con la rotella; trascinare seleziona
        function assicura(r) {
            const y = r.y + te.y
            if (y < contentY + 8) contentY = Math.max(0, y - 8)
            else if (y + r.height > contentY + height - 8) contentY = Math.min(Math.max(0, contentHeight - height), y + r.height - height + 8)
        }
        WheelHandler {
            onWheel: ev => {
                const d = ev.pixelDelta.y !== 0 ? ev.pixelDelta.y : ev.angleDelta.y / 120 * 60
                fl.contentY = Math.max(0, Math.min(fl.contentHeight - fl.height, fl.contentY - d))
            }
        }
        Text {
            id: colori
            x: te.x; y: te.y
            width: te.width
            visible: te.length <= ed.limiteColori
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
            color: te.length > ed.limiteColori ? Core.c.text : "transparent"
            selectedTextColor: te.length > ed.limiteColori ? Core.c.background : "transparent"
            selectionColor: Core.alfa(Core.c.accent, 0.35)
            selectByMouse: true
            persistentSelection: false
            tabStopDistance: 80
            font.family: Core.fontMono; font.pixelSize: Core.ui.font_size || 15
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
                ed.colora()
                if (ed._caricando) return
                Core.modificato(text)
                sugg.controlla()
            }
            onCursorPositionChanged: if (sugg.aperto) sugg.controlla()
            onActiveFocusChanged: if (!activeFocus) sugg.chiudi()
            Keys.onPressed: ev => ed.tasto(ev)
            TapHandler {
                acceptedModifiers: Qt.ControlModifier
                onTapped: (p) => ed.seguiA(te.positionAt(p.position.x, p.position.y))
            }
            HoverHandler { cursorShape: Qt.IBeamCursor }
        }
    }
    // barra di scorrimento (sottile; si trascina)
    Rectangle {
        id: barraScorr
        visible: fl.contentHeight > fl.height
        anchors.right: parent.right; anchors.rightMargin: 2
        width: maScorr.containsMouse || maScorr.pressed ? 8 : 4
        radius: width / 2
        color: Core.alfa(Core.c.accent, maScorr.pressed ? 0.7 : 0.35)
        height: Math.max(30, fl.height * fl.height / Math.max(1, fl.contentHeight))
        y: (fl.height - height) * fl.contentY / Math.max(1, fl.contentHeight - fl.height)
        MouseArea {
            id: maScorr
            anchors { fill: parent; leftMargin: -6 }
            hoverEnabled: true
            property real da: 0
            property real y0: 0
            onPressed: m => { da = mapToItem(ed, 0, m.y).y; y0 = fl.contentY }
            onPositionChanged: m => {
                if (!pressed) return
                const d = mapToItem(ed, 0, m.y).y - da
                fl.contentY = Math.max(0, Math.min(fl.contentHeight - fl.height, y0 + d * fl.contentHeight / fl.height))
            }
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
        te.remove(ini, fine)
        te.insert(ini, nt)
        te.select(ini, ini + nt.length)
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
        x: Math.max(4, Math.min(ed.width - width - 8, te.x + cur.x - fl.contentX - 12))
        y: {
            const sotto = te.y + cur.y + cur.height - fl.contentY + 4
            return sotto + height > ed.height - 4 ? Math.max(4, sotto - cur.height - height - 8) : sotto
        }
        width: Math.min(360, ed.width - 12)
        height: Math.min(voci.length, 8) * 34 + 10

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
                    width: parent.width; height: 34
                    color: index === sugg.scelta ? Core.alfa(Core.c.accent, 0.2) : "transparent"
                    Text {
                        anchors { left: parent.left; leftMargin: 10; right: det.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                        text: modelData.testo; elide: Text.ElideRight
                        color: sugg.tipo === "tag" ? Core.coloreTag(modelData.valore) : Core.c.text
                        font.family: Core.fontTitoli; font.pixelSize: 13
                    }
                    Text {
                        id: det
                        anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                        width: Math.min(implicitWidth, 140)
                        text: modelData.dettaglio !== modelData.testo ? modelData.dettaglio : ""
                        elide: Text.ElideLeft
                        color: Core.c.dim_text
                        font.family: Core.fontMono; font.pixelSize: 11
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
