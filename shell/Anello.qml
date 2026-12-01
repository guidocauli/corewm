// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Anello lanciatore: sei spicchi trapezoidali con fessura costante, righe
// secondarie a destra, ricerca unica in basso.
import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Wayland

PanelWindow {
    id: anello
    visible: Core.anelloAperto
    anchors { top: true; bottom: true; left: true; right: true }
    exclusionMode: ExclusionMode.Ignore
    color: Core.alfa(Core.c.fondo, 0.72)
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: WlrKeyboardFocus.Exclusive
    WlrLayershell.namespace: "corewm-anello"

    // Spicchi: indice = lato dell'esagono a partire dall'alto, in senso orario.
    readonly property var spicchi: [
        { id: "app",          chiave: "ui.spicchio_app",          tasto: "W" },
        { id: "file",         chiave: "ui.spicchio_file",         tasto: "E" },
        { id: "host",         chiave: "ui.spicchio_host",         tasto: "D" },
        { id: "sistema",      chiave: "ui.spicchio_sistema",      tasto: "S" },
        { id: "scenari",      chiave: "ui.spicchio_scenari",      tasto: "A" },
        { id: "impostazioni", chiave: "ui.spicchio_impostazioni", tasto: "Q" }
    ]
    readonly property var tasti: ({ W: 0, E: 1, D: 2, S: 3, A: 4, Q: 5 })
    property int scelto: 0

    readonly property real raggioEst: 160
    readonly property real raggioInt: 72
    readonly property real centro: 180

    function vertice(raggio, k) {
        const a = k * Math.PI / 3
        return Qt.point(centro + raggio * Math.cos(a), centro + raggio * Math.sin(a))
    }
    // lato i: dai vertici (4+i) e (5+i), con 0 = lato in alto
    function puntiSpicchio(i) {
        const a = (4 + i) % 6, b = (5 + i) % 6
        const p = [vertice(raggioEst, a), vertice(raggioEst, b), vertice(raggioInt, b), vertice(raggioInt, a)]
        p.push(p[0])
        return p
    }
    function centroSpicchio(i) {
        const ang = (270 + 60 * i) * Math.PI / 180
        const d = (raggioEst + raggioInt) / 2 * 0.866
        return Qt.point(centro + d * Math.cos(ang), centro + d * Math.sin(ang))
    }
    function spicchioDa(x, y) {
        const dx = x - centro, dy = y - centro
        const dist = Math.sqrt(dx * dx + dy * dy)
        if (dist < raggioInt * 0.85 || dist > raggioEst * 1.05) return -1
        let a = Math.atan2(dy, dx) * 180 / Math.PI
        a = (a + 360) % 360
        return ((Math.round((a - 270) / 60) % 6) + 6) % 6
    }

    // --- righe ---------------------------------------------------------------
    function contiene(t, q) { return t && String(t).toLowerCase().indexOf(q) >= 0 }

    function app(query, limite) {
        const tutte = DesktopEntries.applications.values
        const out = []
        if (query) {
            for (let i = 0; i < tutte.length && out.length < limite; i++) {
                const e = tutte[i]
                if (e.noDisplay) continue
                if (contiene(e.name, query) || contiene(e.genericName, query) || contiene(e.id, query)
                    || (e.keywords && e.keywords.some(k => contiene(k, query))))
                    out.push(e)
            }
        } else {
            const pref = Core.config.preferiti || []
            for (let i = 0; i < pref.length && out.length < limite; i++) {
                const e = Core.app(pref[i])
                if (e && out.indexOf(e) < 0) out.push(e)
            }
            // nessun preferito installato: le prime app in ordine alfabetico
            if (out.length === 0) {
                const ordinate = tutte.filter(e => !e.noDisplay)
                    .sort((a, b) => a.name.localeCompare(b.name))
                for (let i = 0; i < ordinate.length && out.length < limite; i++) out.push(ordinate[i])
            }
        }
        const righe = []
        for (const e of out) {
            righe.push({ titolo: e.name, dettaglio: e.genericName || "", valore: -1, colore: "",
                         azione: function () { Core.lanciaApp(e) } })
            // cercando, anche le azioni del .desktop ("Nuova finestra anonima"…)
            if (query && e.actions) {
                for (const a of e.actions) {
                    if (righe.length >= limite + 4) break
                    righe.push({ titolo: e.name + " · " + a.name, dettaglio: "", valore: -1, colore: "",
                                 azione: function () { Core.lanciaApp(e, a.id) } })
                }
            }
        }
        return righe
    }

    function host(query, limite) {
        return Core.hosts
            .filter(h => !query || contiene(h.nome, query) || contiene(h.indirizzo, query)
                         || contiene(h.gruppo, query) || contiene(h.tipo, query))
            .slice(0, limite)
            .map(h => ({
                titolo: h.nome, dettaglio: h.indirizzo + (h.tipo ? " · " + h.tipo : ""),
                valore: -1, colore: Core.coloreHost(h),
                azione: function () { Core.apriSSH(h) }
            }))
    }

    function documenti(query, limite) {
        return Core.recenti
            .filter(d => !query || contiene(d.nome, query))
            .slice(0, limite)
            .map(d => ({
                titolo: d.nome, dettaglio: d.cartella, valore: -1, colore: "",
                azione: function () { Core.apriDocumento(d.percorso) }
            }))
    }

    function scenari(query, limite) {
        return Core.scenari
            .filter(s => !query || contiene(s.nome, query))
            .slice(0, limite)
            .map(s => ({
                titolo: s.nome, dettaglio: s.descrizione || "", valore: -1, colore: "",
                azione: function () { Core.apriScenario(s) }
            }))
    }

    function righe() {
        const q = ricerca.text.trim().toLowerCase()
        if (q) {
            return app(q, 5).concat(host(q, 4), documenti(q, 3), scenari(q, 2)).slice(0, 10)
        }
        const g = function (b) { return (b / 1073741824).toFixed(1) + " GB" }
        switch (spicchi[scelto].id) {
        case "app": return app("", 8)
        case "file":
            return documenti("", 7).concat([{ titolo: Core.tr("ui.file_manager"), dettaglio: "", valore: -1, colore: "",
                                              azione: function () { Core.apriFileManager() } }])
        case "host": return host("", 9)
        case "sistema": {
            const ris = Core.risorse
            const mon = function () { Core.apriMonitor() }
            const out = [
                { titolo: Core.tr("ui.sistema_cpu"), dettaglio: Math.round(ris.cpu) + "%", valore: ris.cpu / 100, colore: "", azione: mon },
                { titolo: Core.tr("ui.sistema_memoria"), dettaglio: g(ris.mem_usata) + " / " + g(ris.mem_totale),
                  valore: ris.mem_usata / Math.max(1, ris.mem_totale), colore: "", azione: mon },
                { titolo: Core.tr("ui.sistema_disco"), dettaglio: g(ris.disco_usato) + " / " + g(ris.disco_totale),
                  valore: ris.disco_usato / Math.max(1, ris.disco_totale), colore: "", azione: mon },
                { titolo: Core.tr("ui.sistema_carico"), dettaglio: ris.carico.toFixed(2), valore: -1, colore: "", azione: mon }
            ]
            if (ris.batteria >= 0)
                out.push({ titolo: Core.tr("ui.sistema_batteria"), dettaglio: ris.batteria + "%", valore: ris.batteria / 100, colore: "", azione: mon })
            out.push({ titolo: Core.tr("ui.sistema_monitor"), dettaglio: Core.config.monitor, valore: -1, colore: "", azione: mon })
            return out
        }
        case "scenari": return scenari("", 9)
        case "impostazioni":
            return [
                { titolo: Core.tr("ui.impostazioni_apri"), dettaglio: "Super+,", valore: -1, colore: "",
                  azione: function () { Core.apriImpostazioni("generale") } },
                { titolo: Core.tr("ui.impostazioni_tema", Core.tema.titolo), dettaglio: "", valore: -1, colore: "",
                  resta: true, azione: function () { Core.scegliTema(Core.prossimo(Core.temi, Core.tema.nome)) } },
                { titolo: Core.tr("ui.impostazioni_lingua", Core.lingua.toUpperCase()), dettaglio: "", valore: -1, colore: "",
                  resta: true, azione: function () { Core.scegliLingua(Core.prossimo(Core.lingue, Core.lingua)) } },
                { titolo: Core.tr("ui.impostazioni_ricarica"), dettaglio: "", valore: -1, colore: "",
                  azione: function () { Quickshell.reload(true) } },
                { titolo: Core.tr("ui.impostazioni_blocca"), dettaglio: Core.config.blocco, valore: -1, colore: "",
                  azione: function () { Core.blocca() } },
                { titolo: Core.tr("ui.impostazioni_esci"), dettaglio: "", valore: -1, colore: Core.c.critico, pericolo: true,
                  azione: function () { Core.sessioneAperta = true } }
            ]
        }
        return []
    }

    function attiva(riga) {
        if (!riga) return
        riga.azione()
        if (!riga.resta) Core.chiudiAnello()
    }

    onVisibleChanged: if (visible) {
        Core.risincronizza(); ricerca.text = ""; elenco.currentIndex = 0; ricerca.forceActiveFocus() }

    // clic fuori: chiude
    MouseArea {
        anchors.fill: parent
        onClicked: Core.chiudiAnello()
    }

    Item {
        id: gruppo
        width: 360 + 32 + 330
        height: 360 + 80
        anchors.centerIn: parent

        // --- anello ---
        Item {
            id: esagono
            width: 360; height: 360

            Repeater {
                model: 6
                Shape {
                    required property int index
                    anchors.fill: parent
                    layer.enabled: true
                    layer.samples: 4
                    ShapePath {
                        fillColor: Core.forza(index === anello.scelto ? Core.c.accento : Core.c.pannello)
                        strokeColor: Core.forza(Core.c.fondo)
                        strokeWidth: Core.forme.fessura - 1
                        joinStyle: ShapePath.MiterJoin
                        PathPolyline { path: anello.puntiSpicchio(index) }
                    }
                }
            }
            // centro
            Hex {
                x: anello.centro - anello.raggioInt * 0.9; y: anello.centro - anello.raggioInt * 0.78
                width: anello.raggioInt * 1.8; height: anello.raggioInt * 1.56
                riempimento: Core.c.superficie
                tratto: Core.c.critico
                spessore: 2
            }
            Column {
                anchors.centerIn: parent
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Qt.formatDateTime(orologio.date, "hh:mm")
                    color: Core.c.critico
                    font.family: Core.fontTitoli; font.pixelSize: 26; font.weight: Font.Bold
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: orologio.date.toLocaleDateString(Qt.locale(Core.lingua), "ddd d MMM").toUpperCase()
                    color: Core.c.testoTenue
                    font.family: Core.fontTitoli; font.pixelSize: 12
                }
            }
            // etichette
            Repeater {
                model: 6
                Column {
                    required property int index
                    readonly property point p: anello.centroSpicchio(index)
                    readonly property bool attivo: index === anello.scelto
                    x: p.x - width / 2; y: p.y - height / 2
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 74
                        horizontalAlignment: Text.AlignHCenter
                        fontSizeMode: Text.HorizontalFit
                        minimumPixelSize: 9
                        text: Core.tr(anello.spicchi[index].chiave)
                        color: parent.attivo ? Core.c.fondo : Core.c.testo
                        font.family: Core.fontTitoli; font.pixelSize: 15; font.weight: Font.Bold
                        font.letterSpacing: 1
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: anello.spicchi[index].tasto
                        color: parent.attivo ? Core.c.fondo : Core.c.testoTenue
                        font.family: Core.fontMono; font.pixelSize: 11
                    }
                }
            }
            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                onPositionChanged: mouse => {
                    const i = anello.spicchioDa(mouse.x, mouse.y)
                    if (i >= 0 && i !== anello.scelto) { anello.scelto = i; elenco.currentIndex = 0 }
                }
                onClicked: mouse => {
                    const i = anello.spicchioDa(mouse.x, mouse.y)
                    if (i >= 0) { anello.scelto = i; ricerca.text = ""; elenco.currentIndex = 0 }
                    ricerca.forceActiveFocus()
                }
            }
        }

        // --- righe secondarie ---
        ListView {
            id: elenco
            x: 360 + 32
            width: 330
            height: Math.min(contentHeight, 360)
            anchors.verticalCenter: esagono.verticalCenter
            spacing: 6
            clip: true
            interactive: contentHeight > height
            model: anello.visible ? anello.righe() : []
            highlightMoveDuration: Core.anim

            delegate: Item {
                id: riga
                required property var modelData
                required property int index
                readonly property bool attiva: ListView.isCurrentItem
                width: 330; height: 52

                Shape {
                    anchors.fill: parent
                    layer.enabled: true
                    layer.samples: 4
                    ShapePath {
                        fillColor: Core.forza(riga.attiva ? Core.c.accento : Core.c.pannello)
                        strokeColor: "transparent"
                        PathPolyline {
                            path: [Qt.point(0, 0), Qt.point(riga.width - 14, 0), Qt.point(riga.width, riga.height / 2),
                                   Qt.point(riga.width - 14, riga.height), Qt.point(0, riga.height), Qt.point(0, 0)]
                        }
                    }
                }
                Rectangle {
                    visible: riga.modelData.colore !== ""
                    width: 4; height: parent.height
                    color: riga.modelData.colore || "transparent"
                }
                Column {
                    anchors { left: parent.left; leftMargin: 16; right: parent.right; rightMargin: 28; verticalCenter: parent.verticalCenter }
                    spacing: 4
                    Item {
                        width: parent.width; height: titolo.height
                        Text {
                            id: titolo
                            width: parent.width - dettaglio.width - 8
                            elide: Text.ElideRight
                            text: riga.modelData.titolo
                            color: riga.attiva ? Core.c.fondo : (riga.modelData.pericolo ? Core.c.critico : Core.c.testo)
                            font.family: Core.fontTitoli; font.pixelSize: 16; font.weight: Font.Bold
                        }
                        Text {
                            id: dettaglio
                            anchors.right: parent.right
                            anchors.verticalCenter: titolo.verticalCenter
                            width: Math.min(implicitWidth, 150)
                            elide: Text.ElideLeft
                            text: riga.modelData.dettaglio
                            color: riga.attiva ? Core.c.fondo : Core.c.testoTenue
                            font.family: Core.fontMono; font.pixelSize: 11
                        }
                    }
                    Rectangle {
                        visible: riga.modelData.valore >= 0
                        width: parent.width; height: 5
                        color: riga.attiva ? Core.alfa(Core.c.fondo, 0.3) : Core.alfa(Core.c.accento, 0.15)
                        Rectangle {
                            width: parent.width * Math.max(0, Math.min(1, riga.modelData.valore))
                            height: parent.height
                            color: riga.attiva ? Core.c.fondo
                                 : (riga.modelData.valore > 0.9 ? Core.c.critico : Core.c.accento)
                        }
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: elenco.currentIndex = riga.index
                    onClicked: anello.attiva(riga.modelData)
                }
            }
        }
        Text {
            visible: elenco.count === 0
            x: elenco.x; anchors.verticalCenter: esagono.verticalCenter
            text: ricerca.text ? Core.tr("ui.nessun_risultato")
                 : anello.spicchi[anello.scelto].id === "scenari" ? Core.tr("ui.scenari_vuoto")
                 : anello.spicchi[anello.scelto].id === "host" ? Core.tr("ui.host_vuoto")
                 : anello.spicchi[anello.scelto].id === "file" ? Core.tr("ui.documenti_vuoto")
                 : Core.tr("ui.nessun_risultato")
            width: 330; wrapMode: Text.WordWrap
            color: Core.c.testoTenue
            font.family: Core.fontMono; font.pixelSize: 12
        }

        // --- ricerca ---
        Smussato {
            x: 0; y: 360 + 20
            width: 360; height: 38
            riempimento: Core.c.superficie
            linea: ricerca.activeFocus ? Core.c.accento : Core.c.lineaInattiva
            smusso: 8
            TextInput {
                id: ricerca
                anchors { fill: parent; leftMargin: 14; rightMargin: 14 }
                verticalAlignment: TextInput.AlignVCenter
                color: Core.c.testo
                selectionColor: Core.alfa(Core.c.accento, 0.4)
                font.family: Core.fontMono; font.pixelSize: 14
                clip: true
                onTextChanged: elenco.currentIndex = 0

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !ricerca.text
                    text: Core.tr("ui.anello_cerca")
                    color: Core.c.testoTenue
                    font: ricerca.font
                }

                // Ctrl+D, Ctrl+A, Ctrl+W… sono scorciatoie di modifica del testo in Qt:
                // le riserviamo all'anello prima che il campo le consumi.
                Keys.onShortcutOverride: event => {
                    if ((event.modifiers & Qt.ControlModifier) && event.key >= Qt.Key_A && event.key <= Qt.Key_Z
                        && anello.tasti[String.fromCharCode(event.key)] !== undefined)
                        event.accepted = true
                }

                Keys.onPressed: event => {
                    const mod = event.modifiers & Qt.ControlModifier
                    const lettera = event.text ? event.text.toUpperCase() : ""
                    if (event.key === Qt.Key_Escape) {
                        if (ricerca.text) ricerca.text = ""; else Core.chiudiAnello()
                        event.accepted = true
                    } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
                        const passo = (event.key === Qt.Key_Backtab || (event.modifiers & Qt.ShiftModifier)) ? 5 : 1
                        anello.scelto = (anello.scelto + passo) % 6
                        ricerca.text = ""; elenco.currentIndex = 0
                        event.accepted = true
                    } else if (mod && event.key >= Qt.Key_A && event.key <= Qt.Key_Z) {
                        const k = String.fromCharCode(event.key)
                        if (anello.tasti[k] !== undefined) {
                            anello.scelto = anello.tasti[k]; ricerca.text = ""; elenco.currentIndex = 0
                            event.accepted = true
                        }
                    } else if (event.key === Qt.Key_Down) {
                        elenco.incrementCurrentIndex(); event.accepted = true
                    } else if (event.key === Qt.Key_Up) {
                        elenco.decrementCurrentIndex(); event.accepted = true
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        if (elenco.currentItem) anello.attiva(elenco.currentItem.modelData)
                        event.accepted = true
                    }
                }
            }
        }
        Text {
            x: 0; y: 360 + 64
            text: Core.tr("ui.anello_suggerimento")
            color: Core.c.testoTenue
            font.family: Core.fontMono; font.pixelSize: 11
        }
    }

    SystemClock { id: orologio; precision: SystemClock.Minutes }
}
