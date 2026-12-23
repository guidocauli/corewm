// Core:view — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// L'ispettore: il file (cartella, misura, modifica), per le immagini le
// dimensioni e i dati EXIF (con la posizione GPS, che si apre sulla mappa
// di OpenStreetMap), per i PDF le pagine, la versione e i metadati.
import QtQuick

Rectangle {
    id: isp
    property var finestra
    property var immagine
    property var pdfVista
    color: Core.c.surface
    clip: true
    Rectangle { anchors { left: parent.left; top: parent.top; bottom: parent.bottom } width: 1; color: Core.c.inactive_line }

    // le voci: [titolo] o [chiave, valore]
    readonly property var voci: {
        const f = finestra, d = f.dati, out = []
        if (!f.file) return out
        out.push([Core.tr("ui.vw_file")])
        out.push([Core.tr("ui.vw_nome"), Core.nomeBase(f.file)])
        out.push([Core.tr("ui.vw_cartella"), Core.mostra(Core.cartellaDi(f.file))])
        if (d.file) { out.push([Core.tr("ui.vw_misura"), Core.misura(d.file.size)]); out.push([Core.tr("ui.vw_modifica"), d.file.mtime]) }
        if (!f.pdf) {
            const n = immagine.naturale
            if (n.width > 0) {
                out.push([Core.tr("ui.vw_dimensioni"), n.width + " × " + n.height + " px"])
                out.push([Core.tr("ui.vw_megapixel"), (n.width * n.height / 1e6).toFixed(1) + " MP"])
            }
            if (d.exif && d.exif.items.length) {
                out.push([Core.tr("ui.vw_exif")])
                for (const x of d.exif.items) out.push([Core.tr("ui.vw_x_" + x.k) !== "ui.vw_x_" + x.k ? Core.tr("ui.vw_x_" + x.k) : x.k, x.v])
            }
        } else if (pdfVista.info) {
            const i = pdfVista.info
            out.push([Core.tr("ui.vw_documento")])
            out.push([Core.tr("ui.vw_pagine"), String(i.pages.length)])
            if (i.version) out.push(["PDF", i.version])
            const p = i.pages[pdfVista.corrente - 1]
            if (p) out.push([Core.tr("ui.vw_formato_pagina"), Math.round(p.w * 25.4 / 72) + " × " + Math.round(p.h * 25.4 / 72) + " mm"])
            for (const k of ["Title", "Author", "Subject", "Keywords", "Creator", "Producer", "CreationDate", "ModDate", "Encrypted", "Form", "Tagged"])
                if (i.meta[k] && !((k === "Form" && i.meta[k] === "none") || ((k === "Tagged" || k === "Encrypted") && i.meta[k] === "no")))
                    out.push([Core.tr("ui.vw_m_" + k), i.meta[k]])
        }
        return out
    }

    Flickable {
        BarraScorrimento {}
        anchors { fill: parent; margins: 12; leftMargin: 14 }
        contentHeight: col.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        Column {
            id: col
            width: parent.width
            spacing: 6
            Repeater {
                model: isp.voci
                Item {
                    required property var modelData
                    width: col.width
                    height: modelData.length === 1 ? tit.implicitHeight + 10 : Math.max(k.implicitHeight, val.implicitHeight)
                    Text {
                        id: tit
                        visible: modelData.length === 1
                        anchors.bottom: parent.bottom
                        text: modelData[0].toUpperCase()
                        color: Core.c.accent; font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles", "", 1.5)
                    }
                    Text {
                        id: k
                        visible: modelData.length === 2
                        width: parent.width * 0.42
                        text: modelData[0]; wrapMode: Text.Wrap
                        color: Core.c.dim_text; font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles")
                    }
                    TextEdit {
                        id: val
                        visible: modelData.length === 2
                        x: parent.width * 0.45; width: parent.width * 0.55
                        text: modelData[1] || ""; readOnly: true; selectByMouse: true; wrapMode: TextEdit.WrapAnywhere
                        color: Core.c.text; selectionColor: Core.alfa(Core.c.accent, 0.35)
                        font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles")
                    }
                }
            }
            // posizione della foto
            Pulsante {
                visible: !isp.finestra.pdf && !!isp.finestra.dati.exif && isp.finestra.dati.exif.gps
                testo: Core.tr("ui.vw_mappa"); dimensione: 12
                onPremuto: {
                    const e = isp.finestra.dati.exif
                    Qt.openUrlExternally("https://www.openstreetmap.org/?mlat=" + e.lat + "&mlon=" + e.lon + "#map=16/" + e.lat + "/" + e.lon)
                }
            }
        }
    }
}
