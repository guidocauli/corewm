// Monarch — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Scenari: elenco (in esecuzione, all'avvio, scorciatoia), avvia, passa a,
// termina; editor con la mappa dei monitor e degli spazi (le finestre del
// passo scelto si spostano e si ridimensionano trascinandole) e la lista dei
// passi: app, comando, host dell'inventario (anche un gruppo), pausa; per
// ognuno spazio, monitor, tessera/fluttuante/massimizzata, larghezza,
// attesa. Si salva in scenarios.local.toml (corewmctl scenario-put).
import QtQuick
import Quickshell

Item {
    id: pag
    property string scelto: ""
    function apriCon(o) { if (o.scenario) apri(o.scenario) }
    readonly property var briciole: scelto ? [scelto] : []
    function vaiBriciola(i) { }
    // bozza: lo scenario in modifica (copia), con i passi già scomposti
    property var bozza: null
    property string nomeOriginale: ""
    property bool modificata: false
    property int passo: -1
    property int spazio: 1

    Component.onCompleted: { Core.caricaScenari(); Core.caricaUscite() }

    // --- posto: "monitor=DP-1, floating, width=0.5, height=0.4, x=0.1, y=0.2, maximized"
    function scomponi(p) {
        const out = { monitor: "", modo: "tile", larghezza: 0, altezza: 0, x: -1, y: -1 }
        for (const parte of String(p || "").split(",").map(x => x.trim()).filter(x => x)) {
            const i = parte.indexOf("=")
            const k = i > 0 ? parte.slice(0, i).trim() : parte, v = i > 0 ? parte.slice(i + 1).trim() : ""
            const f = () => { let n = parseFloat(v); if (n > 1) n /= 100; return isNaN(n) ? 0 : n }
            if (k === "monitor" || k === "output") out.monitor = v
            else if (k === "floating" || k === "float") out.modo = v === "false" || v === "no" ? "tile" : "floating"
            else if (k === "tile") out.modo = "tile"
            else if (k === "maximized") out.modo = "maximized"
            else if (k === "width") out.larghezza = f()
            else if (k === "height") out.altezza = f()
            else if (k === "x") out.x = f()
            else if (k === "y") out.y = f()
        }
        return out
    }
    function componi(q) {
        const l = []
        const n = x => String(Math.round(x * 1000) / 1000)
        if (q.monitor) l.push("monitor=" + q.monitor)
        if (q.modo === "floating") {
            l.push("floating")
            if (q.larghezza > 0) l.push("width=" + n(q.larghezza))
            if (q.altezza > 0) l.push("height=" + n(q.altezza))
            if (q.x >= 0) l.push("x=" + n(q.x))
            if (q.y >= 0) l.push("y=" + n(q.y))
        } else {
            if (q.modo === "maximized") l.push("maximized")
            if (q.larghezza > 0) l.push("width=" + n(q.larghezza))
        }
        return l.join(", ")
    }
    // tipo di un passo: app (corewmctl launch), host, pausa, comando
    function tipo(s) {
        if (s.host) return "host"
        if (!s.exec && s.wait === "seconds") return "pause"
        if (/(^|\/)corewmctl launch /.test(s.exec || "")) return "app"
        return "command"
    }
    function appDi(s) { const m = /launch\s+(\S+)/.exec(s.exec || ""); return m ? m[1] : "" }
    function voceApp(id) { return DesktopEntries.applications.values.find(e => String(e.id).replace(/\.desktop$/, "") === id) || null }
    function titolo(s) {
        switch (tipo(s)) {
        case "host": return "⇄ " + s.host
        case "pause": return "⏱ " + (s.seconds || 1) + " s"
        case "app": { const e = voceApp(appDi(s)); return e ? e.name : appDi(s) }
        }
        return "> " + (s.exec || "")
    }

    function apri(nome) {
        const s = Core.scenari.find(x => x.name === nome)
        scelto = nome
        if (!s) { bozza = null; return }
        bozza = JSON.parse(JSON.stringify({ name: s.name, description: s.description || "", autostart: !!s.autostart,
            shortcut: s.shortcut || "", output: s.output || "", steps: s.steps || [], local: s.local }))
        nomeOriginale = s.name
        modificata = false
        passo = bozza.steps.length ? 0 : -1
        const w = bozza.steps.length ? parseInt(bozza.steps[0].workspace) : 0
        spazio = w > 0 ? w : 1
    }
    function nuovo() {
        let n = Core.tr("ui.mo_sc_nuovo_nome"), k = 2
        while (Core.scenari.some(x => x.name.toLowerCase() === n.toLowerCase())) n = Core.tr("ui.mo_sc_nuovo_nome") + " " + k++
        bozza = { name: n, description: "", autostart: false, shortcut: "", output: "", steps: [], local: true }
        nomeOriginale = ""
        scelto = ""
        modificata = true
        passo = -1
    }
    // cambia la bozza (un campo dello scenario o di un passo) e la ridisegna
    function cambia(campo, valore) { const b = Object.assign({}, bozza); b[campo] = valore; bozza = b; modificata = true }
    function cambiaPasso(i, campi) {
        const l = bozza.steps.slice()
        l[i] = Object.assign({}, l[i], campi)
        for (const k in l[i]) if (l[i][k] === "" || l[i][k] === 0 || l[i][k] === undefined) delete l[i][k]
        cambia("steps", l)
    }
    function cambiaPosto(i, campi) {
        const q = Object.assign(scomponi(bozza.steps[i].placement), campi)
        cambiaPasso(i, { placement: componi(q) })
    }
    function aggiungiPasso(t) {
        const s = { workspace: String(spazio) }
        if (t === "pause") { delete s.workspace; s.wait = "seconds"; s.seconds = 2 }
        else if (t === "command") s.exec = ""
        else if (t === "app") { s.exec = "corewmctl launch "; s.wait = "window" }
        else if (t === "host") { s.host = Core.hosts.length ? Core.hosts[0].name : "" }
        const l = bozza.steps.concat([s])
        cambia("steps", l)
        passo = l.length - 1
    }
    function sposta(i, d) {
        const j = i + d
        if (j < 0 || j >= bozza.steps.length) return
        const l = bozza.steps.slice()
        const x = l[i]; l[i] = l[j]; l[j] = x
        cambia("steps", l)
        passo = j
    }
    function togli(i) {
        const l = bozza.steps.slice()
        l.splice(i, 1)
        cambia("steps", l)
        passo = Math.min(passo, l.length - 1)
    }
    function salva(poi) {
        if (!bozza || !bozza.name.trim()) { Core.errore = Core.tr("ui.mo_sc_nome_obbligatorio"); return }
        const s = { name: bozza.name.trim(), description: bozza.description, autostart: bozza.autostart,
            shortcut: bozza.shortcut.trim(), output: bozza.output, steps: bozza.steps }
        Core.esegui(["--json", "scenario-put", JSON.stringify(s)].concat(nomeOriginale ? [nomeOriginale] : []), codice => {
            if (codice !== 0) return
            modificata = false
            nomeOriginale = s.name
            scelto = s.name
            Core.caricaScenari()
            if (poi) poi()
        })
    }

    // --- elenco degli scenari ---
    Column {
        id: colElenco
        width: 250
        height: parent.height
        spacing: 8
        Titoletto { width: parent.width; testo: "ui.mo_sez_scenari" }
        ListView {
            BarraScorrimento {}
            id: elenco
            width: parent.width
            height: parent.height - 160
            clip: true
            spacing: 4
            model: Core.scenari
            delegate: Smussato {
                id: vs
                required property var modelData
                width: elenco.width; height: Core.alto(44)
                smusso: 6
                riempimento: pag.scelto === modelData.name ? Core.alfa(Core.c.accent, 0.2) : Core.c.surface
                linea: modelData.running > 0 ? Core.c.accent : Core.c.inactive_line
                Text {
                    x: 10; y: 5
                    width: parent.width - 20; elide: Text.ElideRight
                    text: (vs.modelData.running > 0 ? "▶ " : "") + vs.modelData.name
                    color: vs.modelData.running > 0 ? Core.c.accent : Core.c.text
                    font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles"); font.bold: true
                }
                Text {
                    x: 10; y: 24
                    width: parent.width - 20; elide: Text.ElideRight
                    text: [Core.tr("ui.mo_sc_passi", (vs.modelData.steps || []).length),
                           vs.modelData.running > 0 ? Core.tr("ui.mo_sc_finestre", vs.modelData.running) : "",
                           vs.modelData.autostart ? Core.tr("ui.mo_sc_avvio") : "", vs.modelData.shortcut || "",
                           vs.modelData.output ? "⎚ " + vs.modelData.output : ""].filter(x => x).join(" · ")
                    color: Core.c.dim_text
                    font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
                }
                MouseArea { anchors.fill: parent; onClicked: pag.apri(vs.modelData.name) }
            }
        }
        Flow {
            width: parent.width
            spacing: 6
            Pulsante { implicitHeight: Core.alto(28); dimensione: 11; testo: Core.tr("ui.mo_sc_nuovo"); onPremuto: pag.nuovo() }
            Pulsante {
                implicitHeight: Core.alto(28); dimensione: 11
                testo: Core.tr("ui.mo_sc_da_attuale")
                onPremuto: {
                    let n = Core.tr("ui.mo_sc_disposizione"), k = 2
                    while (Core.scenari.some(x => x.name.toLowerCase() === n.toLowerCase())) n = Core.tr("ui.mo_sc_disposizione") + " " + k++
                    Core.esegui(["--json", "scenario-save", n], c => { if (c === 0) { Core.caricaScenari(); pag.scelto = n; attesaApri.restart() } })
                }
            }
        }
        Flow {
            width: parent.width
            spacing: 6
            readonly property var s: Core.scenari.find(x => x.name === pag.scelto) || null
            opacity: s ? 1 : 0.4
            Pulsante { implicitHeight: Core.alto(28); dimensione: 11; accento: true; testo: Core.tr("ui.mo_sc_avvia"); onPremuto: if (pag.scelto) Core.esegui(["scenario", pag.scelto], () => Core.caricaScenari()) }
            Pulsante { implicitHeight: Core.alto(28); dimensione: 11; testo: Core.tr("ui.mo_sc_passa"); onPremuto: if (pag.scelto) Core.esegui(["scenario-switch", pag.scelto], () => Core.caricaScenari()) }
            Pulsante { implicitHeight: Core.alto(28); dimensione: 11; colore: Core.c.critical; contorno: true; testo: Core.tr("ui.mo_sc_termina"); onPremuto: if (pag.scelto) Core.esegui(["scenario-stop", pag.scelto], () => Core.caricaScenari()) }
        }
    }
    // dopo «dalla disposizione attuale»: si apre quando l'elenco è aggiornato
    Timer { id: attesaApri; interval: 600; onTriggered: pag.apri(pag.scelto) }

    // --- editor ---
    Text {
        anchors.centerIn: editor
        visible: !pag.bozza
        text: Core.tr("ui.mo_sc_scegli")
        color: Core.c.dim_text
        font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
    }
    Flickable {
        BarraScorrimento {}
        id: editor
        anchors { left: colElenco.right; leftMargin: 20; right: parent.right; top: parent.top; bottom: piede.top; bottomMargin: 8 }
        contentHeight: colEd.height
        clip: true
        boundsBehavior: Flickable.StopAtBounds
        visible: !!pag.bozza
        Column {
            id: colEd
            width: editor.width
            spacing: 10
            // --- intestazione ---
            Row {
                spacing: 10
                CampoTesto {
                    width: 260; etichetta: Core.tr("ui.campo_nome")
                    readonly property string v: pag.bozza ? pag.bozza.name : ""
                    onVChanged: if (testo !== v) testo = v
                    onModificato: if (pag.bozza && testo !== pag.bozza.name) pag.cambia("name", testo)
                }
                CampoTesto {
                    width: colEd.width - 270; etichetta: Core.tr("ui.mo_sc_descrizione"); mono: false
                    readonly property string v: pag.bozza ? pag.bozza.description : ""
                    onVChanged: if (testo !== v) testo = v
                    onModificato: if (pag.bozza && testo !== pag.bozza.description) pag.cambia("description", testo)
                }
            }
            Row {
                spacing: 16
                Interruttore {
                    anchors.verticalCenter: parent.verticalCenter
                    testo: Core.tr("ui.mo_sc_all_avvio")
                    acceso: !!pag.bozza && pag.bozza.autostart
                    onCambiato: v => pag.cambia("autostart", v)
                }
                CampoTesto {
                    width: 170; etichetta: Core.tr("ui.mo_sc_scorciatoia")
                    readonly property string v: pag.bozza ? pag.bozza.shortcut : ""
                    onVChanged: if (testo !== v) testo = v
                    onModificato: if (pag.bozza && testo !== pag.bozza.shortcut) pag.cambia("shortcut", testo)
                }
                Column {
                    spacing: 5
                    Text { text: Core.tr("ui.mo_sc_al_monitor"); color: Core.c.dim_text; font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2) }
                    Tendina {
                        width: 220; latoIcona: 0
                        valore: pag.bozza ? pag.bozza.output : ""
                        voci: [{ id: "", text: Core.tr("ui.mo_sc_nessuno") }].concat(Core.uscite.map(o => ({ id: o.name, text: o.name, dettaglio: o.description })))
                        onScelto: v => pag.cambia("output", v)
                    }
                }
            }

            // --- mappa: monitor e spazio ---
            Row {
                spacing: 6
                Text { anchors.verticalCenter: parent.verticalCenter; text: Core.tr("ui.mo_sc_spazio"); color: Core.c.dim_text; font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2) }
                Repeater {
                    model: 7
                    Pulsante {
                        required property int index
                        readonly property int n: (pag.bozza ? pag.bozza.steps : []).filter(s => parseInt(s.workspace) === index + 1).length
                        implicitHeight: Core.alto(26); implicitWidth: 52; dimensione: 11
                        accento: pag.spazio === index + 1
                        testo: (index + 1) + (n ? " · " + n : "")
                        onPremuto: pag.spazio = index + 1
                    }
                }
            }
            Mappa {
                width: colEd.width
                height: 260
                pagina: pag
            }

            // --- passi ---
            Row {
                spacing: 6
                Titoletto { width: 120; testo: "ui.mo_sc_passi_titolo" }
                Pulsante { implicitHeight: Core.alto(26); dimensione: 11; testo: "+ " + Core.tr("ui.mo_sc_tipo_app"); onPremuto: pag.aggiungiPasso("app") }
                Pulsante { implicitHeight: Core.alto(26); dimensione: 11; testo: "+ " + Core.tr("ui.mo_sc_tipo_host"); onPremuto: pag.aggiungiPasso("host") }
                Pulsante { implicitHeight: Core.alto(26); dimensione: 11; testo: "+ " + Core.tr("ui.mo_sc_tipo_comando"); onPremuto: pag.aggiungiPasso("command") }
                Pulsante { implicitHeight: Core.alto(26); dimensione: 11; testo: "+ " + Core.tr("ui.mo_sc_tipo_pausa"); onPremuto: pag.aggiungiPasso("pause") }
            }
            Repeater {
                model: pag.bozza ? pag.bozza.steps : []
                Smussato {
                    id: rp
                    required property var modelData
                    required property int index
                    readonly property var q: pag.scomponi(modelData.placement)
                    width: colEd.width; height: Core.alto(32)
                    smusso: 5
                    riempimento: pag.passo === index ? Core.alfa(Core.c.accent, 0.18) : Core.c.surface
                    linea: pag.passo === index ? Core.c.accent : Core.c.inactive_line
                    Text {
                        x: 10; anchors.verticalCenter: parent.verticalCenter
                        width: parent.width - 330; elide: Text.ElideRight
                        text: (rp.index + 1) + ".  " + pag.titolo(rp.modelData)
                        color: Core.c.text
                        font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                    }
                    Text {
                        anchors { right: comandiRiga.left; rightMargin: 12; verticalCenter: parent.verticalCenter }
                        text: pag.tipo(rp.modelData) === "pause" ? "" : [rp.modelData.workspace ? Core.tr("ui.mo_sc_sp", rp.modelData.workspace) : Core.tr("ui.mo_sc_sp_attuale"),
                               rp.q.monitor || "", Core.tr("ui.mo_sc_modo_" + rp.q.modo),
                               rp.modelData.wait && rp.modelData.wait !== "seconds" ? Core.tr("ui.mo_sc_attende", Core.tr("ui.mo_sc_att_" + rp.modelData.wait)) : ""].filter(x => x).join(" · ")
                        color: Core.c.dim_text
                        font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
                    }
                    MouseArea { anchors.fill: parent; onClicked: { pag.passo = rp.index; const w = parseInt(rp.modelData.workspace); if (w > 0) pag.spazio = w } }
                    Row {
                        id: comandiRiga
                        anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                        spacing: 4
                        Pulsante { implicitHeight: Core.alto(24); implicitWidth: 30; dimensione: 11; testo: "↑"; onPremuto: pag.sposta(rp.index, -1) }
                        Pulsante { implicitHeight: Core.alto(24); implicitWidth: 30; dimensione: 11; testo: "↓"; onPremuto: pag.sposta(rp.index, 1) }
                        Pulsante { implicitHeight: Core.alto(24); implicitWidth: 30; dimensione: 11; colore: Core.c.critical; testo: "✕"; onPremuto: pag.togli(rp.index) }
                    }
                }
            }
            EditorPasso {
                width: colEd.width
                pagina: pag
                visible: !!pag.bozza && pag.passo >= 0 && pag.passo < pag.bozza.steps.length
            }
        }
    }

    // --- salvataggio ---
    Row {
        id: piede
        anchors { left: editor.left; bottom: parent.bottom }
        spacing: 8
        visible: !!pag.bozza
        Pulsante { implicitHeight: Core.alto(30); dimensione: 12; accento: pag.modificata; testo: Core.tr("ui.mo_salva"); onPremuto: pag.salva() }
        Pulsante { implicitHeight: Core.alto(30); dimensione: 12; testo: Core.tr("ui.mo_sc_salva_prova"); onPremuto: pag.salva(() => Core.esegui(["scenario", pag.bozza.name], () => Core.caricaScenari())) }
        Pulsante { implicitHeight: Core.alto(30); dimensione: 12; contorno: true; testo: Core.tr("ui.mo_sc_annulla"); onPremuto: if (pag.nomeOriginale) pag.apri(pag.nomeOriginale); else pag.bozza = null }
        Pulsante {
            implicitHeight: Core.alto(30); dimensione: 12
            visible: !!pag.bozza && pag.bozza.local && pag.nomeOriginale !== ""
            colore: Core.c.critical; contorno: true
            testo: Core.tr("ui.mo_sc_elimina")
            onPremuto: Core.esegui(["--json", "scenario-del", pag.nomeOriginale], () => { pag.bozza = null; pag.scelto = ""; Core.caricaScenari() })
        }
        Text {
            anchors.verticalCenter: parent.verticalCenter
            visible: !!pag.bozza && !pag.bozza.local && pag.nomeOriginale !== ""
            text: Core.tr("ui.mo_sc_scritto_a_mano")
            color: Core.c.dim_text
            font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
        }
    }
}
