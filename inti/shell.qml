//@ pragma NativeTextRendering
// Inti — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Il centro di controllo dell'aspetto di Core:WM in un'app a sé (una
// finestra normale): temi, editor dei temi e notifiche, con il motore in corewmctl.
//   corewm-inti [themes|editor|wallpapers|notifications] [TEMA]
import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
    // un aggiornamento dei pacchetti sostituisce questi file uno alla volta:
    // niente ricarica a metà (errori, e il lavoro aperto andrebbe perso); la
    // versione nuova vale dalla prossima apertura
    settings.watchFiles: false
    FloatingWindow {
        id: finestra
        onDevicePixelRatioChanged: Core.griglia.finestra = devicePixelRatio
        title: "Inti"
        color: Core.c.background
        implicitWidth: 1240
        implicitHeight: 820
        visible: true
        onVisibleChanged: if (!visible) Qt.quit()
        Finestra {
            id: contenuto
            anchors.fill: parent
            Component.onCompleted: {
                Core.sezione = Quickshell.env("INTI_SEZIONE") || "themes"
                const t = Quickshell.env("INTI_TEMA")
                if (t) Core.apriNellEditor(t)
            }
        }
    }
    IpcHandler {
        target: "inti"
        // corewm-inti con Inti già aperto: la sezione (e il tema) chiesti
        function open(section: string, theme: string): void {
            if (theme) Core.apriNellEditor(theme)
            else if (section) Core.sezione = section
        }
    }
}
