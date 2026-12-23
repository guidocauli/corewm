// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Menu contestuale di una finestra: clic destro sulla barra del titolo
// disegnata da ION (qs ipc call window menu ID MONITOR X Y). Uno per
// schermo; si apre su quello del clic, dove è stato premuto il tasto.
// Voci: riduci, massimizza, fluttuante, schermo intero, «Invia allo
// spazio» (sottomenu con i sette spazi), gruppo di input, opzioni
// dell'host, «Sgancia dalla sessione» (terminali ptscry), chiudi.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

Rectangle {
    id: mf
    // pannello di Sovrapposizione.qml, sullo schermo della richiesta
    property var schermo: null
    width: schermo ? schermo.width : 1920
    height: schermo ? schermo.height : 1080
    visible: mf.aperto

    readonly property var richiesta: Core.menuFinestra
    readonly property bool aperto: !!richiesta && richiesta.output === (mf.schermo ? mf.schermo.name : "")
    color: "transparent"

    // la finestra com'è adesso (da corewmctl windows), null finché non arriva
    property var f: null
    property bool spazi: false
    onApertoChanged: {
        f = null; spazi = false
        if (aperto) {
            proc.running = false; proc.running = true
            Core.aggiornaPty()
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
        const m = (f.title || "").match(/(?:^|\s)[\w.-]+@([\w.-]+)/)
        if (!m) return null
        return Core.hosts.find(x => x.name === m[1] || x.name.split(".")[0] === m[1]) || { name: m[1] }
    }

    readonly property var voci: {
        if (!f) return []
        const v = [
            { text: Core.tr("ui.task_riduci"), azione: () => fai("minimize") },
            { text: f.maximized ? Core.tr("ui.task_demassimizza") : Core.tr("ui.task_massimizza"), azione: () => fai("maximize") },
            { text: Core.tr("ui.finestra_fluttuante"), spunta: f.floating ? true : undefined, azione: () => fai("float") },
            { text: Core.tr("ui.finestra_schermo_intero"), spunta: f.fullscreen ? true : undefined, azione: () => fai("fullscreen") },
            { separatore: true },
            { text: Core.tr("ui.finestra_invia") + (spazi ? "  ▾" : "  ▸"), resta: true, azione: () => { mf.spazi = !mf.spazi } }
        ]
        if (spazi)
            for (let k = 1; k <= 7; k++) {
                const nome = Core.config.workspaces ? Core.config.workspaces[k + ".name"] : ""
                const n = k
                v.push({ text: "    " + Core.tr("ui.spazio", k) + (nome ? " · " + nome : ""),
                         active: f.workspace !== k,
                         azione: () => { const id = String(mf.richiesta.id); mf.chiudi(); Core.esegui(["move", String(n), "--stay", "--id", id]) } })
            }
        v.push({ text: Core.tr("ui.finestra_gruppo"), spunta: f.group ? true : undefined, azione: () => fai("group") })
        const h = host()
        if (h) v.push({ text: Core.tr("ui.task_host"), azione: () => { mf.chiudi(); Core.apriOpzioniHost(h.name) } })
        // terminale sganciabile: la sessione ptscry continua senza la finestra
        const pid = f.pid || 0
        if (pid > 0 && (Core.pty.sessions || []).some(s => s.terminal_pid === pid))
            v.push({ text: Core.tr("ui.pty_sgancia"), azione: () => { mf.chiudi(); Core.ptyFai(["detach", "--pid", String(pid)]) } })
        v.push({ separatore: true })
        v.push({ text: Core.tr("ui.task_chiudi"), pericolo: true, azione: () => fai("close") })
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
        riempimento: Core.c.background
        linea: Core.c.accent
        MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons }   // i clic sul menu non lo chiudono
        Column {
            id: colonna
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 6 }
            spacing: 1
            Text {
                width: colonna.width
                leftPadding: 4
                text: mf.f ? (mf.f.title || mf.f.app || "").toUpperCase() : ""
                elide: Text.ElideRight
                color: Core.c.dim_text
                font.family: Core.car(11, "menu", "titles"); font.pixelSize: Core.px(11, "menu", "titles"); font.hintingPreference: Core.nitido(11, "menu", "titles"); font.letterSpacing: Core.passo(11, "menu", "titles", 2)
            }
            Repeater {
                model: mf.voci
                Item {
                    id: voce
                    required property var modelData
                    width: colonna.width
                    height: modelData.separatore ? 7 : 26
                    Rectangle {
                        visible: voce.modelData.separatore === true
                        anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter; margins: 4 }
                        height: 1
                        color: Core.c.inactive_line
                    }
                    VoceMenu {
                        visible: voce.modelData.separatore !== true
                        anchors.fill: parent
                        enabled: voce.modelData.active !== false
                        pericolo: voce.modelData.pericolo === true
                        testo: (voce.modelData.spunta === true ? "✓ " : voce.modelData.spunta === false ? "   " : "")
                               + (voce.modelData.text || "")
                        colore: voce.modelData.pericolo ? Core.c.critical : Core.c.accent
                        onPremuto: if (voce.modelData.azione) voce.modelData.azione()
                    }
                }
            }
        }
    }
}
