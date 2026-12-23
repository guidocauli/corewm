// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Impostazioni → Stampanti (corewmctl print, scan): stampanti di CUPS con
// stato, coda, default, opzioni, pagina di prova; aggiungere (dispositivi
// trovati o indirizzo, IPP Everywhere o driver), sospendere, togliere;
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
    property var dispositivi: null
    property var drivers: []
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
        fatto: d => { imp.stampanti = d; imp.senzaCups = false }
        fallito: e => { if (e.indexOf("CUPS") >= 0) imp.senzaCups = true; else { imp.errore = e; imp.erroreDi = "stato" } }
    }
    Lettura { id: procLavori; command: [Core.ctl, "--json", "print", "jobs"]; fatto: d => imp.lavori = d }
    Lettura { id: procOpzioni; fatto: d => imp.opzioni = d; fallito: e => { imp.errore = e; imp.erroreDi = imp.aperta } }
    Lettura {
        id: procDispositivi
        command: [Core.ctl, "--json", "print", "devices"]
        onStarted: imp.inCorso = "dispositivi"
        fatto: d => imp.dispositivi = d
        fallito: e => { imp.errore = e; imp.erroreDi = "aggiungi" }
        onExited: imp.inCorso = ""
    }
    // autoScegli: dopo la scelta di un dispositivo non IPP, il primo driver trovato
    property bool autoScegli: false
    Lettura { id: procDriver; fatto: d => { imp.drivers = d; if (imp.autoScegli && d.length > 1) driver.valore = d[1].name; imp.autoScegli = false }; fallito: e => { imp.errore = e; imp.erroreDi = "aggiungi" } }
    Lettura {
        id: procScanner
        command: [Core.ctl, "--json", "scan", "devices"]
        onStarted: imp.inCorso = "scanner"
        fatto: d => { imp.scanner = d; imp.senzaSane = false; if (d.length && !d.some(s => s.device === scSceltoScanner.valore)) imp.scegliScanner(d[0].device) }
        fallito: e => { if (e.indexOf("SANE") >= 0) imp.senzaSane = true; else { imp.errore = e; imp.erroreDi = "scan" } }
        onExited: imp.inCorso = ""
    }
    Lettura { id: procOpzScanner; fatto: d => imp.opzScanner = d; fallito: e => { imp.errore = e; imp.erroreDi = "scan" } }

    function aggiorna() {
        procStampanti.running = false; procStampanti.running = true
        procLavori.running = false; procLavori.running = true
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
            imp.aggiorna()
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
    function cercaDriver(t) {
        procDriver.command = [Core.ctl, "--json", "print", "drivers"].concat(t.trim() ? t.trim().split(/\s+/) : [])
        procDriver.running = false; procDriver.running = true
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
                height: colP.implicitHeight + 16
                riempimento: p.default ? Core.alfa(Core.c.accent, 0.08) : Core.c.surface
                Column {
                    id: colP
                    x: 12; y: 8; width: parent.width - 24
                    spacing: 8
                    Item {
                        width: parent.width; height: Core.alto(40)
                        Column {
                            anchors { left: parent.left; right: bottoni.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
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
                        Row {
                            id: bottoni
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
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
        Titoletto { width: col.width; testo: "ui.st_aggiungi"; visible: !imp.senzaCups }
        Column {
            width: col.width
            spacing: 10
            visible: !imp.senzaCups
            Nota { width: parent.width; text: Core.tr("ui.st_aggiungi_aiuto") }
            Pulsante {
                implicitHeight: Core.alto(30); dimensione: 12; contorno: true
                testo: imp.inCorso === "dispositivi" ? "…" : Core.tr("ui.st_cerca_dispositivi")
                onPremuto: if (!procDispositivi.running) { imp.errore = ""; procDispositivi.running = true }
            }
            Nota { width: parent.width; visible: !!imp.dispositivi && imp.dispositivi.length === 0; text: Core.tr("ui.st_nessun_dispositivo") }
            Repeater {
                model: imp.dispositivi || []
                Rectangle {
                    required property var modelData
                    width: col.width; height: Core.alto(34)
                    color: uri.testo === modelData.uri ? Core.alfa(Core.c.accent, 0.12) : (mDisp.containsMouse ? Core.alfa(Core.c.accent, 0.06) : "transparent")
                    Text {
                        anchors { left: parent.left; leftMargin: 8; right: parent.right; rightMargin: 8; verticalCenter: parent.verticalCenter }
                        elide: Text.ElideRight
                        font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text"); color: Core.c.text
                        text: (modelData.model || modelData.info || modelData.uri) + "   " + modelData.class + " · " + modelData.uri
                    }
                    MouseArea {
                        id: mDisp
                        anchors.fill: parent; hoverEnabled: true; cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            uri.testo = modelData.uri
                            if (!nome.testo) nome.testo = imp.nomeDa(modelData.model || modelData.info)
                            if (!descrNuova.testo) descrNuova.testo = modelData.model || modelData.info || ""
                            if (!luogoNuovo.testo) luogoNuovo.testo = modelData.location || ""
                            // le stampanti di rete IPP non hanno bisogno di driver
                            if (/^(ipps?|dnssd):/.test(modelData.uri)) driver.valore = "everywhere"
                            else {
                                driver.valore = "everywhere"
                                const m = modelData.model_id || modelData.model || ""
                                if (m) { cercaDrv.testo = m.split(" ").slice(0, 3).join(" "); imp.autoScegli = true; imp.cercaDriver(cercaDrv.testo) }
                            }
                        }
                    }
                }
            }
            Flow {
                width: parent.width
                spacing: 10
                CampoTesto { id: nome; width: 220; etichetta: Core.tr("ui.st_nome"); aiuto: "HP_LaserJet" }
                CampoTesto { id: uri; width: 360; etichetta: Core.tr("ui.st_indirizzo"); aiuto: "ipp://192.168.1.20/ipp/print" }
                CampoTesto { id: descrNuova; width: 240; etichetta: Core.tr("ui.st_descrizione") }
                CampoTesto { id: luogoNuovo; width: 200; etichetta: Core.tr("ui.st_luogo") }
            }
            Row {
                spacing: 10
                CampoTesto { id: cercaDrv; width: 220; etichetta: Core.tr("ui.st_cerca_driver"); aiuto: "hp laserjet"; onInvio: imp.cercaDriver(testo) }
                Column {
                    spacing: 4
                    Nota { text: Core.tr("ui.st_driver") }
                    Tendina {
                        id: driver
                        width: 420
                        voci: (imp.drivers.length ? imp.drivers : [{ name: "everywhere", description: "IPP Everywhere (driverless)" }]).map(d => ({ id: d.name, text: d.description }))
                        valore: "everywhere"
                        onScelto: v => valore = v
                    }
                }
            }
            Pulsante {
                implicitHeight: Core.alto(30); dimensione: 12; accento: true
                testo: imp.inCorso === "aggiungi" ? "…" : Core.tr("ui.st_aggiungi_pulsante")
                onPremuto: {
                    let a = ["add", nome.testo.trim(), uri.testo.trim(), driver.valore || "everywhere"]
                    if (descrNuova.testo.trim()) a = a.concat(["--description", descrNuova.testo.trim()])
                    if (luogoNuovo.testo.trim()) a = a.concat(["--location", luogoNuovo.testo.trim()])
                    imp.esegui("aggiungi", a, () => { nome.testo = ""; uri.testo = ""; descrNuova.testo = ""; luogoNuovo.testo = ""; cercaDrv.testo = ""; imp.drivers = []; driver.valore = "everywhere"; imp.dispositivi = null; imp.avviso = Core.tr("ui.st_aggiunta") })
                }
            }
            Errore { width: parent.width; visible: imp.erroreDi === "aggiungi" && imp.errore !== ""; text: imp.errore }
        }

        // --- scanner ---
        Titoletto { width: col.width; testo: "ui.st_scanner" }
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
        Item { width: 1; height: 10 }
    }
}
