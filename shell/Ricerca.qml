// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Ricerca (Mod+Spazio, "qs ipc call search toggle"): un campo al centro dello
// schermo che trova app, comandi, file e documenti, finestre aperte, host e
// sezioni delle Impostazioni, con l'anteprima del risultato scelto e i filtri
// per tipologia (Tab). Esegue comandi (Invio; Maiusc+Invio nel terminale,
// ">" davanti per i soli comandi) e calcoli. I file li cerca corewmctl
// search: documenti recenti, plocate/locate, la home.
import QtQuick
import Quickshell
import Quickshell.Io
import Quickshell.Wayland

Rectangle {
    id: ric
    // pannello della finestra unica dei pannelli a comparsa (Sovrapposizione.qml):
    // misura fissa dello schermo, così all'apertura non si ridispone nulla
    property var schermo: null
    width: schermo ? schermo.width : 1920
    height: schermo ? schermo.height : 1080
    visible: ric.aperto
    readonly property bool aperto: Core.ricercaAperta
    color: ric.aperto ? Core.alfa(Core.c.background, 0.55) : "transparent"

    // tipologie, nell'ordine dei filtri
    readonly property var tipi: ["app", "cmd", "file", "cal", "win", "host", "set"]
    property string filtro: ""
    property int indice: 0
    readonly property string testo: campo.text
    readonly property bool soloComandi: testo.replace(/^\s+/, "").startsWith(">")
    readonly property string q: (soloComandi ? testo.replace(/^\s+/, "").slice(1) : testo).trim()
    // dai processi
    property var fileTrovati: []
    property var comandiTrovati: []
    property bool cercando: false
    property var anteprima: null

    onApertoChanged: if (aperto) {
        fileTrovati = []; comandiTrovati = []
        campo.text = Core.testoRicerca; filtro = ""; indice = 0; anteprima = null
        Core.testoRicerca = ""
        Qt.callLater(() => campo.forceActiveFocus())
        Core.risincronizza()
    } else {
        procCerca.running = false
    }

    function chiudi() { Core.ricercaAperta = false }

    // --- risultati ---------------------------------------------------------------
    function contiene(t, p) { return t && String(t).toLowerCase().indexOf(p) >= 0 }
    // tutte le parole in almeno uno dei campi; più punti se nel titolo e all'inizio
    function punti(titolo, altri, w) {
        const t = String(titolo || "").toLowerCase()
        let s = 0
        for (const p of w) {
            if (t.startsWith(p)) s += 30
            else if (t.indexOf(" " + p) >= 0 || t.indexOf("-" + p) >= 0) s += 20
            else if (t.indexOf(p) >= 0) s += 12
            else if (altri.some(a => contiene(a, p))) s += 4
            else return 0
        }
        return s
    }
    // espressione aritmetica: solo cifre, operatori, parentesi
    function calcolo(t) {
        const e = t.replace(/,/g, ".").replace(/\s+/g, "").replace(/\^/g, "**").replace(/[×x]/g, "*").replace(/÷/g, "/")
        if (!/^[0-9.+\-*/%()]+$/.test(e) || !/[0-9]/.test(e) || !/[+\-*/%]/.test(e.replace(/^-/, ""))) return null
        try {
            const v = Function("\"use strict\"; return (" + e + ")")()
            if (typeof v !== "number" || !isFinite(v)) return null
            return Math.round(v * 1e10) / 1e10
        } catch (x) { return null }
    }
    // Core:Cal: eventi e attività (corewm-cal search, tramite corewmctl search)
    property var eventiTrovati: []
    function due(n) { return (n < 10 ? "0" : "") + n }
    function giornoEvento(e) {
        const t = e.type === "todo" ? (e.due || e.start) : e.start
        if (!t) return ""
        const d = new Date(t)
        return d.getFullYear() + "-" + due(d.getMonth() + 1) + "-" + due(d.getDate())
    }
    function quandoEvento(e) {
        const t = e.type === "todo" ? (e.due || e.start) : e.start
        if (!t) return ""
        const d = new Date(t)
        return d.toLocaleDateString(Qt.locale(Core.lingua), Locale.ShortFormat)
               + (e.all_day || (e.type === "todo" && !e.start && e.due && /T00:00:00/.test(e.due)) ? "" : " " + due(d.getHours()) + ":" + due(d.getMinutes()))
    }
    function voceEvento(e) {
        return { tipo: "cal", titolo: (e.type === "todo" ? (e.completed ? "☑ " : "☐ ") : "") + e.summary,
                 sotto: [quandoEvento(e), e.location, e.calendar_name].filter(x => x).join(" · "), dati: e,
                 chiave: "e" + e.calendar + e.uid + (e.start || "") }
    }
    function voceFile(f) {
        // dall'indice dei documenti: tag ed estratto al posto della cartella
        const indice = (f.tags && f.tags.length ? "#" + f.tags.slice(0, 3).join(" #") + "  " : "")
                       + (f.snippet ? f.snippet.replace(/[\u0002\u0003]/g, "") : "")
        return { tipo: "file", titolo: f.name, sotto: indice || f.dir || f.folder || "", dati: f, chiave: "f" + f.path }
    }
    readonly property var perTipo: {
        if (!aperto) return ({})
        const w = q.toLowerCase().split(/\s+/).filter(x => x)
        const out = { calc: [], app: [], cmd: [], file: [], cal: [], win: [], host: [], set: [] }
        // vuoto: documenti recenti e finestre aperte
        if (w.length === 0) {
            out.file = (Core.recenti || []).map(d => ({ tipo: "file", titolo: d.name, sotto: d.folder, dati: { path: d.path, name: d.name, dir: d.folder, recent: true }, chiave: "f" + d.path }))
            out.win = ToplevelManager.toplevels.values.map(t => ({ tipo: "win", titolo: t.title || t.appId, sotto: t.appId, dati: t, chiave: "w" + t.appId + t.title }))
            return out
        }
        if (!soloComandi) {
            const v = calcolo(q)
            if (v !== null) out.calc.push({ tipo: "calc", titolo: String(v), sotto: q + " =", dati: v, chiave: "c" })
            const app = []
            for (const e of DesktopEntries.applications.values) {
                if (e.noDisplay) continue
                const m = Core.appConsentite
                if (m && m[String(e.id).replace(/\.desktop$/, "")] !== true) continue
                const s = punti(e.name, [e.genericName, e.comment, e.id].concat(e.keywords || []), w)
                if (s > 0) app.push({ s: s, v: { tipo: "app", titolo: e.name, sotto: e.genericName || e.comment || "", dati: e, chiave: "a" + e.id } })
            }
            app.sort((a, b) => b.s - a.s || a.v.titolo.localeCompare(b.v.titolo))
            out.app = app.slice(0, 60).map(x => x.v)
            out.file = fileTrovati.map(voceFile)
            out.cal = eventiTrovati.map(voceEvento)
            out.win = ToplevelManager.toplevels.values
                .map(t => ({ s: punti(t.title, [t.appId], w), t: t }))
                .filter(x => x.s > 0)
                .sort((a, b) => b.s - a.s)
                .map(x => ({ tipo: "win", titolo: x.t.title || x.t.appId, sotto: x.t.appId, dati: x.t, chiave: "w" + x.t.appId + x.t.title }))
            out.host = (Core.hosts || [])
                .filter(h => punti(h.name, [h.address, h.type, h.purpose, h.description].concat(h.tags || []), w) > 0)
                .map(h => ({ tipo: "host", titolo: h.name, sotto: h.address || "", dati: h, chiave: "h" + h.name }))
            out.set = Core.meteImpostazioni
                .map(z => ({ s: punti(z.testo, [z.dove, z.extra], w), z: z }))
                .filter(x => x.s > 0)
                .sort((a, b) => b.s - a.s)
                .map(x => ({ tipo: "set", titolo: x.z.testo, sotto: Core.tr("ui.ric_impostazioni") + " › " + x.z.dove, dati: x.z, chiave: "s" + x.z.luogo + x.z.voce }))
        }
        // comandi: la riga com'è, poi i programmi del PATH col primo nome
        // (solo finché si scrive il nome: con gli argomenti resta la riga)
        out.cmd = [{ tipo: "cmd", titolo: q, sotto: Core.tr("ui.ric_esegui_riga"), dati: q, chiave: "r" }]
            .concat(/\s/.test(q) ? [] : comandiTrovati.filter(c => c !== q).map(c => ({ tipo: "cmd", titolo: c, sotto: Core.tr("ui.ric_programma"), dati: c, chiave: "p" + c })))
        return out
    }
    // in "Tutto" pochi per tipo; con un filtro tutti
    readonly property var limiti: ({ calc: 1, app: 6, win: 4, cmd: 4, file: 8, cal: 4, host: 4, set: 3 })
    readonly property var ordine: q === "" ? ["file", "win"] : soloComandi ? ["cmd"] : ["calc", "win", "app", "cmd", "file", "cal", "host", "set"]
    readonly property var risultati: {
        const out = []
        const t = perTipo
        for (const k of ordine) {
            if (filtro && k !== filtro && !(k === "calc" && filtro === "cmd")) continue
            const l = (t[k] || []).slice(0, filtro ? 120 : limiti[k])
            l.forEach((v, i) => out.push(Object.assign({ testa: i === 0 }, v)))
        }
        return out
    }
    readonly property var scelto: risultati[Math.min(indice, risultati.length - 1)] || null
    onRisultatiChanged: if (indice >= risultati.length) indice = Math.max(0, risultati.length - 1)
    onSceltoChanged: {
        if (scelto && scelto.tipo === "file") {
            if (!anteprima || anteprima.path !== scelto.dati.path) { anteprima = null; ritardoAnteprima.restart() }
        }
    }

    // --- processi ------------------------------------------------------------------
    onQChanged: {
        indice = 0
        ritardo.restart()
    }
    Timer {
        id: ritardo
        interval: 160
        onTriggered: {
            procCerca.running = false
            if (!ric.aperto || ric.q === "") { ric.fileTrovati = []; ric.comandiTrovati = []; ric.eventiTrovati = []; ric.cercando = false; return }
            procCerca.command = [Core.ctl, "--json", "search", ric.q, "--limit", "60"]
            ric.cercando = true
            procCerca.running = true
        }
    }
    Process {
        id: procCerca
        stdout: StdioCollector {
            onStreamFinished: {
                ric.cercando = false
                try {
                    const d = JSON.parse(text)
                    if (d.query !== ric.q) return
                    ric.fileTrovati = d.files || []
                    ric.comandiTrovati = d.commands || []
                    ric.eventiTrovati = d.events || []
                } catch (e) {}
            }
        }
    }
    Timer {
        id: ritardoAnteprima
        interval: 90
        onTriggered: {
            if (!ric.scelto || ric.scelto.tipo !== "file") return
            procAnteprima.percorso = ric.scelto.dati.path
            procAnteprima.command = [Core.ctl, "--json", "search-preview", ric.scelto.dati.path]
            procAnteprima.running = false
            procAnteprima.running = true
        }
    }
    Process {
        id: procAnteprima
        property string percorso: ""
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const d = JSON.parse(text)
                    if (ric.scelto && ric.scelto.tipo === "file" && d.path === ric.scelto.dati.path) ric.anteprima = d
                } catch (e) {}
            }
        }
    }

    // --- azioni ----------------------------------------------------------------
    function esegui(v, alternativa) {
        if (!v) return
        switch (v.tipo) {
        case "app": chiudi(); Core.lanciaApp(v.dati); break
        case "cmd":
            chiudi()
            // la riga passa come argomento a una sh interna: pipe, ";", "&"
            // e commenti restano della riga e non toccano il resto
            if (alternativa) Core.esegui(["term", "sh", "-c", "cd \"$HOME\"; sh -c \"$1\"; printf '\\n%s' \"$2\"; read _",
                                          "sh", v.dati, Core.tr("ui.ric_invio_chiude")])
            else Quickshell.execDetached(["sh", "-c", "cd \"$HOME\" && exec sh -c \"$1\"", "sh", v.dati])
            break
        case "calc": Quickshell.clipboardText = String(v.dati); chiudi(); break
        case "file":
            chiudi()
            Core.apriDocumento(alternativa ? (v.dati.dir || v.dati.path.replace(/\/[^/]*$/, "")) : v.dati.path)
            break
        case "win": chiudi(); v.dati.activate(); break
        case "host": chiudi(); Core.apriHost(v.dati); break
        case "set": chiudi(); Core.apriImpostazioni(v.dati.luogo, v.dati.voce); break
        case "cal": chiudi(); Core.apriCalendario(ric.giornoEvento(v.dati)); break
        }
    }
    function nomeTipo(k) { return Core.tr("ui.ric_tipo_" + k) }
    function conta(k) { return (perTipo[k] || []).length + (k === "cmd" ? (perTipo.calc || []).length : 0) }

    // --- disegno ---------------------------------------------------------------
    Item {
        id: tutto
        width: ric.schermo ? ric.schermo.width : 1920
        height: ric.schermo ? ric.schermo.height : 1080
        MouseArea { anchors.fill: parent; onClicked: ric.chiudi() }

        Smussato {
            id: riquadro
            anchors.centerIn: parent
            width: Math.min(1040, parent.width * 0.84)
            height: Math.min(640, parent.height * 0.78)
            smusso: 14
            riempimento: Core.c.background
            linea: Core.c.accent
            // i clic dentro non chiudono
            MouseArea { anchors.fill: parent }

            // campo
            Smussato {
                id: barra
                anchors { left: parent.left; right: parent.right; top: parent.top; margins: 18 }
                height: Core.alto(48, "menu")
                smusso: 9
                riempimento: Core.c.surface
                linea: campo.activeFocus ? Core.c.accent : Core.c.inactive_line
                Text {
                    id: prompt
                    anchors { left: parent.left; leftMargin: 16; verticalCenter: parent.verticalCenter }
                    text: ric.soloComandi ? ">" : "⌕"
                    color: Core.c.accent
                    font.family: Core.car(20, "menu", "text"); font.pixelSize: Core.px(20, "menu", "text"); font.hintingPreference: Core.nitido(20, "menu", "text"); font.letterSpacing: Core.passo(20, "menu", "text"); font.weight: Font.Bold
                }
                TextInput {
                    id: campo
                    anchors { left: prompt.right; leftMargin: 12; right: stato.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                    color: Core.c.text
                    selectionColor: Core.alfa(Core.c.accent, 0.4)
                    font.family: Core.car(17, "menu", "text"); font.pixelSize: Core.px(17, "menu", "text"); font.hintingPreference: Core.nitido(17, "menu", "text"); font.letterSpacing: Core.passo(17, "menu", "text")
                    clip: true
                    Text {
                        anchors.verticalCenter: parent.verticalCenter
                        visible: !campo.text
                        text: Core.tr("ui.ric_segnaposto")
                        color: Core.c.dim_text
                        font: campo.font
                    }
                    Keys.onPressed: event => {
                        const n = ric.risultati.length
                        const mod = (event.modifiers & Qt.ShiftModifier) !== 0
                        if (event.key === Qt.Key_Escape) {
                            if (campo.text) campo.text = ""; else ric.chiudi()
                        } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                            ric.esegui(ric.scelto, mod)
                        } else if (event.key === Qt.Key_Down) {
                            ric.indice = Math.min(n - 1, ric.indice + 1)
                        } else if (event.key === Qt.Key_Up) {
                            ric.indice = Math.max(0, ric.indice - 1)
                        } else if (event.key === Qt.Key_PageDown) {
                            ric.indice = Math.min(n - 1, ric.indice + 8)
                        } else if (event.key === Qt.Key_PageUp) {
                            ric.indice = Math.max(0, ric.indice - 8)
                        } else if (event.key === Qt.Key_Tab || event.key === Qt.Key_Backtab) {
                            // tipologia successiva (o precedente)
                            const l = [""].concat(ric.tipi)
                            const i = l.indexOf(ric.filtro)
                            ric.filtro = l[(i + (event.key === Qt.Key_Backtab ? l.length - 1 : 1)) % l.length]
                            ric.indice = 0
                        } else return
                        event.accepted = true
                    }
                }
                Text {
                    id: stato
                    anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                    text: ric.cercando ? Core.tr("ui.ric_cerco") : (ric.q ? Core.tr("ui.ric_n_risultati", ric.risultati.length) : "")
                    color: Core.c.dim_text
                    font.family: Core.car(11, "menu", "text"); font.pixelSize: Core.px(11, "menu", "text"); font.hintingPreference: Core.nitido(11, "menu", "text"); font.letterSpacing: Core.passo(11, "menu", "text")
                }
            }
            // filtri per tipologia
            Flow {
                id: filtri
                anchors { left: barra.left; right: barra.right; top: barra.bottom; topMargin: 10 }
                spacing: 6
                Repeater {
                    model: [""].concat(ric.tipi)
                    Pulsante {
                        required property var modelData
                        implicitHeight: Core.alto(26, "menu"); dimensione: 12
                        testo: (modelData ? ric.nomeTipo(modelData) : Core.tr("ui.ric_tutto"))
                               + (modelData && ric.q && !ric.soloComandi ? "  " + ric.conta(modelData) : "")
                        accento: ric.filtro === modelData
                        contorno: ric.filtro !== modelData
                        opacity: !modelData || !ric.q || ric.conta(modelData) > 0 ? 1 : 0.45
                        onPremuto: { ric.filtro = modelData; ric.indice = 0; campo.forceActiveFocus() }
                    }
                }
            }

            // elenco
            ListView {
                BarraScorrimento {}
                id: elenco
                anchors { left: barra.left; top: filtri.bottom; topMargin: 12; bottom: piede.top; bottomMargin: 8 }
                width: (barra.width - 16) * 0.55
                clip: true
                boundsBehavior: Flickable.StopAtBounds
                model: ric.risultati
                currentIndex: ric.indice
                highlightMoveDuration: 0
                onCurrentIndexChanged: positionViewAtIndex(currentIndex, ListView.Contain)
                delegate: Column {
                    id: voce
                    required property var modelData
                    required property int index
                    readonly property bool attiva: ric.indice === index
                    width: elenco.width
                    // intestazione della tipologia (in "Tutto")
                    Text {
                        visible: voce.modelData.testa && !ric.filtro
                        topPadding: voce.index === 0 ? 0 : 10
                        bottomPadding: 4
                        text: (voce.modelData.tipo === "calc" ? Core.tr("ui.ric_tipo_calc") : ric.q === "" && voce.modelData.tipo === "file"
                               ? Core.tr("ui.ric_recenti") : ric.nomeTipo(voce.modelData.tipo)).toUpperCase()
                        color: Core.c.dim_text
                        font.family: Core.car(11, "menu", "titles"); font.pixelSize: Core.px(11, "menu", "titles"); font.hintingPreference: Core.nitido(11, "menu", "titles"); font.letterSpacing: Core.passo(11, "menu", "titles", 2); font.weight: Font.Bold
                    }
                    Item {
                        width: elenco.width
                        height: Core.alto(40, "menu")
                        Smussato {
                            anchors.fill: parent
                            smusso: 7
                            riempimento: voce.attiva ? Core.alfa(Core.c.accent, 0.16) : (zona.containsMouse ? Core.alfa(Core.c.accent, 0.06) : "transparent")
                            linea: voce.attiva ? Core.c.accent : "transparent"
                        }
                        IconaVoce {
                            id: ic
                            anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                            v: voce.modelData
                            lato: 24
                        }
                        Column {
                            anchors { left: ic.right; leftMargin: 10; right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                            Text {
                                width: parent.width
                                elide: Text.ElideRight
                                text: voce.modelData.titolo
                                color: voce.attiva ? Core.c.accent : Core.c.text
                                font.family: Core.car(13, "menu", voce.modelData.tipo === "cmd" || voce.modelData.tipo === "calc" ? "text" : "titles")
                                font.pixelSize: Core.px(13, "menu", voce.modelData.tipo === "cmd" || voce.modelData.tipo === "calc" ? "text" : "titles")
                                font.hintingPreference: Core.nitido(13, "menu", voce.modelData.tipo === "cmd" || voce.modelData.tipo === "calc" ? "text" : "titles")
                                font.letterSpacing: Core.passo(13, "menu", voce.modelData.tipo === "cmd" || voce.modelData.tipo === "calc" ? "text" : "titles")
                            }
                            Text {
                                width: parent.width
                                visible: text !== ""
                                elide: Text.ElideMiddle
                                text: voce.modelData.sotto || ""
                                color: Core.c.dim_text
                                font.family: Core.car(10, "menu", "text"); font.pixelSize: Core.px(10, "menu", "text"); font.hintingPreference: Core.nitido(10, "menu", "text"); font.letterSpacing: Core.passo(10, "menu", "text")
                            }
                        }
                        MouseArea {
                            id: zona
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: { ric.indice = voce.index; campo.forceActiveFocus() }
                            onDoubleClicked: ric.esegui(voce.modelData, false)
                        }
                    }
                }
                Text {
                    anchors.centerIn: parent
                    visible: elenco.count === 0
                    width: parent.width - 20
                    horizontalAlignment: Text.AlignHCenter
                    wrapMode: Text.WordWrap
                    text: ric.q ? (ric.cercando ? Core.tr("ui.ric_cerco") : Core.tr("ui.nessun_risultato")) : Core.tr("ui.ric_aiuto")
                    color: Core.c.dim_text
                    font.family: Core.car(13, "menu", "titles"); font.pixelSize: Core.px(13, "menu", "titles"); font.hintingPreference: Core.nitido(13, "menu", "titles"); font.letterSpacing: Core.passo(13, "menu", "titles")
                }
            }

            // anteprima
            Smussato {
                id: pannello
                anchors { left: elenco.right; leftMargin: 16; right: barra.right; top: elenco.top; bottom: elenco.bottom }
                smusso: 10
                riempimento: Core.c.surface
                linea: Core.c.inactive_line
                visible: ric.scelto !== null
                Anteprima {
                    anchors { fill: parent; margins: 16 }
                    v: ric.scelto
                    dati: ric.anteprima
                    onAzione: alt => ric.esegui(ric.scelto, alt)
                }
            }

            // tasti
            Text {
                id: piede
                anchors { left: barra.left; right: barra.right; bottom: parent.bottom; bottomMargin: 12 }
                elide: Text.ElideRight
                text: Core.tr("ui.ric_tasti")
                color: Core.c.dim_text
                font.family: Core.car(10, "menu", "text"); font.pixelSize: Core.px(10, "menu", "text"); font.hintingPreference: Core.nitido(10, "menu", "text"); font.letterSpacing: Core.passo(10, "menu", "text")
            }
        }
    }

    // --- icona di un risultato ---------------------------------------------------
    component IconaVoce: Item {
        id: iv
        property var v: null
        property real lato: 24
        width: lato; height: lato
        readonly property string sorgente: {
            if (!v) return ""
            if (v.tipo === "app") return Core.iconaApp(v.dati)
            if (v.tipo === "win") { const a = Core.app(v.dati.appId); return a ? Core.iconaApp(a) : "" }
            if (v.tipo === "host") return Core.iconaHost(v.dati)
            if (v.tipo === "file") return Quickshell.iconPath(v.dati.is_dir ? "folder" : "text-x-generic", true)
            if (v.tipo === "set") return Core.icona("settings") || Quickshell.iconPath("preferences-system", true)
            if (v.tipo === "cal") return Quickshell.iconPath(v.dati.type === "todo" ? "task-due" : "x-office-calendar", true) || Quickshell.iconPath("x-office-calendar", true)
            return ""
        }
        Icona { id: im; anchors.fill: parent; lato: iv.lato; source: iv.sorgente; asynchronous: true }
        // senza icona: un esagono con il segno della tipologia
        Hex {
            visible: !im.visible
            anchors.fill: parent
            riempimento: Core.alfa(Core.c.accent, 0.16)
            tratto: Core.c.accent; spessore: 1
            Text {
                anchors.centerIn: parent
                text: !iv.v ? "" : iv.v.tipo === "cmd" ? ">" : iv.v.tipo === "calc" ? "=" : iv.v.tipo === "file" ? (iv.v.dati.is_dir ? "/" : "≡")
                      : String(iv.v.titolo || "?").charAt(0).toUpperCase()
                color: Core.c.accent
                font.family: Core.fam("menu", "text"); font.pixelSize: iv.lato * 0.5; font.weight: Font.Bold
            }
        }
    }

    // --- anteprima del risultato scelto ----------------------------------------------
    component Anteprima: Item {
        id: an
        property var v: null
        property var dati: null      // per i file: corewmctl search-preview
        signal azione(bool alternativa)
        readonly property string tipo: v ? v.tipo : ""
        readonly property var info: {
            if (!v) return []
            const d = v.dati
            switch (tipo) {
            case "app": return [[Core.tr("ui.ric_descrizione"), d.comment || ""], [Core.tr("ui.ric_categorie"), (d.categories || []).join(", ")],
                                [Core.tr("ui.ric_comando"), d.execString || (d.command || []).join(" ")]]
            case "win": return [[Core.tr("ui.ric_app"), d.appId || ""], [Core.tr("ui.ric_stato"), d.activated ? Core.tr("ui.ric_attiva") : d.minimized ? Core.tr("ui.ric_ridotta") : ""]]
            case "host": return [[Core.tr("ui.ric_indirizzo"), d.address || ""], [Core.tr("ui.ric_tipo"), d.type || ""], [Core.tr("ui.ric_scopo"), d.purpose || ""],
                                 [Core.tr("ui.ric_protocollo"), d.protocol || "ssh"], ["", (d.tags || []).join(", ")]]
            case "file":
                if (!dati) return [[Core.tr("ui.ric_percorso"), d.path]]
                return [[Core.tr("ui.ric_percorso"), dati.path], [Core.tr("ui.ric_tipo"), dati.mime || ""],
                        [Core.tr("ui.ric_dimensione"), dati.is_dir ? Core.tr("ui.ric_voci", dati.count || 0) : Core.dimensione(dati.size)],
                        [Core.tr("ui.ric_modificato"), Qt.formatDateTime(new Date(dati.modified), "yyyy-MM-dd hh:mm")]]
            case "cmd": return [[Core.tr("ui.ric_cartella"), "~"]]
            case "cal": return [[Core.tr("ui.ric_quando"), ric.quandoEvento(d)], [Core.tr("ui.ric_luogo"), d.location || ""], [Core.tr("ui.ric_calendario"), d.calendar_name || d.calendar]]
            }
            return []
        }
        readonly property var pulsanti: {
            switch (tipo) {
            case "app": return [[Core.tr("ui.ric_avvia"), false]]
            case "cmd": return [[Core.tr("ui.ric_esegui"), false], [Core.tr("ui.ric_nel_terminale"), true]]
            case "calc": return [[Core.tr("ui.ric_copia"), false]]
            case "file": return [[Core.tr("ui.ric_apri"), false], [Core.tr("ui.ric_apri_cartella"), true]]
            case "win": return [[Core.tr("ui.ric_attiva_finestra"), false]]
            case "host": return [[Core.tr("ui.ric_connetti"), false]]
            case "set": return [[Core.tr("ui.ric_apri"), false]]
            case "cal": return [[Core.tr("ui.ric_apri_calendario"), false]]
            }
            return []
        }
        Column {
            id: testa
            width: parent.width
            // su schermi piccoli si taglia, senza finire sotto i pulsanti
            height: Math.min(implicitHeight, an.height - azioni.height - 12)
            clip: true
            spacing: 6
            Row {
                spacing: 12
                IconaVoce { v: an.v; lato: 48; anchors.verticalCenter: parent.verticalCenter }
                Column {
                    anchors.verticalCenter: parent.verticalCenter
                    width: an.width - 60
                    Text {
                        width: parent.width
                        wrapMode: Text.Wrap
                        maximumLineCount: 3
                        elide: Text.ElideRight
                        text: an.v ? (an.tipo === "calc" ? an.v.sotto + " " + an.v.titolo : an.v.titolo) : ""
                        color: Core.c.text
                        font.family: Core.car(an.tipo === "calc" ? 22 : 16, "menu", an.tipo === "cmd" || an.tipo === "calc" ? "text" : "titles")
                        font.pixelSize: Core.px(an.tipo === "calc" ? 22 : 16, "menu", an.tipo === "cmd" || an.tipo === "calc" ? "text" : "titles")
                        font.hintingPreference: Core.nitido(an.tipo === "calc" ? 22 : 16, "menu", an.tipo === "cmd" || an.tipo === "calc" ? "text" : "titles")
                        font.letterSpacing: Core.passo(an.tipo === "calc" ? 22 : 16, "menu", an.tipo === "cmd" || an.tipo === "calc" ? "text" : "titles"); font.weight: Font.DemiBold
                    }
                    Text {
                        width: parent.width
                        elide: Text.ElideRight
                        text: an.v ? (an.tipo === "app" ? (an.v.dati.genericName || "") : (an.tipo === "calc" ? Core.tr("ui.ric_tipo_calc") : ric.nomeTipo(an.tipo))) : ""
                        color: Core.c.accent
                        font.family: Core.car(12, "menu", "titles"); font.pixelSize: Core.px(12, "menu", "titles"); font.hintingPreference: Core.nitido(12, "menu", "titles"); font.letterSpacing: Core.passo(12, "menu", "titles")
                    }
                }
            }
            Item { width: 1; height: 4 }
            Repeater {
                model: an.info.filter(x => x[1])
                Column {
                    required property var modelData
                    width: testa.width
                    Text { visible: modelData[0] !== ""; text: modelData[0]; color: Core.c.dim_text; font.family: Core.car(10, "menu", "titles"); font.pixelSize: Core.px(10, "menu", "titles"); font.hintingPreference: Core.nitido(10, "menu", "titles"); font.letterSpacing: Core.passo(10, "menu", "titles", 1) }
                    Text {
                        width: parent.width
                        wrapMode: Text.WrapAnywhere
                        maximumLineCount: 3
                        elide: Text.ElideRight
                        text: modelData[1]
                        color: Core.c.text
                        font.family: Core.car(12, "menu", "text"); font.pixelSize: Core.px(12, "menu", "text"); font.hintingPreference: Core.nitido(12, "menu", "text"); font.letterSpacing: Core.passo(12, "menu", "text")
                    }
                }
            }
            // azioni del .desktop
            Flow {
                visible: an.tipo === "app" && (an.v.dati.actions || []).length > 0
                width: testa.width
                spacing: 6
                Repeater {
                    model: an.tipo === "app" ? (an.v.dati.actions || []).slice(0, 6) : []
                    Pulsante {
                        required property var modelData
                        implicitHeight: Core.alto(24, "menu"); dimensione: 11; contorno: true
                        testo: modelData.name
                        onPremuto: { const e = an.v.dati; ric.chiudi(); Core.lanciaApp(e, modelData.id) }
                    }
                }
            }
        }
        // contenuto del file: immagine, testo, voci della cartella
        Item {
            id: corpo
            anchors { left: parent.left; right: parent.right; top: testa.bottom; topMargin: 12; bottom: azioni.top; bottomMargin: 12 }
            clip: true
            visible: an.tipo === "file" && an.dati !== null
            Image {
                anchors.fill: parent
                visible: an.dati !== null && an.dati.image === true
                source: visible ? Core.urlDi(an.dati.path) : ""
                fillMode: Image.PreserveAspectFit
                asynchronous: true
                sourceSize: Qt.size(640, 640)
            }
            Rectangle {
                anchors.fill: parent
                visible: an.dati !== null && (!!an.dati.text || (an.dati.entries || []).length > 0)
                color: Core.c.background
                border.width: 1; border.color: Core.c.inactive_line
                Text {
                    anchors { fill: parent; margins: 8 }
                    text: an.dati ? (an.dati.text || (an.dati.entries || []).join("\n") + ((an.dati.count || 0) > (an.dati.entries || []).length ? "\n…" : "")) : ""
                    textFormat: Text.PlainText
                    color: Core.c.dim_text
                    font.family: Core.car(11, "menu", "text"); font.pixelSize: Core.px(11, "menu", "text"); font.hintingPreference: Core.nitido(11, "menu", "text"); font.letterSpacing: Core.passo(11, "menu", "text")
                    wrapMode: Text.NoWrap
                    elide: Text.ElideRight
                }
            }
        }
        Row {
            id: azioni
            anchors { left: parent.left; bottom: parent.bottom }
            spacing: 8
            Repeater {
                model: an.pulsanti
                Pulsante {
                    required property var modelData
                    required property int index
                    implicitHeight: Core.alto(30, "menu"); dimensione: 12
                    accento: index === 0
                    contorno: index !== 0
                    testo: modelData[0] + (index === 0 ? "  ⏎" : "  ⇧⏎")
                    onPremuto: an.azione(modelData[1])
                }
            }
        }
    }
}
