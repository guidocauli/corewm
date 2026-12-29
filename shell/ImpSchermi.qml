// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Impostazioni → Schermi: i monitor collegati. In alto la mappa, dove si
// trascinano (si agganciano ai bordi degli altri); sotto la tabella con uso
// (esteso, duplica un altro, spento), risoluzione, scala, rotazione e monitor
// principale; in fondo dove vanno i monitor nuovi e l'affiancamento.
// Le scelte vanno in ~/.config/corewm/monitor.toml (le applica ION).
import QtQuick
import Quickshell
import Quickshell.Io

Flickable {
    BarraScorrimento { fuori: 8 }
    onContentYChanged: Core.segnaScorrimento()
    id: imp
    contentHeight: col.implicitHeight
    clip: true

    property var stato: null
    readonly property var elenco: (stato && stato.list) || []
    readonly property var attivi: elenco.filter(m => m.active && !m.mirror)
    property string scelto: ""
    // prova di una modifica rischiosa (risoluzione, scala, rotazione, uso):
    // { nome, prima: {…}, secondi }
    property var prova: null

    function monitor(n) { return elenco.find(m => m.name === n) || null }
    function ricarica() { procElenco.running = false; procElenco.running = true }
    function esegui(argv) {
        procCmd.command = [Core.ctl, "--json"].concat(argv)
        procCmd.running = false
        procCmd.running = true
    }
    // una modifica a un monitor; con conferma si torna indietro da soli
    function applica(nome, campi, conConferma) {
        const m = monitor(nome)
        if (conConferma && m)
            prova = { name: nome, secondi: 15,
                      prima: { active: m.active, mirror: m.mirror || "", mode: m.mode || "", scale: m.own_scale ? m.scale : "general", rotation: m.rotation } }
        esegui(["output-apply", JSON.stringify([Object.assign({ name: nome }, campi)])])
    }
    function ripristina() {
        if (!prova) return
        const p = prova
        prova = null
        const c = { name: p.name, active: p.prima.active, mirror: p.prima.mirror, rotation: p.prima.rotation }
        if (p.prima.mode) c.mode = p.prima.mode
        if (!p.prima.mirror) c.scale = p.prima.scale
        esegui(["output-apply", JSON.stringify([c])])
    }

    Process {
        id: procElenco
        command: [Core.ctl, "--json", "outputs"]
        running: true
        stdout: StdioCollector { onStreamFinished: { try { imp.stato = JSON.parse(text) } catch (e) {} } }
    }
    Process {
        id: procCmd
        stdout: StdioCollector { onStreamFinished: { try { if (text) imp.stato = JSON.parse(text) } catch (e) {} } }
        stderr: StdioCollector {
            onStreamFinished: if (text) {
                Core.errore = text.trim().replace(/^corewmctl:\s*/, "")
                imp.prova = null
                imp.ricarica()
            }
        }
    }
    // i monitor cambiano da soli (collegati, scollegati): si rilegge spesso
    Timer {
        interval: 2500; repeat: true
        running: imp.visible && !mappa.trascinando
        onTriggered: imp.ricarica()
    }
    Timer {
        interval: 1000; repeat: true
        running: imp.prova !== null
        onTriggered: {
            if (!imp.prova) return
            if (imp.prova.secondi <= 1) imp.ripristina()
            else imp.prova = Object.assign({}, imp.prova, { secondi: imp.prova.secondi - 1 })
        }
    }

    // --- formati ---
    function nomeModo(s) {
        if (!s) return "—"
        const m = /^(\d+)x(\d+)@(\d+)$/.exec(s)
        if (!m) return s
        const hz = Number(m[3]) / 1000
        return m[1] + "×" + m[2] + (hz > 0 ? " · " + (Math.round(hz * 100) / 100) : "")
    }
    function vociModi(m) {
        const visti = {}
        const l = []
        for (const s of m.modes || []) {
            if (visti[s]) continue
            visti[s] = true
            l.push({ id: s, text: nomeModo(s), dettaglio: "Hz" + (s === m.preferred ? " · " + Core.tr("ui.schermo_preferito") : "") })
        }
        const px = s => { const x = /^(\d+)x(\d+)@(\d+)$/.exec(s); return x ? [Number(x[1]) * Number(x[2]), Number(x[3])] : [0, 0] }
        l.sort((a, b) => { const p = px(a.id), q = px(b.id); return q[0] - p[0] || q[1] - p[1] })
        return l
    }
    readonly property var scale: [0.75, 1, 1.25, 1.5, 1.75, 2, 2.5, 3]
    function vociScala(m) {
        // "general": la scala di Impostazioni → Schermi → Scala e regole (o automatica)
        const l = [{ id: "general", text: Core.tr("ui.schermo_scala_generale") }]
            .concat(scale.map(s => ({ id: String(s), text: Math.round(s * 100) + "%" })))
        const att = String(Math.round(m.scale * 1000) / 1000)
        if (!m.mirror && !l.some(x => Number(x.id) === Number(att))) l.push({ id: att, text: Math.round(m.scale * 100) + "%" })
        return l
    }
    readonly property var rotazioni: ["normal", "90", "180", "270", "flipped", "flipped-90", "flipped-180", "flipped-270"]
        .map(r => ({ id: r, text: Core.tr("ui.rotazione_" + r.replace("-", "_")) }))
    function vociUso(m) {
        const l = [{ id: "esteso", text: Core.tr("ui.schermo_esteso"), icon: "video-display" }]
        for (const x of elenco)
            if (x.name !== m.name && !x.mirror && x.active)
                l.push({ id: "specchio:" + x.name, text: Core.tr("ui.schermo_duplica", x.name), icon: "video-display" })
        l.push({ id: "off", text: Core.tr("ui.schermo_spento") })
        return l
    }
    function uso(m) { return !m.active ? "off" : (m.mirror ? "specchio:" + m.mirror : "esteso") }

    // --- aggancio ai bordi: la posizione libera più vicina accanto a un altro monitor
    function aggancia(nome, x, y) {
        const m = monitor(nome)
        const w = m.logical[0], h = m.logical[1]
        const altri = attivi.filter(o => o.name !== nome)
        if (altri.length === 0) return [0, 0]
        const sovrapposto = (px, py) => altri.some(o => px < o.position[0] + o.logical[0] && px + w > o.position[0]
                                                    && py < o.position[1] + o.logical[1] && py + h > o.position[1])
        const cand = []
        for (const o of altri) {
            const ox = o.position[0], oy = o.position[1], ow = o.logical[0], oh = o.logical[1]
            // lungo il bordo: allineato a un lato se ci si è vicini, altrimenti dove lasciato
            const vicino = (v, l, d) => l.reduce((a, c) => Math.abs(c - v) < d && Math.abs(c - v) < Math.abs(a - v) ? c : a, v)
            const ys = [oy, oy + oh - h, vicino(Math.max(oy - h + 1, Math.min(y, oy + oh - 1)), [oy, oy + oh - h, oy + (oh - h) / 2], h * 0.15)]
            const xs = [ox, ox + ow - w, vicino(Math.max(ox - w + 1, Math.min(x, ox + ow - 1)), [ox, ox + ow - w, ox + (ow - w) / 2], w * 0.15)]
            for (const yy of ys) { cand.push([ox + ow, yy]); cand.push([ox - w, yy]) }
            for (const xx of xs) { cand.push([xx, oy + oh]); cand.push([xx, oy - h]) }
        }
        let meglio = null, d = Infinity
        for (const c of cand) {
            if (sovrapposto(c[0], c[1])) continue
            const dd = Math.hypot(c[0] - x, c[1] - y)
            if (dd < d) { d = dd; meglio = [Math.round(c[0]), Math.round(c[1])] }
        }
        return meglio || [m.position[0], m.position[1]]
    }
    // posiziona un monitor e riporta tutti ad avere l'angolo in alto a sinistra in 0,0
    function sposta(nome, pos) {
        const nuove = {}
        for (const o of attivi) nuove[o.name] = o.name === nome ? pos : o.position
        let mx = Infinity, my = Infinity
        for (const k in nuove) { mx = Math.min(mx, nuove[k][0]); my = Math.min(my, nuove[k][1]) }
        const l = []
        for (const k in nuove) {
            const p = [nuove[k][0] - mx, nuove[k][1] - my]
            const o = monitor(k)
            if (p[0] !== o.position[0] || p[1] !== o.position[1]) l.push({ name: k, position: p })
        }
        if (l.length) esegui(["output-apply", JSON.stringify(l)])
    }

    Column {
        id: col
        // larghezze delle colonne della tabella
        readonly property real cNome: 150
        readonly property real cPrinc: 120
        readonly property real cResto: (col.width - cNome - cPrinc - 5 * 8) / 4
        width: parent.width
        spacing: 14

        Scheda {
            nome: "monitor"
            Text {
                width: col.width; wrapMode: Text.Wrap
                text: Core.tr("ui.schermi_aiuto")
                color: Core.c.dim_text
                font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles")
            }
            Text {
                visible: !!imp.stato && imp.stato.nested
                width: col.width; wrapMode: Text.Wrap
                text: Core.tr("ui.schermi_annidato")
                color: Core.c.maintenance
                font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
            }

            // --- conferma di una modifica rischiosa ---
            Smussato {
                visible: imp.prova !== null
                width: col.width; height: Core.alto(52); smusso: 7
                riempimento: Core.alfa(Core.c.maintenance, 0.12)
                linea: Core.c.maintenance
                Text {
                    x: 14; anchors.verticalCenter: parent.verticalCenter
                    width: parent.width - bottoniProva.width - 40
                    wrapMode: Text.Wrap
                    text: imp.prova ? Core.tr("ui.schermi_conferma", imp.prova.name, imp.prova.secondi) : ""
                    color: Core.c.text
                    font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles")
                }
                Row {
                    id: bottoniProva
                    anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                    spacing: 8
                    Pulsante { implicitHeight: Core.alto(32); dimensione: 12; accento: true; testo: Core.tr("ui.schermi_mantieni"); onPremuto: imp.prova = null }
                    Pulsante { implicitHeight: Core.alto(32); dimensione: 12; testo: Core.tr("ui.ripristina"); onPremuto: imp.ripristina() }
                }
            }

            // --- mappa dei monitor ---
            Rectangle {
                id: mappa
                width: col.width; height: 240
                color: Core.alfa(Core.c.background, 0.6)
                border.width: 1; border.color: Core.c.inactive_line
                property bool trascinando: false
                // area occupata dai monitor accesi, in coordinate logiche
                readonly property var box: {
                    const l = imp.attivi
                    if (l.length === 0) return { x: 0, y: 0, w: 1920, h: 1080 }
                    let x0 = Infinity, y0 = Infinity, x1 = -Infinity, y1 = -Infinity
                    for (const m of l) {
                        x0 = Math.min(x0, m.position[0]); y0 = Math.min(y0, m.position[1])
                        x1 = Math.max(x1, m.position[0] + m.logical[0]); y1 = Math.max(y1, m.position[1] + m.logical[1])
                    }
                    return { x: x0, y: y0, w: x1 - x0, h: y1 - y0 }
                }
                // con un po' di margine per trascinare oltre i bordi
                readonly property real f: Math.min((width - 40) / (box.w * 1.6), (height - 40) / (box.h * 1.6))
                readonly property real ox: (width - box.w * f) / 2
                readonly property real oy: (height - box.h * f) / 2
                Text {
                    visible: imp.elenco.length === 0
                    anchors.centerIn: parent
                    text: Core.tr("ui.schermi_nessuno")
                    color: Core.c.dim_text
                    font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                }
                Repeater {
                    model: imp.elenco.filter(m => m.active)
                    Rectangle {
                        id: rm
                        required property var modelData
                        readonly property bool specchio: !!modelData.mirror
                        readonly property var base: specchio ? (imp.monitor(modelData.mirror) || modelData) : modelData
                        readonly property bool principale: imp.stato && imp.stato.primary === modelData.name
                        // gli specchi stanno sopra la sorgente, un po' spostati
                        x: mappa.ox + (base.position[0] - mappa.box.x) * mappa.f + (specchio ? 10 : 0)
                        y: mappa.oy + (base.position[1] - mappa.box.y) * mappa.f + (specchio ? 10 : 0)
                        width: Math.max(30, base.logical[0] * mappa.f)
                        height: Math.max(20, base.logical[1] * mappa.f)
                        z: area.drag.active ? 10 : (specchio ? 2 : 1)
                        color: imp.scelto === modelData.name ? Core.alfa(Core.c.accent, 0.3) : Core.alfa(specchio ? Core.c.maintenance : Core.c.surface, specchio ? 0.12 : 0.95)
                        border.width: principale || imp.scelto === modelData.name ? 2 : 1
                        border.color: principale ? Core.c.accent : (specchio ? Core.c.maintenance : Core.c.inactive_line)
                        Column {
                            anchors.centerIn: parent
                            spacing: 2
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: (rm.principale ? "★ " : "") + rm.modelData.name
                                color: Core.c.text
                                font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles"); font.weight: Font.Bold
                            }
                            Text {
                                anchors.horizontalCenter: parent.horizontalCenter
                                text: rm.specchio ? "= " + rm.modelData.mirror
                                      : rm.modelData.logical[0] + "×" + rm.modelData.logical[1] + (rm.modelData.workspace ? "  ·  " + rm.modelData.workspace : "")
                                color: rm.specchio ? Core.c.maintenance : Core.c.dim_text
                                font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
                            }
                        }
                        MouseArea {
                            id: area
                            anchors.fill: parent
                            cursorShape: rm.specchio ? Qt.PointingHandCursor : Qt.OpenHandCursor
                            drag.target: rm.specchio ? null : rm
                            preventStealing: true
                            onPressed: imp.scelto = rm.modelData.name
                            onPositionChanged: if (drag.active) mappa.trascinando = true
                            onReleased: {
                                if (!mappa.trascinando) return
                                mappa.trascinando = false
                                // dalla mappa alle coordinate logiche, poi aggancio
                                const lx = Math.round((rm.x - mappa.ox) / mappa.f + mappa.box.x)
                                const ly = Math.round((rm.y - mappa.oy) / mappa.f + mappa.box.y)
                                imp.sposta(rm.modelData.name, imp.aggancia(rm.modelData.name, lx, ly))
                            }
                        }
                    }
                }
            }

            Row {
                spacing: 8
                Pulsante { implicitHeight: Core.alto(30); dimensione: 11; testo: Core.tr("ui.schermi_affianca_o"); onPremuto: imp.esegui(["output-arrange"]) }
                Pulsante { implicitHeight: Core.alto(30); dimensione: 11; testo: Core.tr("ui.schermi_affianca_v"); onPremuto: imp.esegui(["output-arrange", "vertical"]) }
                Pulsante { implicitHeight: Core.alto(30); dimensione: 11; testo: Core.tr("ui.schermi_rileggi"); onPremuto: imp.ricarica() }
            }

            // --- tabella dei monitor ---
            Row {
                spacing: 8
                Repeater {
                    model: [[col.cNome, "ui.schermo_nome"], [col.cResto, "ui.schermo_uso"], [col.cResto, "ui.schermo_risoluzione"],
                            [col.cResto, "ui.schermo_scala"], [col.cResto, "ui.schermo_rotazione"], [col.cPrinc, "ui.schermo_principale"]]
                    Text {
                        required property var modelData
                        width: modelData[0]
                        elide: Text.ElideRight
                        text: Core.tr(modelData[1]).toUpperCase()
                        color: Core.c.dim_text
                        font.family: Core.car(10, "titles"); font.pixelSize: Core.px(10, "titles"); font.hintingPreference: Core.nitido(10, "titles"); font.letterSpacing: Core.passo(10, "titles", "", 2)
                    }
                }
            }
            Rectangle { width: col.width; height: 1; color: Core.alfa(Core.c.accent, 0.4) }
            Column {
                width: col.width
                Repeater {
                    model: imp.elenco
                    Rectangle {
                        id: riga
                        required property var modelData
                        required property int index
                        readonly property bool principale: imp.stato && imp.stato.primary === modelData.name
                        width: col.width
                        height: celle.height + 10
                        color: imp.scelto === modelData.name ? Core.alfa(Core.c.accent, 0.08)
                             : (index % 2 ? Core.alfa(Core.c.text, 0.03) : "transparent")
                        MouseArea { anchors.fill: parent; onClicked: imp.scelto = riga.modelData.name }
                        Row {
                            id: celle
                            y: 5
                            spacing: 8
                            Column {
                                width: col.cNome
                                topPadding: 3
                                Text {
                                    width: parent.width; elide: Text.ElideRight
                                    text: (riga.principale ? "★ " : "") + riga.modelData.name
                                    color: riga.modelData.active ? Core.c.accent : Core.c.dim_text
                                    font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles"); font.weight: Font.Bold
                                }
                                Text {
                                    width: parent.width; elide: Text.ElideRight
                                    text: riga.modelData.description || ""
                                    color: Core.c.dim_text
                                    font.family: Core.car(9, "text"); font.pixelSize: Core.px(9, "text"); font.hintingPreference: Core.nitido(9, "text"); font.letterSpacing: Core.passo(9, "text")
                                }
                            }
                            Tendina {
                                width: col.cResto
                                larghezzaElenco: 230
                                latoIcona: 0
                                voci: imp.vociUso(riga.modelData)
                                valore: imp.uso(riga.modelData)
                                onScelto: v => {
                                    if (v === imp.uso(riga.modelData)) return
                                    if (v === "off") imp.applica(riga.modelData.name, { active: false }, true)
                                    else if (v === "esteso") imp.applica(riga.modelData.name, { active: true, mirror: "" }, true)
                                    else imp.applica(riga.modelData.name, { active: true, mirror: v.slice(9) }, true)
                                }
                            }
                            Tendina {
                                width: col.cResto
                                larghezzaElenco: 230
                                latoIcona: 0
                                voci: imp.vociModi(riga.modelData)
                                valore: riga.modelData.mode || ""
                                onScelto: v => { if (v !== riga.modelData.mode) imp.applica(riga.modelData.name, { mode: v }, true) }
                            }
                            Tendina {
                                width: col.cResto
                                larghezzaElenco: 230
                                latoIcona: 0
                                opacity: riga.modelData.mirror ? 0.5 : 1
                                voci: imp.vociScala(riga.modelData)
                                valore: riga.modelData.own_scale ? String(Math.round(riga.modelData.scale * 1000) / 1000) : "general"
                                vuoto: Math.round(riga.modelData.scale * 100) + "%"
                                onScelto: v => { if (!riga.modelData.mirror) imp.applica(riga.modelData.name, { scale: v === "general" ? "general" : Number(v) }, true) }
                            }
                            Tendina {
                                width: col.cResto
                                larghezzaElenco: 230
                                latoIcona: 0
                                voci: imp.rotazioni
                                valore: riga.modelData.rotation
                                onScelto: v => { if (v !== riga.modelData.rotation) imp.applica(riga.modelData.name, { rotation: v }, true) }
                            }
                            Pulsante {
                                implicitWidth: col.cPrinc; implicitHeight: Core.alto(32); y: 1
                                dimensione: 11
                                enabled: riga.modelData.active && !riga.modelData.mirror
                                opacity: enabled ? 1 : 0.4
                                accento: riga.principale
                                testo: riga.principale ? "★ " + Core.tr("ui.schermo_principale") : Core.tr("ui.schermo_rendi_principale")
                                onPremuto: imp.esegui(["output-primary", riga.modelData.name])
                            }
                        }
                    }
                }
            }

        }
        Scheda {
            nome: "wallpapers"
            // --- sfondi: uno per tutti i monitor e, se serve, uno per ciascuno ---
            Text {
                width: col.width; wrapMode: Text.Wrap
                text: Core.tr("ui.sfondi_aiuto")
                color: Core.c.dim_text
                font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles")
            }
            // sfumature, cartelle a rotazione e anteprime: Inti
            Pulsante {
                implicitHeight: Core.alto(28); dimensione: 11
                testo: Core.tr("ui.sfondi_inti")
                onPremuto: Core.apriInti("wallpapers")
            }
            Repeater {
                model: ["all"].concat(imp.elenco.map(m => m.name))
                Item {
                    id: rs
                    required property string modelData
                    readonly property bool tutti: modelData === "all"
                    readonly property string proprio: (Core.config.wallpapers || {})[modelData] || ""
                    // quello che si vede davvero: il proprio o quello per tutti
                    // ("default" = lo sfondo di serie)
                    readonly property string voceScritta: proprio || (Core.config.wallpapers || {})["all"] || ""
                    readonly property string voce: voceScritta === "default" ? "" : voceScritta
                    readonly property bool tinta: voce.indexOf("#") === 0
                    readonly property bool tema: voce === "theme"
                    readonly property bool sfumata: voce.indexOf("gradient:") === 0
                    readonly property bool cartella: !tinta && !tema && !sfumata && voce.split("|")[0].slice(-1) === "/"
                    // senza voce: lo sfondo di serie (la griglia di Core:WM)
                    readonly property string percorso: tinta || tema || sfumata || cartella ? ""
                        : (voce || Core.sfondoDiSerie).split("|")[0].replace(/^file:\/\//, "")
                    readonly property var modi: ["fill", "fit", "stretch", "center", "tile"]
                    readonly property string modo: voce.split("|").slice(1).find(x => modi.indexOf(x) >= 0) || "fill"
                    // cambia solo il modo, tenendo le altre opzioni (every=, shuffle)
                    function conModo(v, m) {
                        const p = v.split("|")
                        return [p[0], m].concat(p.slice(1).filter(x => modi.indexOf(x) < 0)).join("|")
                    }
                    function salva(v) { Core.salvaConfig("wallpapers." + modelData, v) }
                    width: col.width; height: 64
                    Row {
                        spacing: 10
                        anchors.verticalCenter: parent.verticalCenter
                        // anteprima
                        Smussato {
                            width: 96; height: Core.alto(54); smusso: 6
                            riempimento: rs.tinta ? rs.voce : Core.c.background
                            linea: rs.proprio || rs.tutti ? Core.c.accent : Core.c.inactive_line
                            Image {
                                anchors { fill: parent; margins: 3 }
                                visible: rs.percorso !== ""
                                source: rs.percorso ? "file://" + rs.percorso.replace(/^~\//, (Quickshell.env("HOME") || "") + "/") : ""
                                sourceSize: rs.voce ? Qt.size(192, 108) : undefined
                                fillMode: rs.voce ? Image.PreserveAspectCrop : Image.Tile
                                asynchronous: true
                                clip: true
                            }
                        }
                        Column {
                            width: Math.max(80, col.width - 96 - 100 - 108 - 96 - 2 * 70 - 6 * 10)
                            anchors.verticalCenter: parent.verticalCenter
                            Text {
                                width: parent.width; elide: Text.ElideRight
                                text: rs.tutti ? Core.tr("ui.sfondi_tutti") : rs.modelData
                                color: Core.c.accent
                                font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles"); font.weight: Font.Bold
                            }
                            Text {
                                width: parent.width; elide: Text.ElideRight
                                text: (!rs.proprio && !rs.tutti ? Core.tr("ui.sfondi_come_tutti") + " · " : "")
                                    + (!rs.voce ? Core.tr("ui.sfondi_serie") : rs.tema ? Core.tr("ui.sfondi_tema")
                                       : rs.tinta ? rs.voce : rs.sfumata ? Core.tr("ui.sfondi_sfumatura")
                                       : rs.cartella ? Core.tr("ui.sfondi_cartella", rs.voce.split("|")[0])
                                       : rs.percorso.replace(/^.*\//, ""))
                                color: Core.c.dim_text
                                font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
                            }
                        }
                        Pulsante {
                            implicitWidth: 100; implicitHeight: Core.alto(32)
                            anchors.verticalCenter: parent.verticalCenter
                            dimensione: 11
                            testo: Core.tr("ui.sfondi_immagine")
                            onPremuto: sceltaFile.apri(rs.voce && rs.percorso ? rs.percorso.replace(/\/[^\/]*$/, "") : "~",
                                Core.tr("ui.sfondi_scegli"),
                                p => rs.salva(p + "|" + rs.modo),
                                n => /\.(png|jpe?g|webp|bmp|gif|svg|tiff?|avif|jxl)$/i.test(n))
                        }
                        Tendina {
                            width: 108
                            anchors.verticalCenter: parent.verticalCenter
                            latoIcona: 0
                            enabled: rs.proprio !== "" && (rs.percorso !== "" || rs.cartella)
                            opacity: enabled ? 1 : 0.4
                            voci: rs.modi.map(x => ({ id: x, text: Core.tr("ui.sfondi_modo_" + x) }))
                            valore: rs.modo
                            onScelto: v => { if (v !== rs.modo) rs.salva(rs.conModo(rs.proprio, v)) }
                        }
                        CampoTesto {
                            id: colore
                            width: 96
                            anchors.verticalCenter: parent.verticalCenter
                            testo: rs.tinta && rs.proprio ? rs.proprio : ""
                            input.maximumLength: 7
                            onInvio: {
                                const t = testo.trim()
                                if (/^#?[0-9A-Fa-f]{6}$/.test(t)) rs.salva(t.indexOf("#") === 0 ? t : "#" + t)
                                else errore = true
                            }
                            Text {
                                parent: colore.input
                                anchors.verticalCenter: parent.verticalCenter
                                visible: colore.testo === "" && !colore.input.activeFocus
                                text: "#rrggbb ⏎"
                                color: Core.c.dim_text
                                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                            }
                        }
                        Pulsante {
                            implicitWidth: 70; implicitHeight: Core.alto(32)
                            anchors.verticalCenter: parent.verticalCenter
                            dimensione: 11
                            enabled: rs.proprio !== ""
                            opacity: enabled ? 1 : 0.4
                            testo: Core.tr("ui.sfondi_togli")
                            onPremuto: rs.salva("")
                        }
                        Pulsante {
                            implicitWidth: 70; implicitHeight: Core.alto(32)
                            anchors.verticalCenter: parent.verticalCenter
                            dimensione: 11
                            enabled: rs.proprio !== "theme"
                            opacity: enabled ? 1 : 0.4
                            testo: Core.tr("ui.sfondi_nessuno")
                            onPremuto: rs.salva("theme")
                        }
                    }
                }
            }

        }
        Scheda {
            nome: "general"
            Cursore {
                width: col.width
                chiave: "scale"; etichetta: "ui.opt_scala"; aiuto: "ui.opt_scala_aiuto"; predefinito: "auto"
                minimo: 0.75; massimo: 3; passo: 0.05; fattore: 100; unita: "%"
                speciali: [{ id: "auto", text: "ui.scala_auto" }]
            }
            // --- scelte generali ---
            Titoletto { width: col.width; testo: "ui.schermi_regole" }
            Row {
                spacing: 16
                Column {
                    spacing: 6
                    width: (col.width - 16) / 2
                    Text {
                        text: Core.tr("ui.schermi_principale_scelta").toUpperCase()
                        color: Core.c.dim_text
                        font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2)
                    }
                    Tendina {
                        width: parent.width
                        latoIcona: 16
                        voci: [{ id: "", text: Core.tr("ui.schermi_automatico") }]
                            .concat(imp.elenco.map(m => ({ id: m.name, text: m.name, dettaglio: m.active ? "" : Core.tr("ui.schermo_spento"), icon: "video-display" })))
                        valore: imp.stato && imp.stato.primary_chosen ? imp.stato.primary_chosen : ""
                        onScelto: v => imp.esegui(["output-primary"].concat(v ? [v] : []))
                    }
                    Text {
                        width: parent.width; wrapMode: Text.Wrap
                        text: Core.tr("ui.schermi_principale_aiuto")
                        color: Core.c.dim_text
                        font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles")
                    }
                }
                Column {
                    spacing: 6
                    width: (col.width - 16) / 2
                    Text {
                        text: Core.tr("ui.schermi_nuovi").toUpperCase()
                        color: Core.c.dim_text
                        font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2)
                    }
                    Tendina {
                        width: parent.width
                        latoIcona: 0
                        voci: ["right", "left", "above", "below", "duplicate"].map(x => ({ id: x, text: Core.tr("ui.schermi_nuovi_" + x) }))
                        valore: imp.stato ? imp.stato.new_outputs : "right"
                        onScelto: v => imp.esegui(["output-new", v])
                    }
                    Text {
                        width: parent.width; wrapMode: Text.Wrap
                        text: Core.tr("ui.schermi_nuovi_aiuto")
                        color: Core.c.dim_text
                        font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles")
                    }
                }
            }
            Text {
                width: col.width; wrapMode: Text.Wrap
                text: Core.tr("ui.schermi_ripiego")
                color: Core.c.dim_text
                font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles")
            }
        }
        Item { width: 1; height: 10 }
    }
}
