// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Pannello Audio: dispositivi, mixer delle sorgenti, equalizzatore, profili
// audio e lettori multimediali (MPRIS). Stretto: una sezione alla volta,
// scelta in alto; largo o a tutto schermo: tutte insieme su due colonne.
// I dati arrivano da Core.audio (corewmctl audio status --follow) e da
// Core.audioImp (corewmctl audio settings).
import QtQuick
import Quickshell

Item {
    id: pannello
    readonly property var a: Core.audio
    readonly property bool senzaServer: a.server === ""
    readonly property bool largo: width >= 860
    readonly property var schede: [
        { id: "devices", testo: "ui.audio_scheda_dispositivi" }, { id: "mixer", testo: "ui.audio_scheda_mixer" },
        { id: "eq", testo: "ui.audio_scheda_eq" }, { id: "profiles", testo: "ui.audio_scheda_profili" }]

    component Nota: Text {
        wrapMode: Text.Wrap
        textFormat: Text.PlainText
        color: Core.c.dim_text
        font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
    }
    Nota {
        visible: pannello.senzaServer
        anchors { left: parent.left; right: parent.right; top: parent.top; topMargin: 8 }
        // con il motivo dato da corewmctl (comando mancante, errore del server)
        text: Core.tr("ui.audio_nessun_server_aiuto") + (pannello.a.error ? "\n\n" + pannello.a.error : "")
    }

    // --- sezioni (pannello stretto) --------------------------------------------------
    Row {
        id: barraSchede
        visible: !pannello.senzaServer && !pannello.largo
        height: visible ? Core.alto(28) : 0
        spacing: 4
        Repeater {
            model: pannello.schede
            Pulsante {
                required property var modelData
                width: (pannello.width - 12) / 4; height: barraSchede.height
                dimensione: 11
                accento: Core.audioScheda === modelData.id
                contorno: !accento
                testo: Core.tr(modelData.testo)
                onPremuto: { Core.audioScheda = modelData.id; scorri.contentY = 0 }
            }
        }
    }
    // l'ultimo comando non riuscito (o i dispositivi mancanti di un profilo)
    Rectangle {
        id: avviso
        anchors { left: parent.left; right: parent.right; top: barraSchede.bottom; topMargin: visible ? 8 : 0 }
        visible: Core.audioErrore !== "" && !pannello.senzaServer
        height: visible ? testoAvviso.implicitHeight + 12 : 0
        color: Core.alfa(Core.c.critical, 0.14)
        border.width: 1; border.color: Core.c.critical
        Nota { id: testoAvviso; x: 8; y: 6; width: parent.width - 16; text: Core.audioErrore; color: Core.c.text }
        MouseArea { anchors.fill: parent; onClicked: Core.audioErrore = "" }
    }

    Flickable {
        BarraScorrimento {}
        id: scorri
        visible: !pannello.senzaServer
        anchors { left: parent.left; right: parent.right; top: avviso.bottom; bottom: parent.bottom; topMargin: 8 }
        contentHeight: contenuto.height + 10
        clip: true
        boundsBehavior: Flickable.StopAtBounds

        // lo spazio della barra di scorrimento: non copre valori e pulsanti
        Item {
            id: contenuto
            width: scorri.width - 14
            height: Math.max(sinistra.implicitHeight, pannello.largo ? destra.implicitHeight : 0)
            Column {
                id: sinistra
                width: pannello.largo ? Math.min(420, Math.round(parent.width * 0.36)) : parent.width
                spacing: 12
                Sezione { sorgente: "AudioProfili.qml"; attiva: pannello.largo }
                Sezione { sorgente: "AudioDispositivi.qml"; attiva: pannello.largo || Core.audioScheda === "devices" }
                Sezione { sorgente: "AudioMixer.qml"; attiva: !pannello.largo && Core.audioScheda === "mixer" }
                Sezione { sorgente: "AudioEqualizzatore.qml"; attiva: !pannello.largo && Core.audioScheda === "eq" }
                Sezione { sorgente: "AudioProfili.qml"; attiva: !pannello.largo && Core.audioScheda === "profiles" }
                // lettori multimediali: il modulo MPRIS può mancare in Quickshell
                Sezione { sorgente: "Lettori.qml"; attiva: pannello.largo || Core.audioScheda === "devices" || Core.audioScheda === "mixer" }
                Text {
                    width: parent.width
                    horizontalAlignment: Text.AlignRight
                    text: ({ pipewire: "PipeWire", pulseaudio: "PulseAudio", alsa: "ALSA" })[pannello.a.server] + " · " + pannello.a.driver
                    color: Core.c.dim_text
                    font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
                }
            }
            Column {
                id: destra
                anchors { left: sinistra.right; leftMargin: 28; right: parent.right }
                visible: pannello.largo
                spacing: 12
                Sezione { sorgente: "AudioMixer.qml"; attiva: pannello.largo }
                Sezione { sorgente: "AudioEqualizzatore.qml"; attiva: pannello.largo }
            }
        }
    }
    component Sezione: Loader {
        property string sorgente: ""
        property bool attiva: false
        width: parent ? parent.width : 0
        visible: attiva
        active: attiva
        source: sorgente
    }
}
