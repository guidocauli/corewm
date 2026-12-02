// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Panoramica dei sette spazi di lavoro a nido d'ape.
import QtQuick
import Quickshell
import Quickshell.Wayland

PanelWindow {

    // sul monitor principale: lo schermo lo dà shell.qml, che ricrea la
    // finestra quando il principale cambia (non la sposta da viva)
    id: panoramica
    // Resta sempre sulla scena (1×1, trasparente, senza input né tastiera)
    // e si apre ingrandendosi: niente superfici create e distrutte a ogni
    // apertura, che su alcune macchine facevano sparire la shell.
    visible: true
    readonly property bool aperto: Core.panoramicaAperta
    anchors { top: true; left: true; bottom: panoramica.aperto; right: panoramica.aperto }
    implicitWidth: 1
    implicitHeight: 1
    exclusionMode: ExclusionMode.Ignore
    color: panoramica.aperto ? Core.alfa(Core.c.fondo, 0.85) : "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: !panoramica.aperto ? WlrKeyboardFocus.None : (WlrKeyboardFocus.Exclusive)
    WlrLayershell.namespace: "corewm-panoramica"
    mask: Region { width: panoramica.aperto ? panoramica.width : 0; height: panoramica.aperto ? panoramica.height : 0 }
    Binding { target: panoramica.contentItem; property: "visible"; value: panoramica.aperto }

    property int scelto: 1
    readonly property real largCella: 260          // larghezza di una cella
    readonly property real altCella: largCella * 0.866    // altezza

    onApertoChanged: if (aperto) { scelto = Core.spazioAttivo(); Qt.callLater(() => tastiera.forceActiveFocus()); Core.risincronizza() }

    function chiudi() { Core.panoramicaAperta = false }
    function vai(n) { Core.vaiA(n); chiudi() }

    MouseArea { anchors.fill: parent; onClicked: panoramica.chiudi() }

    Column {
        x: 48; y: 44
        spacing: 10
        Text {
            text: Core.tr("ui.panoramica")
            color: Core.c.accento
            font.family: Core.fontTitoli; font.pixelSize: 34; font.weight: Font.Bold; font.letterSpacing: 3
        }
        Text {
            text: Core.tr("ui.panoramica_aiuto")
            color: Core.c.testoTenue
            font.family: Core.fontMono; font.pixelSize: 12
        }
    }

    Item {
        id: tastiera
        anchors.centerIn: parent
        width: panoramica.largCella * 2.6; height: panoramica.altCella * 3.2
        focus: true
        Keys.onPressed: event => {
            const k = event.text ? event.text.toLowerCase() : ""
            if (event.key === Qt.Key_Escape) { panoramica.chiudi(); event.accepted = true }
            else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) { panoramica.vai(panoramica.scelto); event.accepted = true }
            else if (k >= "1" && k <= "7") { panoramica.vai(Number(k)); event.accepted = true }
            else if (Core.direzioni[k]) { panoramica.scelto = Core.vicino(panoramica.scelto, k); event.accepted = true }
        }

        Repeater {
            model: 7
            Item {
                id: cella
                required property int index
                readonly property int numero: index + 1
                readonly property var pos: Core.posizioni[numero]
                readonly property var info: Core.infoSpazio(numero)
                readonly property bool attiva: info !== null && info.focused
                readonly property bool scelta: panoramica.scelto === numero
                width: panoramica.largCella; height: panoramica.altCella
                x: tastiera.width / 2 - width / 2 + pos[0] * panoramica.largCella * 0.75 * 1.05
                y: tastiera.height / 2 - height / 2 + (pos[1] + pos[0] / 2) * panoramica.altCella * 1.05

                Hex {
                    anchors.fill: parent
                    riempimento: cella.scelta ? Core.alfa(Core.c.accento, 0.18) : Core.c.superficie
                    tratto: cella.attiva ? Core.c.accento
                          : (cella.info && cella.info.urgent ? Core.c.critico
                          : (cella.scelta ? Core.c.testo : Core.c.lineaInattiva))
                    spessore: cella.attiva || cella.scelta ? 3 : 1.5
                }
                Column {
                    anchors.centerIn: parent
                    spacing: 6
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: Core.tr("ui.spazio", cella.info && cella.info.name ? cella.info.name : cella.numero).toUpperCase()
                        color: cella.attiva ? Core.c.accento : (cella.info ? Core.c.testo : Core.c.testoTenue)
                        font.family: Core.fontTitoli; font.pixelSize: 20; font.weight: Font.Bold; font.letterSpacing: 2
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: ["", "", "W", "E", "D", "S", "A", "Q"][cella.numero]
                        color: Core.c.testoTenue
                        font.family: Core.fontMono; font.pixelSize: 12
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: panoramica.scelto = cella.numero
                    onClicked: panoramica.vai(cella.numero)
                }
            }
        }
    }
}
