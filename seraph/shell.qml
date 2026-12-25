//@ pragma NativeTextRendering
// Seraph — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Il greeter grafico di Core:WM, per greetd: gira come utente del greeter
// dentro ION in modo greeter (corewm-ion --greeter), sceglie utente e
// sessione e passa a greetd le risposte per PAM. Non vede mai il sistema di
// autenticazione: password e codici vanno a greetd e basta.
//   corewm-seraph
import QtQuick
import Quickshell
import Quickshell.Wayland

ShellRoot {
    // un aggiornamento dei pacchetti sostituisce questi file uno alla volta:
    // niente ricarica a metà (errori, e il lavoro aperto andrebbe perso); la
    // versione nuova vale dalla prossima apertura
    settings.watchFiles: false
    // un pannello per monitor; l'accesso sta sul primo, gli altri mostrano l'ora
    Variants {
        model: Quickshell.screens
        PanelWindow {
            id: schermo
            required property var modelData
            readonly property bool principale: modelData === Quickshell.screens[0]
            screen: modelData
            anchors { top: true; bottom: true; left: true; right: true }
            exclusionMode: ExclusionMode.Ignore
            color: Core.c.background
            WlrLayershell.layer: WlrLayer.Overlay
            WlrLayershell.namespace: "corewm-seraph"
            WlrLayershell.keyboardFocus: principale ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None

            Image {
                anchors.fill: parent
                fillMode: Image.Tile
                opacity: 0.35
                source: Qt.resolvedUrl("corewm-griglia.png")
            }
            Accesso {
                anchors.fill: parent
                visible: schermo.principale
                attivo: schermo.principale
            }
            Orologio {
                anchors.centerIn: parent
                visible: !schermo.principale
            }
        }
    }
}
