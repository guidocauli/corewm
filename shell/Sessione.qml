// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Fine della sessione: blocca, esci, sospendi, riavvia, spegni. Si apre con
// Super+Shift+Esc (lo chiede ION) o dall'anello. Esc o un clic fuori chiude
// senza fare nulla; le frecce scelgono, Invio conferma. Pulsanti con l'icona
// (session-<azione>) e il testo piccolo sotto. «Salva la sessione»: uscendo,
// riavviando o spegnendo le finestre si ricordano e al prossimo login si
// riaprono (vale per questa volta; di partenza come [servizi] sessione);
// lo Spazio la cambia.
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
        { id: "lock",     key: "ui.sessione_blocca",    icona: "session-lock",     pericolo: false },
        ...(Core.cambioUtente.possible ? [{ id: "cambia", key: "ui.sessione_cambia_utente", icona: "session-switch-user", pericolo: false }] : []),
        { id: "exit",     key: "ui.sessione_esci",      icona: "session-exit",     pericolo: true },
        { id: "suspend",  key: "ui.sessione_sospendi",  icona: "session-suspend",  pericolo: false },
        { id: "riavvia",  key: "ui.sessione_riavvia",   icona: "session-reboot",   pericolo: true },
        { id: "poweroff", key: "ui.sessione_spegni",    icona: "session-poweroff", pericolo: true }
    ]
    property int scelta: 0
    // riaprire le finestre al prossimo login (questa volta)
    property bool salva: false
    // salva le finestre con la scelta per il prossimo login, poi argv
    function salvaE(argv) { Core.dopoSalvataggio(argv, salva ? "--restore" : "--no-restore") }

    function chiudi() { Core.sessioneAperta = false }
    function esegui(id) {
        chiudi()
        if (id === "lock") Core.blocca()
        else if (id === "cambia") Core.cambiaUtente()
        // prima di uscire, riavviare o spegnere si ricordano le finestre
        else if (id === "exit") salvaE([Core.ctl, "exit"])
        else if (id === "suspend") Quickshell.execDetached(["systemctl", "suspend"])
        else if (id === "riavvia") salvaE(["systemctl", "reboot"])
        else if (id === "poweroff") salvaE(["systemctl", "poweroff"])
    }
    onApertoChanged: if (aperto) { salva = Core.valoreConfig("services.session") === "restore"; scelta = Math.max(0, voci.findIndex(v => v.id === "exit")); Qt.callLater(() => tastiera.forceActiveFocus()); Core.risincronizza() }

    MouseArea { anchors.fill: parent; onClicked: sessione.chiudi() }

    Smussato {
        width: Math.max(fila.implicitWidth + 48, 460)
        height: domanda.y + domanda.height + 16 + fila.implicitHeight + 78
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
            id: domanda
            x: 24; y: 42
            width: parent.width - 48
            wrapMode: Text.Wrap
            text: Core.tr(sessione.salva ? "ui.sessione_domanda_salva" : "ui.sessione_domanda")
            color: Core.c.text
            font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
        }
        Row {
            id: fila
            anchors { horizontalCenter: parent.horizontalCenter; top: domanda.bottom; topMargin: 16 }
            spacing: 8
            Repeater {
                model: sessione.voci
                Pulsante {
                    required property var modelData
                    required property int index
                    // stessa larghezza per tutti, testo piccolo sotto l'icona
                    width: 112
                    dimensione: 11
                    lato: 40
                    icona: Core.icona(modelData.icona)
                    testo: Core.tr(modelData.key)
                    colore: modelData.pericolo ? Core.c.critical : Core.c.accent
                    accento: sessione.scelta === index
                    onPremuto: sessione.esegui(modelData.id)
                }
            }
        }
        // salva la sessione: le finestre si riaprono al prossimo login
        Item {
            id: spunta
            anchors { left: parent.left; bottom: parent.bottom; leftMargin: 24; bottomMargin: 22 }
            width: rigaSpunta.implicitWidth; height: Core.alto(22)
            Row {
                id: rigaSpunta
                anchors.verticalCenter: parent.verticalCenter
                spacing: 10
                Rectangle {
                    width: 16; height: 16
                    anchors.verticalCenter: parent.verticalCenter
                    color: sessione.salva ? Core.c.accent : "transparent"
                    border.width: 1
                    border.color: areaSpunta.containsMouse || sessione.salva ? Core.c.accent : Core.c.inactive_line
                    Text {
                        anchors.centerIn: parent
                        visible: sessione.salva
                        text: "✓"
                        color: Core.c.background
                        font.pixelSize: Core.px(12, "titles"); font.bold: true
                    }
                }
                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    text: Core.tr("ui.sessione_salva")
                    color: sessione.salva ? Core.c.text : Core.c.dim_text
                    font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles")
                }
            }
            MouseArea {
                id: areaSpunta
                anchors.fill: parent
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onClicked: sessione.salva = !sessione.salva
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
            else if (e.key === Qt.Key_Space) { sessione.salva = !sessione.salva; e.accepted = true }
            else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) { sessione.esegui(sessione.voci[sessione.scelta].id); e.accepted = true }
        }
    }
}
