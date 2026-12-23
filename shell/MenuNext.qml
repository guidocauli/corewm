// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Menu contestuale in stile Next, sopra un elemento della barra.
// voci: [{ testo, azione: function, pericolo, separatore, attivo, spunta, icona, resta, pallino: "pieno"|"vuoto" }]
// Si chiude quando il mouse ne esce (o se non ci entra entro 4 s), con un
// clic di qualsiasi tasto fuori dal menu (lo chiude ION), con una scelta
// (tranne le voci con resta: true) o chiamando chiudi().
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
    // sotto l'elemento: la barra sta in alto (bar.position = top)
    property bool versoIlBasso: false
    visible: false
    anchor.item: sopra
    anchor.edges: aSinistra ? Edges.Left : versoIlBasso ? Edges.Bottom : Edges.Top
    anchor.gravity: aSinistra ? Edges.Left : versoIlBasso ? Edges.Bottom : Edges.Top
    anchor.margins.top: aSinistra ? 0 : versoIlBasso ? 6 : -6
    anchor.margins.left: aSinistra ? -6 : 0
    // larga quanto la voce più lunga (mai meno di larghezza): niente testo tagliato
    implicitWidth: {
        let m = 0
        for (const v of voci) if (v && !v.separatore) m = Math.max(m, misura.advanceWidth("✓ " + (v.text || "")))
        if (titolo) m = Math.max(m, misuraTitolo.advanceWidth(titolo) + 2 * titolo.length)
        return Math.max(larghezza, Math.min(560, Math.ceil(m) + 48))
    }
    FontMetrics { id: misura; font.family: Core.car(13, "menu", "titles"); font.pixelSize: Core.px(13, "menu", "titles"); font.hintingPreference: Core.nitido(13, "menu", "titles"); font.letterSpacing: Core.passo(13, "menu", "titles"); font.weight: Font.Bold }
    FontMetrics { id: misuraTitolo; font.family: Core.car(11, "menu", "titles"); font.pixelSize: Core.px(11, "menu", "titles"); font.hintingPreference: Core.nitido(11, "menu", "titles"); font.letterSpacing: Core.passo(11, "menu", "titles") }
    implicitHeight: colonna.implicitHeight + 12
    color: "transparent"

    function apri() { visible = true }
    function chiudi() { visible = false }
    // il clic che chiude il menu (ION lo chiude alla pressione) può essere lo
    // stesso che arriva all'elemento che lo apre: non deve riaprirlo
    property real chiusoAlle: 0
    function alterna() {
        if (!visible && Date.now() - chiusoAlle < 400) return
        visible = !visible
    }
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
    onVisibleChanged: {
        if (visible) { entrato = false; chiusura.restart() }
        else chiusoAlle = Date.now()
    }

    Smussato {
        anchors.fill: parent
        sfumato: true
        riempimento: Core.c.background
        linea: Core.c.accent
        Column {
            id: colonna
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 6 }
            spacing: 1
            Text {
                visible: menu.titolo !== ""
                width: colonna.width
                leftPadding: 4
                text: menu.titolo
                elide: Text.ElideRight
                color: Core.c.dim_text
                font.family: Core.car(11, "menu", "titles"); font.pixelSize: Core.px(11, "menu", "titles"); font.hintingPreference: Core.nitido(11, "menu", "titles"); font.letterSpacing: Core.passo(11, "menu", "titles", 2)
            }
            Repeater {
                model: menu.voci
                Item {
                    id: voce
                    required property var modelData
                    width: colonna.width
                    height: modelData.separatore ? 7 : 26
                    // pallino delle finestre: pieno aperta, vuoto ridotta
                    Rectangle {
                        visible: !!voce.modelData.pallino
                        z: 1
                        x: 12; anchors.verticalCenter: parent.verticalCenter
                        width: 8; height: 8; radius: 4
                        color: voce.modelData.pallino === "pieno" ? Core.c.accent : "transparent"
                        border.color: voce.modelData.pallino === "pieno" ? Core.c.accent : Core.c.dim_text
                        border.width: 1.5
                    }
                    Rectangle {
                        visible: voce.modelData.separatore === true
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 4 }
                        height: 1
                        color: Core.c.inactive_line
                    }
                    VoceMenu {
                        visible: voce.modelData.separatore !== true
                        anchors.fill: parent
                        rientro: voce.modelData.pallino ? 16 : 0
                        enabled: voce.modelData.active !== false
                        pericolo: voce.modelData.pericolo === true
                        testo: (voce.modelData.spunta === true ? "✓ " : voce.modelData.spunta === false ? "   " : "")
                               + (voce.modelData.text || "")
                        colore: voce.modelData.pericolo ? Core.c.critical : Core.c.accent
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
