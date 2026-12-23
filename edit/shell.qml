//@ pragma NativeTextRendering
// Core:Edit — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// L'editor di testo di Core:WM: schede, colori della sintassi scritti da
// sé, cerca e sostituisci, file locali e file sugli host via ssh (letti e
// salvati con corewmctl edit). Un'app a sé.
//   corewm-edit [FILE…] [--host HOST PERCORSO] [--new] [--remote]
// Una sola finestra: se Core:Edit è già avviato, corewm-edit gli chiede di
// aprire i file (qs ipc call edit open FILE / openRemote HOST PERCORSO).
import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
    id: radice
    IpcHandler {
        target: "edit"
        // un file locale (vuoto: solo la finestra)
        function open(file: string): void { finestra.visible = true; if (file) vista.apri("", file) }
        // un file su un host
        function openRemote(host: string, file: string): void { finestra.visible = true; if (host && file) vista.apri(host, file) }
        // una scheda nuova, vuota
        function create(): void { finestra.visible = true; vista.nuova() }
        // il dialogo «Apri da host»
        function chooseHost(): void { finestra.visible = true; vista.apriDaHost() }
    }
    FloatingWindow {
        id: finestra
        onDevicePixelRatioChanged: Core.griglia.finestra = devicePixelRatio
        title: vista.titolo
        color: Core.c.background
        implicitWidth: Core.ui.width || 1180
        implicitHeight: Core.ui.height || 780
        visible: true
        property bool uscita: false
        // chiusa dal window manager: Wayland non permette di rifiutare la
        // chiusura, quindi con modifiche non salvate la finestra torna e
        // chiede
        onVisibleChanged: {
            if (visible || uscita) return
            if (vista.modificate() === 0) { Qt.quit(); return }
            Qt.callLater(() => { finestra.visible = true; vista.esci() })
        }
        onWidthChanged: tMisure.restart()
        onHeightChanged: tMisure.restart()
        Timer { id: tMisure; interval: 800; onTriggered: { Core.salvaUi("width", finestra.width); Core.salvaUi("height", finestra.height) } }
        Finestra {
            id: vista
            anchors.fill: parent
            attiva: finestra.visible
            onFinito: { finestra.uscita = true; Qt.quit() }
            Component.onCompleted: {
                // i file della riga di comando (separati da \n; host\tpercorso per i remoti)
                const l = (Quickshell.env("COREWM_EDIT_OPEN") || "").split("\n").filter(x => x)
                for (const x of l) { const t = x.indexOf("\t"); if (t >= 0) apri(x.slice(0, t), x.slice(t + 1)); else apri("", x) }
                if (l.length === 0) nuova()
                if (Quickshell.env("COREWM_EDIT_REMOTE")) apriDaHost()
            }
        }
    }
}
