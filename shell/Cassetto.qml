// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Pannello di una linguetta aperta. Normalmente scorre sopra le tessere
// senza spostarle; con "Blocca aperta" riserva lo spazio e le tessere si
// stringono. Quello dell'audio si allarga trascinando il bordo sinistro
// ([audio] width; doppio clic: la misura di serie) e si espande a tutto
// schermo (pulsante o F11).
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
    readonly property bool audio: Core.linguetta === "audio"
    readonly property bool intero: audio && Core.audioIntero
    // larghezza mentre si trascina il bordo (0: fermo): la finestra è già
    // larga tutto lo schermo e si muove solo il riquadro, così non trema
    property real trascinata: 0
    // bloccato riserva il suo spazio: alle finestre resta almeno il 40%
    readonly property int massima: Math.max(380, Core.linguettaFissa
        ? Math.round((screen ? screen.width : 1280) * 0.6)
        : (screen ? screen.width : 1280) - 34 - 40)
    // l'audio ha a destra gli indicatori e la barra di scorrimento, affiancati
    readonly property int serieAudio: 424
    property int sceltaAudio: 0          // finché la configurazione non la riporta
    readonly property int larghezzaAudio: Math.max(380, Math.min(massima, sceltaAudio || Number(Core.valoreConfig("audio.width")) || serieAudio))
    readonly property bool distesa: aperto && (intero || trascinata > 0)
    function fissaAudio(v) { sceltaAudio = Math.round(v); Core.salvaConfig("audio.width", sceltaAudio === serieAudio ? "" : String(sceltaAudio)) }
    anchors { top: true; bottom: cassetto.aperto; right: true; left: cassetto.distesa }
    implicitWidth: !cassetto.aperto ? 1 : audio ? larghezzaAudio : 400
    implicitHeight: 1
    exclusionMode: ExclusionMode.Normal
    exclusiveZone: Core.linguettaFissa && aperto && !distesa ? implicitWidth : 0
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
        id: riquadro
        anchors { right: parent.right; top: parent.top; bottom: parent.bottom; topMargin: 12; bottomMargin: 12; rightMargin: 8 }
        width: (cassetto.trascinata > 0 ? cassetto.trascinata : parent.width) - 12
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
                visible: cassetto.audio
                implicitHeight: Core.alto(18); implicitWidth: 34
                contorno: true
                accento: cassetto.intero
                Rectangle {
                    anchors.centerIn: parent
                    width: cassetto.intero ? 9 : 13; height: cassetto.intero ? 6 : 9
                    color: "transparent"
                    border.width: 1.5; border.color: cassetto.intero ? Core.c.background : Core.c.accent
                }
                Accessible.name: Core.tr("ui.audio_tutto_schermo")
                onPremuto: Core.audioIntero = !Core.audioIntero
            }
            Pulsante {
                visible: !cassetto.intero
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

    // bordo sinistro: larghezza del pannello Audio
    MouseArea {
        id: bordo
        visible: cassetto.audio && !cassetto.intero
        x: cassetto.width - 8 - riquadro.width - 4; y: 24
        width: 12; height: cassetto.height - 48
        hoverEnabled: true
        cursorShape: Qt.SizeHorCursor
        preventStealing: true
        // Con il tasto premuto ION tiene le posizioni riferite all'origine
        // che la finestra aveva al clic, anche se poi si distende: conta solo
        // lo spostamento dal punto di partenza.
        property real partenza: 0
        property real iniziale: 0
        function ascissa(m) { return mapToItem(null, m.x, 0).x }
        onPressed: m => { partenza = ascissa(m); iniziale = cassetto.larghezzaAudio }
        onPositionChanged: m => {
            if (!pressed) return
            const v = Math.max(380, Math.min(cassetto.massima, iniziale + partenza - ascissa(m)))
            if (cassetto.trascinata > 0 || Math.abs(v - cassetto.larghezzaAudio) > 3) cassetto.trascinata = v
        }
        onReleased: { if (cassetto.trascinata > 0) cassetto.fissaAudio(cassetto.trascinata); cassetto.trascinata = 0 }
        onCanceled: cassetto.trascinata = 0
        onDoubleClicked: { cassetto.trascinata = 0; cassetto.fissaAudio(cassetto.serieAudio) }
        Rectangle {
            anchors.centerIn: parent
            width: 4; height: 56; radius: 2
            color: Core.c.accent
            opacity: bordo.pressed ? 1 : bordo.containsMouse ? 0.8 : 0.35
        }
    }

    Shortcut {
        sequence: "Escape"
        enabled: cassetto.aperto
        onActivated: { if (cassetto.intero) Core.audioIntero = false; else { Core.linguetta = ""; Core.linguettaFissa = false } }
    }
    Shortcut { sequence: "F11"; enabled: cassetto.audio; onActivated: Core.audioIntero = !Core.audioIntero }
}
