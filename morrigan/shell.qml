// Morrigan — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// L'auditor di sicurezza di Core:WM: un'app a sé (una finestra normale),
// con il motore in corewmctl audit.
//   corewm-morrigan [--scan HOST | --arp | --local]
import QtQuick
import Quickshell

ShellRoot {
    FloatingWindow {
        id: finestra
        title: "Morrigan"
        color: Core.c.background
        implicitWidth: 1180
        implicitHeight: 760
        visible: true
        onVisibleChanged: if (!visible) Qt.quit()
        Finestra {
            anchors.fill: parent
            azione: Quickshell.env("MORRIGAN_AZIONE") || ""
            bersaglio: Quickshell.env("MORRIGAN_BERSAGLIO") || ""
        }
    }
}
