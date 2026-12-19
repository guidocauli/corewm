// Core:handy — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Core:handy, gesti della mano con la webcam: l'interfaccia grafica, una
// finestra normale. Il motore (corewm-handy run) gira a parte, anche a
// interfaccia chiusa; qui si accende, si sceglie cosa fanno i gesti e si
// guarda cosa vede.
//   corewm-handy
import QtQuick
import Quickshell
import Quickshell.Io

ShellRoot {
    FloatingWindow {
        id: finestra
        title: "Core:handy"
        color: Core.c.background
        implicitWidth: 1100
        implicitHeight: 760
        visible: true
        onVisibleChanged: if (!visible) Qt.quit()
        Finestra { anchors.fill: parent }
    }
    IpcHandler {
        target: "handy"
        // corewm-handy con l'interfaccia già aperta
        function show(): void { Core.aggiornaStato() }
    }
}
