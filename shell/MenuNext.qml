// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Menu contestuale in stile Next, sopra un elemento della barra.
// voci: [{ testo, azione: function, pericolo, separatore, attivo, spunta, icona, resta }]
// Si chiude quando il mouse ne esce (o se non ci entra entro 4 s), con una
// scelta (tranne le voci con resta: true) o chiamando chiudi().
import QtQuick
import Quickshell
import Quickshell.Widgets

PopupWindow {
    id: menu
    property Item sopra
    property var voci: []
    property string titolo: ""
    property int larghezza: 230
    // da che parte si apre: sopra l'elemento (barra) o a sinistra (linguette)
    property bool aSinistra: false
    visible: false
    anchor.item: sopra
    anchor.edges: aSinistra ? Edges.Left : Edges.Top
    anchor.gravity: aSinistra ? Edges.Left : Edges.Top
    anchor.margins.top: aSinistra ? 0 : -6
    anchor.margins.left: aSinistra ? -6 : 0
    // larga quanto la voce più lunga (mai meno di larghezza): niente testo tagliato
    implicitWidth: {
        let m = 0
        for (const v of voci) if (v && !v.separatore) m = Math.max(m, misura.advanceWidth("✓ " + (v.testo || "")))
        if (titolo) m = Math.max(m, misuraTitolo.advanceWidth(titolo) + 2 * titolo.length)
        return Math.max(larghezza, Math.min(560, Math.ceil(m) + 48))
    }
    FontMetrics { id: misura; font.family: Core.fontTitoli; font.pixelSize: 13; font.weight: Font.Bold }
    FontMetrics { id: misuraTitolo; font.family: Core.fontTitoli; font.pixelSize: 11 }
    implicitHeight: colonna.implicitHeight + 12
    color: "transparent"

    function apri() { visible = true }
    function chiudi() { visible = false }
    function alterna() { visible = !visible }
    // apertura al passaggio del mouse: aspetta che il puntatore ci entri
    function apriSenzaFretta() { if (!visible) visible = true }

    property bool entrato: false
    Timer { id: chiusura; interval: menu.entrato ? 600 : 4000; onTriggered: menu.visible = false }
    HoverHandler {
        onHoveredChanged: {
            if (hovered) { menu.entrato = true; chiusura.stop() }
            else chiusura.restart()
        }
    }
    onVisibleChanged: if (visible) { entrato = false; chiusura.restart() }

    Smussato {
        anchors.fill: parent
        sfumato: true
        riempimento: Core.c.fondo
        linea: Core.c.accento
        Column {
            id: colonna
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 6 }
            spacing: 4
            Text {
                visible: menu.titolo !== ""
                width: colonna.width
                leftPadding: 4
                text: menu.titolo
                elide: Text.ElideRight
                color: Core.c.testoTenue
                font.family: Core.fontTitoli; font.pixelSize: 11; font.letterSpacing: 2
            }
            Repeater {
                model: menu.voci
                Item {
                    id: voce
                    required property var modelData
                    width: colonna.width
                    height: modelData.separatore ? 7 : 28
                    Rectangle {
                        visible: voce.modelData.separatore === true
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 4 }
                        height: 1
                        color: Core.c.lineaInattiva
                    }
                    Pulsante {
                        visible: voce.modelData.separatore !== true
                        anchors.fill: parent
                        dimensione: 13
                        enabled: voce.modelData.attivo !== false
                        opacity: enabled ? 1 : 0.45
                        testo: (voce.modelData.spunta === true ? "✓ " : voce.modelData.spunta === false ? "   " : "")
                               + (voce.modelData.testo || "")
                        colore: voce.modelData.pericolo ? Core.c.critico : Core.c.accento
                        onPremuto: {
                            const azione = voce.modelData.azione
                            if (!voce.modelData.resta) menu.visible = false
                            else {
                                // il menu cambia misura (sottomenu): il puntatore può restarne
                                // fuori, si torna ad aspettarlo come all'apertura
                                menu.entrato = false
                                chiusura.restart()
                            }
                            if (azione) azione()
                        }
                    }
                }
            }
        }
    }
}
