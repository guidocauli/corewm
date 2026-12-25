//@ pragma NativeTextRendering
// Core:view — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Il visualizzatore di Core:WM, sul modello di Anteprima: immagini (anche
// HEIC, AVIF, JPEG XL e RAW, convertiti) e PDF (pagine con poppler, testo
// da cercare e copiare, indice, collegamenti), miniature, ispettore,
// presentazione. Un'app a sé.
//   corewm-view [--edit] [FILE]
// Una sola finestra: se Core:view è già avviato, corewm-view gli chiede di
// aprire il file (qs ipc call view open FILE).
import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
    // un aggiornamento dei pacchetti sostituisce questi file uno alla volta:
    // niente ricarica a metà (errori, e il lavoro aperto andrebbe perso); la
    // versione nuova vale dalla prossima apertura
    settings.watchFiles: false
    IpcHandler {
        target: "view"
        function open(file: string): void { finestra.visible = true; if (file) vista.apri(file) }
        // aprire per ritoccare (le schermate: «Annota»)
        function edit(file: string): void { finestra.visible = true; if (file) vista.apriEModifica(file) }
    }
    FloatingWindow {
        id: finestra
        onDevicePixelRatioChanged: Core.griglia.finestra = devicePixelRatio
        title: vista.file ? Core.nomeBase(vista.file) + " — Core:view" : "Core:view"
        color: Core.c.background
        implicitWidth: Core.ui.width || 1180
        implicitHeight: Core.ui.height || 780
        visible: true
        property bool uscita: false
        // chiusa dal window manager con modifiche: torna e chiede (Wayland non
        // permette di rifiutare la chiusura)
        onVisibleChanged: {
            if (visible || uscita) return
            if (!vista.modificato) { Qt.quit(); return }
            Qt.callLater(() => { finestra.visible = true; vista.esci() })
        }
        Finestra {
            id: vista
            anchors.fill: parent
            onFinito: { finestra.uscita = true; Qt.quit() }
            Component.onCompleted: {
                const p = Quickshell.env("COREWM_VIEW_OPEN")
                if (p) Quickshell.env("COREWM_VIEW_EDIT") ? apriEModifica(p) : apri(p)
                forceActiveFocus()
            }
        }
    }
}
