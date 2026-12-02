// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Menu contestuale di una finestra: clic destro sulla barra del titolo
// disegnata da ION (qs ipc call window menu ID MONITOR X Y). Uno per
// schermo; si apre su quello del clic, dove è stato premuto il tasto.
// Voci: riduci, massimizza, fluttuante, schermo intero, «Invia allo
// spazio» (sottomenu con i sette spazi), gruppo di input, opzioni
// dell'host, chiudi.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

PanelWindow {
    id: mf
    required property var modelData
    screen: modelData

    // Come l'anello: sempre sulla scena, 1×1 e trasparente finché è chiuso.
    readonly property var richiesta: Core.menuFinestra
    readonly property bool aperto: !!richiesta && richiesta.uscita === modelData.name
    visible: true
    anchors { top: true; left: true; bottom: mf.aperto; right: mf.aperto }
    implicitWidth: 1
    implicitHeight: 1
    exclusionMode: ExclusionMode.Ignore
    color: "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: mf.aperto ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    WlrLayershell.namespace: "corewm-menu-finestra"
    mask: Region { width: mf.aperto ? mf.width : 0; height: mf.aperto ? mf.height : 0 }
    Binding { target: mf.contentItem; property: "visible"; value: mf.aperto }

    // la finestra com'è adesso (da corewmctl windows), null finché non arriva
    property var f: null
    property bool spazi: false
    onApertoChanged: {
        f = null; spazi = false
        if (aperto) {
            proc.running = false; proc.running = true
            Qt.callLater(() => tastiera.forceActiveFocus())
            Core.risincronizza()
        }
    }
    Process {
        id: proc
        command: [Core.ctl, "--json", "windows"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const l = JSON.parse(text) || []
                    mf.f = l.find(x => x.id === (mf.richiesta ? mf.richiesta.id : -1)) || null
                    if (!mf.f && mf.aperto) Core.menuFinestra = null   // finestra già chiusa
                } catch (e) {}
            }
        }
    }

    function chiudi() { Core.menuFinestra = null }
    function fai(azione) {
        const id = String(richiesta.id)
        chiudi()
        Core.esegui(["window", azione, id])
    }
    function host() {
        if (!f) return null
        const m = (f.titolo || "").match(/(?:^|\s)[\w.-]+@([\w.-]+)/)
        if (!m) return null
        return Core.hosts.find(x => x.nome === m[1] || x.nome.split(".")[0] === m[1]) || { nome: m[1] }
    }

    readonly property var voci: {
        if (!f) return []
        const v = [
            { testo: Core.tr("ui.task_riduci"), azione: () => fai("minimize") },
            { testo: f.massimizzata ? Core.tr("ui.task_demassimizza") : Core.tr("ui.task_massimizza"), azione: () => fai("maximize") },
            { testo: Core.tr("ui.finestra_fluttuante"), spunta: f.fluttuante ? true : undefined, azione: () => fai("float") },
            { testo: Core.tr("ui.finestra_schermo_intero"), spunta: f.schermo_intero ? true : undefined, azione: () => fai("fullscreen") },
            { separatore: true },
            { testo: Core.tr("ui.finestra_invia") + (spazi ? "  ▾" : "  ▸"), resta: true, azione: () => { mf.spazi = !mf.spazi } }
        ]
        if (spazi)
            for (let k = 1; k <= 7; k++) {
                const nome = Core.config.spazi ? Core.config.spazi[k + ".nome"] : ""
                const n = k
                v.push({ testo: "    " + Core.tr("ui.spazio", k) + (nome ? " · " + nome : ""),
                         attivo: f.spazio !== k,
                         azione: () => { const id = String(mf.richiesta.id); mf.chiudi(); Core.esegui(["move", String(n), "--stay", "--id", id]) } })
            }
        v.push({ testo: Core.tr("ui.finestra_gruppo"), spunta: f.gruppo ? true : undefined, azione: () => fai("group") })
        const h = host()
        if (h) v.push({ testo: Core.tr("ui.task_host"), azione: () => { mf.chiudi(); Core.apriOpzioniHost(h.nome) } })
        v.push({ separatore: true })
        v.push({ testo: Core.tr("ui.task_chiudi"), pericolo: true, azione: () => fai("close") })
        return v
    }

    // clic fuori: chiude
    MouseArea {
        anchors.fill: parent
        acceptedButtons: Qt.LeftButton | Qt.RightButton | Qt.MiddleButton
        onPressed: mf.chiudi()
    }
    Item {
        id: tastiera
        focus: true
        Keys.onEscapePressed: mf.chiudi()
    }

    Smussato {
        id: scatola
        visible: mf.f !== null
        width: 250
        height: colonna.implicitHeight + 12
        // al punto del clic, dentro lo schermo
        x: mf.richiesta ? Math.max(4, Math.min(mf.richiesta.x, mf.width - width - 4)) : 0
        y: mf.richiesta ? Math.max(4, Math.min(mf.richiesta.y, mf.height - height - 4)) : 0
        riempimento: Core.c.fondo
        linea: Core.c.accento
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }   // i clic sul menu non lo chiudono
        Column {
            id: colonna
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 6 }
            spacing: 4
            Text {
                width: colonna.width
                leftPadding: 4
                text: mf.f ? (mf.f.titolo || mf.f.app || "").toUpperCase() : ""
                elide: Text.ElideRight
                color: Core.c.testoTenue
                font.family: Core.fontTitoli; font.pixelSize: 11; font.letterSpacing: 2
            }
            Repeater {
                model: mf.voci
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
                        onPremuto: if (voce.modelData.azione) voce.modelData.azione()
                    }
                }
            }
        }
    }
}
