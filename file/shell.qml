// Core:File — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Il file manager di Core:WM: un'app a sé (una finestra normale, in tiling
// come le altre), con il motore in corewmctl fm-serve.
//   corewm-file [CARTELLA | HOST:CARTELLA]
import QtQuick
import Quickshell

ShellRoot {
    FloatingWindow {
        id: finestra
        title: "Core:File"
        color: Core.c.background
        implicitWidth: 1180
        implicitHeight: 740
        visible: true
        onVisibleChanged: if (!visible) Qt.quit()
        Finestra {
            anchors.fill: parent
            iniziale: Quickshell.env("COREWM_FILE_DIR") || ""
            onTitolo: t => finestra.title = t
        }
    }
}
