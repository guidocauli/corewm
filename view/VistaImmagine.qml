// Core:view — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Un'immagine: adattata alla finestra o ingrandita (rotella sul punto del
// puntatore, trascinare per spostarsi, doppio clic tra adatta e 1:1),
// ruotata e specchiata solo nella vista. GIF e WebP animate si muovono.
// I formati che Qt non legge (HEIC, AVIF, JPEG XL, RAW) passano dalla
// conversione del motore. L'orientamento EXIF si applica da sé.
import QtQuick

Item {
    id: v
    property string file: ""
    property real scala: 1
    property bool adatta: true
    property int rotazione: 0          // 0, 90, 180, 270
    property bool specchio: false
    property string sorgente: ""
    property string errore: ""
    property bool convertendo: false
    readonly property bool animata: /\.(gif|webp)$/i.test(file)
    readonly property var img: animata ? animata_ : fissa
    // la misura vera (già girata secondo l'EXIF), presa quando l'immagine è
    // pronta: un legame diretto farebbe un giro (misura → scala → misura)
    property size naturale: Qt.size(0, 0)
    function prendiMisura(i) { naturale = i.status === Image.Ready ? Qt.size(i.implicitWidth, i.implicitHeight) : Qt.size(0, 0) }
    // a fine evento (non dentro il cambio di stato dell'immagine)
    Timer { id: tMisura; interval: 0; onTriggered: v.prendiMisura(v.img) }
    readonly property bool pronta: img.status === Image.Ready
    readonly property bool girata: rotazione % 180 !== 0
    readonly property real lw: girata ? naturale.height : naturale.width
    readonly property real la: girata ? naturale.width : naturale.height
    readonly property real scalaAdatta: lw > 0 && la > 0 ? Math.max(0.02, Math.min(1, (fl.width - 24) / lw, (fl.height - 24) / la)) : 1
    readonly property real scalaVista: adatta ? scalaAdatta : scala
    signal cambiata()

    onFileChanged: { errore = ""; convertendo = false; sorgente = file ? "file://" + encodeURI(file).replace(/#/g, "%23").replace(/\?/g, "%3F") : ""; adatta = true; rotazione = 0; specchio = false }

    // ingrandisci di un fattore, tenendo fermo il punto (coordinate della vista)
    function zoom(f, px, py) {
        const vecchia = scalaVista
        const nuova = Math.max(0.02, Math.min(32, vecchia * f))
        if (px === undefined) { px = fl.width / 2; py = fl.height / 2 }
        const cx = (fl.contentX + px - cont.x) / vecchia, cy = (fl.contentY + py - cont.y) / vecchia
        adatta = false
        scala = nuova
        Qt.callLater(() => {
            fl.contentX = Math.max(0, Math.min(fl.contentWidth - fl.width, cx * nuova + cont.x - px))
            fl.contentY = Math.max(0, Math.min(fl.contentHeight - fl.height, cy * nuova + cont.y - py))
        })
        cambiata()
    }
    function unoAUno() { zoom(1 / scalaVista) }
    function adattaVista() { adatta = true; cambiata() }
    function ruota(d) { rotazione = (rotazione + d + 360) % 360; cambiata() }

    Flickable {
        BarraScorrimento {}
        BarraScorrimento { orizzontale: true }
        id: fl
        anchors.fill: parent
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        contentWidth: Math.max(width, v.lw * v.scalaVista + 24)
        contentHeight: Math.max(height, v.la * v.scalaVista + 24)
        interactive: !v.adatta || contentWidth > width || contentHeight > height
        Item {
            id: cont
            width: v.lw * v.scalaVista; height: v.la * v.scalaVista
            x: (fl.contentWidth - width) / 2; y: (fl.contentHeight - height) / 2
            // scacchiera sotto le immagini trasparenti
            Image {
                anchors.fill: parent
                visible: v.pronta && /\.(png|webp|gif|svgz?|ico|tiff?|avif|heic)$/i.test(v.file)
                fillMode: Image.Tile
                source: "data:image/png;base64,iVBORw0KGgoAAAANSUhEUgAAABgAAAAYCAIAAABvFaqvAAAAKklEQVR4nGNQUtcliLT0zQgihlGDRg0aNQivQcQoIsayUYNGDRo1CC8CAOdMJbB3gv32AAAAAElFTkSuQmCC"
            }
            Item {
                anchors.centerIn: parent
                width: v.naturale.width * v.scalaVista; height: v.naturale.height * v.scalaVista
                rotation: v.rotazione
                transform: Scale { origin.x: width / 2; xScale: v.specchio ? -1 : 1 }
                Image {
                    id: fissa
                    anchors.fill: parent
                    visible: !v.animata
                    source: v.animata ? "" : v.sorgente
                    asynchronous: true; autoTransform: true; cache: false
                    smooth: true; mipmap: true    // (fisso: cambiarlo ricaricherebbe l'immagine)
                    fillMode: Image.Stretch
                    onStatusChanged: { if (!v.animata) tMisura.restart(); if (status === Image.Error) v.converti() }
                }
                AnimatedImage {
                    id: animata_
                    anchors.fill: parent
                    visible: v.animata
                    source: v.animata ? v.sorgente : ""
                    asynchronous: true; cache: false; smooth: true
                    playing: v.visible
                    onStatusChanged: { if (v.animata) tMisura.restart(); if (status === Image.Error) v.converti() }
                }
            }
        }
        // rotella: ingrandisce sul puntatore; Maiusc: di lato
        WheelHandler {
            // sotto Wayland Qt dà anche la rotella del mouse come touchpad
            acceptedDevices: PointerDevice.AllDevices
            onWheel: ev => {
                const d = ev.angleDelta.y !== 0 ? ev.angleDelta.y : ev.pixelDelta.y
                if (d === 0) return
                if (ev.modifiers & Qt.ShiftModifier) { fl.contentX = Math.max(0, Math.min(fl.contentWidth - fl.width, fl.contentX - d)); return }
                // (coordinate del contenuto: il gestore sta nel contentItem)
                v.zoom(d > 0 ? 1.15 : 1 / 1.15, ev.x - fl.contentX, ev.y - fl.contentY)
            }
        }
        TapHandler {
            onDoubleTapped: ev => {
                if (v.adatta && v.scalaAdatta < 1) v.zoom(1 / v.scalaVista, ev.position.x - fl.contentX, ev.position.y - fl.contentY)
                else v.adattaVista()
            }
        }
    }

    // conversione: una volta per file
    function converti() {
        if (convertendo || !file || sorgente.indexOf("/.cache/corewm/view/") >= 0) {
            if (sorgente.indexOf("/.cache/corewm/view/") >= 0) errore = Core.tr("ui.vw_non_leggibile")
            return
        }
        convertendo = true
        const f = file
        Core.chiedi(["convert", f], (ok, d) => {
            if (f !== v.file) return
            convertendo = false
            if (ok) sorgente = "file://" + d.path
            else errore = d.error
        })
    }

    Column {
        anchors.centerIn: parent
        spacing: 8
        visible: v.errore !== "" || v.convertendo || (!v.pronta && v.img.status === Image.Loading)
        Text {
            anchors.horizontalCenter: parent.horizontalCenter
            text: v.errore ? v.errore : v.convertendo ? Core.tr("ui.vw_converto") : Core.tr("ui.vw_carico")
            color: v.errore ? Core.c.critical : Core.c.dim_text
            font.family: Core.car(14, "titles"); font.pixelSize: Core.px(14, "titles"); font.hintingPreference: Core.nitido(14, "titles"); font.letterSpacing: Core.passo(14, "titles")
            width: Math.min(implicitWidth, v.width - 40); wrapMode: Text.Wrap; horizontalAlignment: Text.AlignHCenter
        }
    }
}
