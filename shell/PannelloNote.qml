// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Note dell'incidente in corso, salvate in ~/.config/corewm/note.md.
import QtQuick
import Quickshell.Io

Item {
    id: pannello
    // toccato: l'utente ha scritto qualcosa dopo l'apertura; da quel momento
    // il file non viene più ricaricato sopra il testo
    property bool toccato: false
    property bool carico: false

    FileView {
        id: file
        path: Core.dirConfig + "/note.md"
        printErrors: false
        atomicWrites: true
        onLoaded: if (!pannello.toccato) {
            pannello.carico = true
            area.text = text()
            pannello.carico = false
        }
    }

    Timer {
        id: salva
        interval: 800
        onTriggered: file.setText(area.text)
    }

    Flickable {
        id: scorri
        anchors.fill: parent
        contentHeight: area.implicitHeight
        clip: true
        TextEdit {
            id: area
            width: scorri.width
            wrapMode: TextEdit.Wrap
            color: Core.c.testo
            selectionColor: Core.alfa(Core.c.accento, 0.4)
            font.family: Core.fontMono; font.pixelSize: 13
            focus: true
            onTextChanged: if (!pannello.carico) { pannello.toccato = true; salva.restart() }
            Text {
                visible: !area.text
                text: Core.tr("ui.note_vuoto")
                color: Core.c.testoTenue
                font: area.font
            }
        }
    }
}
