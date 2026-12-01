// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Pannello di una linguetta aperta. Normalmente scorre sopra le tessere
// senza spostarle; con "Blocca aperta" riserva lo spazio e le tessere si
// stringono.
import QtQuick
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: cassetto
    visible: Core.linguetta !== ""
    anchors { top: true; bottom: true; right: true }
    implicitWidth: 400
    exclusionMode: ExclusionMode.Normal
    exclusiveZone: Core.linguettaFissa ? implicitWidth : 0
    color: "transparent"
    // sopra le barre del titolo delle finestre (livello Top)
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: Core.linguettaFissa ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.Exclusive
    WlrLayershell.namespace: "corewm-cassetto"
    onVisibleChanged: if (visible) Core.risincronizza()

    readonly property var titoli: ({
        host: "ui.linguetta_host", notifiche: "ui.linguetta_notifiche",
        appunti: "ui.linguetta_appunti", note: "ui.linguetta_note"
    })

    Smussato {
        anchors { fill: parent; topMargin: 12; bottomMargin: 12; leftMargin: 4; rightMargin: 8 }
        riempimento: Core.c.fondo
        linea: Core.c.accento

        Rectangle {
            anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 1; rightMargin: 1 }
            anchors.topMargin: 26
            height: 1
            color: Core.c.accento
        }
        Etichetta {
            x: 1; y: 1
            height: 26
            testo: Core.tr(cassetto.titoli[Core.linguetta] || "")
        }
        Row {
            anchors { right: parent.right; rightMargin: 14; top: parent.top; topMargin: 4 }
            spacing: 3
            Pulsante {
                implicitHeight: 18; implicitWidth: 34
                accento: Core.linguettaFissa
                testo: "◆"
                onPremuto: Core.linguettaFissa = !Core.linguettaFissa
            }
            Pulsante {
                implicitHeight: 18; implicitWidth: 34
                testo: "»"
                onPremuto: { Core.linguetta = ""; Core.linguettaFissa = false }
            }
        }

        Loader {
            anchors { fill: parent; topMargin: 36; leftMargin: 14; rightMargin: 14; bottomMargin: 14 }
            focus: true
            source: Core.linguetta === "host" ? "PannelloHost.qml"
                  : Core.linguetta === "notifiche" ? "PannelloNotifiche.qml"
                  : Core.linguetta === "appunti" ? "PannelloAppunti.qml"
                  : Core.linguetta === "note" ? "PannelloNote.qml" : ""
        }
    }

    Shortcut {
        sequence: "Escape"
        enabled: cassetto.visible
        onActivated: { Core.linguetta = ""; Core.linguettaFissa = false }
    }
}
