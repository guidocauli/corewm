// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Fine della sessione: blocca, esci, sospendi, riavvia, spegni. Si apre con
// Super+Shift+Esc (lo chiede ION) o dall'anello. Esc o un clic fuori chiude
// senza fare nulla; le frecce scelgono, Invio conferma.
import QtQuick
import Quickshell
import Quickshell.Wayland

Rectangle {

    id: sessione
    // pannello della finestra unica dei pannelli a comparsa (Sovrapposizione.qml):
    // misura fissa dello schermo, così all'apertura non si ridispone nulla
    property var schermo: null
    width: schermo ? schermo.width : 1920
    height: schermo ? schermo.height : 1080
    visible: sessione.aperto
    readonly property bool aperto: Core.sessioneAperta
    color: sessione.aperto ? Core.alfa(Core.c.background, 0.7) : "transparent"

    // comandi di sistema: systemd/logind, come in ogni sessione Wayland
    readonly property var voci: [
        { id: "lock",    key: "ui.sessione_blocca",    pericolo: false },
        ...(Core.cambioUtente.possible ? [{ id: "cambia", key: "ui.sessione_cambia_utente", pericolo: false }] : []),
        { id: "exit",      key: "ui.sessione_esci",      pericolo: true },
        { id: "suspend",  key: "ui.sessione_sospendi",  pericolo: false },
        { id: "riavvia",   key: "ui.sessione_riavvia",   pericolo: true },
        { id: "poweroff",    key: "ui.sessione_spegni",    pericolo: true }
    ]
    property int scelta: 0

    function chiudi() { Core.sessioneAperta = false }
    function esegui(id) {
        chiudi()
        if (id === "lock") Core.blocca()
        else if (id === "cambia") Core.cambiaUtente()
        // prima di uscire, riavviare o spegnere si ricordano le finestre
        else if (id === "exit") Core.dopoSalvataggio([Core.ctl, "exit"])
        else if (id === "suspend") Quickshell.execDetached(["systemctl", "suspend"])
        else if (id === "riavvia") Core.dopoSalvataggio(["systemctl", "reboot"])
        else if (id === "poweroff") Core.dopoSalvataggio(["systemctl", "poweroff"])
    }
    onApertoChanged: if (aperto) { scelta = Math.max(0, voci.findIndex(v => v.id === "exit")); Qt.callLater(() => tastiera.forceActiveFocus()); Core.risincronizza() }

    MouseArea { anchors.fill: parent; onClicked: sessione.chiudi() }

    Smussato {
        width: Math.max(fila.implicitWidth + 48, 420)
        height: 140
        anchors.centerIn: parent
        riempimento: Core.c.background
        linea: Core.c.critical
        MouseArea { anchors.fill: parent }  // i clic qui non chiudono

        Etichetta {
            x: 1; y: 1
            taglio: Core.forme.bevel
            testo: Core.tr("ui.sessione_titolo")
        }
        Text {
            anchors { left: parent.left; top: parent.top; leftMargin: 24; topMargin: 42 }
            text: Core.tr("ui.sessione_domanda")
            color: Core.c.text
            font.family: Core.fontTitoli; font.pixelSize: 13
        }
        Row {
            id: fila
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 24 }
            spacing: 8
            Repeater {
                model: sessione.voci
                Pulsante {
                    required property var modelData
                    required property int index
                    testo: Core.tr(modelData.key)
                    colore: modelData.pericolo ? Core.c.critical : Core.c.accent
                    accento: sessione.scelta === index
                    onPremuto: sessione.esegui(modelData.id)
                }
            }
        }
    }

    Item {
        id: tastiera
        focus: true
        Keys.onPressed: e => {
            if (e.key === Qt.Key_Escape) { sessione.chiudi(); e.accepted = true }
            else if (e.key === Qt.Key_Left || e.key === Qt.Key_Backtab) { sessione.scelta = (sessione.scelta + sessione.voci.length - 1) % sessione.voci.length; e.accepted = true }
            else if (e.key === Qt.Key_Right || e.key === Qt.Key_Tab) { sessione.scelta = (sessione.scelta + 1) % sessione.voci.length; e.accepted = true }
            else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { sessione.esegui(sessione.voci[sessione.scelta].id); e.accepted = true }
        }
    }
}
