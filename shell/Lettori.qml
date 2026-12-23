// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Lettori multimediali (MPRIS) nel mixer: copertina, titolo, artista,
// precedente / riproduci-pausa / successivo e avanzamento. Caricato a
// parte: se Quickshell non ha il modulo Mpris il mixer funziona lo stesso.
import QtQuick
import Quickshell
import Quickshell.Services.Mpris

Column {
    id: lettori
    readonly property var elenco: Mpris.players.values
    spacing: 10
    visible: elenco.length > 0

    Titoletto { width: lettori.width; testo: "ui.audio_lettori" }
    Repeater {
        model: lettori.elenco
        Item {
            id: lt
            required property var modelData
            readonly property var p: modelData
            width: lettori.width
            height: 64
            Rectangle {
                id: copertina
                width: 56; height: 56
                anchors.verticalCenter: parent.verticalCenter
                color: Core.c.surface
                border.width: 1
                border.color: Core.c.inactive_line
                Image {
                    anchors { fill: parent; margins: 1 }
                    source: lt.p.trackArtUrl || ""
                    fillMode: Image.PreserveAspectCrop
                    asynchronous: true
                    sourceSize: Qt.size(112, 112)
                }
                Altoparlante {
                    anchors.centerIn: parent
                    visible: !lt.p.trackArtUrl
                    lato: 24
                    colore: Core.c.dim_text
                }
            }
            Column {
                anchors { left: copertina.right; leftMargin: 10; right: parent.right; top: copertina.top }
                spacing: 1
                Text {
                    width: parent.width
                    elide: Text.ElideRight
                    text: lt.p.trackTitle || lt.p.identity
                    color: Core.c.text
                    font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles"); font.weight: Font.DemiBold
                }
                Text {
                    width: parent.width
                    elide: Text.ElideRight
                    text: [lt.p.trackArtist, lt.p.identity].filter(x => !!x).join(" · ")
                    color: Core.c.dim_text
                    font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles")
                }
                Row {
                    spacing: 6
                    topPadding: 4
                    Pulsante {
                        implicitHeight: Core.alto(22); implicitWidth: 34
                        dimensione: 12; contorno: true
                        testo: "⏮"
                        enabled: lt.p.canGoPrevious
                        opacity: enabled ? 1 : 0.4
                        onPremuto: lt.p.previous()
                    }
                    Pulsante {
                        implicitHeight: Core.alto(22); implicitWidth: 44
                        dimensione: 12
                        accento: lt.p.isPlaying
                        contorno: !lt.p.isPlaying
                        testo: lt.p.isPlaying ? "⏸" : "▶"
                        enabled: lt.p.canTogglePlaying
                        opacity: enabled ? 1 : 0.4
                        onPremuto: lt.p.togglePlaying()
                    }
                    Pulsante {
                        implicitHeight: Core.alto(22); implicitWidth: 34
                        dimensione: 12; contorno: true
                        testo: "⏭"
                        enabled: lt.p.canGoNext
                        opacity: enabled ? 1 : 0.4
                        onPremuto: lt.p.next()
                    }
                }
            }
            // avanzamento del brano
            Rectangle {
                visible: lt.p.lengthSupported && lt.p.length > 0
                anchors { left: copertina.right; leftMargin: 10; right: parent.right; bottom: copertina.bottom }
                height: 3
                color: Core.c.inactive_line
                Rectangle {
                    width: parent.width * Math.max(0, Math.min(1, lt.p.position / Math.max(1, lt.p.length)))
                    height: parent.height
                    color: Core.c.accent
                }
            }
            // la posizione non avvisa da sola mentre suona
            Timer {
                interval: 1000
                running: lt.p.isPlaying && lt.visible
                repeat: true
                onTriggered: lt.p.positionChanged()
            }
        }
    }
}
