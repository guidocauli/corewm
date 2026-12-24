// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Pannello di una linguetta aperta. Normalmente scorre sopra le tessere
// senza spostarle; con "Blocca aperta" riserva lo spazio e le tessere si
// stringono.
import QtQuick
import Quickshell
import Quickshell.Wayland

PanelWindow {

    // sul monitor principale: lo schermo lo dà shell.qml, che ricrea la
    // finestra quando il principale cambia (non la sposta da viva)
    id: cassetto
    // Resta sempre sulla scena (1×1, trasparente, senza input né tastiera)
    // e si apre ingrandendosi: niente superfici create e distrutte a ogni
    // apertura, che su alcune macchine facevano sparire la shell.
    visible: true
    readonly property bool aperto: Core.linguetta !== ""
    anchors { top: true; bottom: cassetto.aperto; right: true }
    // l'audio ha a destra gli indicatori e la barra di scorrimento, affiancati
    implicitWidth: !cassetto.aperto ? 1 : Core.linguetta === "audio" ? 424 : 400
    implicitHeight: 1
    exclusionMode: ExclusionMode.Normal
    exclusiveZone: Core.linguettaFissa && aperto ? implicitWidth : 0
    color: cassetto.aperto ? "transparent" : "transparent"
    // sopra le barre del titolo delle finestre (livello Top)
    WlrLayershell.layer: WlrLayer.Overlay
    // fissata, o con Impostazioni e opzioni aperte, la tastiera la prende solo
    // con un clic: le finestre restano utilizzabili
    WlrLayershell.keyboardFocus: !cassetto.aperto ? WlrKeyboardFocus.None
        : ((Core.linguettaFissa || Core.impostazioniAperte || Core.opzioniAperte) ? WlrKeyboardFocus.OnDemand : WlrKeyboardFocus.Exclusive)
    WlrLayershell.namespace: "corewm-cassetto"
    mask: Region { width: cassetto.aperto ? cassetto.width : 0; height: cassetto.aperto ? cassetto.height : 0 }
    Binding { target: cassetto.contentItem; property: "visible"; value: cassetto.aperto }
    onApertoChanged: if (aperto) Core.risincronizza()

    readonly property var titoli: ({
        host: "ui.linguetta_host", notifications: "ui.linguetta_notifiche",
        clipboard: "ui.linguetta_appunti", notes: "ui.linguetta_note", audio: "ui.linguetta_audio"
    })

    Smussato {
        anchors { fill: parent; topMargin: 12; bottomMargin: 12; leftMargin: 4; rightMargin: 8 }
        riempimento: Core.c.background
        linea: Core.c.accent

        Rectangle {
            anchors { left: parent.left; right: parent.right; top: parent.top; leftMargin: 1; rightMargin: 1 }
            anchors.topMargin: 26
            height: 1
            color: Core.c.accent
        }
        // testata come la barra del titolo delle finestre: l'etichetta segue
        // lo smusso in alto a sinistra e finisce sopra la linea, senza coprirla
        Etichetta {
            x: 1; y: 1
            height: Core.alto(25)
            taglio: Core.forme.bevel
            dimensione: 13
            testo: Core.tr(cassetto.titoli[Core.linguetta] || "")
        }
        Row {
            anchors { right: parent.right; rightMargin: 14; top: parent.top; topMargin: 4 }
            spacing: 3
            Pulsante {
                implicitHeight: Core.alto(18); implicitWidth: 34
                contorno: true
                accento: Core.linguettaFissa
                testo: "◆"
                onPremuto: Core.linguettaFissa = !Core.linguettaFissa
            }
            Pulsante {
                implicitHeight: Core.alto(18); implicitWidth: 34
                contorno: true
                testo: "»"
                onPremuto: { Core.linguetta = ""; Core.linguettaFissa = false }
            }
        }

        Loader {
            anchors { fill: parent; topMargin: 36; leftMargin: 14; rightMargin: 14; bottomMargin: 14 }
            focus: true
            source: Core.linguetta === "host" ? "PannelloHost.qml"
                  : Core.linguetta === "notifications" ? "PannelloNotifiche.qml"
                  : Core.linguetta === "clipboard" ? "PannelloAppunti.qml"
                  : Core.linguetta === "notes" ? "PannelloNote.qml"
                  : Core.linguetta === "audio" ? "PannelloAudio.qml"
                  : Core.linguetta === "calendar" ? "PannelloCalendario.qml" : ""
        }
    }

    Shortcut {
        sequence: "Escape"
        enabled: cassetto.aperto
        onActivated: { Core.linguetta = ""; Core.linguettaFissa = false }
    }
}
