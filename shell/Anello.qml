// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Anello lanciatore: sei spicchi trapezoidali con fessura costante, righe
// secondarie a destra, ricerca unica in basso.
import QtQuick
import QtQuick.Shapes
import Quickshell
import Quickshell.Wayland
import "Calcolo.js" as Calcolo

PanelWindow {

    // sul monitor principale: lo schermo lo dà shell.qml, che ricrea la
    // finestra quando il principale cambia (non la sposta da viva)
    id: anello
    // Resta sempre sulla scena (1×1, trasparente, senza input né tastiera)
    // e si apre ingrandendosi: niente superfici create e distrutte a ogni
    // apertura, che su alcune macchine facevano sparire la shell.
    visible: true
    readonly property bool aperto: Core.anelloAperto
    anchors { top: true; left: true; bottom: anello.aperto; right: anello.aperto }
    implicitWidth: 1
    implicitHeight: 1
    exclusionMode: ExclusionMode.Ignore
    color: anello.aperto ? Core.alfa(Core.c.fondo, 0.72) : "transparent"
    WlrLayershell.layer: WlrLayer.Overlay
    WlrLayershell.keyboardFocus: !anello.aperto ? WlrKeyboardFocus.None : (WlrKeyboardFocus.Exclusive)
    WlrLayershell.namespace: "corewm-anello"
    mask: Region { width: anello.aperto ? anello.width : 0; height: anello.aperto ? anello.height : 0 }
    Binding { target: anello.contentItem; property: "visible"; value: anello.aperto }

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
    // -1: nessuno spicchio aperto (così si parte all'apertura)
    property int scelto: -1
    readonly property bool vuoto: scelto < 0 && !ricerca.text.trim()
    // stile dock (sperimentale): le voci dello spicchio come icone affiancate;
    // i risultati della ricerca restano in righe
    readonly property bool dock: Core.config.stile_anello === "dock" && !ricerca.text
    // voci del dock: le risorse di Sistema diventano una voce ciascuna
    function vociDock() {
        const out = []
        for (const r of righe()) {
            if (r.risorse) {
                for (const v of r.risorse)
                    out.push({ titolo: v.nome, dettaglio: v.dettaglio, icona: v.icona, valore: v.valore, colore: "", azione: r.azione })
            } else out.push(r)
        }
        return out
    }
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
            righe.push({ titolo: e.name, dettaglio: e.genericName || "", valore: -1, colore: "", icona: Core.iconaApp(e),
                         azione: function () { Core.lanciaApp(e) } })
            // cercando, anche le azioni del .desktop ("Nuova finestra anonima"…)
            if (query && e.actions) {
                for (const a of e.actions) {
                    if (righe.length >= limite + 4) break
                    righe.push({ titolo: e.name + " · " + a.name, dettaglio: "", valore: -1, colore: "", icona: Core.iconaApp(e),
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
                titolo: h.nome, dettaglio: (h.url || h.indirizzo) + (h.tipo ? " · " + h.tipo : ""),
                valore: -1, colore: Core.coloreHost(h), icona: Core.iconaHost(h),
                azione: function () { Core.apriHost(h) }
            }))
    }

    function documenti(query, limite) {
        return Core.recenti
            .filter(d => !query || contiene(d.nome, query))
            .slice(0, limite)
            .map(d => ({
                titolo: d.nome, dettaglio: d.cartella, valore: -1, colore: "", icona: Core.icona("file-documento"),
                azione: function () { Core.apriDocumento(d.percorso) }
            }))
    }

    function scenari(query, limite) {
        return Core.scenari
            .filter(s => !query || contiene(s.nome, query))
            .slice(0, limite)
            .map(s => ({
                titolo: s.nome, dettaglio: s.descrizione || "", valore: -1, colore: "", icona: Core.icona("scenario"),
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
            { titolo: Core.tr("ui.esegui_comando", cmd), dettaglio: nome, valore: -1, colore: "",
              icona: Core.icona("linguetta-terminale"),
              azione: function () { Quickshell.execDetached([sh, "-c", cmd]) } },
            { titolo: Core.tr("ui.esegui_terminale", cmd), dettaglio: Core.config.terminale || "", valore: -1, colore: "",
              icona: Core.icona("linguetta-terminale"),
              // il terminale resta aperto con la shell dopo il comando
              azione: function () { Core.esegui(["term", sh, "-c", cmd + "; exec " + sh]) } }
        ]
    }

    // calcoli e conversioni (2+3, 10.0.0.0/22, 1536 MiB, timestamp, 0xff):
    // Invio copia il risultato negli appunti
    function calcoli(testo) {
        return Calcolo.calcola(testo).map(r => ({
            titolo: r.titolo, dettaglio: r.dettaglio, valore: -1, colore: "", icona: Core.icona("calcolo"),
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
            out.push({ titolo: nome, dettaglio: host ? Core.tr("ui.snippet_su", host) : cmd, valore: -1, colore: "", icona: Core.icona("comando"),
                       azione: function () { Core.esegui(["snippet", "run", nome].concat(host ? [host] : [])) } })
            if (completi)
                out.push({ titolo: Core.tr("ui.snippet_copia", nome), dettaglio: cmd, valore: -1, colore: "", icona: Core.icona("linguetta-appunti"),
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
            return nome ? [{ titolo: Core.tr("ui.scenario_salva_come", nome), dettaglio: Core.tr("ui.scenario_salva_dettaglio"), valore: -1, colore: "",
                             icona: Core.icona("scenario"), azione: function () { Core.salvaScenario(nome) } }] : []
        }
        if (q) {
            const calc = calcoli(testo)
            const trovati = calc.concat(snippet(q, 2, false), app(q, 5), host(q, 4), documenti(q, 3), scenari(q, 2)).slice(0, 10)
            // un calcolo riuscito non è un comando da eseguire
            if (calc.length) return trovati
            return trovati.length ? trovati.concat(comandi(testo)) : comandi(testo)
        }
        if (scelto < 0) return []
        const g = function (b) { return (b / 1073741824).toFixed(1) + " GB" }
        switch (spicchi[scelto].id) {
        case "app":
            // tutte le app, a tutto schermo, per prima: vicino all'esagono
            return [{ titolo: Core.tr("ui.tutte_le_app"), dettaglio: "Mod+P", valore: -1, colore: "", icona: Core.icona("spicchio-app"),
                      azione: function () { Core.lanciatoreAperto = true } }].concat(app("", 8))
        case "file":
            // sottomenu dei file recenti: la prima riga torna indietro
            if (sottomenu === "recenti")
                return [{ titolo: "‹ " + Core.tr("ui.indietro"), dettaglio: Core.tr("ui.file_recenti"), valore: -1, colore: "", icona: "",
                          resta: true, azione: function () { anello.esciSottomenu() } }].concat(documenti("", 12))
            // il file manager per primo: la prima riga è la più vicina all'esagono
            return [{ titolo: Core.tr("ui.file_manager"), dettaglio: "", valore: -1, colore: "", icona: Core.icona("file-manager"),
                      azione: function () { Core.apriFileManager() } },
                    { titolo: Core.tr("ui.file_recenti") + "  ›", dettaglio: Core.tr("ui.file_recenti_quanti", Core.recenti.length), valore: -1, colore: "",
                      icona: Core.icona("file-documento"), resta: true, azione: function () { anello.entraSottomenu("recenti") } }]
        case "host": return host("", 9)
        case "sistema": {
            const ris = Core.risorse
            const mon = function () { Core.apriMonitor() }
            // le risorse in una sola riga: icone, valore e barra (il nome nel suggerimento)
            const pc = function (a, b) { return Math.round(100 * a / Math.max(1, b)) + "%" }
            const voci = [
                { nome: Core.tr("ui.sistema_cpu"), icona: Core.icona("sistema-cpu"), dettaglio: Math.round(ris.cpu) + "%", valore: ris.cpu / 100 },
                { nome: Core.tr("ui.sistema_memoria") + " " + g(ris.mem_usata) + " / " + g(ris.mem_totale), icona: Core.icona("sistema-memoria"),
                  dettaglio: pc(ris.mem_usata, ris.mem_totale), valore: ris.mem_usata / Math.max(1, ris.mem_totale) },
                { nome: Core.tr("ui.sistema_disco") + " " + g(ris.disco_usato) + " / " + g(ris.disco_totale), icona: Core.icona("sistema-disco"),
                  dettaglio: pc(ris.disco_usato, ris.disco_totale), valore: ris.disco_usato / Math.max(1, ris.disco_totale) },
                { nome: Core.tr("ui.sistema_carico"), icona: Core.icona("sistema-carico"), dettaglio: ris.carico.toFixed(2), valore: -1 }
            ]
            if (ris.batteria >= 0)
                voci.push({ nome: Core.tr("ui.sistema_batteria"), icona: Core.icona("sistema-batteria"), dettaglio: ris.batteria + "%", valore: ris.batteria / 100 })
            const out = [{ risorse: voci, titolo: Core.tr("ui.spicchio_sistema"), dettaglio: "", valore: -1, colore: "", icona: "", azione: mon }]
            out.push({ titolo: Core.tr("ui.sistema_monitor"), icona: Core.icona("sistema-monitor"), dettaglio: Core.config.monitor, valore: -1, colore: "", azione: mon })
            if (Core.registrazione.attiva)
                out.push({ titolo: Core.tr("ui.registrazione_ferma"), icona: Core.icona("registra"), dettaglio: Core.registrazione.file.split("/").pop(), valore: -1, colore: Core.c.critico,
                           azione: function () { Core.fermaRegistrazione() } })
            else {
                out.push({ titolo: Core.tr("ui.registra_schermo"), icona: Core.icona("registra"), dettaglio: "wf-recorder", valore: -1, colore: "",
                           azione: function () { Core.registra("screen") } })
                out.push({ titolo: Core.tr("ui.registra_finestra"), icona: Core.icona("registra"), dettaglio: "", valore: -1, colore: "",
                           azione: function () { Core.registra("window") } })
            }
            out.push({ titolo: Core.tr("ui.qr_leggi"), icona: Core.icona("qr"), dettaglio: Core.tr("ui.qr_leggi_dettaglio"), valore: -1, colore: "",
                       azione: function () { Core.leggiQR() } })
            out.push({ titolo: Core.tr("ui.qr_fai"), icona: Core.icona("qr"), dettaglio: "", valore: -1, colore: "",
                       azione: function () { Core.qrDagliAppunti() } })
            return out
        }
        case "scenari":
            // salvare lo stato attuale: si scrive il nome dopo "+"
            return [{ titolo: Core.tr("ui.scenario_salva"), dettaglio: "+ " + Core.tr("ui.scenario_nome"), valore: -1, colore: "", icona: Core.icona("scenario"),
                      resta: true, azione: function () { anello.scelto = -1; ricerca.text = "+ "; ricerca.forceActiveFocus() } }]
                .concat(scenari("", 8))
        case "impostazioni":
            return [
                { icona: Core.icona("impostazioni-apri"), titolo: Core.tr("ui.impostazioni_apri"), dettaglio: "Super+,", valore: -1, colore: "",
                  azione: function () { Core.apriImpostazioni("generale") } },
                { icona: Core.icona("impostazioni-tema"), titolo: Core.tr("ui.impostazioni_tema", Core.tema.titolo), dettaglio: "", valore: -1, colore: "",
                  resta: true, azione: function () { Core.scegliTema(Core.prossimo(Core.temi, Core.tema.nome)) } },
                { icona: Core.icona("impostazioni-lingua"), titolo: Core.tr("ui.impostazioni_lingua", Core.lingua.toUpperCase()), dettaglio: "", valore: -1, colore: "",
                  resta: true, azione: function () { Core.scegliLingua(Core.prossimo(Core.lingue, Core.lingua)) } },
                { icona: Core.icona("impostazioni-ricarica"), titolo: Core.tr("ui.impostazioni_ricarica"), dettaglio: "", valore: -1, colore: "",
                  azione: function () { Core.esegui(["reload", "--notify"]) } },
                { icona: Core.icona("impostazioni-blocca"), titolo: Core.tr("ui.impostazioni_blocca"), dettaglio: Core.config.blocco, valore: -1, colore: "",
                  azione: function () { Core.blocca() } },
                { icona: Core.icona("impostazioni-esci"), titolo: Core.tr("ui.impostazioni_esci"), dettaglio: "", valore: -1, colore: Core.c.critico, pericolo: true,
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
        for (const r of (elenco.model || [])) if (!r.risorse) m = Math.max(m, misuraTitolo.advanceWidth(r.titolo || ""))
        return Math.max(340, Math.min(Math.max(340, width / 2 - raggioEst - distacco - 20), Math.ceil(m) + 100))
    }
    FontMetrics { id: misuraTitolo; font.family: Core.fontTitoli; font.pixelSize: 16; font.weight: Font.Bold }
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
                    required property int index
                    anchors.fill: parent
                    // antialiasing senza framebuffer MSAA: leggero anche senza GPU
                    preferredRendererType: Shape.CurveRenderer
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
                    readonly property string icona: Core.icona("spicchio-" + anello.spicchi[index].id)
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
                            riempimento: Core.c.fondo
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
                        text: Core.tr(anello.spicchi[index].chiave)
                        color: parent.attivo ? Core.c.fondo : Core.c.testo
                        font.family: Core.fontTitoli; font.pixelSize: parent.icona !== "" ? 11 : 15; font.weight: Font.Bold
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
                    // all'apertura il puntatore può già stare su uno spicchio:
                    // si apre solo quando lo si muove davvero
                    if (!anello.puntoApertura) { anello.puntoApertura = Qt.point(mouse.x, mouse.y); return }
                    if (Math.abs(mouse.x - anello.puntoApertura.x) + Math.abs(mouse.y - anello.puntoApertura.y) < 6) return
                    anello.puntoApertura = Qt.point(-100000, -100000)   // mosso: d'ora in poi segue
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
                // riga delle risorse: la cella sotto il puntatore (-1 nessuna)
                property int cellaSotto: -1
                width: anello.largElenco; height: 52

                Shape {
                    anchors.fill: parent
                    // antialiasing senza framebuffer MSAA: leggero anche senza GPU
                    preferredRendererType: Shape.CurveRenderer
                    ShapePath {
                        fillColor: Core.forza(riga.attiva ? Core.c.accento : Core.c.pannello)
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
                    visible: riga.modelData.colore !== ""
                    x: anello.specchio ? parent.width - 4 : 0
                    width: 4; height: parent.height
                    color: riga.modelData.colore || "transparent"
                }
                // riga delle risorse dello spicchio Sistema: una cella per risorsa
                Row {
                    id: risorse
                    visible: !!riga.modelData.risorse
                    readonly property var voci: riga.modelData.risorse || []
                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter
                              leftMargin: anello.specchio ? 22 : 10; rightMargin: anello.specchio ? 10 : 22 }
                    spacing: 6
                    Repeater {
                        model: risorse.voci
                        Item {
                            id: cella
                            required property var modelData
                            required property int index
                            readonly property bool sopra: riga.cellaSotto === index
                            z: sopra ? 1 : 0
                            width: (risorse.width - risorse.spacing * (risorse.voci.length - 1)) / Math.max(1, risorse.voci.length)
                            height: 40
                            Item {
                                id: iconaCella
                                width: 26; height: 26
                                // fondo scuro sulla riga accesa: le icone neon restano leggibili
                                Smussato {
                                    anchors.fill: parent
                                    visible: riga.attiva
                                    smusso: 5
                                    riempimento: Core.c.fondo
                                    linea: "transparent"
                                }
                                Icona { anchors.centerIn: parent; lato: 22; source: cella.modelData.icona || "" }
                            }
                            Text {
                                anchors { left: iconaCella.right; leftMargin: 4; right: parent.right; verticalCenter: iconaCella.verticalCenter }
                                elide: Text.ElideRight
                                text: cella.modelData.dettaglio
                                color: riga.attiva ? Core.c.fondo : Core.c.testo
                                font.family: Core.fontMono; font.pixelSize: 12; font.weight: Font.Bold
                            }
                            Rectangle {
                                visible: cella.modelData.valore >= 0
                                y: 32; width: parent.width; height: 4
                                color: riga.attiva ? Core.alfa(Core.c.fondo, 0.3) : Core.alfa(Core.c.accento, 0.15)
                                Rectangle {
                                    width: parent.width * Math.max(0, Math.min(1, cella.modelData.valore))
                                    height: parent.height
                                    color: riga.attiva ? Core.c.fondo
                                         : (cella.modelData.valore > 0.9 ? Core.c.critico : Core.c.accento)
                                }
                            }
                            // il nome della risorsa al passaggio del puntatore
                            Rectangle {
                                // dentro la riga (l'elenco taglia quello che esce)
                                visible: cella.sopra
                                y: 20
                                x: Math.max(-cella.x, Math.min(risorse.width - cella.x - width, (parent.width - width) / 2))
                                width: nomeCella.implicitWidth + 14; height: 20
                                color: Core.c.fondo
                                border.width: 1; border.color: Core.c.accento
                                Text {
                                    id: nomeCella
                                    anchors.centerIn: parent
                                    text: cella.modelData.nome
                                    color: Core.c.testo
                                    font.family: Core.fontMono; font.pixelSize: 11
                                }
                            }
                        }
                    }
                }
                Item {
                    id: iconaRiga
                    visible: !!riga.modelData.icona && !riga.modelData.risorse
                    x: anello.specchio ? 22 : 10
                    anchors.verticalCenter: parent.verticalCenter
                    width: 34; height: 34
                    // fondo scuro sulla riga accesa: le icone neon restano leggibili
                    Smussato {
                        anchors.fill: parent
                        visible: riga.attiva
                        smusso: 6
                        riempimento: Core.c.fondo
                        linea: "transparent"
                    }
                    Icona {
                        anchors.centerIn: parent
                        lato: 28
                        source: riga.modelData.icona || ""
                    }
                }
                Column {
                    visible: !riga.modelData.risorse
                    anchors { left: parent.left; right: parent.right; verticalCenter: parent.verticalCenter
                              leftMargin: (anello.specchio ? 24 : 16) + (iconaRiga.visible ? 38 : 0)
                              rightMargin: anello.specchio ? 12 : 28 }
                    spacing: 2
                    // titolo su tutta la larghezza, il dettaglio sotto: niente testo tagliato
                    Text {
                        id: titolo
                        width: parent.width
                        elide: Text.ElideRight
                        text: riga.modelData.titolo
                        color: riga.attiva ? Core.c.fondo : (riga.modelData.pericolo ? Core.c.critico : Core.c.testo)
                        font.family: Core.fontTitoli; font.pixelSize: 16; font.weight: Font.Bold
                    }
                    Text {
                        id: dettaglio
                        visible: text !== ""
                        width: parent.width
                        elide: Text.ElideMiddle
                        text: riga.modelData.dettaglio || ""
                        color: riga.attiva ? Core.c.fondo : Core.c.testoTenue
                        font.family: Core.fontMono; font.pixelSize: 11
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
                    // solo una riga del tutto visibile diventa quella scelta: una
                    // riga a metà farebbe saltare l'elenco mentre si scorre
                    onEntered: if (elenco.intera(riga)) elenco.currentIndex = riga.index
                    onExited: riga.cellaSotto = -1
                    onPositionChanged: mouse => {
                        if (risorse.visible) {
                            const p = mapToItem(risorse, mouse.x, mouse.y)
                            const n = risorse.voci.length
                            const passo = (risorse.width + risorse.spacing) / Math.max(1, n)
                            riga.cellaSotto = p.x >= 0 && p.x < risorse.width ? Math.min(n - 1, Math.floor(p.x / passo)) : -1
                        }
                        if (elenco.currentIndex !== riga.index && !scorri.running && elenco.intera(riga)) elenco.currentIndex = riga.index
                    }
                    onClicked: anello.attiva(riga.modelData)
                }
            }
        }
        // --- stile dock: icone affiancate, la prima vicino all'esagono ---
        ListView {
            id: barraDock
            readonly property real lato: 56
            readonly property real largMax: anello.lato === 0 || anello.lato === 3 ? anello.width - 80
                                          : anello.width / 2 - anello.raggioEst - anello.distacco - 30
            orientation: ListView.Horizontal
            layoutDirection: anello.specchio ? Qt.RightToLeft : Qt.LeftToRight
            spacing: 8
            width: Math.min(contentWidth, largMax)
            height: lato + 24
            clip: false
            interactive: contentWidth > width
            boundsBehavior: Flickable.StopAtBounds
            visible: !anello.vuoto && anello.dock
            model: anello.aperto && anello.dock ? anello.vociDock() : []
            highlightMoveDuration: Core.anim
            x: anello.lato === 0 || anello.lato === 3 ? anello.cx - width / 2
               : anello.specchio ? anello.cx - anello.raggioEst - anello.distacco - width
               : anello.cx + anello.raggioEst + anello.distacco
            y: anello.lato === 0 ? anello.cy - anello.raggioEst * 0.87 - anello.distacco - height
               : anello.lato === 3 ? anello.cy + anello.raggioEst * 0.87 + anello.distacco
               : anello.lato === 1 || anello.lato === 5 ? anello.cy - 10 - height
               : anello.cy + 10
            WheelHandler {
                target: null
                onWheel: ev => {
                    const d = ev.angleDelta.y !== 0 ? ev.angleDelta.y : ev.angleDelta.x
                    if (d < 0) barraDock.incrementCurrentIndex(); else barraDock.decrementCurrentIndex()
                }
            }
            delegate: Item {
                id: cellaDock
                required property var modelData
                required property int index
                readonly property bool attiva: ListView.isCurrentItem
                width: barraDock.lato; height: barraDock.height
                Smussato {
                    id: tessera
                    width: barraDock.lato; height: barraDock.lato
                    anchors.verticalCenter: parent.verticalCenter
                    smusso: 9
                    riempimento: cellaDock.attiva ? Core.c.accento : Core.c.pannello
                    linea: cellaDock.modelData.pericolo ? Core.c.critico : (cellaDock.attiva ? Core.c.accento : Core.c.lineaInattiva)
                    // evidenziazione: la voce sotto il puntatore cresce
                    scale: cellaDock.attiva ? 1.16 : 1
                    Behavior on scale { NumberAnimation { duration: 120; easing.type: Easing.OutCubic } }
                    Smussato {
                        anchors.centerIn: parent
                        width: 40; height: 40
                        visible: cellaDock.attiva && !!cellaDock.modelData.icona
                        smusso: 6
                        riempimento: Core.c.fondo
                        linea: "transparent"
                    }
                    Icona {
                        anchors.centerIn: parent
                        lato: 32
                        source: cellaDock.modelData.icona || ""
                    }
                    // senza icona: l'iniziale
                    Text {
                        visible: !cellaDock.modelData.icona
                        anchors.centerIn: parent
                        text: String(cellaDock.modelData.titolo || "?").replace(/^[‹+\s]+/, "").charAt(0).toUpperCase()
                        color: cellaDock.attiva ? Core.c.fondo : Core.c.testo
                        font.family: Core.fontTitoli; font.pixelSize: 22; font.weight: Font.Bold
                    }
                    // valore (risorse): una barra sottile in basso
                    Rectangle {
                        visible: cellaDock.modelData.valore >= 0
                        anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 6 }
                        height: 3
                        color: Core.alfa(cellaDock.attiva ? Core.c.fondo : Core.c.accento, 0.25)
                        Rectangle {
                            width: parent.width * Math.max(0, Math.min(1, cellaDock.modelData.valore))
                            height: parent.height
                            color: cellaDock.attiva ? Core.c.fondo : (cellaDock.modelData.valore > 0.9 ? Core.c.critico : Core.c.accento)
                        }
                    }
                    Rectangle {
                        visible: cellaDock.modelData.colore !== "" && cellaDock.modelData.colore !== undefined
                        anchors { left: parent.left; top: parent.top; bottom: parent.bottom; margins: 4 }
                        width: 3
                        color: cellaDock.modelData.colore || "transparent"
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
        // descrizione della voce scelta, sul lato lontano dall'esagono
        Smussato {
            id: etichettaDock
            readonly property var voce: barraDock.currentItem ? barraDock.currentItem.modelData : null
            readonly property real centro: barraDock.currentItem
                ? barraDock.x + barraDock.currentItem.x - barraDock.contentX + barraDock.lato / 2 : 0
            visible: barraDock.visible && voce !== null
            opacity: barraDock.opacity
            width: Math.max(testoDock.implicitWidth, dettaglioDock.implicitWidth) + 28
            height: dettaglioDock.text ? 46 : 30
            x: Math.max(8, Math.min(anello.width - width - 8, centro - width / 2))
            y: anello.versoAlto ? barraDock.y - height - 4 : barraDock.y + barraDock.height + 4
            smusso: 7
            riempimento: Core.c.fondo
            linea: Core.c.accento
            Behavior on x { NumberAnimation { duration: Core.anim; easing.type: Easing.OutCubic } }
            Column {
                anchors.centerIn: parent
                spacing: 2
                Text {
                    id: testoDock
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: etichettaDock.voce ? etichettaDock.voce.titolo : ""
                    color: etichettaDock.voce && etichettaDock.voce.pericolo ? Core.c.critico : Core.c.testo
                    font.family: Core.fontTitoli; font.pixelSize: 14; font.weight: Font.Bold
                }
                Text {
                    id: dettaglioDock
                    visible: text !== ""
                    anchors.horizontalCenter: parent.horizontalCenter
                    text: etichettaDock.voce ? (etichettaDock.voce.dettaglio || "") : ""
                    color: Core.c.testoTenue
                    font.family: Core.fontMono; font.pixelSize: 11
                }
            }
        }
        Text {
            visible: (anello.dock ? barraDock.count : elenco.count) === 0 && !anello.vuoto
            x: elenco.x; y: elenco.y + 16
            text: ricerca.text || anello.scelto < 0 ? Core.tr("ui.nessun_risultato")
                 : anello.spicchi[anello.scelto].id === "scenari" ? Core.tr("ui.scenari_vuoto")
                 : anello.spicchi[anello.scelto].id === "host" ? Core.tr("ui.host_vuoto")
                 : anello.spicchi[anello.scelto].id === "file" ? Core.tr("ui.documenti_vuoto")
                 : Core.tr("ui.nessun_risultato")
            width: anello.largElenco; wrapMode: Text.WordWrap
            color: Core.c.testoTenue
            font.family: Core.fontMono; font.pixelSize: 12
        }

        // --- ricerca ---
        Smussato {
            id: campoRicerca
            x: anello.cx - width / 2; y: anello.cimaRicerca
            width: 420; height: 38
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
                        // dock: avanti = lontano dall'esagono
                        const avanti = event.key === (anello.specchio ? Qt.Key_Left : Qt.Key_Right) || event.key === Qt.Key_Down
                        if (avanti) barraDock.incrementCurrentIndex(); else barraDock.decrementCurrentIndex()
                        event.accepted = true
                    } else if (event.key === Qt.Key_Down || event.key === Qt.Key_Up) {
                        // con le righe verso l'alto la prima è in basso
                        const avanti = (event.key === Qt.Key_Down) !== anello.versoAlto
                        if (avanti) elenco.incrementCurrentIndex(); else elenco.decrementCurrentIndex()
                        event.accepted = true
                    } else if (event.key === Qt.Key_Return || event.key === Qt.Key_Enter) {
                        const corrente = anello.dock ? barraDock.currentItem : elenco.currentItem
                        if (corrente) anello.attiva(corrente.modelData)
                        event.accepted = true
                    }
                }
            }
        }
        Text {
            anchors.horizontalCenter: campoRicerca.horizontalCenter
            y: campoRicerca.y + 46
            text: Core.tr("ui.anello_suggerimento")
            color: Core.c.testoTenue
            font.family: Core.fontMono; font.pixelSize: 11
        }
    }

    SystemClock { id: orologio; precision: SystemClock.Minutes }
}
