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
    id: seraph
    // il monitor dell'accesso: quello sotto il mouse; finché il mouse non si
    // è fatto vedere (o se quel monitor si scollega) il primo
    property var sotto: null
    readonly property var scelto: {
        const s = Quickshell.screens
        for (let i = 0; i < s.length; i++) if (s[i] === sotto) return sotto
        return s.length ? s[0] : null
    }
    property var scena: null          // il contenuto della finestra scelta
    // un aggiornamento dei pacchetti sostituisce questi file uno alla volta:
    // niente ricarica a metà (errori, e il lavoro aperto andrebbe perso); la
    // versione nuova vale dalla prossima apertura
    settings.watchFiles: false
    // un pannello per monitor: uno ha l'accesso, gli altri mostrano l'ora
    Variants {
        model: Quickshell.screens
        PanelWindow {
            id: schermo
            required property var modelData
            readonly property bool principale: modelData === seraph.scelto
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
            HoverHandler { onHoveredChanged: if (hovered) seraph.sotto = schermo.modelData }
            function ospita() { if (principale) seraph.scena = schermo.contentItem }
            onPrincipaleChanged: ospita()
            Component.onCompleted: ospita()
            Orologio {
                anchors.centerIn: parent
                visible: !schermo.principale
            }
        }
    }
    // uno solo per tutti i monitor (una sola sessione di greetd): segue il
    // mouse con quello che si è già scritto
    Accesso {
        parent: seraph.scena
        anchors.fill: parent
        onParentChanged: if (parent) Qt.callLater(riprendiFuoco)
    }
}
