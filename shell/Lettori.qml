// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Lettori multimediali (MPRIS) nel mixer: copertina, titolo, artista,
// precedente / riproduci-pausa / successivo e avanzamento. Caricato a
// parte: se Quickshell non ha il modulo Mpris il mixer funziona lo stesso.
import QtQuick
import QtQuick.Shapes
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
            height: Math.max(58, corpo.implicitHeight + 2)
            Rectangle {
                id: copertina
                width: 56; height: 56
                y: 1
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
                id: corpo
                anchors { left: copertina.right; leftMargin: 10; right: parent.right; top: copertina.top }
                spacing: 2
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
                // avanzamento: una riga sua, sopra i pulsanti; un clic o un
                // trascinamento sposta la riproduzione, se il lettore lo permette
                Item {
                    id: avanzamento
                    readonly property bool sposta: lt.p.canSeek && lt.p.positionSupported
                    property real presa: -1
                    readonly property real frazione: presa >= 0 ? presa : Math.max(0, Math.min(1, lt.p.position / Math.max(1, lt.p.length)))
                    visible: lt.p.lengthSupported && lt.p.length > 0
                    width: parent.width; height: Core.alto(18)
                    function tempo(s) {
                        s = Math.max(0, Math.floor(s))
                        const m = Math.floor(s / 60), h = Math.floor(m / 60), z = x => (x < 10 ? "0" : "") + x
                        return (h ? h + ":" + z(m % 60) : m) + ":" + z(s % 60)
                    }
                    Rectangle {
                        id: binario
                        anchors { left: parent.left; right: tempi.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                        height: 3
                        color: Core.c.inactive_line
                        Rectangle { width: parent.width * avanzamento.frazione; height: parent.height; color: Core.c.accent }
                    }
                    Text {
                        id: tempi
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        text: avanzamento.tempo(avanzamento.frazione * lt.p.length) + " / " + avanzamento.tempo(lt.p.length)
                        color: Core.c.dim_text
                        font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
                    }
                    MouseArea {
                        anchors { left: binario.left; right: binario.right; top: parent.top; bottom: parent.bottom }
                        enabled: avanzamento.sposta
                        cursorShape: enabled ? Qt.PointingHandCursor : Qt.ArrowCursor
                        preventStealing: true
                        function da(x) { return Math.max(0, Math.min(1, x / Math.max(1, width))) }
                        onPressed: m => avanzamento.presa = da(m.x)
                        onPositionChanged: m => { if (pressed) avanzamento.presa = da(m.x) }
                        onReleased: m => { lt.p.position = da(m.x) * lt.p.length; avanzamento.presa = -1 }
                        onCanceled: avanzamento.presa = -1
                    }
                }
                Row {
                    spacing: 6
                    topPadding: 2
                    Pulsante {
                        implicitHeight: Core.alto(22); implicitWidth: 34
                        dimensione: 12; contorno: true
                        Accessible.name: Core.tr("ui.audio_precedente")
                        SegnoMedia { tipo: "prev" }
                        enabled: lt.p.canGoPrevious
                        opacity: enabled ? 1 : 0.4
                        onPremuto: lt.p.previous()
                    }
                    Pulsante {
                        implicitHeight: Core.alto(22); implicitWidth: 44
                        dimensione: 12
                        accento: lt.p.isPlaying
                        contorno: !lt.p.isPlaying
                        Accessible.name: Core.tr("ui.audio_riproduci")
                        SegnoMedia { tipo: lt.p.isPlaying ? "pause" : "play"; colore: lt.p.isPlaying ? Core.c.background : Core.c.accent }
                        enabled: lt.p.canTogglePlaying
                        opacity: enabled ? 1 : 0.4
                        onPremuto: lt.p.togglePlaying()
                    }
                    Pulsante {
                        implicitHeight: Core.alto(22); implicitWidth: 34
                        dimensione: 12; contorno: true
                        Accessible.name: Core.tr("ui.audio_successivo")
                        SegnoMedia { tipo: "next" }
                        enabled: lt.p.canGoNext
                        opacity: enabled ? 1 : 0.4
                        onPremuto: lt.p.next()
                    }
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

    // segni disegnati: nei caratteri della shell non ci sono
    component SegnoMedia: Shape {
        id: sg
        property string tipo: "play"
        property color colore: Core.c.accent
        anchors.centerIn: parent
        width: 14; height: 12
        preferredRendererType: Shape.CurveRenderer
        ShapePath {
            strokeWidth: 0; strokeColor: "transparent"
            fillColor: sg.colore
            PathSvg {
                path: sg.tipo === "pause" ? "M2 0H6V12H2Z M8 0H12V12H8Z"
                    : sg.tipo === "prev" ? "M0 0H2.5V12H0Z M13 0V12L3.5 6Z"
                    : sg.tipo === "next" ? "M11.5 0H14V12H11.5Z M1 0V12L10.5 6Z"
                    : "M2 0L13 6L2 12Z"
            }
        }
    }
}
