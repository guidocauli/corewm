// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Anteprime dei task (come Aero): passando sopra un task della barra, dopo un
// attimo ([bar] preview_delay), un riquadro con la miniatura della finestra,
// il titolo e lo spazio di lavoro; su un gruppo o un cassetto una riga di
// miniature. Le disegna ION (corewmctl thumbnail), anche per le finestre di
// altri spazi o ridotte. Clic: la finestra in primo piano; tasto centrale:
// la chiude. Resta aperto finché il puntatore è sul task o sul riquadro.
import QtQuick
import Quickshell
import Quickshell.Io

PopupWindow {
    id: ant
    // il task sotto il puntatore e le sue finestre (Toplevel)
    property Item sopra: null
    property var finestre: []
    // anteprime pronte: [{ id, title, app, workspace, monitor, minimized, active, file }]
    property var voci: []
    property real versione: 0
    // il puntatore è sul task (lo dice la barra) o sul riquadro
    property bool sulTask: false
    readonly property bool sulRiquadro: dentro.hovered

    visible: false
    anchor.item: sopra
    anchor.edges: Core.barraInAlto ? Edges.Bottom : Edges.Top
    anchor.gravity: Core.barraInAlto ? Edges.Bottom : Edges.Top
    anchor.margins.top: Core.barraInAlto ? 6 : -6
    color: "transparent"
    readonly property int latoL: 220
    readonly property int latoA: 138
    implicitWidth: Math.max(1, riga.implicitWidth + 20)
    implicitHeight: latoA + 64

    // la barra chiama queste due
    function entra(item, tl) {
        sulTask = true
        if (sopra === item && visible && finestre.length === tl.length && tl.every((t, i) => t === finestre[i])) { chiusura.stop(); return }
        sopra = item
        finestre = tl
        apertura.restart()
    }
    function esce() {
        sulTask = false
        apertura.stop()
        chiusura.restart()
    }
    function chiudi() { apertura.stop(); chiusura.stop(); visible = false; voci = []; Core.procTask = null }

    Timer {
        id: apertura
        interval: Core.ritardoAnteprime
        onTriggered: {
            if (!ant.sulTask || !ant.finestre.length) return
            // una finestra sola: anche CPU e memoria del suo processo
            const info = ant.finestre.length === 1 ? Core.infoTask(ant.finestre[0]) : null
            Core.leggiProc(info ? info.pid : 0)
            proc.command = [Core.ctl, "--json", "thumbnail", "--size", (ant.latoL * 2) + "x" + (ant.latoA * 2)]
                .concat(ant.finestre.slice(0, 8).map(t => {
                    // per numero: con titoli uguali app e titolo non bastano
                    const x = Core.infoTask(t)
                    return x ? String(x.id) : (t.appId || "") + "\t" + (t.title || "")
                }))
            proc.running = false
            proc.running = true
        }
    }
    // uscendo dal task verso il riquadro c'è un attimo senza nessuno dei due
    Timer {
        id: chiusura
        interval: 280
        onTriggered: if (!ant.sulTask && !ant.sulRiquadro) ant.chiudi()
    }
    onSulRiquadroChanged: if (!sulRiquadro && !sulTask) chiusura.restart()
    Process {
        id: proc
        stdout: StdioCollector {
            onStreamFinished: {
                let l = []
                try { l = JSON.parse(text) || [] } catch (e) { l = [] }
                if (!ant.sulTask && !ant.sulRiquadro) return
                ant.versione = Date.now()
                ant.voci = l
                ant.visible = l.length > 0
            }
        }
    }

    HoverHandler { id: dentro }
    Smussato {
        anchors.fill: parent
        smusso: 8
        riempimento: Core.alfa(Core.c.background, 0.96)
        linea: Core.c.accent
    }
    Row {
        id: riga
        x: 10; y: 10
        spacing: 10
        Repeater {
            model: ant.voci
            Item {
                id: scheda
                required property var modelData
                width: ant.latoL; height: ant.latoA + 44
                readonly property bool sopra: zona.containsMouse
                Rectangle {
                    anchors.fill: parent
                    anchors.margins: -4
                    color: scheda.sopra ? Core.alfa(Core.c.accent, 0.14) : "transparent"
                    border.color: scheda.modelData.active ? Core.c.accent : scheda.sopra ? Core.alfa(Core.c.accent, 0.5) : "transparent"
                }
                Image {
                    id: img
                    width: ant.latoL; height: ant.latoA
                    fillMode: Image.PreserveAspectFit
                    asynchronous: true
                    cache: false
                    smooth: true; mipmap: true
                    source: scheda.modelData.file ? "file://" + scheda.modelData.file + "?" + ant.versione : ""
                    opacity: scheda.modelData.minimized ? 0.55 : 1
                }
                Text {
                    visible: img.status !== Image.Ready
                    anchors.centerIn: img
                    text: Core.tr("ui.ant_nessuna")
                    color: Core.c.dim_text
                    font.family: Core.car(11, "bar", "text"); font.pixelSize: Core.px(11, "bar", "text"); font.hintingPreference: Core.nitido(11, "bar", "text"); font.letterSpacing: Core.passo(11, "bar", "text")
                }
                // pallino come negli elenchi: pieno aperta, vuoto ridotta
                Rectangle {
                    id: pall
                    x: 0; y: ant.latoA + 9
                    width: 8; height: 8; radius: 4
                    color: scheda.modelData.minimized ? "transparent" : Core.c.accent
                    border.color: scheda.modelData.minimized ? Core.c.dim_text : Core.c.accent
                    border.width: 1.5
                }
                Text {
                    anchors { left: pall.right; leftMargin: 6; right: parent.right }
                    y: ant.latoA + 4
                    elide: Text.ElideRight
                    text: scheda.modelData.title || scheda.modelData.app
                    color: scheda.modelData.active ? Core.c.text : Core.c.dim_text
                    font.family: Core.car(12, "bar", "titles"); font.pixelSize: Core.px(12, "bar", "titles"); font.hintingPreference: Core.nitido(12, "bar", "titles"); font.letterSpacing: Core.passo(12, "bar", "titles"); font.weight: Font.Bold
                }
                Text {
                    anchors { left: parent.left; right: parent.right }
                    y: ant.latoA + 22
                    elide: Text.ElideRight
                    text: Core.tr("ui.spazio", scheda.modelData.workspace % 100)
                          + (Quickshell.screens.length > 1 && scheda.modelData.monitor ? " · " + scheda.modelData.monitor : "")
                          + (scheda.modelData.minimized ? " · " + Core.tr("ui.sugg_ridotta") : "")
                          + (Core.procTask && ant.voci.length === 1 ? " · " + Core.testoProc(Core.procTask) : "")
                    color: Core.c.dim_text
                    font.family: Core.car(10, "bar", "text"); font.pixelSize: Core.px(10, "bar", "text"); font.hintingPreference: Core.nitido(10, "bar", "text"); font.letterSpacing: Core.passo(10, "bar", "text")
                }
                MouseArea {
                    id: zona
                    anchors.fill: parent
                    hoverEnabled: true
                    acceptedButtons: Qt.LeftButton | Qt.MiddleButton
                    cursorShape: Qt.PointingHandCursor
                    onClicked: m => {
                        Core.esegui(["window", m.button === Qt.MiddleButton ? "close" : "focus", String(scheda.modelData.id)])
                        ant.chiudi()
                    }
                }
            }
        }
    }
}
