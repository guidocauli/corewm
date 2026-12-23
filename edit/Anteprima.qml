// Core:Edit — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// L'anteprima di un file Markdown, accanto all'editor o al suo posto. Il
// testo è diviso in blocchi (Markdown.js): si rifà poco dopo l'ultima
// modifica, solo se si vede e solo per i blocchi cambiati, e scorre con
// l'editor. Le immagini si leggono solo dal disco: quelle in rete restano
// collegamenti.
// Clic su un collegamento: un file si apre nell'editor, #sezione ci va, il
// resto lo apre il browser.
import QtQuick
import Quickshell
import "Markdown.js" as Markdown
import "Sintassi.js" as Sintassi

Rectangle {
    id: ap
    property var ed: null
    property string percorso: ""       // "" o su un host: niente immagini né file vicini
    property bool insieme: true        // accanto all'editor: lo segue
    signal apriFile(string percorso)
    color: Core.c.background
    readonly property string cartella: percorso ? percorso.slice(0, percorso.lastIndexOf("/") + 1) : ""
    readonly property int corpo: Core.ui.font_size || 15

    ListModel { id: modello }
    property var _blocchi: []
    property var _di: null             // l'editor dei blocchi mostrati
    function aggiorna() {
        if (!visible || !ed) return
        const n = Markdown.blocchi(ed.campo.text, Core.c.accent.toString()), v = _di === ed ? _blocchi : []
        const uguale = (a, b) => a.tipo === b.tipo && a.md === b.md && a.info === b.info
        // solo i blocchi cambiati: gli altri non si ridisegnano
        let i = 0, j = 0
        const min = Math.min(n.length, v.length)
        while (i < min && uguale(n[i], v[i])) i++
        while (j < min - i && uguale(n[n.length - 1 - j], v[v.length - 1 - j])) j++
        const riga = b => ({ tipo: b.tipo, md: b.md, info: b.info })
        const vecchi = v.length - i - j, nuovi = n.length - i - j
        for (let k = 0; k < Math.min(vecchi, nuovi); k++) modello.set(i + k, riga(n[i + k]))
        if (vecchi > nuovi) modello.remove(i + nuovi, vecchi - nuovi)
        for (let k = vecchi; k < nuovi; k++) modello.insert(i + k, riga(n[i + k]))
        const altro = _di !== ed
        _blocchi = n
        _di = ed
        if (altro) lista.positionViewAtBeginning()
        if (insieme) Qt.callLater(segui)
    }
    // il blocco alla riga in cima all'editor, in cima
    function segui() {
        if (!visible || !insieme || !ed || _di !== ed || !_blocchi.length) return
        const mr = ed.vista.contentHeight - ed.vista.height
        if (mr > 4 && ed.vista.contentY >= mr - 2) { lista.positionViewAtEnd(); return }
        const r = ed.rigaAllaY(ed.vista.contentY)
        if (r < 1) { lista.positionViewAtBeginning(); return }
        let lo = 0, hi = _blocchi.length
        while (lo < hi) { const h = (lo + hi) >> 1; if (_blocchi[h].riga <= r) lo = h + 1; else hi = h }
        const i = Math.max(0, lo - 1), b = _blocchi[i]
        lista.positionViewAtIndex(i, ListView.Beginning)
        const e = lista.itemAtIndex(i)
        if (e) lista.contentY = Math.min(Math.max(lista.originY, lista.originY + lista.contentHeight - lista.height), lista.contentY + e.height * Math.max(0, Math.min(1, (r - b.riga) / b.righe)))
    }
    function vaiAncora(a) {
        a = decodeURIComponent(a).toLowerCase()
        const i = _blocchi.findIndex(b => b.tipo === "titolo" && b.info === a)
        if (i < 0) return
        if (insieme && ed) { ed.vista.contentY = Math.max(0, Math.min(ed.vista.contentHeight - ed.vista.height, ed.yRiga(_blocchi[i].riga) + ed.margine)) }
        lista.positionViewAtIndex(i, ListView.Beginning)
    }
    function collegamento(l) {
        if (l[0] === "#") { vaiAncora(l.slice(1)); return }
        if (/^[a-z][a-z0-9+.-]+:/i.test(l) && !/^file:/i.test(l)) { Qt.openUrlExternally(l); return }
        let p = decodeURIComponent(l.replace(/^file:\/\//i, "").replace(/[#?].*$/, ""))
        if (p[0] !== "/") { if (!cartella) return; p = cartella + p }
        // «..» e «.»
        const v = []
        for (const x of p.split("/")) { if (x === "..") v.pop(); else if (x !== "." && x !== "") v.push(x) }
        ap.apriFile("/" + v.join("/"))
    }
    Timer { id: tRendi; interval: ap.ed && ap.ed.campo.length > 300000 ? 700 : 180; onTriggered: ap.aggiorna() }
    Connections {
        target: ap.ed
        function onTestoCambiato() { tRendi.restart() }
        function onScorso() { if (ap.visible) ap.segui() }
    }
    onEdChanged: Qt.callLater(aggiorna)
    onVisibleChanged: if (visible) aggiorna()
    onInsiemeChanged: Qt.callLater(segui)

    component Prosa: Text {
        id: pr
        property color tinta: Core.c.text
        textFormat: Text.MarkdownText
        wrapMode: Text.Wrap
        color: tinta
        baseUrl: ap.cartella ? "file://" + encodeURI(ap.cartella) : ""
        font.family: Core.griglia.nome(Core.fontMono, ap.corpo); font.pixelSize: ap.corpo; font.hintingPreference: Core.griglia.nitido(Core.fontMono, ap.corpo); font.letterSpacing: Core.griglia.passo(Core.fontMono, ap.corpo)
        lineHeight: 1.15
        onLinkActivated: l => ap.collegamento(l)
        HoverHandler { cursorShape: pr.hoveredLink ? Qt.PointingHandCursor : Qt.ArrowCursor }
    }

    ListView {
        id: lista
        BarraScorrimento {}
        anchors { fill: parent; topMargin: 6; bottomMargin: 6 }
        clip: true
        model: modello
        spacing: 12
        cacheBuffer: 600
        boundsBehavior: Flickable.StopAtBounds
        header: Item { width: 1; height: 10 }
        footer: Item { width: 1; height: 40 }
        delegate: Item {
            id: bl
            required property string tipo
            required property string md
            required property string info
            readonly property real largo: Math.max(40, lista.width - 48)
            width: lista.width
            height: dentro.item ? dentro.item.height : 0
            Loader {
                id: dentro
                x: 22
                sourceComponent: bl.tipo === "codice" || bl.tipo === "dati" ? cCodice : bl.tipo === "immagine" ? cImmagine
                               : bl.tipo === "linea" ? cLinea : bl.tipo === "citazione" ? cCitazione : cTesto
            }
            Component { id: cTesto; Prosa { width: bl.largo; text: bl.md; tinta: bl.tipo === "titolo" ? Core.c.accent : Core.c.text } }
            Component { id: cLinea; Item { width: bl.largo; height: 13; Rectangle { y: 6; width: parent.width; height: 1; color: Core.c.inactive_line } } }
            Component {
                id: cCitazione
                Item {
                    readonly property color tinta: /warning|caution|important/.test(bl.info) ? Core.c.maintenance : bl.info ? Core.c.accent : Core.c.dim_text
                    width: bl.largo; height: cit.height + 8
                    Rectangle { width: 3; height: parent.height; color: parent.tinta }
                    Prosa { id: cit; x: 14; y: 4; width: parent.width - 14; text: bl.md; tinta: bl.info ? Core.c.text : Core.c.dim_text }
                }
            }
            Component {
                id: cImmagine
                Item {
                    width: bl.largo; height: img.status === Image.Ready ? img.height : manca.height
                    Image {
                        id: img
                        source: !ap.cartella && !/^(file:|\/)/.test(bl.md) ? "" : /^file:/.test(bl.md) ? bl.md : "file://" + (bl.md[0] === "/" ? bl.md : encodeURI(ap.cartella) + bl.md)
                        asynchronous: true
                        fillMode: Image.PreserveAspectFit
                        width: Math.min(implicitWidth, bl.largo)
                        height: implicitWidth > 0 ? implicitHeight * width / implicitWidth : 0
                    }
                    Testo { id: manca; visible: img.status !== Image.Ready && img.status !== Image.Loading; text: "[" + (bl.info || bl.md) + "]"; color: Core.c.dim_text; corpo: 13 }
                }
            }
            Component {
                id: cCodice
                Rectangle {
                    readonly property string lingua: bl.info ? Sintassi.daNome(bl.info) : "testo"
                    width: bl.largo; height: cod.implicitHeight + 20
                    color: Core.c.surface
                    border.width: 1; border.color: Core.c.inactive_line
                    Flickable {
                        id: flc
                        BarraScorrimento { orizzontale: true }
                        anchors { fill: parent; margins: 1 }
                        contentWidth: cod.implicitWidth + 24
                        clip: true
                        interactive: false
                        boundsBehavior: Flickable.StopAtBounds
                        Text {
                            id: cod
                            x: 12; y: 9
                            textFormat: Text.RichText
                            color: bl.tipo === "dati" ? Core.c.dim_text : Core.c.text
                            font.family: Core.griglia.nome(Core.fontMono, ap.corpo); font.pixelSize: ap.corpo; font.hintingPreference: Core.griglia.nitido(Core.fontMono, ap.corpo); font.letterSpacing: Core.griglia.passo(Core.fontMono, ap.corpo)
                            text: {
                                let st = ""
                                const o = []
                                for (const r of bl.md.split("\n", 2000)) { const h = Sintassi.html(lingua, Sintassi.espandi(r, 4), st, Core.colori); o.push(h.html); st = h.stato }
                                return '<div style="white-space:pre">' + o.join("<br>") + "</div>"
                            }
                        }
                    }
                }
            }
        }
    }
    Testo { anchors.centerIn: parent; visible: modello.count === 0; text: Core.tr("ui.ed_md_vuoto"); color: Core.c.dim_text; corpo: 13 }
}
