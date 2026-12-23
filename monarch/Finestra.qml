// Monarch — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// La finestra di Monarch: sezioni a sinistra con un riassunto dal vivo,
// la pagina a destra con le briciole in testa, in basso gli errori.
// Navigazione: Alt+← Alt+→ (cronologia), Esc (dal dettaglio alla sezione),
// Ctrl+K (vai a…); i collegamenti tra le sezioni passano da Core.naviga.
import QtQuick

Item {
    id: fin
    property string sezione: "system"
    // il dettaglio aperto nella sezione: { spazio: "/home" } (analisi dello spazio)
    property var dettaglio: null
    focus: true

    // --- navigazione ---------------------------------------------------------------------
    function vai(s, d, opzioni) {
        sezione = s
        dettaglio = d || null
        if (opzioni) Qt.callLater(() => { const it = s === "logs" ? registri.item : pagina.item; if (it && it.apriCon) it.apriCon(opzioni) })
        segna()
    }
    readonly property var paginaAttiva: sezione === "logs" ? registri.item : dettaglio && dettaglio.spazio !== undefined ? spazio.item : pagina.item
    function segna() {
        const it = paginaAttiva
        cron.segna({ s: sezione, d: dettaglio, st: it && it.stato !== undefined ? it.stato : null })
    }
    onSezioneChanged: { if (sezione === "logs") registri.active = true; if (!cron.ripristino) Qt.callLater(segna) }
    Component.onCompleted: if (sezione === "logs") registri.active = true
    Cronologia {
        id: cron
        onVai: l => {
            fin.sezione = l.s
            fin.dettaglio = l.d
            // la pagina è già caricata (il Loader carica subito): si ripristina
            // ora, mentre la cronologia non segna
            const it = fin.paginaAttiva
            if (it && it.ripristina && l.st) it.ripristina(l.st)
        }
    }
    Connections {
        target: Core
        function onNaviga(s, d, opzioni) { fin.vai(s, d, opzioni) }
    }
    Shortcut { sequence: "Alt+Left"; onActivated: cron.indietro() }
    Shortcut { sequence: "Alt+Right"; onActivated: cron.avanti() }
    Shortcut { sequence: "Ctrl+K"; onActivated: vaiA.apri(fin.mete()) }

    // le briciole: la sezione, poi quelle della pagina (o del dettaglio)
    readonly property string nomeSezione: { const x = sezioni.find(v => v.id === sezione); return x ? Core.tr(x.key) : "" }
    readonly property var briciole: {
        const it = paginaAttiva
        const dopo = it && it.briciole ? it.briciole : []
        if (dettaglio && dettaglio.spazio !== undefined) return [nomeSezione, Core.tr("ui.mo_filesystem")].concat(dopo)
        return [nomeSezione].concat(dopo)
    }
    function vaiBriciola(i) {
        const conDett = dettaglio && dettaglio.spazio !== undefined
        if (i === 0 || (conDett && i === 1)) { if (dettaglio) vai(sezione, null); else if (pagina.item && pagina.item.vaiBriciola) pagina.item.vaiBriciola(-1); return }
        const it = paginaAttiva
        if (it && it.vaiBriciola) it.vaiBriciola(i - (conDett ? 2 : 1))
    }

    // vai a…: sezioni, file system da analizzare, processi, host, scenari
    function mete() {
        const r = []
        for (const x of sezioni) r.push({ tipo: Core.tr("ui.mo_meta_sezione"), testo: Core.tr(x.key), azione: () => fin.vai(x.id, null) })
        r.push({ tipo: Core.tr("ui.mo_meta_monitora"), testo: Core.tr("ui.mo_questa_macchina"), azione: () => Core.scegliHost("") })
        for (const h of Core.hostSsh) r.push({ tipo: Core.tr("ui.mo_meta_monitora"), testo: h.name, azione: () => { Core.scegliHost(h.name); fin.vai("system", null) } })
        for (const f of (Core.sys && !Core.host ? Core.sys.filesystems : []))
            r.push({ tipo: Core.tr("ui.mo_meta_spazio"), testo: f.mount, azione: () => fin.vai("system", { spazio: f.mount }) })
        const visti = {}
        for (const p of (Core.sys && Core.sys.processes ? Core.sys.processes : []).slice().sort((a, b) => b.cpu - a.cpu)) {
            if (visti[p.name]) continue
            visti[p.name] = true
            r.push({ tipo: Core.tr("ui.mo_meta_processo"), testo: p.name, azione: () => fin.vai("processes", null, { filtro: p.name }) })
            if (Object.keys(visti).length >= 60) break
        }
        for (const h of Core.hosts) r.push({ tipo: Core.tr("ui.mo_meta_host"), testo: h.name || h.alias || h.host || "", azione: () => fin.vai("inventory", null, { host: h.name }) })
        for (const s of Core.scenari) r.push({ tipo: Core.tr("ui.mo_meta_scenario"), testo: s.name || s.title || "", azione: () => fin.vai("scenarios", null, { scenario: s.name }) })
        return r.filter(x => x.testo)
    }

    readonly property var sezioni: [
        { id: "system", key: "ui.mo_sez_sistema" },
        { id: "processes", key: "ui.mo_sez_processi" },
        { id: "services", key: "ui.mo_sez_servizi" },
        { id: "sensors", key: "ui.mo_sez_sensori" },
        { id: "logs", key: "ui.mo_sez_log" },
        { id: "inventory", key: "ui.mo_sez_inventario" },
        { id: "scenarios", key: "ui.mo_sez_scenari" }
    ]
    readonly property var file: ({ system: "PaginaSistema.qml", processes: "PaginaProcessi.qml", services: "PaginaServizi.qml",
        sensors: "PaginaSensori.qml", inventory: "PaginaInventario.qml", scenarios: "PaginaScenari.qml" })
    // riassunto accanto alla voce
    function riassunto(id) {
        const s = Core.sys
        if (!s) return ""
        switch (id) {
        case "system": return Core.percento(s.cpu.total) + " · " + Core.percento(s.memory.total ? 100 * s.memory.used / s.memory.total : 0)
        case "processes": return String(s.processes_total)
        case "sensors": {
            const t = (s.sensors || []).filter(x => x.kind === "temp").map(x => x.value)
            return t.length ? Math.round(Math.max.apply(null, t)) + "°" : ""
        }
        case "logs": return registri.item && registri.item.accesi ? "● " + registri.item.accesi : ""
        case "inventory": return String(Core.hosts.length)
        case "scenarios": {
            const n = Core.scenari.filter(x => x.running > 0).length
            return n ? "▶ " + n : String(Core.scenari.length)
        }
        }
        return ""
    }

    // l'elenco delle macchine, per il menu e per la barra delle finestre strette
    readonly property var macchine: [{ id: "", text: Core.tr("ui.mo_questa_macchina"), icon: "computer" }].concat(Core.hostSsh.map(h => ({ id: h.name, text: h.name, icon: "utilities-terminal" })),
        Core.host && !Core.hostSsh.some(h => h.name === Core.host) ? [{ id: Core.host, text: Core.host, icon: "utilities-terminal" }] : [])
    // finestra stretta: al posto del menu, due tendine in alto
    readonly property bool stretta: width > 0 && width < 640
    Row {
        id: barra
        visible: fin.stretta
        x: 16; y: 12; z: 6
        width: fin.width - 32
        spacing: 8
        Tendina { width: (barra.width - 8) / 2; height: Core.alto(30); voci: fin.sezioni.map(s => ({ id: s.id, text: Core.tr(s.key) })); valore: fin.sezione; onScelto: s => fin.vai(s, null) }
        Tendina { width: (barra.width - 8) / 2; height: Core.alto(30); voci: fin.macchine; valore: Core.host; onScelto: n => Core.scegliHost(n) }
    }

    Column {
        id: menu
        visible: !fin.stretta
        x: 16; y: 18
        width: 200
        spacing: 4
        Text {
            text: "MONARCH"
            color: Core.c.accent
            font.family: Core.car(20, "titles"); font.pixelSize: Core.px(20, "titles"); font.hintingPreference: Core.nitido(20, "titles"); font.letterSpacing: Core.passo(20, "titles", "", 5); font.weight: Font.Bold
            bottomPadding: 2
        }
        Text {
            width: menu.width
            wrapMode: Text.WordWrap
            text: Core.sys ? Core.sys.host + " · " + Core.sys.kernel + " · " + Core.tr("ui.mo_acceso_da", Core.durata(Core.sys.uptime))
                : Core.erroreSys ? Core.tr("ui.mo_host_giu", Core.host) : Core.host ? Core.tr("ui.mo_host_connessione", Core.host) : ""
            color: Core.erroreSys ? Core.c.critical : Core.c.dim_text
            font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
            bottomPadding: 6
        }
        // la macchina che si guarda
        Rectangle {
            width: menu.width; height: sceltaHost.height
            color: "transparent"
            Tendina {
                id: sceltaHost
                width: parent.width; height: Core.alto(32)
                voci: fin.macchine
                valore: Core.host
                larghezzaElenco: 260
                onScelto: n => Core.scegliHost(n)
            }
            // il colore dell'ambiente dell'host, come il contorno delle finestre
            Rectangle { visible: Core.host !== ""; anchors { left: parent.left; bottom: parent.bottom } width: 4; height: parent.height; color: Core.coloreHost }
        }
        Item { width: 1; height: 6 }
        Repeater {
            model: fin.sezioni
            Item {
                id: voce
                required property var modelData
                readonly property bool attiva: fin.sezione === modelData.id
                width: menu.width; height: Core.alto(32)
                Etichetta {
                    anchors.fill: parent
                    fondo: voce.attiva ? Core.c.accent : (area.containsMouse ? Core.alfa(Core.c.accent, 0.2) : Core.c.panel)
                    colore: voce.attiva ? Core.c.background : Core.c.text
                    testo: Core.tr(voce.modelData.key)
                    dimensione: 14
                }
                Text {
                    anchors { right: parent.right; rightMargin: 22; verticalCenter: parent.verticalCenter }
                    text: (Core.giro, Core.scenari, Core.hosts, fin.riassunto(voce.modelData.id))
                    color: voce.attiva ? Core.c.background : Core.c.dim_text
                    font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
                }
                MouseArea {
                    id: area
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onClicked: fin.vai(voce.modelData.id, null)
                }
            }
        }
    }

    Briciole {
        id: briciole
        anchors { left: fin.stretta ? parent.left : menu.right; leftMargin: fin.stretta ? 16 : 24; right: parent.right; rightMargin: fin.stretta ? 16 : 24; top: fin.stretta ? barra.bottom : parent.top; topMargin: fin.stretta ? 6 : 14 }
        height: Core.alto(28)
        cronologia: cron
        voci: fin.briciole
        onScelto: i => fin.vaiBriciola(i)
    }
    Item {
        id: contenuto
        anchors { left: briciole.left; right: briciole.right; top: briciole.bottom; topMargin: 10; bottom: stato.top; bottomMargin: 8 }
        Loader {
            id: pagina
            anchors.fill: parent
            visible: fin.sezione !== "logs" && !(fin.dettaglio && fin.dettaglio.spazio !== undefined)
            source: fin.sezione === "logs" ? "" : fin.file[fin.sezione] || fin.file.system
            onLoaded: if (item.spostato) item.spostato.connect(fin.segna)
        }
        // i log restano aperti passando alle altre sezioni
        Loader {
            id: registri
            anchors.fill: parent
            active: false
            visible: fin.sezione === "logs"
            source: "PaginaLog.qml"
        }
        // l'analisi dello spazio resta viva (con l'albero in memoria) tornando indietro
        Loader {
            id: spazio
            anchors.fill: parent
            active: false
            visible: !!fin.dettaglio && fin.dettaglio.spazio !== undefined
            source: "PaginaSpazio.qml"
            onLoaded: item.spostato.connect(fin.segna)
        }
    }
    onDettaglioChanged: {
        if (!dettaglio || dettaglio.spazio === undefined) return
        spazio.active = true
        if (!spazio.item) return
        if (dettaglio.spazio && spazio.item.radice !== dettaglio.spazio && spazio.item.analizzata !== dettaglio.spazio) spazio.item.radice = dettaglio.spazio
        spazio.item.forceActiveFocus()
    }
    VaiA { id: vaiA; z: 50 }
    Dialogo { id: dialogo; anchors.fill: parent; z: 60 }
    Connections {
        target: Core
        function onPasswordServe(h, sbagliata, fatto, testo) { dialogo.password(h, sbagliata, fatto, testo) }
        function onConfermaServe(testo, fatto) { dialogo.conferma(testo, fatto) }
    }
    Connections { target: Core; function onVaiAChiesto() { if (!vaiA.visible) vaiA.apri(fin.mete()) } }

    Item {
        id: stato
        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; leftMargin: 16; rightMargin: 16; bottomMargin: 10 }
        height: Core.alto(26)
        Rectangle { anchors { left: parent.left; right: parent.right; top: parent.top } height: 1; color: Core.c.inactive_line }
        Text {
            anchors { left: parent.left; leftMargin: fin.stretta ? 0 : 224; right: parent.right; verticalCenter: parent.verticalCenter; verticalCenterOffset: 3 }
            elide: Text.ElideRight
            text: Core.errore || (fin.sezione !== "system" && fin.sezione !== "logs" ? Core.erroreSys : "")
            color: Core.c.critical
            font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
            MouseArea { anchors.fill: parent; onClicked: Core.errore = "" }
        }
    }
}
