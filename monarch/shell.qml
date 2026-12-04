// Monarch — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Risorse, processi, servizi, sensori, inventario degli host e scenari di
// Core:WM in un'app a sé (una finestra normale), con il motore in
// corewmctl monarch.
//   corewm-monarch [system|processes|services|sensors|inventory|scenarios]
import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
    FloatingWindow {
        id: finestra
        title: "Monarch"
        color: Core.c.background
        implicitWidth: 1240
        implicitHeight: 800
        visible: true
        onVisibleChanged: if (!visible) Qt.quit()
        Finestra {
            id: contenuto
            anchors.fill: parent
            sezione: Quickshell.env("MONARCH_SEZIONE") || "system"
        }
    }
    IpcHandler {
        target: "monarch"
        // corewm-monarch con Monarch già aperto: la sezione chiesta
        function open(section: string): void { if (section) contenuto.sezione = section }
    }
}
