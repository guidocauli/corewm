// Core:view — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// La barra laterale: le miniature (pagine del PDF o immagini della
// cartella, disegnate solo quelle che si vedono) e, per i PDF con i
// segnalibri, l'indice. Un clic porta lì.
import QtQuick

Rectangle {
    id: lat
    property var finestra
    property var pdfVista
    property var cartella
    property string scheda: "miniature"          // miniature, indice
    readonly property bool pdf: finestra.pdf
    readonly property bool conIndice: pdf && pdfVista.struttura.outline.length > 0
    color: Core.c.surface
    clip: true
    Rectangle { anchors { right: parent.right; top: parent.top; bottom: parent.bottom } width: 1; color: Core.c.inactive_line }

    Row {
        id: schede
        visible: lat.conIndice
        height: visible ? 34 : 0
        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 6 }
        spacing: 6
        Pulsante { testo: Core.tr("ui.vw_miniature"); dimensione: 11; accento: lat.scheda === "miniature"; onPremuto: lat.scheda = "miniature" }
        Pulsante { testo: Core.tr("ui.vw_indice"); dimensione: 11; accento: lat.scheda === "indice"; onPremuto: lat.scheda = "indice" }
    }

    // --- pagine del PDF ------------------------------------------------------------
    ListView {
        BarraScorrimento {}
        id: pagine
        visible: lat.pdf && (lat.scheda === "miniature" || !lat.conIndice)
        anchors { left: parent.left; right: parent.right; top: schede.bottom; bottom: parent.bottom; margins: 8; rightMargin: 9 }
        clip: true
        spacing: 10
        cacheBuffer: 300
        model: lat.pdf && lat.pdfVista.info ? lat.pdfVista.pagine : 0
        boundsBehavior: Flickable.StopAtBounds
        readonly property int corrente: lat.pdfVista.corrente
        onCorrenteChanged: if (visible) positionViewAtIndex(corrente - 1, ListView.Contain)
        delegate: Item {
            id: mp
            required property int index
            readonly property var dim: lat.pdfVista.info.pages[index]
            width: pagine.width
            height: lw * dim.h / dim.w + 22
            readonly property real lw: Math.min(width - 16, (width - 16) * Math.min(1, dim.w / lat.pdfVista.maxL * 1.2))
            property string sorgente: ""
            Component.onCompleted: {
                const f = lat.pdfVista.file
                Core.chiedi(["page", f, String(index + 1), String(Math.round(lw * Screen.devicePixelRatio))], (ok, d) => {
                    if (ok && f === lat.pdfVista.file) mp.sorgente = Core.urlDi(d.path)
                })
            }
            Rectangle {
                id: foglio
                anchors.horizontalCenter: parent.horizontalCenter
                width: mp.lw; height: mp.height - 22
                color: "white"
                border.width: mp.index + 1 === lat.pdfVista.corrente ? 2 : 1
                border.color: mp.index + 1 === lat.pdfVista.corrente ? Core.c.accent : Core.c.inactive_line
                Image { anchors.fill: parent; anchors.margins: parent.border.width; source: mp.sorgente; asynchronous: true; smooth: true; mipmap: true }
            }
            Text {
                anchors { horizontalCenter: parent.horizontalCenter; top: foglio.bottom; topMargin: 3 }
                text: mp.index + 1
                color: mp.index + 1 === lat.pdfVista.corrente ? Core.c.accent : Core.c.dim_text
                font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles")
            }
            // in modifica: Ctrl+clic aggiunge o toglie, Maiusc+clic un intervallo
            readonly property bool scelta: lat.finestra.modifica && lat.finestra.pagineScelte.indexOf(index + 1) >= 0
            Rectangle {
                visible: mp.scelta
                anchors.fill: foglio; anchors.margins: -4
                color: Core.alfa(Core.c.accent, 0.18); border.color: Core.c.accent; border.width: 2
                z: -1
            }
            MouseArea {
                anchors.fill: parent
                onClicked: m => {
                    const n = mp.index + 1, f = lat.finestra
                    lat.pdfVista.vai(n)
                    if (!f.modifica) return
                    let s = f.pagineScelte.slice()
                    if (m.modifiers & Qt.ControlModifier) s = s.indexOf(n) >= 0 ? s.filter(x => x !== n) : s.concat([n])
                    else if ((m.modifiers & Qt.ShiftModifier) && s.length) {
                        const a = s[s.length - 1]
                        for (let i = Math.min(a, n); i <= Math.max(a, n); i++) if (s.indexOf(i) < 0) s.push(i)
                    } else s = s.length === 1 && s[0] === n ? [] : [n]
                    f.pagineScelte = s
                }
            }
        }
    }

    // --- indice del PDF ------------------------------------------------------------
    ListView {
        BarraScorrimento {}
        id: indice
        visible: lat.conIndice && lat.scheda === "indice"
        anchors { left: parent.left; right: parent.right; top: schede.bottom; bottom: parent.bottom; margins: 6; rightMargin: 7 }
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        model: {
            const out = []
            const giu = (l, p) => { for (const x of l) { out.push({ t: x.title, page: x.page, y: x.y, p: p }); if (x.kids) giu(x.kids, p + 1) } }
            giu(lat.pdfVista.struttura.outline, 0)
            return out
        }
        delegate: Item {
            required property var modelData
            width: indice.width; height: Core.alto(28)
            Rectangle { anchors.fill: parent; color: sopraI.hovered ? Core.alfa(Core.c.accent, 0.08) : "transparent" }
            Text {
                anchors { left: parent.left; leftMargin: 6 + modelData.p * 14; right: num.left; rightMargin: 6; verticalCenter: parent.verticalCenter }
                elide: Text.ElideRight
                text: modelData.t
                color: modelData.page ? Core.c.text : Core.c.dim_text
                font.family: Core.car(modelData.p === 0 ? 13 : 12, "titles"); font.pixelSize: Core.px(modelData.p === 0 ? 13 : 12, "titles"); font.hintingPreference: Core.nitido(modelData.p === 0 ? 13 : 12, "titles"); font.letterSpacing: Core.passo(modelData.p === 0 ? 13 : 12, "titles")
            }
            Text {
                id: num
                anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                text: modelData.page || ""
                color: Core.c.dim_text; font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles")
            }
            HoverHandler { id: sopraI; cursorShape: modelData.page ? Qt.PointingHandCursor : Qt.ArrowCursor }
            TapHandler { onTapped: if (modelData.page) lat.pdfVista.vai(modelData.page, modelData.y) }
        }
    }

    // le miniature si chiedono due alla volta, dalle ultime comparse; quelle
    // scorse via nel frattempo si saltano
    property var fila: []
    property var aVista: ({})
    property int attive: 0
    signal miniPronta(string p, string url)
    function chiediMini(p) { aVista[p] = true; fila.push(p); Qt.callLater(avantiMini) }
    function lasciaMini(p) { delete aVista[p] }
    function avantiMini() {
        while (attive < 2 && fila.length) {
            const p = fila.pop()
            if (!aVista[p]) continue
            attive++
            Core.chiedi(["thumb", p], (ok, d) => {
                attive--
                miniPronta(p, ok ? Core.urlDi(d.path) : p.indexOf("/corewm/mounts/") < 0 ? Core.urlDi(p) : "")
                avantiMini()
            })
        }
    }

    // --- immagini della cartella -----------------------------------------------------
    ListView {
        BarraScorrimento {}
        id: immagini
        visible: !lat.pdf
        anchors { fill: parent; margins: 8; rightMargin: 9 }
        clip: true
        spacing: 8
        cacheBuffer: 200
        model: lat.pdf || !lat.visible ? null : lat.cartella
        boundsBehavior: Flickable.StopAtBounds
        readonly property int corrente: lat.finestra.posizione
        onCorrenteChanged: if (corrente >= 0) positionViewAtIndex(corrente, ListView.Contain)
        delegate: Item {
            id: mi
            required property int index
            required property string filePath
            required property string fileName
            readonly property bool qui: index === lat.finestra.posizione
            property string mini: ""
            property bool chiesta: false
            width: immagini.width; height: 112
            Component.onCompleted: lat.chiediMini(filePath)
            Component.onDestruction: lat.lasciaMini(filePath)
            Connections { target: lat; function onMiniPronta(p, url) { if (p === mi.filePath) { mi.mini = url; mi.chiesta = true } } }
            Rectangle {
                anchors.fill: parent
                color: mi.qui ? Core.alfa(Core.c.accent, 0.12) : "transparent"
                border.width: mi.qui ? 1 : 0; border.color: Core.c.accent
            }
            Image {
                id: mini
                anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 6 }
                width: parent.width - 12; height: 80
                fillMode: Image.PreserveAspectFit
                sourceSize.width: 256; sourceSize.height: 160
                asynchronous: true; autoTransform: true; smooth: true
                // la miniatura in cache, comune a Core:File; ciò che il motore non
                // sa ridurre (SVG, HEIC…) lo legge Qt, ma mai da un telefono
                source: mi.mini
            }
            Text {
                anchors.centerIn: mini
                visible: mini.status === Image.Error || (mi.chiesta && mi.mini === "")
                text: Core.estensione(mi.fileName).toUpperCase()
                color: Core.c.dim_text; font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
            }
            Text {
                anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 6 }
                horizontalAlignment: Text.AlignHCenter
                elide: Text.ElideMiddle
                text: mi.fileName
                color: mi.qui ? Core.c.accent : Core.c.dim_text
                font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles")
            }
            TapHandler { onTapped: lat.finestra.apri(mi.filePath) }
        }
    }
}
