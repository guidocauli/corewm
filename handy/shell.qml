//@ pragma NativeTextRendering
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
    // un aggiornamento dei pacchetti sostituisce questi file uno alla volta:
    // niente ricarica a metà (errori, e il lavoro aperto andrebbe perso); la
    // versione nuova vale dalla prossima apertura
    settings.watchFiles: false
    FloatingWindow {
        id: finestra
        onDevicePixelRatioChanged: Core.griglia.finestra = devicePixelRatio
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
        // corewm-handy con l'interfaccia già aperta; --section: la pagina (una
        // funzione per pagina: qs ipc call non passa sempre gli argomenti)
        function show(): void { Core.aggiornaStato() }
        function status(): void { Core.sezione = "status"; Core.aggiornaStato() }
        function gestures(): void { Core.sezione = "gestures"; Core.aggiornaStato() }
        function tuning(): void { Core.sezione = "tuning"; Core.aggiornaStato() }
        function calibration(): void { Core.sezione = "calibration"; Core.aggiornaStato() }
    }
}
