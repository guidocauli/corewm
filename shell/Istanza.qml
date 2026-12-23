// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Un'app che si sta aprendo è già aperta in un'altra sessione dello stesso
// utente (un'altra console): molti programmi tengono una sola istanza per
// profilo. Si sceglie se chiuderla là e aprirla qui, se aprirla qui con un
// profilo separato per questa console (browser, posta, app Electron) o
// lasciar perdere; la scelta si può ricordare ([istanze] in corewm.toml).
import QtQuick
import Quickshell
import Quickshell.Wayland

Rectangle {
    id: ist
    // pannello della finestra unica dei pannelli a comparsa (Sovrapposizione.qml):
    // misura fissa dello schermo, così all'apertura non si ridispone nulla
    property var schermo: null
    width: schermo ? schermo.width : 1920
    height: schermo ? schermo.height : 1080
    visible: ist.aperto
    readonly property var c: Core.conflittoIstanza
    readonly property bool aperto: c !== null
    readonly property var conf: c ? c.conflict : ({ processes: [], separable: false, program: "" })
    // le console vere: dove è aperto (là) e questa (qui), "tty2", "tty3"
    readonly property string dove: conf.processes && conf.processes.length > 0 ? conf.processes[0].session : ""
    readonly property string qui: conf.here || ""
    property bool ricorda: false
    color: ist.aperto ? Core.alfa(Core.c.background, 0.7) : "transparent"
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
                font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
            }
            Text {
                width: parent.width
                wrapMode: Text.Wrap
                text: ist.conf.separable ? Core.tr("ui.istanza_aiuto_separabile", ist.dove, ist.qui, ist.qui, ist.dove)
                                          : Core.tr("ui.istanza_aiuto", ist.dove, ist.qui)
                color: Core.c.dim_text
                font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles")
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
                            font.pixelSize: Core.px(12, "titles"); font.bold: true
                        }
                    }
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        text: Core.tr("ui.istanza_ricorda")
                        color: Core.c.dim_text
                        font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles")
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
