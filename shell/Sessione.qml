// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Fine della sessione: blocca, esci, sospendi, riavvia, spegni. Si apre con
// Super+Shift+Esc (lo chiede ION) o dall'anello. Esc o un clic fuori chiude
// senza fare nulla; le frecce scelgono, Invio conferma.
import QtQuick
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: sessione
    visible: Core.sessioneAperta
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: Core.alfa(Core.c.fondo, 0.7)
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    WlrLayershell.namespace: "corewm-sessione"

    // comandi di sistema: systemd/logind, come in ogni sessione Wayland
    readonly property var voci: [
        { id: "blocca",    chiave: "ui.sessione_blocca",    pericolo: false },
        { id: "esci",      chiave: "ui.sessione_esci",      pericolo: true },
        { id: "sospendi",  chiave: "ui.sessione_sospendi",  pericolo: false },
        { id: "riavvia",   chiave: "ui.sessione_riavvia",   pericolo: true },
        { id: "spegni",    chiave: "ui.sessione_spegni",    pericolo: true }
    ]
    property int scelta: 0

    function chiudi() { Core.sessioneAperta = false }
    function esegui(id) {
        chiudi()
        if (id === "blocca") Core.blocca()
        else if (id === "esci") Core.esegui(["esci"])
        else if (id === "sospendi") Quickshell.execDetached(["systemctl", "suspend"])
        else if (id === "riavvia") Quickshell.execDetached(["systemctl", "reboot"])
        else if (id === "spegni") Quickshell.execDetached(["systemctl", "poweroff"])
    }
    onVisibleChanged: if (visible) { scelta = 1; tastiera.forceActiveFocus(); Core.risincronizza() }

    MouseArea { anchors.fill: parent; onClicked: sessione.chiudi() }

    Smussato {
        width: Math.max(fila.implicitWidth + 48, 420)
        height: 140
        anchors.centerIn: parent
        riempimento: Core.c.fondo
        linea: Core.c.critico
        MouseArea { anchors.fill: parent }  // i clic qui non chiudono

        Etichetta {
            x: 1; y: 1
            testo: Core.tr("ui.sessione_titolo")
        }
        Text {
            anchors { left: parent.left; top: parent.top; leftMargin: 24; topMargin: 42 }
            text: Core.tr("ui.sessione_domanda")
            color: Core.c.testo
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
                    testo: Core.tr(modelData.chiave)
                    colore: modelData.pericolo ? Core.c.critico : Core.c.accento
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
