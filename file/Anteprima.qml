// Core:File — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Anteprima rapida dell'elemento sotto il cursore del pannello attivo:
// testo, immagini, pagine dei PDF, esadecimale per i binari (anche su un
// host via SFTP).
import QtQuick

Smussato {
    id: ant
    property var pannello
    readonly property var voce: pannello && pannello.cursore >= 0 && pannello.cursore < pannello.elenco.length ? pannello.elenco[pannello.cursore] : null
    property var dati: null
    property string errore: ""
    property int richiesta: 0
    riempimento: Core.c.surface
    linea: Core.c.inactive_line
    smusso: 8

    onVoceChanged: attesa.restart()
    onVisibleChanged: if (visible) attesa.restart()
    Timer {
        id: attesa
        interval: 180
        onTriggered: {
            ant.dati = null; ant.errore = ""
            const v = ant.voce
            if (!v || !ant.visible) return
            if (v.dir) { ant.dati = { type: "folder" }; return }
            ant.chiedi(v, 1)
        }
    }
    function chiedi(v, pagina) {
        const n = ++ant.richiesta
        Core.richiesta("preview", { place: ant.pannello.luogo, path: v.path, page: pagina },
                       d => { if (n === ant.richiesta) { ant.dati = d; ant.errore = "" } },
                       e => { if (n === ant.richiesta) ant.errore = e })
    }
    readonly property bool pdf: !!dati && dati.type === "pdf"
    // pagina del PDF: si chiede quella nuova e si tiene la vecchia finché non arriva
    function pagina(passo) {
        if (!pdf || !voce) return
        const p = dati.page + passo
        if (p < 1 || (dati.pages > 0 && p > dati.pages)) return
        chiedi(voce, p)
    }

    Column {
        id: testa
        x: 12; y: 12
        width: parent.width - 24
        spacing: 6
        Icona {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: !ant.dati || (ant.dati.type !== "image" && ant.dati.type !== "pdf")
            lato: 64
            source: ant.voce ? Core.iconaDi(ant.voce, 64) : ""
        }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WrapAnywhere
            maximumLineCount: 3
            elide: Text.ElideRight
            text: ant.voce ? ant.voce.name : Core.tr("ui.fm_niente_anteprima")
            color: Core.c.accent
            font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text"); font.bold: true
        }
        Text {
            visible: !!ant.voce
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: !ant.voce ? "" : (ant.voce.dir ? Core.tr("ui.fm_cartella") : ant.voce.mime + "  ·  " + Core.misura(ant.voce.size))
                  + "\n" + ant.voce.permissions + "  " + ant.voce.owner + ":" + ant.voce.group
                  + "\n" + Core.data(ant.voce.changed)
                  + (ant.voce.destination ? "\n→ " + ant.voce.destination : "")
            color: Core.c.dim_text
            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
        }
        Rectangle { width: parent.width; height: 1; color: Core.c.inactive_line }
    }
    Item {
        anchors { left: parent.left; right: parent.right; top: testa.bottom; bottom: parent.bottom; margins: 12 }
        clip: true
        Image {
            visible: !!ant.dati && ant.dati.type === "image"
            anchors.fill: parent
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            sourceSize: Qt.size(width * 2, height * 2)
            source: ant.dati && ant.dati.type === "image" ? "file://" + ant.dati.local : ""
        }
        // PDF: la pagina e sotto i comandi per scorrere
        Image {
            id: paginaPdf
            visible: ant.pdf
            anchors { left: parent.left; right: parent.right; top: parent.top; bottom: comandiPdf.top; bottomMargin: 6 }
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            cache: false
            source: ant.pdf ? "file://" + ant.dati.local : ""
            MouseArea {
                anchors.fill: parent
                acceptedButtons: Qt.NoButton
                onWheel: w => ant.pagina(w.angleDelta.y < 0 ? 1 : -1)
            }
        }
        Row {
            id: comandiPdf
            visible: ant.pdf
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom }
            height: visible ? 26 : 0
            spacing: 14
            Repeater {
                model: [{ t: "◂", p: -1 }, { t: "", p: 0 }, { t: "▸", p: 1 }]
                Text {
                    required property var modelData
                    anchors.verticalCenter: parent.verticalCenter
                    text: modelData.p === 0
                        ? (ant.pdf ? ant.dati.page + (ant.dati.pages > 0 ? " / " + ant.dati.pages : "") : "")
                        : modelData.t
                    color: modelData.p === 0 ? Core.c.dim_text : (zona.containsMouse ? Core.c.accent : Core.c.text)
                    font.family: Core.car(modelData.p === 0 ? 12 : 16, "text"); font.pixelSize: Core.px(modelData.p === 0 ? 12 : 16, "text"); font.hintingPreference: Core.nitido(modelData.p === 0 ? 12 : 16, "text"); font.letterSpacing: Core.passo(modelData.p === 0 ? 12 : 16, "text")
                    MouseArea {
                        id: zona
                        enabled: parent.modelData.p !== 0
                        anchors { fill: parent; margins: -6 }
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: ant.pagina(parent.modelData.p)
                    }
                }
            }
        }
        Flickable {
            BarraScorrimento {}
            visible: !!ant.dati && (ant.dati.type === "text" || ant.dati.type === "binary")
            anchors.fill: parent
            contentWidth: testo.implicitWidth
            contentHeight: testo.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            clip: true
            Text {
                id: testo
                text: ant.dati && ant.dati.text ? ant.dati.text + (ant.dati.truncated ? "\n…" : "") : ""
                textFormat: Text.PlainText
                color: ant.dati && ant.dati.type === "binary" ? Core.c.dim_text : Core.c.text
                font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
            }
        }
        Text {
            visible: ant.errore !== ""
            width: parent.width
            wrapMode: Text.Wrap
            text: ant.errore
            color: Core.c.critical
            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
        }
    }
}
