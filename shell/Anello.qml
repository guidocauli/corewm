// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Anello lanciatore: sei spicchi trapezoidali con fessura costante, righe
// secondarie a destra, ricerca unica in basso.
import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Wayland
import "Calcolo.js" as Calcolo

Rectangle {

    id: anello
    // pannello della finestra unica dei pannelli a comparsa (Sovrapposizione.qml):
    // misura fissa dello schermo, così all'apertura non si ridispone nulla
    property var schermo: null
    width: schermo ? schermo.width : 1920
    height: schermo ? schermo.height : 1080
    visible: anello.aperto
    readonly property bool aperto: Core.anelloAperto
    color: anello.aperto ? Core.alfa(Core.c.background, 0.72) : "transparent"

    // Spicchi: indice = lato dell'esagono a partire dall'alto, in senso orario.
    // Sopra le azioni a icone (App, Sistema, Impostazioni), sotto gli elenchi
    // da leggere (Host, Scenari, File recenti). Ogni spicchio è anche un
    // pulsante: il clic fa la sua azione principale.
    readonly property var spicchi: [
        { id: "app",          key: "ui.spicchio_app",          tasto: "W" },
        { id: "system",      key: "ui.spicchio_sistema",      tasto: "E" },
        { id: "host",         key: "ui.spicchio_host",         tasto: "D" },
        { id: "scenarios",      key: "ui.spicchio_scenari",      tasto: "S" },
        { id: "file",         key: "ui.spicchio_file",         tasto: "A" },
        { id: "settings",     key: "ui.spicchio_impostazioni", tasto: "Q" }
    ]
    // azione principale di uno spicchio (clic, o Maiusc+Invio)
    function azioneSpicchio(i) {
        if (i < 0) return
        const id = spicchi[i].id
        Core.chiudiAnello()
        if (id === "app") Core.lanciatoreAperto = true
        else if (id === "system") Core.apriMonarch("system")
        else if (id === "host") { if (Core.linguetta !== "host") Core.alternaLinguetta("host") }
        else if (id === "scenarios") Core.apriMonarch("scenarios")
        else if (id === "file") Core.apriFileManager()
        else if (id === "settings") Core.apriImpostazioni("generale")
    }
    readonly property var tasti: ({ W: 0, E: 1, D: 2, S: 3, A: 4, Q: 5 })
    // -1: nessuno spicchio aperto (così si parte all'apertura)
    property int scelto: -1
    readonly property bool vuoto: scelto < 0 && !ricerca.text.trim()
    // stile dock (sperimentale): le voci dello spicchio come icone affiancate;
    // i risultati della ricerca restano in righe
    // gli spicchi in alto (App, Sistema, Impostazioni) mostrano icone affiancate
    readonly property bool dock: !ricerca.text && scelto >= 0 && (scelto === 0 || scelto === 1 || scelto === 5)
    function vociDock() { return righe() }
    property var puntoApertura: null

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
            const pref = Core.config.favorites || []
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
            righe.push({ title: e.name, dettaglio: e.genericName || "", value: -1, color: "", icon: Core.iconaApp(e),
                         azione: function () { Core.lanciaApp(e) } })
            // cercando, anche le azioni del .desktop ("Nuova finestra anonima"…)
            if (query && e.actions) {
                for (const a of e.actions) {
                    if (righe.length >= limite + 4) break
                    righe.push({ title: e.name + " · " + a.name, dettaglio: "", value: -1, color: "", icon: Core.iconaApp(e),
                                 azione: function () { Core.lanciaApp(e, a.id) } })
                }
            }
        }
        return righe
    }

    function host(query, limite) {
        return Core.hosts
            .filter(h => !query || contiene(h.name, query) || contiene(h.address, query)
                         || contiene(h.group, query) || contiene(h.type, query))
            .slice(0, limite)
            .map(h => ({
                title: h.name, dettaglio: (h.url || h.address) + (h.type ? " · " + h.type : ""),
                value: -1, color: Core.coloreHost(h), icon: Core.iconaHost(h),
                azione: function () { Core.apriHost(h) }
            }))
    }

    // finestre aperte (i task della barra) per titolo o app: il clic la porta in
    // primo piano, anche da un altro spazio o monitor
    function finestre(query, limite) {
        const w = query.split(/\s+/).filter(x => x)
        return ToplevelManager.toplevels.values
            .filter(t => w.every(p => contiene(t.title, p) || contiene(t.appId, p)))
            .slice(0, limite)
            .map(t => ({
                title: t.title || t.appId, dettaglio: Core.tr("ui.ric_finestra_aperta") + (t.appId ? " · " + t.appId : ""),
                value: -1, color: "", icon: Core.iconaPerId(t.appId),
                azione: function () { t.activate() }
            }))
    }

    function documenti(query, limite) {
        return Core.recenti
            .filter(d => !query || contiene(d.name, query))
            .slice(0, limite)
            .map(d => ({
                title: d.name, dettaglio: d.folder, value: -1, color: "", icon: Core.icona("file-document"),
                azione: function () { Core.apriDocumento(d.path) }
            }))
    }

    function scenari(query, limite) {
        return Core.scenari
            .filter(s => !query || contiene(s.name, query))
            .slice(0, limite)
            .map(s => ({
                title: s.name, dettaglio: s.description || "", value: -1, color: "", icon: Core.icona("scenario"),
                azione: function () { Core.apriScenario(s) }
            }))
    }

    // comandi della shell di default ($SHELL): con ">" (o "$") davanti solo
    // quelli, altrimenti in fondo ai risultati (in cima se non c'è altro)
    readonly property string shellUtente: Quickshell.env("SHELL") || "/bin/sh"
    function comandi(testo) {
        const cmd = testo.replace(/^[>$]\s*/, "").trim()
        if (!cmd) return []
        const sh = anello.shellUtente
        const nome = sh.split("/").pop()
        return [
            { title: Core.tr("ui.esegui_comando", cmd), dettaglio: nome, value: -1, color: "",
              icon: Core.icona("tab-terminal"),
              azione: function () { Quickshell.execDetached([sh, "-c", cmd]) } },
            { title: Core.tr("ui.esegui_terminale", cmd), dettaglio: Core.config.terminal || "", value: -1, color: "",
              icon: Core.icona("tab-terminal"),
              // il terminale resta aperto con la shell dopo il comando
              azione: function () { Core.esegui(["term", sh, "-c", cmd + "; exec " + sh]) } }
        ]
    }

    // calcoli e conversioni (2+3, 10.0.0.0/22, 1536 MiB, timestamp, 0xff):
    // Invio copia il risultato negli appunti
    function calcoli(testo) {
        return Calcolo.calcola(testo).map(r => ({
            title: r.title, dettaglio: r.dettaglio, value: -1, color: "", icon: Core.icona("calculator"),
            azione: function () { Quickshell.execDetached(["wl-copy", "--", r.copia]) }
        }))
    }

    // snippet ([snippet]): Invio li esegue sull'host della finestra attiva (o
    // nel terminale); con "!" davanti solo loro, anche da copiare
    function snippet(q, limite, completi) {
        const m = Core.config.snippet || {}
        const host = Core.hostFinestra
        const out = []
        for (const nome of Object.keys(m).sort()) {
            const cmd = String(m[nome])
            if (q && !contiene(nome, q) && !contiene(cmd, q)) continue
            out.push({ title: nome, dettaglio: host ? Core.tr("ui.snippet_su", host) : cmd, value: -1, color: "", icon: Core.icona("command"),
                       azione: function () { Core.esegui(["snippet", "run", nome].concat(host ? [host] : [])) } })
            if (completi)
                out.push({ title: Core.tr("ui.snippet_copia", nome), dettaglio: cmd, value: -1, color: "", icon: Core.icona("tab-clipboard"),
                           azione: function () { Quickshell.execDetached(["wl-copy", "--", cmd]) } })
            if (out.length >= limite) break
        }
        return out
    }

    function righe() {
        const testo = ricerca.text.trim()
        const q = testo.toLowerCase()
        if (/^[>$]/.test(testo)) return comandi(testo)
        if (/^!/.test(testo)) return snippet(q.slice(1).trim(), 10, true)
        if (/^\+/.test(testo)) {
            const nome = testo.slice(1).trim()
            return nome ? [{ title: Core.tr("ui.scenario_salva_come", nome), dettaglio: Core.tr("ui.scenario_salva_dettaglio"), value: -1, color: "",
                             icon: Core.icona("scenario"), azione: function () { Core.salvaScenario(nome) } }] : []
        }
        if (q) {
            const calc = calcoli(testo)
            const trovati = calc.concat(finestre(q, 3), snippet(q, 2, false), app(q, 5), host(q, 4), documenti(q, 3), scenari(q, 2)).slice(0, 10)
            // un calcolo riuscito non è un comando da eseguire
            if (calc.length) return trovati
            return trovati.length ? trovati.concat(comandi(testo)) : comandi(testo)
        }
        if (scelto < 0) return []
        switch (spicchi[scelto].id) {
        // a icone stanno tutti i preferiti (su più righe); a righe i primi 10
        case "app": return app("", dock ? 60 : 10)
        // i file recenti (il clic sullo spicchio apre il file manager)
        case "file": return documenti("", 12)
        case "host": return host("", 9)
        case "system": {
            const mon = function () { Core.apriMonitor() }
            const out = []
            out.push({ title: "Monarch", icon: Core.icona("system-monitor"), dettaglio: Core.tr("ui.mo_sottotitolo"), value: -1, color: "",
                       azione: function () { Core.apriMonarch("system") } })
            out.push({ title: "Inti", icon: Core.icona("settings-theme"), dettaglio: Core.tr("ui.in_sottotitolo"), value: -1, color: "",
                       azione: function () { Core.apriInti("themes") } })
            // con Monarch come monitor la voce c'è già
            if (!Core.monitorMonarch)
                out.push({ title: Core.tr("ui.sistema_monitor"), icon: Core.icona("system-monitor"), dettaglio: Core.config.monitor, value: -1, color: "", azione: mon })
            out.push({ title: Core.tr("ui.app_aggiorna"), icon: Core.icona("sector-app"), dettaglio: Core.tr("ui.app_aggiorna_dettaglio"), value: -1, color: "",
                       azione: function () { Core.aggiornaApp(false) } })
            out.push({ title: Core.tr("ui.cattura_menu"), icon: Core.icona("screenshot-area"), dettaglio: Core.tr("ui.cattura_dettaglio"), value: -1, color: "",
                       azione: function () { Core.apriCattura() } })
            if (Core.registrazione.active)
                out.push({ title: Core.tr("ui.registrazione_ferma"), icon: Core.icona("record"), dettaglio: Core.registrazione.file.split("/").pop(), value: -1, color: Core.c.critical,
                           azione: function () { Core.fermaRegistrazione() } })
            else {
                out.push({ title: Core.tr("ui.registra_scegli"), icon: Core.icona("record"), dettaglio: "Ctrl+Stamp", value: -1, color: "",
                           azione: function () { Core.apriRegistrazione() } })
            }
            if (Core.morrigan)
                out.push({ title: "Morrigan", icon: Core.iconaMorrigan(), dettaglio: Core.tr("ui.mr_sottotitolo"), value: -1, color: "",
                           azione: function () { Core.apriMorrigan([]) } })
            out.push({ title: Core.tr("ui.qr_leggi"), icon: Core.icona("qr"), dettaglio: Core.tr("ui.qr_leggi_dettaglio"), value: -1, color: "",
                       azione: function () { Core.leggiQR() } })
            out.push({ title: Core.tr("ui.qr_fai"), icon: Core.icona("qr"), dettaglio: "", value: -1, color: "",
                       azione: function () { Core.qrDagliAppunti() } })
            return out
        }
        case "scenarios":
            // salvare lo stato attuale: si scrive il nome dopo "+"
            return [{ title: Core.tr("ui.scenario_salva"), dettaglio: "+ " + Core.tr("ui.scenario_nome"), value: -1, color: "", icon: Core.icona("scenario"),
                      resta: true, azione: function () { anello.scelto = -1; ricerca.text = "+ "; ricerca.forceActiveFocus() } }]
                .concat([{ title: Core.tr("ui.scenari_editor"), dettaglio: "Monarch", value: -1, color: "", icon: Core.icona("scenario"),
                           azione: function () { Core.apriMonarch("scenarios") } }])
                .concat(scenari("", 8))
        case "settings":
            return [
                { icon: Core.icona("settings-open"), title: Core.tr("ui.impostazioni_apri"), dettaglio: "Super+,", value: -1, color: "",
                  azione: function () { Core.apriImpostazioni("generale") } },
                { icon: Core.icona("settings-theme"), title: Core.tr("ui.impostazioni_tema", Core.tema.title), dettaglio: "", value: -1, color: "",
                  resta: true, azione: function () { Core.scegliTema(Core.prossimo(Core.temiDelloSchema(), Core.tema.name)) } },
                { icon: Core.icona("settings-language"), title: Core.tr("ui.impostazioni_lingua", Core.lingua.toUpperCase()), dettaglio: "", value: -1, color: "",
                  resta: true, azione: function () { Core.scegliLingua(Core.prossimo(Core.lingue, Core.lingua)) } },
                { icon: Core.icona("settings-reload"), title: Core.tr("ui.impostazioni_ricarica"), dettaglio: "", value: -1, color: "",
                  azione: function () { Core.esegui(["reload", "--notify"]) } },
                { icon: Core.icona("settings-lock"), title: Core.tr("ui.impostazioni_blocca"), dettaglio: Core.config.lock, value: -1, color: "",
                  azione: function () { Core.blocca() } },
                { icon: Core.icona("settings-exit"), title: Core.tr("ui.impostazioni_esci"), dettaglio: "", value: -1, color: Core.c.critical, pericolo: true,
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

    onApertoChanged: if (aperto) {
        Core.aggiornaHostFinestra();
        Core.risincronizza(); Core.rileggiIcone(); ricerca.text = Core.cercaAnello; Core.cercaAnello = ""; anello.scelto = -1; anello.sottomenu = ""; dissolvenza.stop(); elenco.opacity = 1; anello.puntoApertura = null; elenco.currentIndex = 0; Qt.callLater(() => ricerca.forceActiveFocus()) }

    // clic fuori: chiude
    MouseArea {
        anchors.fill: parent
        onClicked: Core.chiudiAnello()
    }

    // L'esagono sta al centro dello schermo; le righe escono dal lato dello
    // spicchio scelto (a destra quando si cerca), la ricerca è in basso.
    readonly property real cx: width / 2
    readonly property real cy: height / 2 - 40
    // larga quanto serve alla riga più lunga (titolo in grassetto 16 px), entro un limite
    readonly property real largElenco: {
        let m = 0
        for (const r of (elenco.model || [])) m = Math.max(m, misuraTitolo.advanceWidth(r.title || ""))
        return Math.max(340, Math.min(Math.max(340, width / 2 - raggioEst - distacco - 20), Math.ceil(m) + 100))
    }
    FontMetrics { id: misuraTitolo; font.family: Core.car(16, "menu", "titles"); font.pixelSize: Core.px(16, "menu", "titles"); font.hintingPreference: Core.nitido(16, "menu", "titles"); font.letterSpacing: Core.passo(16, "menu", "titles"); font.weight: Font.Bold }
    // sottomenu aperto nello spicchio ("recenti" in File); "" nessuno
    property string sottomenu: ""
    // dissolvenza delle righe: cambiando spicchio compaiono piano; entrando o
    // uscendo da un sottomenu le vecchie svaniscono prima che compaiano le nuove
    onSceltoChanged: { sottomenu = ""; dissolvenza.stop(); comparsa.restart() }
    function cambiaElenco(f) { dissolvenza.dopo = f; dissolvenza.restart() }
    function entraSottomenu(n) { cambiaElenco(function () { anello.sottomenu = n; elenco.currentIndex = 0; barraDock.currentIndex = 0 }) }
    function esciSottomenu() { cambiaElenco(function () { anello.sottomenu = ""; elenco.currentIndex = 0; barraDock.currentIndex = 0 }) }
    NumberAnimation { id: comparsa; target: anello.dock ? barraDock : elenco; property: "opacity"; from: 0; to: 1; duration: 160; easing.type: Easing.OutCubic }
    SequentialAnimation {
        id: dissolvenza
        property var dopo: null
        NumberAnimation { target: anello.dock ? barraDock : elenco; property: "opacity"; to: 0; duration: 110; easing.type: Easing.InCubic }
        ScriptAction { script: { const f = dissolvenza.dopo; dissolvenza.dopo = null; if (f) f() } }
        NumberAnimation { target: anello.dock ? barraDock : elenco; property: "opacity"; to: 1; duration: 160; easing.type: Easing.OutCubic }
    }
    readonly property real distacco: 26
    readonly property real cimaRicerca: height - 130
    readonly property int lato: ricerca.text ? -1 : scelto
    readonly property bool versoAlto: lato === 0 || lato === 1 || lato === 5
    readonly property bool specchio: lato === 4 || lato === 5
    readonly property real spazioElenco: {
        switch (lato) {
        case 0: return cy - raggioEst * 0.87 - distacco - 30
        case 3: return cimaRicerca - 24 - (cy + raggioEst * 0.87 + distacco)
        case 1: case 5: return cy - 10 - 30
        case 2: case 4: return cimaRicerca - 24 - (cy + 10)
        default: return Math.min(600, cimaRicerca - 60)
        }
    }

    Item {
        id: gruppo
        anchors.fill: parent

        // --- anello ---
        Item {
            id: esagono
            width: 360; height: 360
            x: anello.cx - anello.centro; y: anello.cy - anello.centro

            Repeater {
                model: 6
                Shape {
                    id: formaSpicchio
                    required property int index
                    anchors.fill: parent
                    // antialiasing senza framebuffer MSAA: leggero anche senza GPU
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        id: pathSpicchio
                        readonly property color pieno: Core.forza(formaSpicchio.index === anello.scelto ? Core.c.accent : Core.c.panel)
                        // gradiente chiaro-scuro su tutto l'esagono: luce dall'alto
                        fillGradient: LinearGradient {
                            x1: 0; y1: 0; x2: 0; y2: formaSpicchio.height
                            GradientStop { position: 0; color: Core.piuChiaro(pathSpicchio.pieno) }
                            GradientStop { position: 1; color: Core.piuScuro(pathSpicchio.pieno) }
                        }
                        strokeColor: Core.forza(Core.c.background)
                        strokeWidth: Core.forme.gap - 1
                        joinStyle: ShapePath.MiterJoin
                        PathPolyline { path: anello.puntiSpicchio(index) }
                    }
                }
            }
            // centro
            Hex {
                x: anello.centro - anello.raggioInt * 0.9; y: anello.centro - anello.raggioInt * 0.78
                width: anello.raggioInt * 1.8; height: anello.raggioInt * 1.56
                riempimento: Core.c.surface
                tratto: Core.c.critical
                spessore: 2
            }
            Column {
                anchors.centerIn: parent
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: Qt.formatDateTime(orologio.date, "hh:mm")
                    color: Core.c.critical
                    font.family: Core.griglia.nome(Core.fam("menu", "titles"), Math.min(28, Core.px(26, "menu", "titles"))); font.pixelSize: Math.min(28, Core.px(26, "menu", "titles")); font.hintingPreference: Core.griglia.nitido(Core.fam("menu", "titles"), Math.min(28, Core.px(26, "menu", "titles"))); font.letterSpacing: Core.griglia.passo(Core.fam("menu", "titles"), Math.min(28, Core.px(26, "menu", "titles"))); font.weight: Font.Bold
                }
                Text {
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: orologio.date.toLocaleDateString(Qt.locale(Core.lingua), "ddd d MMM").toUpperCase()
                    color: Core.c.dim_text
                    font.family: Core.griglia.nome(Core.fam("menu", "titles"), Math.min(13, Core.px(12, "menu", "titles"))); font.pixelSize: Math.min(13, Core.px(12, "menu", "titles")); font.hintingPreference: Core.griglia.nitido(Core.fam("menu", "titles"), Math.min(13, Core.px(12, "menu", "titles"))); font.letterSpacing: Core.griglia.passo(Core.fam("menu", "titles"), Math.min(13, Core.px(12, "menu", "titles")))
                }
            }
            // etichette
            Repeater {
                model: 6
                Column {
                    required property int index
                    readonly property point p: anello.centroSpicchio(index)
                    readonly property bool attivo: index === anello.scelto
                    readonly property string icona: Core.icona("sector-" + anello.spicchi[index].id)
                    x: p.x - width / 2; y: p.y - height / 2
                    spacing: 2
                    // icona Core:Hack dello spicchio (se c'è), sopra il nome
                    // le icone neon sono luminose: sullo spicchio acceso stanno su un esagono scuro
                    Item {
                        visible: parent.icona !== ""
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 40; height: 36
                        Hex {
                            anchors.fill: parent
                            visible: parent.parent.attivo
                            riempimento: Core.c.background
                        }
                        Icona {
                            anchors.centerIn: parent
                            lato: 32
                            source: parent.parent.icona
                        }
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        width: 74
                        horizontalAlignment: Text.AlignHCenter
                        fontSizeMode: Text.HorizontalFit
                        minimumPixelSize: 9
                        text: Core.tr(anello.spicchi[index].key)
                        color: parent.attivo ? Core.c.background : Core.c.text
                        // l'esagono ha una misura fissa: qui il testo cresce poco
                        font.family: Core.griglia.nome(Core.fam("menu", "titles"), Math.min(parent.icona !== "" ? 12 : 17, Core.px(parent.icona !== "" ? 11 : 15, "menu", "titles"))); font.pixelSize: Math.min(parent.icona !== "" ? 12 : 17, Core.px(parent.icona !== "" ? 11 : 15, "menu", "titles")); font.hintingPreference: Core.griglia.nitido(Core.fam("menu", "titles"), Math.min(parent.icona !== "" ? 12 : 17, Core.px(parent.icona !== "" ? 11 : 15, "menu", "titles"))); font.letterSpacing: Core.griglia.passo(Core.fam("menu", "titles"), Math.min(parent.icona !== "" ? 12 : 17, Core.px(parent.icona !== "" ? 11 : 15, "menu", "titles")), 1); font.weight: Font.Bold
                    }
                    Text {
                        anchors.horizontalCenter: parent.horizontalCenter
                        text: anello.spicchi[index].tasto
                        color: parent.attivo ? Core.c.background : Core.c.dim_text
                        font.family: Core.griglia.nome(Core.fam("menu", "text"), Math.min(12, Core.px(11, "menu", "text"))); font.pixelSize: Math.min(12, Core.px(11, "menu", "text")); font.hintingPreference: Core.griglia.nitido(Core.fam("menu", "text"), Math.min(12, Core.px(11, "menu", "text"))); font.letterSpacing: Core.griglia.passo(Core.fam("menu", "text"), Math.min(12, Core.px(11, "menu", "text")))
                    }
                }
            }
            MouseArea {
                anchors.fill: parent
                hoverEnabled: true
                onPositionChanged: mouse => {
                    // all'apertura il puntatore può già stare su uno spicchio:
                    // si apre solo quando lo si muove davvero
                    if (!anello.puntoApertura) { anello.puntoApertura = Qt.point(mouse.x, mouse.y); return }
                    if (Math.abs(mouse.x - anello.puntoApertura.x) + Math.abs(mouse.y - anello.puntoApertura.y) < 6) return
                    anello.puntoApertura = Qt.point(-100000, -100000)   // mosso: d'ora in poi segue
                    const i = anello.spicchioDa(mouse.x, mouse.y)
                    if (i >= 0 && i !== anello.scelto) { anello.scelto = i; elenco.currentIndex = 0 }
                }
                // lo spicchio è anche un pulsante: il clic fa la sua azione
                onClicked: mouse => {
                    const i = anello.spicchioDa(mouse.x, mouse.y)
                    if (i >= 0) anello.azioneSpicchio(i)
                    else ricerca.forceActiveFocus()
                }
            }
        }

        // --- righe secondarie ---
        ListView {
            id: elenco
            width: anello.largElenco
            height: Math.max(52, Math.min(contentHeight, anello.spazioElenco))
            x: anello.lato === 0 || anello.lato === 3 ? anello.cx - width / 2
               : anello.specchio ? anello.cx - anello.raggioEst - anello.distacco - width
               : anello.cx + anello.raggioEst + anello.distacco
            y: anello.lato === 0 ? anello.cy - anello.raggioEst * 0.87 - anello.distacco - height
               : anello.lato === 3 ? anello.cy + anello.raggioEst * 0.87 + anello.distacco
               : anello.lato === 1 || anello.lato === 5 ? anello.cy - 10 - height
               : anello.lato === 2 || anello.lato === 4 ? anello.cy + 10
               : anello.cy - height / 2
            // la prima riga sta sempre vicino all'esagono
            verticalLayoutDirection: anello.versoAlto ? ListView.BottomToTop : ListView.TopToBottom
            spacing: 6
            clip: true
            interactive: contentHeight > height
            visible: !anello.vuoto && !anello.dock
            model: anello.aperto ? anello.righe() : []
            highlightMoveDuration: Core.anim
            boundsBehavior: Flickable.StopAtBounds

            function intera(it) {
                return it.y >= contentY - 1 && it.y + it.height <= contentY + height + 1
            }
            // rotella: una riga per scatto, con un'animazione breve; il touchpad
            // scorre a pixel. In su e in giù come il contenuto, in entrambi i versi.
            NumberAnimation { id: scorri; target: elenco; property: "contentY"; duration: 140; easing.type: Easing.OutCubic }
            WheelHandler {
                target: null
                acceptedDevices: PointerDevice.Mouse | PointerDevice.TouchPad
                onWheel: ev => {
                    if (elenco.contentHeight <= elenco.height) return
                    const da = scorri.running ? scorri.to : elenco.contentY
                    const passo = ev.pixelDelta.y !== 0 ? -ev.pixelDelta.y : -ev.angleDelta.y / 120 * 58
                    const min = elenco.originY, max = elenco.originY + elenco.contentHeight - elenco.height
                    const a = Math.max(min, Math.min(max, da + passo))
                    scorri.stop()
                    if (ev.pixelDelta.y !== 0) elenco.contentY = a
                    else { scorri.from = elenco.contentY; scorri.to = a; scorri.start() }
                }
            }

            delegate: Item {
                id: riga
                required property var modelData
                required property int index
                readonly property bool attiva: ListView.isCurrentItem
                width: anello.largElenco; height: Core.alto(52, "menu")

                Shape {
                    anchors.fill: parent
                    // antialiasing senza framebuffer MSAA: leggero anche senza GPU
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        id: pathRiga
                        readonly property color pieno: Core.forza(riga.attiva ? Core.c.accent : Core.c.panel)
                        fillGradient: LinearGradient {
                            x1: 0; y1: 0; x2: 0; y2: riga.height
                            GradientStop { position: 0; color: Core.piuChiaro(pathRiga.pieno) }
                            GradientStop { position: 1; color: Core.piuScuro(pathRiga.pieno) }
                        }
                        strokeColor: "transparent"
                        // punta verso l'esterno: a sinistra per le righe del lato sinistro
                        PathPolyline {
                            path: anello.specchio
                                ? [Qt.point(14, 0), Qt.point(riga.width, 0), Qt.point(riga.width, riga.height),
                                   Qt.point(14, riga.height), Qt.point(0, riga.height / 2), Qt.point(14, 0)]
                                : [Qt.point(0, 0), Qt.point(riga.width - 14, 0), Qt.point(riga.width, riga.height / 2),
                                   Qt.point(riga.width - 14, riga.height), Qt.point(0, riga.height), Qt.point(0, 0)]
                        }
                    }
                }
                Rectangle {
                    visible: riga.modelData.color !== ""
                    x: anello.specchio ? parent.width - 4 : 0
                    width: 4; height: parent.height
                    color: riga.modelData.color || "transparent"
                }
                Item {
                    id: iconaRiga
                    visible: !!riga.modelData.icon
                    x: anello.specchio ? 22 : 10
                    anchors.verticalCenter: parent.verticalCenter
                    width: 34; height: 34
                    // fondo scuro sulla riga accesa: le icone neon restano leggibili
                    Smussato {
                        anchors.fill: parent
                        visible: riga.attiva
                        smusso: 6
                        riempimento: Core.c.background
                        linea: "transparent"
                    }
                    Icona {
                        anchors.centerIn: parent
                        lato: 28
                        source: riga.modelData.icon || ""
                    }
                }
                Column {
                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter
                              leftMargin: (anello.specchio ? 24 : 16) + (iconaRiga.visible ? 38 : 0)
                              rightMargin: anello.specchio ? 12 : 28 }
                    spacing: 2
                    // titolo su tutta la larghezza, il dettaglio sotto: niente testo tagliato
                    Text {
                        id: titolo
                        width: parent.width
                        elide: Text.ElideRight
                        text: riga.modelData.title
                        color: riga.attiva ? Core.c.background : (riga.modelData.pericolo ? Core.c.critical : Core.c.text)
                        font.family: Core.car(16, "menu", "titles"); font.pixelSize: Core.px(16, "menu", "titles"); font.hintingPreference: Core.nitido(16, "menu", "titles"); font.letterSpacing: Core.passo(16, "menu", "titles"); font.weight: Font.Bold
                    }
                    Text {
                        id: dettaglio
                        visible: text !== ""
                        width: parent.width
                        elide: Text.ElideMiddle
                        text: riga.modelData.dettaglio || ""
                        color: riga.attiva ? Core.c.background : Core.c.dim_text
                        font.family: Core.car(11, "menu", "text"); font.pixelSize: Core.px(11, "menu", "text"); font.hintingPreference: Core.nitido(11, "menu", "text"); font.letterSpacing: Core.passo(11, "menu", "text")
                    }
                    Rectangle {
                        visible: riga.modelData.value >= 0
                        width: parent.width; height: 5
                        color: riga.attiva ? Core.alfa(Core.c.background, 0.3) : Core.alfa(Core.c.accent, 0.15)
                        Rectangle {
                            width: parent.width * Math.max(0, Math.min(1, riga.modelData.value))
                            height: parent.height
                            color: riga.attiva ? Core.c.background
                                 : (riga.modelData.value > 0.9 ? Core.c.critical : Core.c.accent)
                        }
                    }
                }
                MouseArea {
                    anchors.fill: parent
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    // solo una riga del tutto visibile diventa quella scelta: una
                    // riga a metà farebbe saltare l'elenco mentre si scorre
                    onEntered: if (elenco.intera(riga)) elenco.currentIndex = riga.index
                    onPositionChanged: mouse => {
                        if (elenco.currentIndex !== riga.index && !scorri.running && elenco.intera(riga)) elenco.currentIndex = riga.index
                    }
                    onClicked: anello.attiva(riga.modelData)
                }
            }
        }
        // --- stile dock: icone affiancate, la prima vicino all'esagono ---
        // Le icone vanno a capo prima di arrivare al 15% della larghezza dello
        // schermo dal bordo; le righe in più si allontanano dall'esagono (verso
        // l'alto sopra, verso il basso sotto). Oltre lo spazio disponibile si scorre.
        GridView {
            id: barraDock
            readonly property real lato: 56
            readonly property real passo: lato + 8
            readonly property real cellaAlta: lato + 16
            readonly property real margine: anello.width * 0.15
            readonly property real largMax: anello.lato === 0 || anello.lato === 3 ? anello.width - 2 * margine
                                          : anello.specchio ? anello.cx - anello.raggioEst - anello.distacco - margine
                                          : anello.width - margine - (anello.cx + anello.raggioEst + anello.distacco)
            readonly property int perRiga: Math.max(1, Math.floor((largMax + 8) / passo))
            readonly property int righe: Math.max(1, Math.ceil(count / perRiga))
            // posto per le righe, tolta l'etichetta
            readonly property int righeMax: Math.max(1, Math.floor((anello.spazioElenco - 56) / cellaAlta))
            flow: GridView.FlowLeftToRight
            layoutDirection: anello.specchio ? Qt.RightToLeft : Qt.LeftToRight
            verticalLayoutDirection: anello.versoAlto ? GridView.BottomToTop : GridView.TopToBottom
            cellWidth: passo
            cellHeight: cellaAlta
            width: Math.max(1, Math.min(count, perRiga)) * passo
            height: Math.min(righe, righeMax) * cellaAlta
            clip: righe > righeMax
            interactive: righe > righeMax
            boundsBehavior: Flickable.StopAtBounds
            visible: !anello.vuoto && anello.dock
            model: anello.aperto && anello.dock ? anello.vociDock() : []
            highlightMoveDuration: Core.anim
            x: anello.lato === 0 || anello.lato === 3 ? anello.cx - (width - 8) / 2
               : anello.specchio ? anello.cx - anello.raggioEst - anello.distacco - width + 8
               : anello.cx + anello.raggioEst + anello.distacco
            y: anello.lato === 0 ? anello.cy - anello.raggioEst * 0.87 - anello.distacco - height
               : anello.lato === 3 ? anello.cy + anello.raggioEst * 0.87 + anello.distacco
               : anello.lato === 1 || anello.lato === 5 ? anello.cy - 10 - height
               : anello.cy + 10
            // spostamenti da tastiera e rotella: d = ±1 (voce) o ±perRiga (riga)
            function sposta(d) { if (count > 0) currentIndex = Math.max(0, Math.min(count - 1, currentIndex + d)) }
            WheelHandler {
                // sotto Wayland Qt dà anche la rotella del mouse come touchpad
                acceptedDevices: PointerDevice.AllDevices
                target: null
                onWheel: ev => {
                    const d = ev.angleDelta.y !== 0 ? ev.angleDelta.y : ev.angleDelta.x
                    barraDock.sposta(d < 0 ? 1 : -1)
                }
            }
            delegate: Item {
                id: cellaDock
                required property var modelData
                required property int index
                readonly property bool attiva: GridView.isCurrentItem
                width: barraDock.lato; height: barraDock.cellaAlta
                Smussato {
                    id: tessera
                    sfumato: true
                    width: barraDock.lato; height: barraDock.lato
                    anchors.verticalCenter: parent.verticalCenter
                    smusso: 9
                    riempimento: cellaDock.attiva ? Core.c.accent : Core.c.panel
                    linea: cellaDock.modelData.pericolo ? Core.c.critical : (cellaDock.attiva ? Core.c.accent : Core.c.inactive_line)
                    // evidenziazione: la voce sotto il puntatore cresce
                    scale: cellaDock.attiva ? 1.16 : 1
                    Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                    Smussato {
                        anchors.centerIn: parent
                        width: 40; height: 40
                        visible: cellaDock.attiva && !!cellaDock.modelData.icon
                        smusso: 6
                        riempimento: Core.c.background
                        linea: "transparent"
                    }
                    Icona {
                        anchors.centerIn: parent
                        lato: 32
                        source: cellaDock.modelData.icon || ""
                    }
                    // senza icona: l'iniziale
                    Text {
                        visible: !cellaDock.modelData.icon
                        anchors.centerIn: parent
                        text: String(cellaDock.modelData.title || "?").replace(/^[‹+\s]+/, "").charAt(0).toUpperCase()
                        color: cellaDock.attiva ? Core.c.background : Core.c.text
                        font.family: Core.car(22, "menu", "titles"); font.pixelSize: Core.px(22, "menu", "titles"); font.hintingPreference: Core.nitido(22, "menu", "titles"); font.letterSpacing: Core.passo(22, "menu", "titles"); font.weight: Font.Bold
                    }
                    // valore: una barra sottile in basso
                    Rectangle {
                        visible: cellaDock.modelData.value >= 0
                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 6 }
                        height: 3
                        color: Core.alfa(cellaDock.attiva ? Core.c.background : Core.c.accent, 0.25)
                        Rectangle {
                            width: parent.width * Math.max(0, Math.min(1, cellaDock.modelData.value))
                            height: parent.height
                            color: cellaDock.attiva ? Core.c.background : (cellaDock.modelData.value > 0.9 ? Core.c.critical : Core.c.accent)
                        }
                    }
                    Rectangle {
                        visible: cellaDock.modelData.color !== "" && cellaDock.modelData.color !== undefined
                        anchors { left: parent.left; top: parent.top; bottom: parent.bottom; margins: 4 }
                        width: 3
                        color: cellaDock.modelData.color || "transparent"
                    }
                }
                MouseArea {
                    anchors.fill: tessera
                    hoverEnabled: true
                    cursorShape: Qt.PointingHandCursor
                    onEntered: barraDock.currentIndex = cellaDock.index
                    onClicked: anello.attiva(cellaDock.modelData)
                }
            }
        }
        // descrizione della voce scelta, sul lato lontano dall'esagono. Compare e
        // sparisce in dissolvenza; cambiando voce si ridissolve (il testo resta
        // quello dell'ultima voce mentre svanisce)
        Smussato {
            id: etichettaDock
            readonly property var voce: barraDock.currentItem ? barraDock.currentItem.modelData : null
            property var mostrata: null
            onVoceChanged: {
                if (!voce) return
                mostrata = voce
                if (Core.anim > 0) comparsaDock.restart()
            }
            readonly property bool presente: barraDock.visible && voce !== null
            readonly property real centro: barraDock.currentItem
                ? barraDock.x + barraDock.currentItem.x - barraDock.contentX + barraDock.lato / 2 : 0
            property real velo: presente ? 1 : 0
            Behavior on velo { enabled: Core.anim > 0; NumberAnimation { duration: 140; easing.type: Easing.OutCubic } }
            visible: velo > 0.01 && mostrata !== null
            opacity: velo * lampo * barraDock.opacity
            width: Math.max(testoDock.implicitWidth, dettaglioDock.implicitWidth) + 28
            height: Core.alto(dettaglioDock.text ? 46 : 30, "menu")
            x: Math.max(8, Math.min(anello.width - width - 8, centro - width / 2))
            y: anello.versoAlto ? barraDock.y - height - 4 : barraDock.y + barraDock.height + 4
            smusso: 7
            riempimento: Core.c.background
            linea: Core.c.accent
            Behavior on x { NumberAnimation { duration: Core.anim; easing.type: Easing.OutCubic } }
            // nuova voce: l'etichetta intera riappare dal trasparente
            property real lampo: 1
            NumberAnimation {
                id: comparsaDock
                target: etichettaDock; property: "lampo"
                from: 0.2; to: 1; duration: Math.max(Core.anim, 160); easing.type: Easing.OutCubic
            }
            Column {
                id: contenutoDock
                anchors.centerIn: parent
                spacing: 2
                Text {
                    id: testoDock
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: etichettaDock.mostrata ? etichettaDock.mostrata.title : ""
                    color: etichettaDock.mostrata && etichettaDock.mostrata.pericolo ? Core.c.critical : Core.c.text
                    font.family: Core.car(14, "menu", "titles"); font.pixelSize: Core.px(14, "menu", "titles"); font.hintingPreference: Core.nitido(14, "menu", "titles"); font.letterSpacing: Core.passo(14, "menu", "titles"); font.weight: Font.Bold
                }
                Text {
                    id: dettaglioDock
                    visible: text !== ""
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: etichettaDock.mostrata ? (etichettaDock.mostrata.dettaglio || "") : ""
                    color: Core.c.dim_text
                    font.family: Core.car(11, "menu", "text"); font.pixelSize: Core.px(11, "menu", "text"); font.hintingPreference: Core.nitido(11, "menu", "text"); font.letterSpacing: Core.passo(11, "menu", "text")
                }
            }
        }
        Text {
            visible: (anello.dock ? barraDock.count : elenco.count) === 0 && !anello.vuoto
            x: elenco.x; y: elenco.y + 16
            text: ricerca.text || anello.scelto < 0 ? Core.tr("ui.nessun_risultato")
                 : anello.spicchi[anello.scelto].id === "scenarios" ? Core.tr("ui.scenari_vuoto")
                 : anello.spicchi[anello.scelto].id === "host" ? Core.tr("ui.host_vuoto")
                 : anello.spicchi[anello.scelto].id === "file" ? Core.tr("ui.documenti_vuoto")
                 : Core.tr("ui.nessun_risultato")
            width: anello.largElenco; wrapMode: Text.WordWrap
            color: Core.c.dim_text
            font.family: Core.car(12, "menu", "text"); font.pixelSize: Core.px(12, "menu", "text"); font.hintingPreference: Core.nitido(12, "menu", "text"); font.letterSpacing: Core.passo(12, "menu", "text")
        }

        // --- ricerca ---
        Smussato {
            id: campoRicerca
            x: anello.cx - width / 2; y: anello.cimaRicerca
            width: 420; height: Core.alto(38, "menu")
            riempimento: Core.c.surface
            linea: ricerca.activeFocus ? Core.c.accent : Core.c.inactive_line
            smusso: 8
            TextInput {
                id: ricerca
                anchors { fill: parent; leftMargin: 14; rightMargin: 14 }
                verticalAlignment: TextInput.AlignVCenter
                color: Core.c.text
                selectionColor: Core.alfa(Core.c.accent, 0.4)
                font.family: Core.car(14, "menu", "text"); font.pixelSize: Core.px(14, "menu", "text"); font.hintingPreference: Core.nitido(14, "menu", "text"); font.letterSpacing: Core.passo(14, "menu", "text")
                clip: true
                onTextChanged: elenco.currentIndex = 0

                Text {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: !ricerca.text
                    text: Core.tr("ui.anello_cerca")
                    color: Core.c.dim_text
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
                        if (ricerca.text) ricerca.text = ""
                        else if (anello.sottomenu) anello.esciSottomenu()
                        else Core.chiudiAnello()
                        event.accepted = true
                    } else if (event.key === Qt.Key_Left && anello.sottomenu && !ricerca.text && !anello.dock) {
                        anello.esciSottomenu()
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
                    } else if (anello.dock && (event.key === Qt.Key_Left || event.key === Qt.Key_Right
                                               || event.key === Qt.Key_Down || event.key === Qt.Key_Up)) {
                        // dock: avanti = lontano dall'esagono; su e giù cambiano riga
                        // (le righe in più sono più lontane dall'esagono)
                        if (event.key === Qt.Key_Left || event.key === Qt.Key_Right)
                            barraDock.sposta(event.key === (anello.specchio ? Qt.Key_Left : Qt.Key_Right) ? 1 : -1)
                        else if (barraDock.righe > 1)
                            barraDock.sposta(((event.key === Qt.Key_Up) === anello.versoAlto ? 1 : -1) * barraDock.perRiga)
                        else barraDock.sposta(event.key === Qt.Key_Down ? 1 : -1)
                        event.accepted = true
                    } else if (event.key === Qt.Key_Down || event.key === Qt.Key_Up) {
                        // con le righe verso l'alto la prima è in basso
                        const avanti = (event.key === Qt.Key_Down) !== anello.versoAlto
                        if (avanti) elenco.incrementCurrentIndex(); else elenco.decrementCurrentIndex()
                        event.accepted = true
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        const corrente = anello.dock ? barraDock.currentItem : elenco.currentItem
                        // Maiusc+Invio (o un elenco vuoto): l'azione dello spicchio
                        if (!ricerca.text && anello.scelto >= 0 && ((event.modifiers & Qt.ShiftModifier) || !corrente))
                            anello.azioneSpicchio(anello.scelto)
                        else if (corrente) anello.attiva(corrente.modelData)
                        event.accepted = true
                    }
                }
            }
        }
        Text {
            anchors.horizontalCenter: campoRicerca.horizontalCenter
            y: campoRicerca.y + campoRicerca.height + 8
            // con uno spicchio scelto: che cosa fa il suo clic
            text: anello.scelto >= 0 && !ricerca.text
                  ? Core.tr("ui.spicchio_clic", Core.tr("ui.azione_" + anello.spicchi[anello.scelto].id))
                  : Core.tr("ui.anello_suggerimento")
            color: Core.c.dim_text
            font.family: Core.car(11, "menu", "text"); font.pixelSize: Core.px(11, "menu", "text"); font.hintingPreference: Core.nitido(11, "menu", "text"); font.letterSpacing: Core.passo(11, "menu", "text")
        }
    }

    SystemClock { id: orologio; precision: SystemClock.Minutes }
}
