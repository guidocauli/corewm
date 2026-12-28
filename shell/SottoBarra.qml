// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Sottobarra dei task ([bar] subbar = "on"): passando sopra un gruppo della
// barra, le sue finestre in fila accanto alla barra, dalla più recente per
// uso. L'ordine è quello del momento dell'apertura: finché è aperta i
// tasselli non si spostano sotto il puntatore. Resta aperta con il puntatore
// sul gruppo, sulla sottobarra o sul menu di una sua finestra, e per
// 150 ms dopo: la finestra arriva fino al tassello padre (la striscia in
// mezzo è trasparente ma tiene il puntatore), così non ci sono buchi.
// Ogni scheda ha icona, titolo, miniatura (se [bar] previews non è "off"),
// spazio di lavoro, stato e risorse del processo: si leggono all'apertura,
// niente riquadri al passaggio.
// Clic: la finestra in primo piano; centrale: la chiude; destro: il menu,
// al puntatore, con la chiusura in fondo.
import QtQuick
import Quickshell
import Quickshell.Io

PopupWindow {
    id: sb
    required property Item attivita       // Attivita: menu, suggerimenti, attivazione
    property Item padre: null             // il tassello del gruppo
    property string chiave: ""            // la voce della barra
    property var ordine: []               // le finestre, nell'ordine dell'apertura
    property bool sulPadre: false
    property bool occupata: false         // il menu di una sua finestra
    // chiusa con un clic: non si riapre finché il puntatore non lascia il gruppo
    property string sospesa: ""
    readonly property bool dentro: sulPadre || zona.hovered || occupata

    signal menuChiesto(Item ancora, var finestra)
    signal scelta(var finestra)

    readonly property int passo: 6
    readonly property bool conMiniature: Core.anteprimeTask
    readonly property int testata: 44     // icona, titolo e seconda riga
    readonly property int altoMini: 116
    readonly property int altezza: testata + (conMiniature ? altoMini + 4 : 0) + 20
    readonly property int margine: 8
    // dal tassello padre al bordo della barra, più lo stacco
    property real striscia: 17
    property real larghezzaBarra: 1280
    property real xPadre: 0               // nella barra
    property real xBarra: 0               // Attivita nella barra
    readonly property int bordoDestro: 48    // le linguette stanno sopra
    readonly property real spazioMax: Math.max(200, larghezzaBarra - 8 - bordoDestro)
    readonly property int nn: ordine.length
    readonly property real largo: nn === 0 ? 0 : Math.max(conMiniature ? 176 : 150, Math.min(240, Math.floor((spazioMax - 2 * margine - (nn - 1) * passo) / nn)))
    readonly property real contenuto: nn * (largo + passo) - passo
    readonly property real larghezzaTutta: Math.min(spazioMax, contenuto + 2 * margine)
    // comincia dal tassello padre; se non ci sta scorre a sinistra
    readonly property real xs: Math.max(8, Math.min(larghezzaBarra - bordoDestro - larghezzaTutta, xPadre))

    visible: false
    color: "transparent"
    implicitWidth: Math.max(1, larghezzaTutta)
    implicitHeight: altezza + 2 * margine + striscia
    anchor.item: base
    anchor.edges: Core.barraInAlto ? Edges.Bottom : Edges.Top
    anchor.gravity: Core.barraInAlto ? Edges.Bottom : Edges.Top
    // cambiano gruppo o numero di finestre: si riposiziona
    onXsChanged: if (visible) Qt.callLater(riposiziona)
    onLarghezzaTuttaChanged: if (visible) Qt.callLater(riposiziona)
    function riposiziona() { if (visible) anchor.updateAnchor() }

    // riferimenti nella barra: la base della sottobarra e il punto del clic,
    // per il menu (così è un popup della barra, non di un altro popup)
    Item {
        id: base
        parent: sb.attivita
        x: sb.xs - sb.xBarra
        width: sb.larghezzaTutta
        height: 30
    }
    Item { id: punto; parent: sb.attivita; width: 1; height: 1 }
    function menuDi(t, x, y) {
        punto.x = base.x + x
        punto.y = (Core.barraInAlto ? base.y + base.height : base.y - implicitHeight) + y
        menuChiesto(punto, t)
    }

    // --- miniature e risorse, lette all'apertura --------------------------------------
    property var mini: ({})        // id di ION → { file, monitor, versione }
    property var risorse: ({})     // pid → { cpu, rss… }
    property var coda: []          // miniature da chiedere
    property var _pidLetti: []
    // tutte: anche quelle già lette (all'apertura); altrimenti solo le mancanti
    function leggi(tutte) {
        if (!visible) return
        const l = ordine.map(t => Core.infoTask(t)).filter(x => x)
        if (conMiniature) {
            const ids = l.map(x => x.id).filter(id => coda.indexOf(id) < 0 && procMini.ids.indexOf(id) < 0 && (tutte || !mini[id]))
            if (ids.length) coda = coda.concat(ids)
            _prossime()
        }
        // un processo con più finestre (browser, server dei terminali): le
        // risorse non sono di una finestra sola, non si mostrano
        const pid = l.map(x => x.pid || 0).filter((p, i, a) => p > 1 && a.indexOf(p) === a.lastIndexOf(p))
        if (procRisorse.running || !tutte && pid.every(p => _pidLetti.indexOf(p) >= 0)) return
        _pidLetti = pid
        if (!pid.length) { risorse = ({}); return }
        procRisorse.command = [Core.ctl, "--json", "proc"].concat(pid.map(String))
        procRisorse.running = true
    }
    function _prossime() {
        if (procMini.running || !coda.length) return
        procMini.ids = coda.slice(0, 8)
        coda = coda.slice(8)
        procMini.command = [Core.ctl, "--json", "thumbnail", "--size", "480x" + (altoMini * 2)].concat(procMini.ids.map(String))
        procMini.running = true
    }
    Process {
        id: procMini
        property var ids: []
        property int finiti: 0
        // uscita e flusso finiscono in qualunque ordine
        stdout: StdioCollector { id: uscitaMini; onStreamFinished: procMini.finito() }
        onExited: finito()
        function finito() {
            if (++finiti < 2) return
            finiti = 0
            let l = []
            try { l = JSON.parse(uscitaMini.text) || [] } catch (e) {}
            const chieste = ids
            ids = []
            if (!sb.visible) return
            const m = Object.assign({}, sb.mini)
            for (const id of chieste) {
                const x = l.find(y => y.id === id)
                m[id] = { file: x ? x.file : "", monitor: x ? x.monitor || "" : "", versione: Date.now() }
            }
            sb.mini = m
            Qt.callLater(sb._prossime)
        }
    }
    Process {
        id: procRisorse
        property int finiti: 0
        // uscita e flusso finiscono in qualunque ordine
        stdout: StdioCollector { id: uscitaRisorse; onStreamFinished: procRisorse.finito() }
        onExited: finito()
        function finito() {
            if (++finiti < 2) return
            finiti = 0
            let l = []
            try { l = [].concat(JSON.parse(uscitaRisorse.text) || []) } catch (e) {}
            if (!sb.visible) return
            const m = {}
            for (const p of l) m[p.pid] = p
            sb.risorse = m
            // il gruppo è cambiato durante la lettura
            Qt.callLater(sb.leggi, false)
        }
    }
    // ION dice id e pid delle finestre nuove poco dopo la loro comparsa
    Connections {
        target: Core
        enabled: sb.visible
        function onTaskIonChanged() { Qt.callLater(sb.leggi, false) }
    }

    function _prepara(tassello, finestre, chi) {
        const w = attivita.QsWindow.window
        larghezzaBarra = w ? w.width : 1280
        const p = tassello.mapToItem(null, 0, 0), a = attivita.mapToItem(null, 0, 0)
        xBarra = a.x
        xPadre = p.x
        base.y = p.y - a.y
        base.height = tassello.height
        striscia = Math.max(0, Core.barraInAlto ? (w ? w.height : 52) - p.y - tassello.height : p.y) + 4
        padre = tassello
        chiave = chi
        ordine = Core.perUso(finestre)
        fila.contentX = 0
    }
    // il puntatore entra in un gruppo; ferma: 0 se una è già aperta
    function entra(tassello, finestre, chi) {
        sulPadre = true
        chiusura.stop()
        if (sospesa === chi || visible && chiave === chi) return
        sospesa = ""
        apertura.t = { tassello: tassello, finestre: finestre, chi: chi }
        if (visible || Core.ritardoSottobarra === 0) apertura.triggered()
        else apertura.restart()
    }
    function esce() {
        sulPadre = false
        sospesa = ""
        apertura.stop()
        if (visible) chiusura.restart()
    }
    // rotella sul gruppo a sottobarra chiusa: resta chiusa finché non si esce
    function sospendi(chi) { if (!visible) { apertura.stop(); sospesa = chi } }
    function chiudi() { apertura.stop(); chiusura.stop(); visible = false }
    function apri(tassello, finestre, chi) {
        apertura.stop()
        sospesa = ""
        _prepara(tassello, finestre, chi)
        if (ordine.length === 0) return
        Core.leggiTerminali()
        visible = true
        riposiziona()
        leggi(true)
    }
    // ION chiude i popup alla pressione fuori: il clic che segue sul gruppo
    // non deve riaprire
    property real chiusaAlle: 0
    property string chiusaDi: ""
    function alterna(tassello, finestre, chi) {
        const eraAperta = visible && chiave === chi || Date.now() - chiusaAlle < 400 && chiusaDi === chi
        if (eraAperta) { chiudi(); sospesa = chi }
        else apri(tassello, finestre, chi)
    }
    onVisibleChanged: if (!visible) { chiusaAlle = Date.now(); chiusaDi = chiave; coda = []; mini = ({}); risorse = ({}); _pidLetti = [] }
    onDentroChanged: if (dentro) chiusura.stop(); else if (visible) chiusura.restart()
    Timer {
        id: apertura
        property var t: null
        interval: Math.max(1, Core.ritardoSottobarra)
        onTriggered: { stop(); if (t && sb.sulPadre) sb.apri(t.tassello, t.finestre, t.chi) }
    }
    Timer { id: chiusura; interval: 150; onTriggered: if (!sb.dentro) sb.chiudi() }

    // le finestre del gruppo cambiano: via le chiuse, in fondo le nuove
    function aggiorna(finestre) {
        const r = ordine.filter(t => finestre.indexOf(t) >= 0)
        const n = r.concat(finestre.filter(t => r.indexOf(t) < 0))
        if (n.length === ordine.length && n.every((t, i) => t === ordine[i])) return
        ordine = n
        if (n.length === 0) chiudi(); else Qt.callLater(leggi, false)
    }

    HoverHandler { id: zona }
    Smussato {
        x: 0
        y: Core.barraInAlto ? sb.striscia : 0
        width: sb.width; height: sb.altezza + 2 * sb.margine
        smusso: 9
        riempimento: Core.alfa(Core.c.background, 0.97)
        linea: Core.c.accent
        Flickable {
            id: fila
            anchors { fill: parent; margins: sb.margine }
            contentWidth: sb.contenuto
            clip: true
            interactive: false
            WheelHandler {
                acceptedDevices: PointerDevice.AllDevices
                onWheel: ev => {
                    const max = Math.max(0, fila.contentWidth - fila.width)
                    const d = ev.angleDelta.y || -ev.angleDelta.x
                    fila.contentX = Math.max(0, Math.min(max, fila.contentX - d / 2))
                }
            }
            Repeater {
                id: tasselli
                model: sb.ordine
                Item {
                    id: tt
                    required property var modelData
                    required property int index
                    readonly property var info: (Core.taskIon, Core.infoTask(modelData))
                    readonly property var vista: (Core.terminali, Core.vistaTask(modelData, info))
                    readonly property bool attiva: modelData.activated
                    readonly property bool urgente: !!(info && info.urgent)
                    readonly property bool sopra: area.containsMouse
                    readonly property var m: info ? sb.mini[info.id] || null : null
                    readonly property var ris: info ? sb.risorse[info.pid] || null : null
                    readonly property bool bloccata: !!(info && info.hung)
                    x: index * (sb.largo + sb.passo)
                    width: sb.largo; height: sb.altezza
                    Rectangle {
                        anchors.fill: parent
                        color: tt.attiva ? Core.alfa(Core.c.accent, 0.18) : tt.sopra ? Core.alfa(Core.c.panel, 0.95) : Core.alfa(Core.c.surface, 0.8)
                        border.width: tt.urgente ? 2 : 1
                        border.color: tt.urgente ? Core.c.critical : tt.vista.avviso ? Core.c.maintenance
                            : tt.attiva ? Core.c.accent : tt.sopra ? Core.alfa(Core.c.accent, 0.7) : Core.c.inactive_line
                    }
                    // ambiente dell'host
                    Rectangle { visible: !!tt.vista.h; width: 3; height: parent.height; color: Core.coloreHost(tt.vista.h) }
                    component Riga: Text {
                        property int n: 12
                        textFormat: Text.PlainText
                        maximumLineCount: 1
                        elide: Text.ElideRight
                        font.family: Core.car(n, "bar", "text"); font.pixelSize: Core.px(n, "bar", "text"); font.hintingPreference: Core.nitido(n, "bar", "text"); font.letterSpacing: Core.passo(n, "bar", "text")
                    }
                    Icona {
                        id: icona
                        x: 10; y: 10
                        lato: 24
                        source: Core.iconaPerId(tt.modelData.appId)
                        opacity: tt.modelData.minimized || tt.bloccata ? 0.6 : 1
                    }
                    Riga {
                        n: 16
                        visible: !icona.visible
                        x: 10; y: 10; width: 24; height: 24
                        horizontalAlignment: Text.AlignHCenter; verticalAlignment: Text.AlignVCenter
                        text: String(tt.modelData.appId || tt.modelData.title || "?").charAt(0).toUpperCase()
                        color: tt.attiva ? Core.c.accent : Core.c.dim_text
                        font.bold: true
                    }
                    Item {
                        id: prima
                        x: 42; y: 4
                        width: parent.width - 50; height: 20
                        Riga {
                            id: ut
                            visible: text !== ""
                            anchors.verticalCenter: parent.verticalCenter
                            width: Math.min(implicitWidth, parent.width * 0.45)
                            text: tt.vista.host && tt.vista.utente ? tt.vista.utente + "@" : ""
                            color: tt.vista.root ? Core.c.critical : Core.c.dim_text
                        }
                        Riga {
                            anchors.verticalCenter: parent.verticalCenter
                            x: ut.visible ? ut.width : 0
                            width: parent.width - x
                            text: tt.vista.host || tt.vista.testo
                            color: tt.attiva ? Core.c.accent : Core.c.text
                            font.bold: true
                        }
                    }
                    Riga {
                        n: 11
                        x: 42; y: 24
                        width: parent.width - 50
                        text: tt.vista.host ? tt.vista.testo : tt.vista.sotto
                        color: Core.c.dim_text
                    }
                    // miniatura disegnata da ION, anche per altri spazi o ridotte
                    Item {
                        visible: sb.conMiniature
                        x: 8; y: sb.testata
                        width: parent.width - 16; height: sb.altoMini
                        Image {
                            id: immagine
                            anchors.fill: parent
                            fillMode: Image.PreserveAspectFit
                            asynchronous: true
                            cache: false
                            smooth: true; mipmap: true
                            source: tt.m && tt.m.file ? "file://" + tt.m.file + "?" + tt.m.versione : ""
                            opacity: tt.modelData.minimized ? 0.55 : 1
                        }
                        Riga {
                            n: 11
                            visible: !!tt.m && (!tt.m.file || immagine.status === Image.Error)
                            anchors.centerIn: parent
                            text: Core.tr("ui.ant_nessuna")
                            color: Core.c.dim_text
                        }
                    }
                    // pallino come negli elenchi (pieno aperta, vuoto ridotta),
                    // spazio, monitor, stato, risorse
                    Rectangle {
                        x: 10; y: parent.height - 14; width: 8; height: 8; radius: 4
                        color: tt.modelData.minimized ? "transparent" : tt.attiva ? Core.c.accent : Core.c.dim_text
                        border.width: 1.5; border.color: tt.modelData.minimized || !tt.attiva ? Core.c.dim_text : Core.c.accent
                    }
                    Riga {
                        n: 10
                        x: 24; y: parent.height - 18; height: 16
                        width: parent.width - 32
                        verticalAlignment: Text.AlignVCenter
                        text: [tt.bloccata ? Core.tr("ui.task_non_risponde") : "",
                               tt.info && tt.info.workspace > 0 ? Core.tr("ui.spazio", tt.info.workspace % 100) : "",
                               Quickshell.screens.length > 1 && tt.m ? tt.m.monitor : "",
                               tt.ris ? Core.testoProc(tt.ris) : "",
                               tt.modelData.minimized ? Core.tr("ui.sugg_ridotta") : ""].filter(x => x).join(" · ")
                        color: tt.bloccata ? Core.c.critical : Core.c.dim_text
                    }
                    MouseArea {
                        id: area
                        anchors.fill: parent
                        hoverEnabled: true
                        acceptedButtons: Qt.LeftButton | Qt.MiddleButton | Qt.RightButton
                        cursorShape: Qt.PointingHandCursor
                        onClicked: m => {
                            if (m.button === Qt.MiddleButton) { tt.modelData.close(); return }
                            if (m.button === Qt.RightButton) { const p = area.mapToItem(null, m.x, m.y); sb.menuDi(tt.modelData, p.x, p.y); return }
                            const t = tt.modelData
                            sb.chiudi()
                            sb.scelta(t)
                        }
                    }
                }
            }
        }
        // altre finestre oltre il bordo
        Rectangle { visible: fila.contentX > 1; x: 2; y: 10; width: 3; height: parent.height - 20; color: Core.c.accent }
        Rectangle { visible: fila.contentX < fila.contentWidth - fila.width - 1; x: parent.width - 5; y: 10; width: 3; height: parent.height - 20; color: Core.c.accent }
    }
}
