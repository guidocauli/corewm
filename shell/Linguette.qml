// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Linguette sul bordo destro. Lo spazio occupato è riservato, così le
// tessere non ci finiscono sotto; l'area vuota lascia passare i clic.
import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: striscia
    anchors { top: true; bottom: true; right: true }
    implicitWidth: 34
    exclusiveZone: 34
    color: "transparent"
    WlrLayershell.namespace: "corewm-linguette"
    mask: Region { item: colonna }

    // altezza di una linguetta: 134 px, meno se lo schermo è basso (scala alta)
    readonly property real alta: Math.max(70, Math.min(134, (striscia.height - 40) / voci.length - 8))

    readonly property var voci: [
        { id: "terminale", chiave: "ui.linguetta_terminale" },
        { id: "notifiche", chiave: "ui.linguetta_notifiche" },
        { id: "appunti",   chiave: "ui.linguetta_appunti" },
        { id: "host",      chiave: "ui.linguetta_host" },
        { id: "note",      chiave: "ui.linguetta_note" }
    ]

    Column {
        id: colonna
        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
        spacing: 8

        Repeater {
            model: striscia.voci
            Item {
                id: voce
                required property var modelData
                readonly property bool aperta: Core.linguetta === modelData.id
                readonly property int contatore: modelData.id === "notifiche" ? Core.notifiche.values.length : 0
                width: 34; height: striscia.alta

                Shape {
                    anchors.fill: parent
                    // antialiasing senza framebuffer MSAA: leggero anche senza GPU
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        fillColor: Core.forza(voce.aperta ? Core.c.accento
                                 : (voce.contatore > 0 && Core.critiche > 0 ? Core.c.critico
                                 : (area.containsMouse ? Core.alfa(Core.c.accento, 0.3) : Core.c.pannello)))
                        strokeColor: "transparent"
                        // trapezio con il lato lungo verso lo schermo
                        PathPolyline {
                            path: [Qt.point(0, 10), Qt.point(34, 0), Qt.point(34, voce.height), Qt.point(0, voce.height - 10), Qt.point(0, 10)]
                        }
                    }
                }
                // icona della linguetta, in basso (su fondo scuro quando è aperta)
                readonly property string icona: Core.icona("linguetta-" + modelData.id)
                Item {
                    id: iconaL
                    visible: voce.icona !== "" && striscia.alta >= 96
                    anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 10 }
                    width: 24; height: 24
                    Rectangle {
                        anchors.fill: parent
                        visible: voce.aperta
                        radius: 3
                        color: Core.c.fondo
                    }
                    Image {
                        anchors.centerIn: parent
                        source: voce.icona
                        width: 20; height: 20
                        sourceSize: Qt.size(40, 40)
                        smooth: true
                    }
                }
                Text {
                    anchors.centerIn: parent
                    anchors.verticalCenterOffset: (voce.contatore > 0 ? 12 : 0) - (iconaL.visible ? 12 : 0)
                    rotation: -90
                    text: Core.tr(voce.modelData.chiave)
                    color: voce.aperta || (voce.contatore > 0 && Core.critiche > 0) ? Core.c.fondo : Core.c.accento
                    font.family: Core.fontTitoli; font.pixelSize: striscia.alta < 115 ? 11 : 13; font.weight: Font.Bold
                    font.letterSpacing: striscia.alta < 115 ? 1 : 2
                }
                Hex {
                    visible: voce.contatore > 0
                    anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 12 }
                    width: 22; height: 19
                    riempimento: Core.c.critico
                    Text {
                        anchors.centerIn: parent
                        text: voce.contatore > 9 ? "9+" : voce.contatore
                        color: Core.c.fondo
                        font.family: Core.fontMono; font.pixelSize: 11; font.weight: Font.Bold
                    }
                }
                MouseArea {
                    id: area
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: Core.alternaLinguetta(voce.modelData.id)
                }
            }
        }
    }
}
