//@ pragma NativeTextRendering
// Core:Project — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Progetti e attività di Core:WM, in locale: raccolta, oggi, settimana,
// in ritardo; progetti con albero delle attività (WBS), bacheca,
// dipendenze, ore inserite a mano, ricorrenze, scadenze in Core:Cal.
// Un'app a sé, con il motore in corewm-proj.
//   corewm-project [--capture TESTO] [PROGETTO]
// Una sola finestra: se Core:Project è già avviato, corewm-project gli
// chiede di mostrare il progetto o di aggiungere l'attività
// (qs ipc call project open PROGETTO / capture TESTO).
import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
    // un aggiornamento dei pacchetti sostituisce questi file uno alla volta:
    // niente ricarica a metà (errori, e il lavoro aperto andrebbe perso); la
    // versione nuova vale dalla prossima apertura
    settings.watchFiles: false
    id: radice
    IpcHandler {
        target: "project"
        // mostra un progetto (ID o nome; vuoto: solo la finestra)
        function open(progetto: string): void { finestra.visible = true; if (progetto) vista.apriProgetto(progetto) }
        // aggiunge un'attività alla raccolta (cattura veloce)
        function capture(testo: string): void { finestra.visible = true; if (testo) Core.chiedi("capture", { text: testo }, () => {}); else vista.cattura() }
    }
    FloatingWindow {
        id: finestra
        onDevicePixelRatioChanged: Core.griglia.finestra = devicePixelRatio
        title: "Core:Project"
        color: Core.c.background
        implicitWidth: 1320
        implicitHeight: 820
        visible: true
        onVisibleChanged: if (!visible) Qt.quit()
        Finestra {
            id: vista
            anchors.fill: parent
            iniziale: Quickshell.env("COREWM_PROJ_OPEN") || ""
            Component.onCompleted: { const t = Quickshell.env("COREWM_PROJ_CAPTURE"); if (t) Qt.callLater(() => Core.chiedi("capture", { text: t }, () => {})) }
        }
    }
}
