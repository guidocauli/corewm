// Core:File — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Il file manager di Core:WM: un'app a sé (finestre normali, in tiling
// come le altre), con il motore in corewmctl fm-serve.
//   corewm-file [CARTELLA | HOST:CARTELLA]
// Più finestre nello stesso processo: corewm-file, se Core:File è già
// avviato, gli chiede una finestra nuova (qs ipc call file open CARTELLA)
// invece di avviarne un altro; il processo finisce con l'ultima finestra.
// Con l'opzione separate_process ogni finestra ha un processo suo.
import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
    id: radice
    // finestre aperte: { n, cartella }
    property var finestre: [{ n: 1, cartella: Quickshell.env("COREWM_FILE_DIR") || "" }]
    property int prossima: 2
    function apri(cartella) {
        finestre = finestre.concat([{ n: prossima, cartella: cartella || "" }])
        prossima++
    }
    function chiudi(n) {
        finestre = finestre.filter(f => f.n !== n)
        if (finestre.length === 0) Qt.quit()
    }

    IpcHandler {
        target: "file"
        // una finestra nuova nella cartella (vuoto: la home)
        function open(dir: string): void { radice.apri(dir) }
    }

    Variants {
        model: radice.finestre
        FloatingWindow {
            id: finestra
            required property var modelData
            title: "Core:File"
            color: Core.c.background
            implicitWidth: 1180
            implicitHeight: 740
            visible: true
            onVisibleChanged: if (!visible) radice.chiudi(modelData.n)
            Finestra {
                anchors.fill: parent
                iniziale: finestra.modelData.cartella
                onTitolo: t => finestra.title = t
            }
        }
    }
}
