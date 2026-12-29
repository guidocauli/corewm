// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Impostazioni → Stampanti (corewmctl print, scan): stampanti di CUPS con
// stato, coda, default, opzioni, pagina di prova; aggiungere (stampanti
// trovate o indirizzo; di ciascuna le connessioni possibili e i driver per il
// modello, anche da pacchetti da installare o da un PPD), cambiare connessione
// e driver, sospendere, togliere;
// scanner SANE con modo, risoluzione, sorgente e formato. Aggiungere,
// togliere e sospendere chiedono l'autorizzazione (polkit).
import QtQuick
import Quickshell
import Quickshell.Io

Flickable {
    BarraScorrimento { fuori: 8 }
    onContentYChanged: Core.segnaScorrimento()
    id: imp
    contentHeight: col.implicitHeight
    clip: true

    readonly property bool visibile: Core.impostazioniAperte && Core.sezione === "printers"
    property var stampanti: []
    property var lavori: []
    property bool senzaCups: false
    property string errore: ""
    property string erroreDi: ""
    property string inCorso: ""
    property string aperta: ""               // stampante con le opzioni aperte
    property var opzioni: []
    property string modificata: ""           // stampante con descrizione e luogo aperti
    property string daTogliere: ""
    property string avviso: ""
    // aggiunta
    property var dispositivi: null           // stampanti trovate, con le connessioni
    property var scelto: null
    property string connessione: ""          // l'indirizzo scelto
    property var drivers: []
    property bool cercatoTesto: false        // drivers viene da una ricerca per testo
    property string ppd: ""                  // file PPD scelto a mano
    property var pacchetti: null             // pacchetti con altri driver
    property string erroreDriver: ""
    property string modifica: ""             // coda di cui si cambia la connessione
    // scanner
    property var scanner: null
    property var opzScanner: null
    property bool senzaSane: false
    property real avanzamento: -1
    property string scansione: ""            // l'ultimo file

    component Nota: Text { color: Core.c.dim_text; font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text"); wrapMode: Text.WordWrap }
    component Errore: Text { color: Core.c.critical; font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text"); wrapMode: Text.WordWrap }
    component Riga: Text { color: Core.c.text; font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text"); elide: Text.ElideRight }
    component Lettura: Process {
        id: lp
        property var fatto: function (d) {}
        property var fallito: function (e) {}
        stdout: StdioCollector { onStreamFinished: { try { lp.fatto(JSON.parse(text)) } catch (e) {} } }
        stderr: StdioCollector { onStreamFinished: if (text.trim()) lp.fallito(text.trim().replace(/^corewmctl:\s*/, "")) }
    }

    Lettura {
        id: procStampanti
        command: [Core.ctl, "--json", "print", "printers"]
        onExited: if (imp.ancora) { imp.ancora = false; Qt.callLater(imp.aggiorna) }
        fatto: d => {
            // si ricostruisce l'elenco solo se è cambiato: i campi aperti restano
            if (JSON.stringify(d) !== JSON.stringify(imp.stampanti)) imp.stampanti = d
            imp.senzaCups = false
        }
        fallito: e => { if (e.indexOf("CUPS") >= 0) imp.senzaCups = true; else { imp.errore = e; imp.erroreDi = "stato" } }
    }
    Lettura { id: procLavori; command: [Core.ctl, "--json", "print", "jobs"]; fatto: d => { if (JSON.stringify(d) !== JSON.stringify(imp.lavori)) imp.lavori = d } }
    Lettura { id: procOpzioni; fatto: d => imp.opzioni = d; fallito: e => { imp.errore = e; imp.erroreDi = imp.aperta } }
    Lettura {
        id: procDispositivi
        onStarted: imp.inCorso = "dispositivi"
        fatto: d => {
            imp.dispositivi = d
            // una sola stampante, o quella che si sta modificando: già aperta
            if (d.length === 1 && d[0].host !== "" || imp.modifica && d.length) imp.scegliApparecchio(d[0])
        }
        fallito: e => { imp.errore = e; imp.erroreDi = "aggiungi" }
        onExited: if (imp.inCorso === "dispositivi") imp.inCorso = ""
    }
    Lettura {
        id: procDriver
        fatto: d => {
            imp.drivers = d
            const c = d.find(x => x.recommended) || (imp.cercatoTesto && d.length === 1 ? d[0] : null)
            driver.valore = c ? c.name : ""
        }
        fallito: e => { imp.drivers = []; imp.erroreDriver = e }
    }
    Lettura { id: procPacchetti; fatto: d => imp.pacchetti = d }
    Process {
        id: procPPD
        command: [Core.ctl, "choose", "--title", Core.tr("ui.st_ppd_scegli"), "--filter", "PPD:*.ppd,*.ppd.gz,*.PPD"]
        stdout: StdioCollector { onStreamFinished: { const f = text.split("\n")[0]; if (f) imp.ppd = f } }
    }
    // i driver appena installati compaiono subito
    Connections {
        target: Core
        function onPkgFinito() {
            if (Core.pkgEsito !== "stampa-driver" && Core.pkgErrore === "") return
            if (!imp.scelto) return
            imp.erroreDriver = Core.pkgEsito === "stampa-driver" ? "" : Core.pkgErrore
            imp.cercaDriverPer()
            imp.cercaPacchetti()
        }
    }
    Lettura {
        id: procScanner
        command: [Core.ctl, "--json", "scan", "devices"]
        onStarted: imp.inCorso = "scanner"
        fatto: d => { imp.scanner = d; imp.senzaSane = false; if (d.length && !d.some(s => s.device === scSceltoScanner.valore)) imp.scegliScanner(d[0].device) }
        fallito: e => { if (e.indexOf("SANE") >= 0) imp.senzaSane = true; else { imp.errore = e; imp.erroreDi = "scan" } }
        onExited: imp.inCorso = ""
    }
    Lettura { id: procOpzScanner; fatto: d => imp.opzScanner = d; fallito: e => { imp.errore = e; imp.erroreDi = "scan" } }

    // una lettura in corso non si interrompe: lpstat può metterci qualche
    // secondo, e ricominciando ogni volta non finirebbe mai. ancora: dopo
    // un'azione, un'altra lettura appena finisce quella in corso
    property bool ancora: false
    function aggiorna(dopoAzione) {
        if (procStampanti.running) { if (dopoAzione) ancora = true } else procStampanti.running = true
        if (!procLavori.running) procLavori.running = true
    }
    onVisibileChanged: if (visibile) aggiorna()
    Component.onCompleted: if (visibile) aggiorna()
    // stato e coda si aggiornano ogni 4 secondi, solo con la pagina aperta
    Timer { interval: 4000; repeat: true; running: imp.visibile && !imp.senzaCups; onTriggered: imp.aggiorna() }

    // --- azioni ----------------------------------------------------------------------
    Process {
        id: procAzione
        property string di: ""
        property var poi: null
        stdout: StdioCollector { id: outAzione }
        stderr: StdioCollector {
            onStreamFinished: if (text.trim()) { imp.errore = text.trim().replace(/^corewmctl:\s*/, ""); imp.erroreDi = procAzione.di }
        }
        onExited: codice => {
            if (codice === 0 && procAzione.poi) procAzione.poi(outAzione.text)
            imp.inCorso = ""
            imp.aggiorna(true)
        }
    }
    function esegui(di, argv, poi) {
        if (procAzione.running) return
        errore = ""; erroreDi = ""; avviso = ""
        inCorso = di
        procAzione.di = di
        procAzione.poi = poi || null
        procAzione.command = [Core.ctl, "--json", "print"].concat(argv)
        procAzione.running = true
    }
    function apriOpzioni(nome) {
        if (aperta === nome) { aperta = ""; return }
        aperta = nome; opzioni = []
        procOpzioni.command = [Core.ctl, "--json", "print", "options", nome]
        procOpzioni.running = false; procOpzioni.running = true
    }
    // dopo un cambio: i valori come li ha salvati lpoptions
    function rileggiOpzioni() {
        if (!aperta) return
        procOpzioni.command = [Core.ctl, "--json", "print", "options", aperta]
        procOpzioni.running = false; procOpzioni.running = true
    }
    // testo "": tutti i dispositivi (autorizzazione); altrimenti un host o un indirizzo
    function cercaApparecchi(testo) {
        testo = testo.trim()
        if (testo.startsWith("-")) return
        errore = ""; erroreDi = ""; avviso = ""
        dispositivi = null; scelto = null; connessione = ""
        procDispositivi.running = false
        procDispositivi.command = [Core.ctl, "--json", "print", "discover"].concat(testo ? [testo] : [])
        procDispositivi.running = true
    }
    function scegliApparecchio(a) {
        scelto = a
        ppd = ""; cercaDrv.testo = ""; erroreDriver = ""
        nome.testo = nomeDa(a.model || a.name)
        descrNuova.testo = a.name || a.model || ""
        luogoNuovo.testo = a.location || ""
        const c = a.connections.find(x => x.recommended) || a.connections[0]
        scegliConnessione(c ? c.uri : "")
        cercaPacchetti()
    }
    function scegliConnessione(u) {
        connessione = u
        cercaDriverPer()
    }
    function _leggiDriver(argv, testo) {
        procDriver.running = false
        drivers = []; driver.valore = ""; erroreDriver = ""
        cercatoTesto = testo
        procDriver.command = [Core.ctl, "--json", "print"].concat(argv)
        procDriver.running = true
    }
    // i driver per la stampante e la connessione scelte
    function cercaDriverPer() {
        if (!scelto || !connessione) return
        const c = scelto.connections.find(x => x.uri === connessione)
        _leggiDriver(["drivers-for", connessione, "--make", scelto.make, "--model", scelto.model, "--languages", scelto.languages.join(",")]
                     .concat(c && c.driverless ? ["--driverless"] : []), false)
    }
    // i driver che contengono il testo; senza testo, di nuovo quelli proposti
    function cercaDriver(t) {
        if (!t.trim()) { cercaDriverPer(); return }
        _leggiDriver(["drivers"].concat(t.trim().split(/\s+/)), true)
    }
    function cercaPacchetti() {
        procPacchetti.running = false
        pacchetti = null
        procPacchetti.command = [Core.ctl, "--json", "print", "driver-packages"].concat(scelto && scelto.make && !scelto.make.startsWith("-") ? [scelto.make] : [])
        procPacchetti.running = true
    }
    function nomeTipo(k) { return Core.tr("ui.st_con_" + k) }
    function nomeConnessione(c) {
        return nomeTipo(c.kind) + (c.by_name ? " · " + Core.tr("ui.st_con_nome") : "") + (c.driverless ? " · " + Core.tr("ui.st_con_senza_driver") : "")
               + (c.recommended ? "  — " + Core.tr("ui.st_consigliato") : "")
    }
    function dettaglioDriver(d) {
        return (d.kind ? Core.tr("ui.st_drv_" + d.kind) : "") + (d.recommended ? " · " + Core.tr("ui.st_consigliato") : "")
    }
    readonly property string notaDriver: {
        if (procDriver.running || !scelto) return ""
        if (drivers.length === 0) return Core.tr("ui.st_drv_vuoto")
        if (cercatoTesto || drivers.some(d => d.kind === "model" || d.kind === "driverless" && d.recommended)) return ""
        return Core.tr("ui.st_drv_solo_generici")
    }
    function modificaCoda(p) {
        azzera()
        modifica = p.name
        indirizzo.testo = p.uri
        cercaApparecchi(p.uri)
        tVai.restart()
    }
    function azzera() {
        procDispositivi.running = false; procDriver.running = false
        modifica = ""; scelto = null; connessione = ""; dispositivi = null; drivers = []; ppd = ""; pacchetti = null
        indirizzo.testo = ""; cercaDrv.testo = ""; nome.testo = ""; descrNuova.testo = ""; luogoNuovo.testo = ""
        erroreDriver = ""
        if (erroreDi === "aggiungi") { errore = ""; erroreDi = "" }
    }
    Timer { id: tVai; interval: 50; onTriggered: imp.contentY = Math.max(0, Math.min(titoloAggiungi.y - 12, imp.contentHeight - imp.height)) }
    function salvaCoda() {
        const drv = ppd ? ["--ppd", ppd] : [driver.valore]
        if (modifica) {
            const n = modifica
            esegui("aggiungi", ["set", n, connessione].concat(drv), () => { azzera(); avviso = Core.tr("ui.st_cambiata", n) })
            return
        }
        let a = ["add", nome.testo.trim(), connessione].concat(drv)
        if (descrNuova.testo.trim()) a = a.concat(["--description", descrNuova.testo.trim()])
        if (luogoNuovo.testo.trim()) a = a.concat(["--location", luogoNuovo.testo.trim()])
        esegui("aggiungi", a, () => { azzera(); avviso = Core.tr("ui.st_aggiunta") })
    }
    // un nome di coda dal nome del dispositivo: lettere, cifre, _ . -
    function nomeDa(s) {
        return (s || "").replace(/[^A-Za-z0-9_.-]+/g, "_").replace(/^[-_.]+|_+$/g, "").slice(0, 60)
    }
    function scegliScanner(dev) {
        scSceltoScanner.valore = dev
        opzScanner = null
        procOpzScanner.command = [Core.ctl, "--json", "scan", "options", dev]
        procOpzScanner.running = false; procOpzScanner.running = true
    }
    function statoTesto(p) {
        if (p.state === "printing") return Core.tr("ui.st_in_stampa")
        if (p.state === "disabled") return Core.tr("ui.st_sospesa") + (p.reason && p.reason !== "Paused" ? ": " + p.reason : "")
        return Core.tr("ui.st_pronta")
    }

    // scansione: l'avanzamento da scanimage (stderr), il file da stdout
    Process {
        id: procScan
        stdout: StdioCollector { id: outScan }
        stderr: SplitParser {
            splitMarker: "\r"
            onRead: r => {
                const m = /Progress:\s*([\d.]+)%/.exec(r)
                if (m) imp.avanzamento = Number(m[1]) / 100
                else if (r.trim() && !/^\s*$/.test(r) && r.indexOf("Progress") < 0) imp.ultimoScan = r.trim()
            }
        }
        onExited: codice => {
            imp.avanzamento = -1
            imp.inCorso = ""
            if (codice === 0) { try { imp.scansione = JSON.parse(outScan.text).file } catch (e) {} }
            else { imp.errore = (imp.ultimoScan || Core.tr("ui.st_scan_fallita")).replace(/^corewmctl:\s*/, ""); imp.erroreDi = "scan" }
        }
    }
    property string ultimoScan: ""
    function scansiona() {
        if (procScan.running || !scSceltoScanner.valore) return
        errore = ""; erroreDi = ""; scansione = ""; ultimoScan = ""
        inCorso = "scan"; avanzamento = 0
        let a = [Core.ctl, "--json", "scan", "run", scSceltoScanner.valore, "--format", scFormato.valore]
        if (scModo.valore) a = a.concat(["--mode", scModo.valore])
        if (scRis.valore) a = a.concat(["--resolution", scRis.valore])
        if (scSorgente.valore) a = a.concat(["--source", scSorgente.valore])
        procScan.command = a
        procScan.running = true
    }

    Column {
        id: col
        width: imp.width
        spacing: 12

        Scheda {
            nome: "printers"
            // --- stampanti ---
            Titoletto { width: col.width; testo: "ui.st_stampanti" }
            Nota { width: col.width; visible: imp.senzaCups; text: Core.tr("ui.st_senza_cups") }
            Nota { width: col.width; visible: !imp.senzaCups && imp.stampanti.length === 0; text: Core.tr("ui.st_nessuna") }
            Errore { width: col.width; visible: imp.erroreDi === "stato" && imp.errore !== ""; text: imp.errore }
            Repeater {
                model: imp.stampanti
                Smussato {
                    id: sp
                    required property var modelData
                    readonly property var p: modelData
                    width: col.width
                    // l'altezza si prende a disposizione finita: Flow la cambia
                    // mentre si dispone, e la cornice resterebbe quella di prima
                    height: Core.alto(90)
                    function adatta() { height = colP.implicitHeight + 16 }
                    riempimento: p.default ? Core.alfa(Core.c.accent, 0.08) : Core.c.surface
                    Column {
                        id: colP
                        x: 12; y: 8; width: sp.width - 24
                        onImplicitHeightChanged: Qt.callLater(sp.adatta)
                        Component.onCompleted: Qt.callLater(sp.adatta)
                        spacing: 8
                        Column {
                            id: testata
                            width: sp.width - 24
                            spacing: 8
                            Column {
                                width: sp.width - 24
                                Riga {
                                    width: parent.width
                                    text: (sp.p.description || sp.p.name) + (sp.p.default ? "  · " + Core.tr("ui.st_default") : "")
                                }
                                Text {
                                    width: parent.width; elide: Text.ElideRight
                                    font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                                    color: sp.p.state === "disabled" ? Core.c.maintenance : sp.p.state === "printing" ? Core.c.accent : Core.c.dim_text
                                    text: imp.statoTesto(sp.p) + (sp.p.jobs ? "  ·  " + Core.tr("ui.st_in_coda", sp.p.jobs) : "")
                                          + (sp.p.location ? "  ·  " + sp.p.location : "") + "  ·  " + sp.p.uri
                                }
                            }
                            Flow {
                                width: sp.width - 24
                                spacing: 6
                                Pulsante {
                                    implicitHeight: Core.alto(28); dimensione: 11; contorno: true
                                    visible: !sp.p.default
                                    testo: Core.tr("ui.st_rendi_default")
                                    onPremuto: imp.esegui(sp.p.name, ["default", sp.p.name])
                                }
                                Pulsante {
                                    implicitHeight: Core.alto(28); dimensione: 11; contorno: true
                                    testo: Core.tr("ui.st_prova")
                                    onPremuto: imp.esegui(sp.p.name, ["test", sp.p.name], () => imp.avviso = Core.tr("ui.st_prova_inviata", sp.p.description || sp.p.name))
                                }
                                Pulsante {
                                    implicitHeight: Core.alto(28); dimensione: 11
                                    accento: imp.aperta === sp.p.name; contorno: !accento
                                    testo: Core.tr("ui.st_opzioni")
                                    onPremuto: imp.apriOpzioni(sp.p.name)
                                }
                                Pulsante {
                                    implicitHeight: Core.alto(28); dimensione: 11
                                    accento: imp.modifica === sp.p.name; contorno: !accento
                                    testo: Core.tr("ui.st_connessione_driver")
                                    onPremuto: imp.modificaCoda(sp.p)
                                }
                                Pulsante {
                                    implicitHeight: Core.alto(28); dimensione: 11; contorno: true
                                    testo: Core.tr(sp.p.state === "disabled" ? "ui.st_riprendi" : "ui.st_sospendi")
                                    onPremuto: imp.esegui(sp.p.name, [sp.p.state === "disabled" ? "enable" : "disable", sp.p.name])
                                }
                                Pulsante {
                                    implicitHeight: Core.alto(28); dimensione: 11
                                    colore: Core.c.critical; contorno: imp.daTogliere !== sp.p.name; accento: imp.daTogliere === sp.p.name
                                    testo: imp.daTogliere === sp.p.name ? Core.tr("ui.st_conferma") : Core.tr("ui.st_rimuovi")
                                    onPremuto: {
                                        if (imp.daTogliere !== sp.p.name) { imp.daTogliere = sp.p.name; tTogli.restart(); return }
                                        imp.daTogliere = ""
                                        imp.esegui(sp.p.name, ["remove", sp.p.name])
                                    }
                                }
                            }
                        }
                        // opzioni del driver (default dell'utente) e descrizione
                        Column {
                            visible: imp.aperta === sp.p.name
                            width: parent.width
                            spacing: 8
                            Nota { width: parent.width; text: Core.tr("ui.st_opzioni_aiuto") }
                            Flow {
                                width: parent.width
                                spacing: 10
                                Repeater {
                                    model: imp.aperta === sp.p.name ? imp.opzioni : []
                                    Column {
                                        required property var modelData
                                        spacing: 4
                                        Nota { text: modelData.label }
                                        Tendina {
                                            width: 220
                                            voci: modelData.choices.map(c => ({ id: c, text: c }))
                                            valore: modelData.value
                                            onScelto: v => imp.esegui(sp.p.name, ["option-set", sp.p.name, modelData.key, v], () => imp.rileggiOpzioni())
                                        }
                                    }
                                }
                            }
                            Row {
                                spacing: 10
                                CampoTesto { id: descr; width: 240; etichetta: Core.tr("ui.st_descrizione"); testo: sp.p.description }
                                CampoTesto { id: luogo; width: 240; etichetta: Core.tr("ui.st_luogo"); testo: sp.p.location }
                                Pulsante {
                                    anchors.bottom: parent.bottom
                                    implicitHeight: Core.alto(30); dimensione: 12; contorno: true
                                    testo: Core.tr("ui.st_salva")
                                    onPremuto: imp.esegui(sp.p.name, ["describe", sp.p.name, descr.testo.trim(), luogo.testo.trim()])
                                }
                            }
                        }
                        Errore { width: parent.width; visible: !!sp.p.missing_filter; text: Core.tr("ui.st_senza_filtro") }
                        Errore { width: parent.width; visible: imp.erroreDi === sp.p.name && imp.errore !== ""; text: imp.errore }
                    }
                }
            }
            Timer { id: tTogli; interval: 5000; onTriggered: imp.daTogliere = "" }
            Text { width: col.width; visible: imp.avviso !== ""; text: imp.avviso; color: Core.c.accent; font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text"); wrapMode: Text.WordWrap }

            // --- coda di stampa ---
            Titoletto { width: col.width; testo: "ui.st_coda"; visible: !imp.senzaCups }
            Nota { width: col.width; visible: !imp.senzaCups && imp.lavori.length === 0; text: Core.tr("ui.st_coda_vuota") }
            Repeater {
                model: imp.lavori
                Item {
                    required property var modelData
                    width: col.width; height: Core.alto(30)
                    Text {
                        anchors { left: parent.left; right: annulla.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                        elide: Text.ElideRight
                        font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                        color: modelData.active ? Core.c.accent : Core.c.text
                        text: (modelData.active ? "▶ " : "") + (modelData.title || modelData.id) + "   " + modelData.printer + " · " + modelData.user
                              + " · " + Math.max(1, Math.round(modelData.bytes / 1024)) + " KB · " + modelData.date
                    }
                    Pulsante {
                        id: annulla
                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                        implicitHeight: Core.alto(26); dimensione: 11; contorno: true; colore: Core.c.critical
                        testo: Core.tr("ui.st_annulla")
                        onPremuto: imp.esegui("coda", ["cancel", modelData.id])
                    }
                }
            }
            Errore { width: col.width; visible: imp.erroreDi === "coda" && imp.errore !== ""; text: imp.errore }

            // --- aggiungi ---
            Titoletto { id: titoloAggiungi; width: col.width; testo: imp.modifica ? "ui.st_modifica" : "ui.st_aggiungi"; visible: !imp.senzaCups }
            Column {
                width: col.width
                spacing: 10
                visible: !imp.senzaCups
                Nota { width: parent.width; text: Core.tr(imp.modifica ? "ui.st_modifica_aiuto" : "ui.st_aggiungi_aiuto") }
                Pulsante {
                    visible: !imp.modifica
                    implicitHeight: Core.alto(34); dimensione: 12; contorno: true
                    testo: Core.tr(imp.inCorso === "dispositivi" ? "ui.st_ricerca" : "ui.st_cerca_dispositivi")
                    onPremuto: imp.cercaApparecchi("")
                }
                Row {
                    id: rigaIndirizzo
                    spacing: 10
                    CampoTesto { id: indirizzo; width: Math.min(360, col.width - bRileva.width - bLascia.width - 20); etichetta: Core.tr("ui.st_indirizzo"); onInvio: imp.cercaApparecchi(testo) }
                    Pulsante {
                        id: bRileva
                        anchors.bottom: parent.bottom
                        implicitHeight: Core.alto(34); dimensione: 12; contorno: true
                        testo: Core.tr("ui.st_rileva")
                        onPremuto: imp.cercaApparecchi(indirizzo.testo)
                    }
                    Pulsante {
                        id: bLascia
                        anchors.bottom: parent.bottom
                        visible: imp.modifica !== "" || !!imp.scelto
                        implicitHeight: Core.alto(34); dimensione: 12; contorno: true
                        testo: Core.tr("ui.st_lascia")
                        onPremuto: imp.azzera()
                    }
                }
                Nota { width: parent.width; visible: imp.inCorso !== "dispositivi" && !!imp.dispositivi && imp.dispositivi.length === 0; text: Core.tr("ui.st_nessun_dispositivo") }
                Repeater {
                    model: imp.modifica ? [] : imp.dispositivi || []
                    Rectangle {
                        id: rigaApp
                        required property var modelData
                        readonly property bool scelta: imp.scelto === modelData
                        width: col.width; height: Core.alto(44)
                        color: scelta ? Core.alfa(Core.c.accent, 0.12) : (mDisp.containsMouse ? Core.alfa(Core.c.accent, 0.06) : "transparent")
                        Column {
                            anchors { left: parent.left; leftMargin: 10; right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                            spacing: 2
                            Riga { width: parent.width; text: rigaApp.modelData.name || rigaApp.modelData.model }
                            Nota {
                                width: parent.width; wrapMode: Text.NoWrap; elide: Text.ElideRight
                                text: [rigaApp.modelData.model !== rigaApp.modelData.name ? rigaApp.modelData.model : "", rigaApp.modelData.location, rigaApp.modelData.host,
                                       rigaApp.modelData.connections.map(c => imp.nomeTipo(c.kind)).filter((x, i, l) => l.indexOf(x) === i).join(", ")].filter(x => x).join("  ·  ")
                            }
                        }
                        MouseArea { id: mDisp; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: imp.scegliApparecchio(rigaApp.modelData) }
                    }
                }

                // --- connessione, driver e nome dell'apparecchio scelto ---
                Column {
                    width: parent.width
                    spacing: 10
                    visible: !!imp.scelto
                    Titoletto { width: parent.width; testo: "ui.st_connessione" }
                    Repeater {
                        model: imp.scelto ? imp.scelto.connections : []
                        Rectangle {
                            id: rigaConn
                            required property var modelData
                            readonly property bool scelta: imp.connessione === modelData.uri
                            width: col.width; height: Core.alto(44)
                            color: scelta ? Core.alfa(Core.c.accent, 0.12) : (mConn.containsMouse ? Core.alfa(Core.c.accent, 0.06) : "transparent")
                            Accessible.role: Accessible.RadioButton
                            Accessible.name: imp.nomeConnessione(modelData)
                            Rectangle {
                                id: pallino
                                anchors { left: parent.left; leftMargin: 10; verticalCenter: parent.verticalCenter }
                                width: 12; height: 12; radius: 6; color: "transparent"
                                border { width: 1; color: rigaConn.scelta ? Core.c.accent : Core.c.dim_text }
                                Rectangle { anchors.centerIn: parent; width: 6; height: 6; radius: 3; color: Core.c.accent; visible: rigaConn.scelta }
                            }
                            Column {
                                anchors { left: pallino.right; leftMargin: 10; right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                                spacing: 2
                                Riga { width: parent.width; text: imp.nomeConnessione(rigaConn.modelData) }
                                Nota { width: parent.width; wrapMode: Text.NoWrap; elide: Text.ElideMiddle; text: rigaConn.modelData.uri }
                            }
                            MouseArea { id: mConn; anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: imp.scegliConnessione(rigaConn.modelData.uri) }
                        }
                    }
                    Titoletto { width: parent.width; testo: "ui.st_driver" }
                    Flow {
                        width: parent.width
                        spacing: 10
                        Column {
                            spacing: 5
                            Nota { text: imp.ppd ? Core.tr("ui.st_driver_ppd") : Core.tr(imp.cercatoTesto ? "ui.st_driver_trovati" : "ui.st_driver_scelto", imp.drivers.length) }
                            Tendina {
                                id: driver
                                width: Math.min(460, col.width)
                                enabled: !imp.ppd; opacity: enabled ? 1 : 0.5
                                vuoto: Core.tr(procDriver.running ? "ui.st_ricerca" : "ui.st_driver_nessuno")
                                voci: imp.drivers.map(d => ({ id: d.name, text: d.description, dettaglio: imp.dettaglioDriver(d) }))
                                onScelto: v => valore = v
                            }
                        }
                        CampoTesto { id: cercaDrv; width: 220; etichetta: Core.tr("ui.st_cerca_driver"); onInvio: imp.cercaDriver(testo) }
                    }
                    Nota { width: parent.width; visible: !imp.ppd && imp.notaDriver !== ""; text: imp.notaDriver }
                    Flow {
                        width: parent.width
                        spacing: 10
                        Pulsante {
                            visible: !!imp.pacchetti && imp.pacchetti.missing.length > 0
                            implicitHeight: Core.alto(30); dimensione: 12; contorno: true
                            testo: Core.tr(Core.pkgInCorso === "stampa-driver" ? "ui.st_driver_installo" : "ui.st_driver_installa")
                            onPremuto: if (Core.pkgInCorso === "") Core.pkgOpera("stampa-driver", ["install"].concat(imp.pacchetti.missing))
                        }
                        Pulsante {
                            implicitHeight: Core.alto(30); dimensione: 12; contorno: true
                            testo: Core.tr(imp.ppd ? "ui.st_ppd_togli" : "ui.st_ppd_scegli")
                            onPremuto: { if (imp.ppd) imp.ppd = ""; else if (!procPPD.running) procPPD.running = true }
                        }
                        Nota { visible: imp.ppd !== ""; height: Core.alto(30); verticalAlignment: Text.AlignVCenter; text: imp.ppd.replace(/^.*\//, "") }
                    }
                    Nota {
                        width: parent.width
                        visible: !!imp.pacchetti && (imp.pacchetti.missing.length > 0 || imp.pacchetti.aur.length > 0)
                        text: !imp.pacchetti ? "" : [imp.pacchetti.missing.length ? Core.tr("ui.st_driver_pacchetti", imp.pacchetti.missing.join(", ")) : "",
                                                     imp.pacchetti.aur.length ? Core.tr("ui.st_driver_aur", imp.pacchetti.aur.join(", ")) : ""].filter(x => x).join("\n")
                    }
                    Nota { width: parent.width; visible: Core.pkgInCorso === "stampa-driver"; wrapMode: Text.NoWrap; elide: Text.ElideRight; text: Core.pkgContaRighe >= 0 && Core.pkgRighe.length ? Core.pkgRighe[Core.pkgRighe.length - 1] : "" }
                    Errore { width: parent.width; visible: imp.erroreDriver !== ""; text: imp.erroreDriver }
                    Titoletto { width: parent.width; testo: "ui.st_nome"; visible: !imp.modifica }
                    Flow {
                        width: parent.width
                        spacing: 10
                        visible: !imp.modifica
                        CampoTesto { id: nome; width: 220; etichetta: Core.tr("ui.st_nome_coda") }
                        CampoTesto { id: descrNuova; width: 240; etichetta: Core.tr("ui.st_descrizione") }
                        CampoTesto { id: luogoNuovo; width: 200; etichetta: Core.tr("ui.st_luogo") }
                    }
                    Pulsante {
                        readonly property bool pronto: imp.connessione !== "" && (imp.ppd !== "" || driver.attuale !== null) && (imp.modifica !== "" || nome.testo.trim() !== "")
                        implicitHeight: Core.alto(30); dimensione: 12; accento: true
                        enabled: pronto; opacity: pronto ? 1 : 0.5
                        testo: imp.inCorso === "aggiungi" ? "…" : Core.tr(imp.modifica ? "ui.st_applica" : "ui.st_aggiungi_pulsante")
                        onPremuto: imp.salvaCoda()
                    }
                }
                Errore { width: parent.width; visible: imp.erroreDi === "aggiungi" && imp.errore !== ""; text: imp.errore }
            }

        }
        Scheda {
            nome: "scanner"
            // --- scanner ---
            Nota { width: col.width; visible: imp.senzaSane; text: Core.tr("ui.st_senza_sane") }
            Row {
                spacing: 10
                visible: !imp.senzaSane
                Pulsante {
                    implicitHeight: Core.alto(30); dimensione: 12; contorno: true
                    testo: imp.inCorso === "scanner" ? "…" : Core.tr("ui.st_cerca_scanner")
                    onPremuto: if (!procScanner.running) { imp.errore = ""; procScanner.running = true }
                }
                Nota { anchors.verticalCenter: parent.verticalCenter; visible: !!imp.scanner && imp.scanner.length === 0; text: Core.tr("ui.st_nessuno_scanner") }
            }
            Flow {
                width: col.width
                spacing: 10
                visible: !!imp.scanner && imp.scanner.length > 0
                Column {
                    spacing: 4
                    Nota { text: Core.tr("ui.st_scanner_scelto") }
                    Tendina {
                        id: scSceltoScanner
                        width: 300
                        voci: (imp.scanner || []).map(s => ({ id: s.device, text: (s.vendor + " " + s.model).trim() + " · " + s.device }))
                        onScelto: v => imp.scegliScanner(v)
                    }
                }
                Column {
                    spacing: 4
                    visible: !!imp.opzScanner && (imp.opzScanner.modes || []).length > 0
                    Nota { text: Core.tr("ui.st_modo") }
                    Tendina { id: scModo; width: 140; voci: (imp.opzScanner ? imp.opzScanner.modes || [] : []).map(m => ({ id: m, text: m })); valore: imp.opzScanner ? imp.opzScanner.mode || "" : ""; onScelto: v => valore = v }
                }
                Column {
                    spacing: 4
                    visible: !!imp.opzScanner && (imp.opzScanner.resolutions || []).length > 0
                    Nota { text: Core.tr("ui.st_risoluzione") }
                    Tendina { id: scRis; width: 120; voci: (imp.opzScanner ? imp.opzScanner.resolutions || [] : []).map(r => ({ id: String(r), text: r + " dpi" })); valore: imp.opzScanner && imp.opzScanner.resolution ? String(imp.opzScanner.resolution) : ""; onScelto: v => valore = v }
                }
                Column {
                    spacing: 4
                    visible: !!imp.opzScanner && (imp.opzScanner.sources || []).length > 1
                    Nota { text: Core.tr("ui.st_sorgente") }
                    Tendina { id: scSorgente; width: 220; voci: (imp.opzScanner ? imp.opzScanner.sources || [] : []).map(s => ({ id: s, text: s })); valore: imp.opzScanner ? imp.opzScanner.source || "" : ""; onScelto: v => valore = v }
                }
                Column {
                    spacing: 4
                    Nota { text: Core.tr("ui.st_formato") }
                    Tendina { id: scFormato; width: 100; voci: [{ id: "pdf", text: "PDF" }, { id: "png", text: "PNG" }, { id: "jpeg", text: "JPEG" }, { id: "tiff", text: "TIFF" }]; valore: "pdf"; onScelto: v => valore = v }
                }
            }
            Row {
                spacing: 10
                visible: !!imp.scanner && imp.scanner.length > 0
                Pulsante {
                    implicitHeight: Core.alto(30); dimensione: 12; accento: true
                    testo: imp.inCorso === "scan" ? Math.round(Math.max(0, imp.avanzamento) * 100) + "%" : Core.tr("ui.st_scansiona")
                    onPremuto: imp.scansiona()
                }
                // barra di avanzamento
                Rectangle {
                    anchors.verticalCenter: parent.verticalCenter
                    visible: imp.avanzamento >= 0
                    width: 240; height: 6; color: Core.alfa(Core.c.accent, 0.15)
                    Rectangle { width: parent.width * Math.max(0, imp.avanzamento); height: parent.height; color: Core.c.accent }
                }
            }
            Row {
                spacing: 10
                visible: imp.scansione !== ""
                Riga { anchors.verticalCenter: parent.verticalCenter; width: Math.min(col.width - 260, implicitWidth); text: imp.scansione }
                Pulsante { implicitHeight: Core.alto(28); dimensione: 11; contorno: true; testo: Core.tr("ui.st_apri"); onPremuto: Core.apriFile(imp.scansione) }
                Pulsante { implicitHeight: Core.alto(28); dimensione: 11; contorno: true; testo: Core.tr("ui.st_apri_cartella"); onPremuto: Core.apriFile(imp.scansione.replace(/\/[^\/]*$/, "")) }
            }
            Errore { width: col.width; visible: imp.erroreDi === "scan" && imp.errore !== ""; text: imp.errore }
        }
        Item { width: 1; height: 10 }
    }
}
