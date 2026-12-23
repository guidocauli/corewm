// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Connessione SSH non riuscita: finestra modale con il messaggio di ssh,
// Riprova, Opzioni dell'host e Chiudi. Pannello di Sovrapposizione.qml.
import QtQuick
import Quickshell
import Quickshell.Wayland

Rectangle {

    id: errore
    // pannello della finestra unica dei pannelli a comparsa (Sovrapposizione.qml):
    // misura fissa dello schermo, così all'apertura non si ridispone nulla
    property var schermo: null
    width: schermo ? schermo.width : 1920
    height: schermo ? schermo.height : 1080
    visible: errore.aperto
    readonly property bool aperto: Core.erroreSsh !== null
    readonly property var e: Core.erroreSsh || ({ host: "", message: "" })
    color: errore.aperto ? Core.alfa(Core.c.background, 0.7) : "transparent"
    onApertoChanged: if (aperto) { Qt.callLater(() => riprova.forceActiveFocus()); Core.risincronizza() }

    function chiudi() { Core.erroreSsh = null }
    // suggerimento a partire dal messaggio di ssh
    readonly property string consiglio: {
        const m = (e.message || "").toLowerCase()
        if (m.indexOf("connection refused") >= 0) return Core.tr("ui.ssh_err_rifiutata")
        if (m.indexOf("timed out") >= 0 || m.indexOf("no route") >= 0 || m.indexOf("unreachable") >= 0) return Core.tr("ui.ssh_err_rete")
        if (m.indexOf("could not resolve") >= 0 || m.indexOf("name or service") >= 0) return Core.tr("ui.ssh_err_nome")
        if (m.indexOf("permission denied") >= 0) return Core.tr("ui.ssh_err_permesso")
        if (m.indexOf("host key verification failed") >= 0 || m.indexOf("remote host identification has changed") >= 0) return Core.tr("ui.ssh_err_chiave_host")
        if (m.indexOf("no such identity") >= 0 || m.indexOf("no such file") >= 0) return Core.tr("ui.ssh_err_file_chiave")
        return ""
    }

    MouseArea { anchors.fill: parent; onClicked: errore.chiudi() }
    // nella stessa finestra di Istanza, che sta sopra: un solo Esc attivo
    Shortcut { sequence: "Escape"; enabled: errore.aperto && Core.conflittoIstanza === null; onActivated: errore.chiudi() }

    Smussato {
        width: Math.min(640, errore.width - 80)
        height: corpo.implicitHeight + 70
        anchors.centerIn: parent
        riempimento: Core.c.background
        linea: Core.c.critical
        MouseArea { anchors.fill: parent }

        Etichetta { x: 1; y: 1; taglio: Core.forme.bevel; fondo: Core.c.critical; testo: Core.tr("ui.ssh_err_titolo", errore.e.host) }
        Column {
            id: corpo
            x: 20; y: 44
            width: parent.width - 40
            spacing: 12
            Smussato {
                width: parent.width
                height: msg.implicitHeight + 20
                smusso: 6
                riempimento: Core.c.surface
                linea: Core.c.inactive_line
                Text {
                    id: msg
                    x: 10; y: 10
                    width: parent.width - 20
                    wrapMode: Text.WrapAnywhere
                    text: errore.e.message || Core.tr("ui.ssh_err_senza_messaggio")
                    textFormat: Text.PlainText
                    color: Core.c.text
                    font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                }
            }
            Text {
                visible: errore.consiglio !== ""
                width: parent.width
                wrapMode: Text.Wrap
                text: errore.consiglio
                color: Core.c.dim_text
                font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles")
            }
            Row {
                spacing: 8
                Pulsante {
                    id: riprova
                    accento: true
                    testo: Core.tr("ui.ssh_err_riprova")
                    onPremuto: { const h = errore.e.host; errore.chiudi(); Core.apriSSH({ name: h }) }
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
