// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Barra in basso: pulsante dell'anello, nido d'ape degli spazi, tray,
// task manager, allarme, risorse e ora.
import QtQuick
import Quickshell
import Quickshell.Wayland
import Quickshell.Widgets
import Quickshell.Services.SystemTray

PanelWindow {
    id: barra
    required property var modelData
    screen: modelData

    anchors { left: true; right: true; bottom: true }
    implicitHeight: 52
    color: Core.c.superficie
    WlrLayershell.namespace: "corewm-barra"

    function giga(b) { return (b / 1073741824).toFixed(1) }
    function velocita(bps) {
        if (bps > 1048576) return (bps / 1048576).toFixed(1) + " MB/s"
        if (bps > 1024) return Math.round(bps / 1024) + " kB/s"
        return bps + " B/s"
    }

    Rectangle {
        anchors { left: parent.left; right: parent.right; top: parent.top }
        height: 1
        color: Core.alfa(Core.c.accento, 0.35)
    }

    // --- sinistra --------------------------------------------------------
    Row {
        id: sinistra
        anchors { left: parent.left; leftMargin: 20; verticalCenter: parent.verticalCenter }
        spacing: 16

        Hex {
            width: 44; height: 38
            anchors.verticalCenter: parent.verticalCenter
            riempimento: areaAnello.containsMouse ? Core.c.accento : Core.c.critico
            MouseArea {
                id: areaAnello
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: Core.alternaAnello()
            }
        }

        // Nido d'ape: 7 spazi di lavoro
        Item {
            id: nido
            width: 44; height: 40
            anchors.verticalCenter: parent.verticalCenter
            Repeater {
                model: 7
                Hex {
                    required property int index
                    readonly property int numero: index + 1
                    readonly property var pos: Core.posizioni[numero]
                    readonly property var info: Core.infoSpazio(numero)
                    width: 14; height: 12
                    x: 15 + pos[0] * 11.3
                    y: 14 + (pos[1] + pos[0] / 2) * 13
                    riempimento: info && info.focused ? Core.c.accento
                               : info && info.urgent ? Core.c.critico
                               : info ? Core.c.testoTenue
                               : Core.c.lineaInattiva
                    MouseArea {
                        anchors.fill: parent
                        cursorShape: Qt.PointingHandCursor
                        onClicked: Core.vaiA(parent.numero)
                    }
                }
            }
            MouseArea {
                anchors.fill: parent
                z: -1
                onClicked: Core.panoramicaAperta = true
            }
        }

        // Tray
        Row {
            anchors.verticalCenter: parent.verticalCenter
            spacing: 8
            Repeater {
                model: SystemTray.items
                IconImage {
                    required property var modelData
                    implicitSize: 20
                    source: modelData.icon
                    MouseArea {
                        anchors.fill: parent
                        acceptedButtons: Qt.LeftButton | Qt.RightButton
                        onClicked: mouse => {
                            if (mouse.button === Qt.LeftButton && !parent.modelData.onlyMenu)
                                parent.modelData.activate()
                            else if (parent.modelData.hasMenu)
                                parent.modelData.display(barra, parent.x + mouse.x, 0)
                        }
                    }
                }
            }
        }
    }

    // --- task manager, fra il lato sinistro e quello destro -----------------
    Attivita {
        schermo: barra.screen
        anchors {
            left: sinistra.right; leftMargin: 22
            right: destra.left; rightMargin: 22
            top: parent.top; bottom: parent.bottom
        }
    }

    // --- destra ---------------------------------------------------------------
    Row {
        id: destra
        anchors { right: parent.right; rightMargin: 20; verticalCenter: parent.verticalCenter }
        spacing: 18

        // --- allarme: sei sfere che ruotano quando c'è una notifica critica ---
        Item {
            id: allarme
            visible: Core.critiche > 0
            width: 30; height: 30
            anchors.verticalCenter: parent.verticalCenter
            Repeater {
                model: 6
                Rectangle {
                    required property int index
                    width: 6; height: 6; radius: 3
                    color: Core.c.critico
                    x: 12 + 11 * Math.cos(index * Math.PI / 3 + rotazione.angolo)
                    y: 12 + 11 * Math.sin(index * Math.PI / 3 + rotazione.angolo)
                    opacity: 0.4 + 0.6 * ((index + 1) / 6)
                }
            }
            QtObject { id: rotazione; property real angolo: 0 }
            NumberAnimation {
                target: rotazione; property: "angolo"
                from: 0; to: 2 * Math.PI; duration: 1600
                loops: Animation.Infinite
                running: allarme.visible && Core.anim > 0
            }
            MouseArea {
                anchors.fill: parent
                onClicked: Core.alternaLinguetta("notifiche")
            }
        }


        Text {
            anchors.verticalCenter: parent.verticalCenter
            color: Core.c.testoTenue
            font.family: Core.fontMono
            font.pixelSize: 13
            text: Core.tr("ui.sistema_cpu") + " " + Math.round(Core.risorse.cpu) + "%   "
                + Core.tr("ui.sistema_memoria") + " " + barra.giga(Core.risorse.mem_usata) + "/" + barra.giga(Core.risorse.mem_totale) + " GB   "
                + "▼ " + barra.velocita(Core.risorse.rx_bps)
                + (Core.risorse.batteria >= 0 ? "   " + Core.tr("ui.sistema_batteria") + " " + Core.risorse.batteria + "%" : "")
            MouseArea {
                anchors.fill: parent
                cursorShape: Qt.PointingHandCursor
                onClicked: Core.apriMonitor()
            }
        }

        Text {
            anchors.verticalCenter: parent.verticalCenter
            color: Core.c.accento
            font.family: Core.fontMono
            font.pixelSize: 14
            font.weight: Font.DemiBold
            text: Qt.formatDateTime(orologio.date, "hh:mm")
        }
    }

    SystemClock { id: orologio; precision: SystemClock.Minutes }
}
