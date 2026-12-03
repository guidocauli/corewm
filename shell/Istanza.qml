// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Un'app che si sta aprendo è già aperta in un'altra sessione dello stesso
// utente (un'altra console): molti programmi tengono una sola istanza per
// profilo. Si sceglie se chiuderla là e aprirla qui, se aprirla qui con un
// profilo separato per questa console (browser, posta, app Electron) o
// lasciar perdere; la scelta si può ricordare ([istanze] in corewm.toml).
// Resta sempre sulla scena (1×1) e si apre ingrandendosi, come gli altri.
import QtQuick
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: ist
    visible: true
    readonly property var c: Core.conflittoIstanza
    readonly property bool aperto: c !== null
    readonly property var conf: c ? c.conflict : ({ processes: [], separable: false, program: "" })
    // le console vere: dove è aperto (là) e questa (qui), "tty2", "tty3"
    readonly property string dove: conf.processes && conf.processes.length > 0 ? conf.processes[0].session : ""
    readonly property string qui: conf.here || ""
    property bool ricorda: false
    anchors { top: true; left: true; bottom: ist.aperto; right: ist.aperto }
    implicitWidth: 1
    implicitHeight: 1
    exclusionMode: ExclusionMode.Ignore
    color: ist.aperto ? Core.alfa(Core.c.background, 0.7) : "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: !ist.aperto ? WlrKeyboardFocus.None : WlrKeyboardFocus.Exclusive
    WlrLayershell.namespace: "corewm-istanza"
    mask: Region { width: ist.aperto ? ist.width : 0; height: ist.aperto ? ist.height : 0 }
    Binding { target: ist.contentItem; property: "visible"; value: ist.aperto }
    onApertoChanged: if (aperto) { ricorda = false; Qt.callLater(() => prendi.forceActiveFocus()); Core.risincronizza() }

    function chiudi() { Core.conflittoIstanza = null }
    function scegli(modo, ricordato) {
        const x = c
        chiudi()
        if (ricorda && ricordato) Core.salvaConfig("instances." + x.id, ricordato)
        Core.lanciaId(x.id, x.azione, modo, x.file)
    }

    MouseArea { anchors.fill: parent; onClicked: ist.chiudi() }
    Shortcut { sequence: "Escape"; enabled: ist.aperto; onActivated: ist.chiudi() }

    Smussato {
        width: Math.min(640, Math.max(420, ist.width - 80))
        height: corpo.implicitHeight + 70
        anchors.centerIn: parent
        riempimento: Core.c.background
        linea: Core.c.accent
        MouseArea { anchors.fill: parent }

        Etichetta { x: 1; y: 1; taglio: Core.forme.bevel; testo: Core.tr("ui.istanza_titolo", ist.dove, ist.c ? ist.c.name : "") }
        Column {
            id: corpo
            x: 20; y: 44
            width: parent.width - 40
            spacing: 12
            Text {
                width: parent.width
                wrapMode: Text.Wrap
                text: Core.tr("ui.istanza_testo", ist.c ? ist.c.name : "", ist.dove, ist.qui, ist.dove)
                color: Core.c.text
                font.family: Core.fontTitoli; font.pixelSize: 13
            }
            Text {
                width: parent.width
                wrapMode: Text.Wrap
                text: ist.conf.separable ? Core.tr("ui.istanza_aiuto_separabile", ist.dove, ist.qui, ist.qui, ist.dove)
                                          : Core.tr("ui.istanza_aiuto", ist.dove, ist.qui)
                color: Core.c.dim_text
                font.family: Core.fontTitoli; font.pixelSize: 11
            }
            // ricorda la scelta per questa app
            Item {
                width: riga.implicitWidth; height: riga.implicitHeight
                Row {
                    id: riga
                    spacing: 8
                    Rectangle {
                        width: 16; height: 16
                        anchors.verticalCenter: parent.verticalCenter
                        color: ist.ricorda ? Core.c.accent : "transparent"
                        border.color: ist.ricorda ? Core.c.accent : Core.c.inactive_line
                        border.width: 1
                        Text {
                            anchors.centerIn: parent
                            visible: ist.ricorda
                            text: "✓"
                            color: Core.c.background
                            font.pixelSize: 12; font.bold: true
                        }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: Core.tr("ui.istanza_ricorda")
                        color: Core.c.dim_text
                        font.family: Core.fontTitoli; font.pixelSize: 12
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    cursorShape: Qt.PointingHandCursor
                    onClicked: ist.ricorda = !ist.ricorda
                }
            }
            Flow {
                width: parent.width
                spacing: 8
                Pulsante {
                    id: prendi
                    accento: true
                    testo: Core.tr("ui.istanza_chiudi_la", ist.dove, ist.qui)
                    onPremuto: ist.scegli("--takeover", "close")
                }
                Pulsante {
                    visible: ist.conf.separable === true
                    testo: Core.tr("ui.istanza_separato", ist.qui)
                    onPremuto: ist.scegli("--separate", "separate")
                }
                Pulsante {
                    testo: Core.tr("ui.annulla")
                    onPremuto: ist.chiudi()
                }
            }
        }
    }
}
