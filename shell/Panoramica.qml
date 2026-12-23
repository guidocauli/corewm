// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Panoramica dei sette spazi di lavoro a nido d'ape.
import QtQuick
import Quickshell
import Quickshell.Wayland

Rectangle {

    id: panoramica
    // pannello della finestra unica dei pannelli a comparsa (Sovrapposizione.qml):
    // misura fissa dello schermo, così all'apertura non si ridispone nulla
    property var schermo: null
    width: schermo ? schermo.width : 1920
    height: schermo ? schermo.height : 1080
    visible: panoramica.aperto
    readonly property bool aperto: Core.panoramicaAperta
    color: panoramica.aperto ? Core.alfa(Core.c.background, 0.85) : "transparent"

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
            color: Core.c.accent
            font.family: Core.car(34, "titles"); font.pixelSize: Core.px(34, "titles"); font.hintingPreference: Core.nitido(34, "titles"); font.letterSpacing: Core.passo(34, "titles", "", 3); font.weight: Font.Bold
        }
        Text {
            text: Core.tr("ui.panoramica_aiuto")
            color: Core.c.dim_text
            font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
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
                    riempimento: cella.scelta ? Core.alfa(Core.c.accent, 0.18) : Core.c.surface
                    tratto: cella.attiva ? Core.c.accent
                          : (cella.info && cella.info.urgent ? Core.c.critical
                          : (cella.scelta ? Core.c.text : Core.c.inactive_line))
                    spessore: cella.attiva || cella.scelta ? 3 : 1.5
                }
                Column {
                    anchors.centerIn: parent
                    spacing: 6
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: Core.tr("ui.spazio", cella.info && cella.info.name ? cella.info.name : cella.numero).toUpperCase()
                        color: cella.attiva ? Core.c.accent : (cella.info ? Core.c.text : Core.c.dim_text)
                        font.family: Core.car(20, "titles"); font.pixelSize: Core.px(20, "titles"); font.hintingPreference: Core.nitido(20, "titles"); font.letterSpacing: Core.passo(20, "titles", "", 2); font.weight: Font.Bold
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: ["", "", "W", "E", "D", "S", "A", "Q"][cella.numero]
                        color: Core.c.dim_text
                        font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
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
