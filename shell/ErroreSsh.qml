// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Connessione SSH non riuscita: finestra modale con il messaggio di ssh,
// Riprova, Opzioni dell'host e Chiudi. Resta sempre sulla scena (1×1) e si
// apre ingrandendosi, come gli altri pannelli.
import QtQuick
import Quickshell
import Quickshell.Wayland

PanelWindow {

    // sul monitor principale: lo schermo lo dà shell.qml, che ricrea la
    // finestra quando il principale cambia (non la sposta da viva)
    id: errore
    visible: true
    readonly property bool aperto: Core.erroreSsh !== null
    readonly property var e: Core.erroreSsh || ({ host: "", messaggio: "" })
    anchors { top: true; left: true; bottom: errore.aperto; right: errore.aperto }
    implicitWidth: 1
    implicitHeight: 1
    exclusionMode: ExclusionMode.Ignore
    color: errore.aperto ? Core.alfa(Core.c.fondo, 0.7) : "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: !errore.aperto ? WlrKeyboardFocus.None : WlrKeyboardFocus.Exclusive
    WlrLayershell.namespace: "corewm-errore-ssh"
    mask: Region { width: errore.aperto ? errore.width : 0; height: errore.aperto ? errore.height : 0 }
    Binding { target: errore.contentItem; property: "visible"; value: errore.aperto }
    onApertoChanged: if (aperto) { Qt.callLater(() => riprova.forceActiveFocus()); Core.risincronizza() }

    function chiudi() { Core.erroreSsh = null }
    // suggerimento a partire dal messaggio di ssh
    readonly property string consiglio: {
        const m = (e.messaggio || "").toLowerCase()
        if (m.indexOf("connection refused") >= 0) return Core.tr("ui.ssh_err_rifiutata")
        if (m.indexOf("timed out") >= 0 || m.indexOf("no route") >= 0 || m.indexOf("unreachable") >= 0) return Core.tr("ui.ssh_err_rete")
        if (m.indexOf("could not resolve") >= 0 || m.indexOf("name or service") >= 0) return Core.tr("ui.ssh_err_nome")
        if (m.indexOf("permission denied") >= 0) return Core.tr("ui.ssh_err_permesso")
        if (m.indexOf("host key verification failed") >= 0 || m.indexOf("remote host identification has changed") >= 0) return Core.tr("ui.ssh_err_chiave_host")
        if (m.indexOf("no such identity") >= 0 || m.indexOf("no such file") >= 0) return Core.tr("ui.ssh_err_file_chiave")
        return ""
    }

    MouseArea { anchors.fill: parent; onClicked: errore.chiudi() }
    Shortcut { sequence: "Escape"; enabled: errore.aperto; onActivated: errore.chiudi() }

    Smussato {
        width: Math.min(640, errore.width - 80)
        height: corpo.implicitHeight + 70
        anchors.centerIn: parent
        riempimento: Core.c.fondo
        linea: Core.c.critico
        MouseArea { anchors.fill: parent }

        Etichetta { x: 1; y: 1; taglio: Core.forme.smusso; fondo: Core.c.critico; testo: Core.tr("ui.ssh_err_titolo", errore.e.host) }
        Column {
            id: corpo
            x: 20; y: 44
            width: parent.width - 40
            spacing: 12
            Smussato {
                width: parent.width
                height: msg.implicitHeight + 20
                smusso: 6
                riempimento: Core.c.superficie
                linea: Core.c.lineaInattiva
                Text {
                    id: msg
                    x: 10; y: 10
                    width: parent.width - 20
                    wrapMode: Text.WrapAnywhere
                    text: errore.e.messaggio || Core.tr("ui.ssh_err_senza_messaggio")
                    textFormat: Text.PlainText
                    color: Core.c.testo
                    font.family: Core.fontMono; font.pixelSize: 12
                }
            }
            Text {
                visible: errore.consiglio !== ""
                width: parent.width
                wrapMode: Text.Wrap
                text: errore.consiglio
                color: Core.c.testoTenue
                font.family: Core.fontTitoli; font.pixelSize: 12
            }
            Row {
                spacing: 8
                Pulsante {
                    id: riprova
                    accento: true
                    testo: Core.tr("ui.ssh_err_riprova")
                    onPremuto: { const h = errore.e.host; errore.chiudi(); Core.apriSSH({ nome: h }) }
                }
                Pulsante {
                    testo: Core.tr("ui.host_opzioni")
                    onPremuto: { const h = errore.e.host; errore.chiudi(); Core.apriOpzioniHost(h) }
                }
                Pulsante {
                    testo: Core.tr("ui.chiudi")
                    onPremuto: errore.chiudi()
                }
            }
        }
    }
}
