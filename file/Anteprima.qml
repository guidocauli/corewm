// Core:File — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Anteprima rapida dell'elemento sotto il cursore del pannello attivo:
// testo, immagini, esadecimale per i binari (anche su un host via SFTP).
import QtQuick

Smussato {
    id: ant
    property var pannello
    readonly property var voce: pannello && pannello.cursore >= 0 && pannello.cursore < pannello.elenco.length ? pannello.elenco[pannello.cursore] : null
    property var dati: null
    property string errore: ""
    property int richiesta: 0
    riempimento: Core.c.superficie
    linea: Core.c.lineaInattiva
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
            if (v.dir) { ant.dati = { tipo: "cartella" }; return }
            const n = ++ant.richiesta
            Core.richiesta("anteprima", { luogo: ant.pannello.luogo, percorso: v.percorso }, d => { if (n === ant.richiesta) ant.dati = d },
                           e => { if (n === ant.richiesta) ant.errore = e })
        }
    }

    Column {
        id: testa
        x: 12; y: 12
        width: parent.width - 24
        spacing: 6
        Icona {
            anchors.horizontalCenter: parent.horizontalCenter
            visible: !ant.dati || ant.dati.tipo !== "immagine"
            lato: 64
            source: ant.voce ? Core.iconaDi(ant.voce, 64) : ""
        }
        Text {
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.WrapAnywhere
            maximumLineCount: 3
            elide: Text.ElideRight
            text: ant.voce ? ant.voce.nome : Core.tr("ui.fm_niente_anteprima")
            color: Core.c.accento
            font.family: Core.fontMono; font.pixelSize: 13; font.bold: true
        }
        Text {
            visible: !!ant.voce
            width: parent.width
            horizontalAlignment: Text.AlignHCenter
            wrapMode: Text.Wrap
            text: !ant.voce ? "" : (ant.voce.dir ? Core.tr("ui.fm_cartella") : ant.voce.mime + "  ·  " + Core.misura(ant.voce.dimensione))
                  + "\n" + ant.voce.permessi + "  " + ant.voce.proprietario + ":" + ant.voce.gruppo
                  + "\n" + Core.data(ant.voce.modificato)
                  + (ant.voce.destinazione ? "\n→ " + ant.voce.destinazione : "")
            color: Core.c.testoTenue
            font.family: Core.fontMono; font.pixelSize: 11
        }
        Rectangle { width: parent.width; height: 1; color: Core.c.lineaInattiva }
    }
    Item {
        anchors { left: parent.left; right: parent.right; top: testa.bottom; bottom: parent.bottom; margins: 12 }
        clip: true
        Image {
            visible: !!ant.dati && ant.dati.tipo === "immagine"
            anchors.fill: parent
            fillMode: Image.PreserveAspectFit
            asynchronous: true
            sourceSize: Qt.size(width * 2, height * 2)
            source: ant.dati && ant.dati.tipo === "immagine" ? "file://" + ant.dati.locale : ""
        }
        Flickable {
            visible: !!ant.dati && (ant.dati.tipo === "testo" || ant.dati.tipo === "binario")
            anchors.fill: parent
            contentWidth: testo.implicitWidth
            contentHeight: testo.implicitHeight
            boundsBehavior: Flickable.StopAtBounds
            clip: true
            Text {
                id: testo
                text: ant.dati && ant.dati.testo ? ant.dati.testo + (ant.dati.troncato ? "\n…" : "") : ""
                textFormat: Text.PlainText
                color: ant.dati && ant.dati.tipo === "binario" ? Core.c.testoTenue : Core.c.testo
                font.family: Core.fontMono; font.pixelSize: 11
            }
        }
        Text {
            visible: ant.errore !== ""
            width: parent.width
            wrapMode: Text.Wrap
            text: ant.errore
            color: Core.c.critico
            font.family: Core.fontMono; font.pixelSize: 11
        }
    }
}
