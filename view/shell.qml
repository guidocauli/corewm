// Core:view — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Il visualizzatore di Core:WM, sul modello di Anteprima: immagini (anche
// HEIC, AVIF, JPEG XL e RAW, convertiti) e PDF (pagine con poppler, testo
// da cercare e copiare, indice, collegamenti), miniature, ispettore,
// presentazione. Un'app a sé.
//   corewm-view [FILE]
// Una sola finestra: se Core:view è già avviato, corewm-view gli chiede di
// aprire il file (qs ipc call view open FILE).
import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
    IpcHandler {
        target: "view"
        function open(file: string): void { finestra.visible = true; if (file) vista.apri(file) }
    }
    FloatingWindow {
        id: finestra
        title: vista.file ? Core.nomeBase(vista.file) + " — Core:view" : "Core:view"
        color: Core.c.background
        implicitWidth: Core.ui.width || 1180
        implicitHeight: Core.ui.height || 780
        visible: true
        onVisibleChanged: if (!visible) Qt.quit()
        Finestra {
            id: vista
            anchors.fill: parent
            onFinito: Qt.quit()
            Component.onCompleted: { const p = Quickshell.env("COREWM_VIEW_OPEN"); if (p) apri(p); forceActiveFocus() }
        }
    }
}
