// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Cattura dello schermo (Stamp): su ogni monitor una foto ferma dello schermo
// su cui si sceglie cosa catturare. Area: si traccia un rettangolo (si sposta
// trascinandolo, Invio o doppio clic cattura); Finestra: clic sulla finestra;
// Schermo: clic sullo schermo. Tab cambia modo, Esc o clic destro annulla.
// Senza ritardo il ritaglio viene dalla foto ferma (niente sovrapposizioni
// nella schermata); con il ritardo l'overlay si chiude e si cattura dal vivo.
// Con Core.catturaScopo "rec" la stessa scelta avvia una registrazione
// (corewmctl record), con audio, formato e fotogrammi nella barra.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

PanelWindow {
    id: cat
    property var schermo
    screen: schermo
    readonly property bool aperta: Core.catturaAperta
    // si mostra quando la foto è pronta (la cattura avviene prima, a finestra nascosta)
    visible: aperta && foto.status === Image.Ready && pronta
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: "black"
    WlrLayershell.layer: WlrLayer.Overlay
    // la tastiera al monitor dell'interfaccia; gli altri overlay prendono il mouse
    WlrLayershell.keyboardFocus: schermo && Core.schermoUI && schermo.name === Core.schermoUI.name ? WlrKeyboardFocus.Exclusive : WlrKeyboardFocus.None
    WlrLayershell.namespace: "corewm-cattura"

    property bool pronta: false
    property string file: ""
    property var finestre: []
    // selezione dell'area (coordinate logiche di questo monitor); w = 0: nessuna
    property rect sel: Qt.rect(0, 0, 0, 0)
    // finestra sotto il puntatore (modo Finestra)
    property var sotto: null
    property bool puntato: false
    readonly property string modo: Core.catturaModo
    // rettangolo evidenziato: selezione, finestra o tutto lo schermo
    readonly property rect evid: modo === "area" ? sel
        : modo === "window" ? (sotto ? sotto.r : Qt.rect(0, 0, 0, 0))
        : (puntato ? Qt.rect(0, 0, width, height) : Qt.rect(0, 0, 0, 0))

    // le istanze nascono con la cattura già aperta (Variants in shell.qml)
    Component.onCompleted: avvia()
    onApertaChanged: avvia()
    function avvia() {
        pronta = false
        sel = Qt.rect(0, 0, 0, 0); sotto = null; puntato = false
        if (!aperta) { foto.source = ""; return }
        congela.command = [Core.ctl, "--json", "shot", "freeze", schermo.name]
        congela.running = true
        elenco.running = true
    }
    Process {
        id: congela
        stdout: StdioCollector {
            onStreamFinished: {
                try { cat.file = JSON.parse(text).file || "" } catch (e) { cat.file = "" }
                if (!cat.file) { Core.catturaAperta = false; return }
                foto.source = ""
                foto.source = "file://" + cat.file
                cat.pronta = true
            }
        }
        stderr: StdioCollector { onStreamFinished: if (text.trim()) { Core.mostraOsd({ tipo: "error", testo: text.trim().replace(/^corewmctl:\s*/, "") }); Core.catturaAperta = false } }
    }
    // finestre degli spazi visibili su questo monitor, quelle fluttuanti per ultime
    Process {
        id: elenco
        command: [Core.ctl, "--json", "windows"]
        stdout: StdioCollector {
            onStreamFinished: {
                let l = []
                try { l = JSON.parse(text) || [] } catch (e) { l = [] }
                const vis = {}
                for (const s of Core.spazi) if (s.visible) vis[s.number] = true
                const sx = cat.schermo.x, sy = cat.schermo.y
                cat.finestre = l.filter(f => f.tile && !f.minimized && vis[f.workspace])
                    .sort((a, b) => (a.floating ? 1 : 0) - (b.floating ? 1 : 0))
                    .map(f => ({ id: f.id, title: f.title,
                                 r: Qt.rect(f.tile.x - sx, f.tile.y - sy, f.tile.width, f.tile.height) }))
                    .filter(f => f.r.x < cat.schermo.width && f.r.y < cat.schermo.height && f.r.x + f.r.width > 0 && f.r.y + f.r.height > 0)
            }
        }
    }
    function finestraIn(x, y) {
        for (let i = finestre.length - 1; i >= 0; i--) {
            const r = finestre[i].r
            if (x >= r.x && x < r.x + r.width && y >= r.y && y < r.y + r.height) return finestre[i]
        }
        return null
    }
    // il rettangolo dentro lo schermo, intero
    function dentro(r) {
        const x = Math.max(0, Math.floor(r.x)), y = Math.max(0, Math.floor(r.y))
        const x2 = Math.min(width, Math.ceil(r.x + r.width)), y2 = Math.min(height, Math.ceil(r.y + r.height))
        return Qt.rect(x, y, Math.max(0, x2 - x), Math.max(0, y2 - y))
    }
    function cattura() {
        const ritardo = Core.catturaRitardo
        let r
        if (modo === "area") r = dentro(sel)
        else if (modo === "window") {
            if (!sotto) return
            r = dentro(sotto.r)
        } else r = Qt.rect(0, 0, width, height)
        if (r.width < 2 || r.height < 2) return
        // registrazione: dal vivo, dopo il conto alla rovescia (coordinate globali)
        if (Core.catturaScopo === "rec") {
            let dove
            if (modo === "window") dove = ["--window", String(sotto.id)]
            else if (modo === "screen") dove = [schermo.name]
            else dove = ["--geometry", (r.x + schermo.x) + "," + (r.y + schermo.y) + " " + r.width + "x" + r.height]
            Core.registra(dove, ritardo)
            Core.catturaAperta = false
            return
        }
        // gli argomenti prima di chiudere: chiudendo l'overlay si distrugge
        let argv
        if (ritardo > 0) {
            const d = ["--delay", String(ritardo)]
            if (modo === "window") argv = ["window", String(sotto.id)].concat(d)
            else if (modo === "screen") argv = ["screen", schermo.name].concat(d)
            else argv = ["area", (r.x + schermo.x) + "," + (r.y + schermo.y), r.width + "x" + r.height].concat(d)
        } else argv = ["crop", file, r.x + "," + r.y, r.width + "x" + r.height, String(Math.round(width)), String(Math.round(height))]
        Core.cattura(argv)
        Core.catturaAperta = false
    }

    Image {
        id: foto
        anchors.fill: parent
        cache: false
        smooth: true
        fillMode: Image.Stretch
        asynchronous: false
    }
    // velo fuori dal rettangolo evidenziato
    Item {
        anchors.fill: parent
        readonly property rect r: cat.evid
        readonly property color velo: Core.alfa("black", 0.45)
        Rectangle { x: 0; y: 0; width: parent.width; height: parent.r.width > 0 ? parent.r.y : parent.height; color: parent.velo }
        Rectangle { visible: parent.r.width > 0; x: 0; y: parent.r.y; width: parent.r.x; height: parent.r.height; color: parent.velo }
        Rectangle { visible: parent.r.width > 0; x: parent.r.x + parent.r.width; y: parent.r.y; width: parent.width - x; height: parent.r.height; color: parent.velo }
        Rectangle { visible: parent.r.width > 0; x: 0; y: parent.r.y + parent.r.height; width: parent.width; height: parent.height - y; color: parent.velo }
        Rectangle {
            visible: parent.r.width > 0
            x: parent.r.x - 1; y: parent.r.y - 1; width: parent.r.width + 2; height: parent.r.height + 2
            color: "transparent"
            border.color: Core.c.accent
            border.width: 2
        }
        // misura del rettangolo (pixel logici)
        Rectangle {
            visible: cat.modo === "area" && parent.r.width > 0
            x: Math.min(cat.width - width - 4, parent.r.x)
            y: parent.r.y > 26 ? parent.r.y - 24 : Math.min(cat.height - 24, parent.r.y + parent.r.height + 4)
            width: misura.implicitWidth + 12; height: Core.alto(20)
            color: Core.alfa(Core.c.background, 0.9)
            Text {
                id: misura
                anchors.centerIn: parent
                text: Math.round(cat.sel.width) + " × " + Math.round(cat.sel.height)
                color: Core.c.accent
                font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
            }
        }
        // titolo della finestra puntata
        Rectangle {
            visible: cat.modo === "window" && cat.sotto !== null
            x: parent.r.x + 8; y: parent.r.y + 8
            width: Math.min(parent.r.width - 16, tit.implicitWidth + 16); height: Core.alto(24)
            color: Core.alfa(Core.c.background, 0.9)
            Text {
                id: tit
                anchors { fill: parent; leftMargin: 8; rightMargin: 8 }
                verticalAlignment: Text.AlignVCenter
                elide: Text.ElideRight
                text: cat.sotto ? cat.sotto.title : ""
                color: Core.c.text
                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            }
        }
    }

    MouseArea {
        id: area
        anchors.fill: parent
        hoverEnabled: true
        acceptedButtons: Qt.LeftButton | Qt.RightButton
        cursorShape: cat.modo === "area" ? (sposta ? Qt.SizeAllCursor : Qt.CrossCursor) : Qt.PointingHandCursor
        property point inizio
        property bool sposta: false
        property rect partenza
        onExited: { cat.puntato = false; cat.sotto = null }
        onPositionChanged: m => {
            cat.puntato = true
            if (cat.modo === "window") { cat.sotto = cat.finestraIn(m.x, m.y); return }
            if (cat.modo !== "area" || !pressed) return
            if (sposta) {
                cat.sel = Qt.rect(Math.max(0, Math.min(cat.width - partenza.width, partenza.x + m.x - inizio.x)),
                                  Math.max(0, Math.min(cat.height - partenza.height, partenza.y + m.y - inizio.y)),
                                  partenza.width, partenza.height)
            } else {
                const x = Math.max(0, Math.min(cat.width, m.x)), y = Math.max(0, Math.min(cat.height, m.y))
                cat.sel = Qt.rect(Math.min(inizio.x, x), Math.min(inizio.y, y), Math.abs(x - inizio.x), Math.abs(y - inizio.y))
            }
        }
        onPressed: m => {
            if (m.button === Qt.RightButton) { Core.catturaAperta = false; return }
            if (cat.modo !== "area") return
            const s = cat.sel
            sposta = s.width > 0 && m.x >= s.x && m.x <= s.x + s.width && m.y >= s.y && m.y <= s.y + s.height
            inizio = Qt.point(m.x, m.y)
            partenza = s
            if (!sposta) cat.sel = Qt.rect(m.x, m.y, 0, 0)
        }
        onReleased: m => {
            sposta = false
            // un clic senza trascinare non lascia un rettangolo di zero
            if (cat.modo === "area" && (cat.sel.width < 3 || cat.sel.height < 3)) cat.sel = Qt.rect(0, 0, 0, 0)
        }
        onClicked: m => {
            if (m.button !== Qt.LeftButton) return
            if (cat.modo === "window") { cat.sotto = cat.finestraIn(m.x, m.y); cat.cattura() }
            else if (cat.modo === "screen") cat.cattura()
        }
        onDoubleClicked: m => { if (cat.modo === "area" && cat.sel.width > 2) cat.cattura() }
    }

    // barra dei modi, in basso al centro (sopra la selezione se ci finisce sotto)
    Smussato {
        id: barra
        anchors.horizontalCenter: parent.horizontalCenter
        y: cat.modo === "area" && cat.sel.width > 0 && cat.sel.y + cat.sel.height > cat.height - height - 40 && cat.sel.y > height + 40 ? 24 : cat.height - height - 40
        readonly property bool reg: Core.catturaScopo === "rec"
        width: Math.max(righe.implicitWidth, righeReg.implicitWidth) + 24
        height: reg ? 92 : 52
        riempimento: Core.alfa(Core.c.background, 0.95)
        linea: reg ? Core.c.critical : Core.c.accent
        // registrazione: audio, formato, fotogrammi (la GIF è senza audio)
        Row {
            id: righeReg
            visible: barra.reg
            anchors { horizontalCenter: parent.horizontalCenter; top: parent.top; topMargin: 8 }
            spacing: 6
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: Core.tr("ui.reg_audio")
                color: Core.c.dim_text
                font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
            }
            Repeater {
                model: [["", "ui.reg_audio_no"], ["system", "ui.reg_audio_sistema"], ["mic", "ui.reg_audio_mic"]]
                Pulsante {
                    required property var modelData
                    implicitHeight: Core.alto(28)
                    dimensione: 11
                    enabled: Core.regFormato !== "gif"
                    opacity: enabled ? 1 : 0.4
                    accento: Core.regAudio === modelData[0] && enabled
                    testo: Core.tr(modelData[1])
                    onPremuto: Core.regAudio = modelData[0]
                }
            }
            Item { width: 10; height: 1 }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: Core.tr("ui.reg_formato")
                color: Core.c.dim_text
                font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
            }
            Repeater {
                model: ["mp4", "mkv", "gif"]
                Pulsante {
                    required property string modelData
                    implicitHeight: Core.alto(28)
                    dimensione: 11
                    accento: Core.regFormato === modelData
                    testo: modelData.toUpperCase()
                    onPremuto: Core.regFormato = modelData
                }
            }
            Item { width: 10; height: 1 }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: Core.tr("ui.reg_fps")
                color: Core.c.dim_text
                font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
            }
            Repeater {
                model: [0, 30, 60]
                Pulsante {
                    required property int modelData
                    implicitHeight: Core.alto(28)
                    dimensione: 11
                    accento: Core.regFps === modelData
                    testo: modelData > 0 ? String(modelData) : Core.tr("ui.reg_fps_auto")
                    onPremuto: Core.regFps = modelData
                }
            }
        }
        Row {
            id: righe
            anchors { horizontalCenter: parent.horizontalCenter; bottom: parent.bottom; bottomMargin: 10 }
            spacing: 6
            Repeater {
                model: [["area", "screenshot-area", "ui.cattura_area"], ["window", "screenshot-window", "ui.cattura_finestra"], ["screen", "screenshot-screen", "ui.cattura_schermo"]]
                Pulsante {
                    required property var modelData
                    implicitHeight: Core.alto(32)
                    dimensione: 12
                    accento: Core.catturaModo === modelData[0]
                    testo: Core.tr(modelData[2])
                    onPremuto: { Core.catturaModo = modelData[0]; cat.sotto = null }
                }
            }
            Item { width: 10; height: 1 }
            Text {
                anchors.verticalCenter: parent.verticalCenter
                text: Core.tr("ui.cattura_ritardo")
                color: Core.c.dim_text
                font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
            }
            Repeater {
                model: [0, 3, 5, 10]
                Pulsante {
                    required property int modelData
                    implicitHeight: Core.alto(32)
                    dimensione: 12
                    accento: Core.catturaRitardo === modelData
                    testo: modelData + " s"
                    onPremuto: Core.catturaRitardo = modelData
                }
            }
            Item { width: 10; height: 1 }
            // sempre presente (la barra non cambia misura): in Finestra cattura
            // quella puntata, in Schermo questo schermo
            Pulsante {
                implicitHeight: Core.alto(32)
                dimensione: 12
                contorno: true
                colore: barra.reg ? Core.c.critical : Core.c.accent
                testo: Core.tr(barra.reg ? "ui.reg_avvia" : "ui.cattura_cattura")
                onPremuto: cat.cattura()
            }
            Pulsante {
                implicitHeight: Core.alto(32)
                dimensione: 12
                testo: Core.tr("ui.cattura_annulla")
                onPremuto: Core.catturaAperta = false
            }
        }
    }

    Item {
        anchors.fill: parent
        focus: true
        Keys.onPressed: e => {
            if (e.key === Qt.Key_Escape) Core.catturaAperta = false
            else if (e.key === Qt.Key_Return || e.key === Qt.Key_Enter) cat.cattura()
            else if (e.key === Qt.Key_Tab || e.key === Qt.Key_Backtab) {
                const m = ["area", "window", "screen"]
                Core.catturaModo = m[(m.indexOf(Core.catturaModo) + (e.key === Qt.Key_Backtab ? 2 : 1)) % 3]
                cat.sotto = null
            } else return
            e.accepted = true
        }
    }
}
