// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Impostazioni → Backup (corewmctl backup, restic): profili con repository
// (cartella, disco esterno, sftp, rest, rclone, s3), password (file 0600 o
// voce di pass), cartelle ed esclusioni, conservazione e pianificazione
// (timer utente di systemd); esecuzione con avanzamento e Annulla,
// istantanee da sfogliare e ripristinare in una cartella nuova, verifica,
// sblocco.
import QtQuick
import Quickshell
import Quickshell.Io

Flickable {
    BarraScorrimento { fuori: 8 }
    onContentYChanged: Core.segnaScorrimento()
    id: imp
    contentHeight: col.implicitHeight
    clip: true

    readonly property bool visibile: Core.impostazioniAperte && Core.sezione === "backup"
    property var profili: []
    property bool restic: true
    property string errore: ""
    property string erroreDi: ""
    property string inCorso: ""
    property string avviso: ""
    property string avvisoDi: ""
    property string daConfermare: ""
    // esecuzione
    // (in Core: il backup continua anche a pagina chiusa)
    readonly property string inEsecuzione: Core.backupInCorso
    readonly property var avanzamento: Core.backupAvanzamento
    // istantanee e contenuto
    property string aperto: ""
    property var istantanee: null
    property string istantanea: ""
    property string cartella: ""
    property var voci: null
    // editor
    property bool modifica: false
    property bool nuovo: false
    property var cartelle: []
    property var esclusi: []

    component Nota: Text { color: Core.c.dim_text; font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text"); wrapMode: Text.WordWrap }
    component Errore: Text { color: Core.c.critical; font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text"); wrapMode: Text.WordWrap }
    component Avviso: Text { color: Core.c.accent; font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text"); wrapMode: Text.WordWrap }
    component Riga: Text { color: Core.c.text; font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text"); elide: Text.ElideRight }

    Process {
        id: procLista
        command: [Core.ctl, "--json", "backup", "list"]
        stdout: StdioCollector { onStreamFinished: { try { const d = JSON.parse(text); imp.profili = d.backups || []; imp.restic = d.restic } catch (e) {} } }
    }
    function aggiorna() { procLista.running = false; procLista.running = true }
    onVisibileChanged: if (visibile) aggiorna()
    Component.onCompleted: if (visibile) aggiorna()

    // --- azioni in catena ------------------------------------------------------------
    // passi: [{ argv, segreto, poi(d) }], eseguiti uno dopo l'altro; il primo errore ferma
    property var coda: []
    Process {
        id: procAzione
        property string di: ""
        property var passo: null
        stdinEnabled: true
        onStarted: { write(passo && passo.segreto ? passo.segreto : ""); stdinEnabled = false }
        stdout: StdioCollector { id: outAzione }
        stderr: StdioCollector {
            onStreamFinished: if (text.trim()) { imp.errore = text.trim().replace(/^corewmctl:\s*/, ""); imp.erroreDi = procAzione.di }
        }
        onExited: codice => {
            procAzione.stdinEnabled = true
            if (codice === 0 && procAzione.passo && procAzione.passo.poi) { let d = null; try { d = JSON.parse(outAzione.text) } catch (e) {} procAzione.passo.poi(d) }
            if (codice === 0 && imp.coda.length) { tProssimo.start(); return }
            imp.coda = []
            imp.inCorso = ""
            imp.aggiorna()
        }
    }
    Timer { id: tProssimo; interval: 1; onTriggered: imp.avviaPasso() }
    function avviaPasso() {
        const p = coda[0]
        coda = coda.slice(1)
        procAzione.passo = p
        procAzione.command = [Core.ctl, "--json"].concat(p.argv)
        procAzione.running = true
    }
    function catena(di, passi) {
        if (procAzione.running || !passi.length) return
        errore = ""; erroreDi = ""; avviso = ""; avvisoDi = ""
        inCorso = di
        procAzione.di = di
        coda = passi
        avviaPasso()
    }
    function annuncia(di, testo) { avviso = testo; avvisoDi = di }
    function conferma(chiave) {
        if (daConfermare === chiave) { daConfermare = ""; return true }
        daConfermare = chiave; tConferma.restart(); return false
    }
    Timer { id: tConferma; interval: 5000; onTriggered: imp.daConfermare = "" }

    // --- esecuzione con avanzamento ------------------------------------------------------
    Connections {
        target: Core
        function onBackupFinito(nome, risultato, errore) {
            if (errore) { imp.errore = errore; imp.erroreDi = nome }
            else if (risultato)
                imp.annuncia(nome, Core.tr("ui.bk_fatto", risultato.snapshot || "", imp.misura(risultato.data_added)) + (risultato.warning ? "  ·  " + risultato.warning : ""))
            imp.aggiorna()
            if (imp.aperto === nome) imp.leggiIstantanee(nome)
        }
    }
    function esegui(nome) {
        if (inEsecuzione !== "") return
        errore = ""; erroreDi = ""; avviso = ""; avvisoDi = ""
        Core.backupEsegui(nome)
    }

    // --- istantanee e contenuto ------------------------------------------------------------
    Process {
        id: procIst
        property string nome: ""
        stdout: StdioCollector { onStreamFinished: { try { imp.istantanee = JSON.parse(text) } catch (e) { imp.istantanee = [] } } }
        stderr: StdioCollector { onStreamFinished: if (text.trim()) { imp.errore = text.trim().replace(/^corewmctl:\s*/, ""); imp.erroreDi = procIst.nome; imp.istantanee = [] } }
    }
    function leggiIstantanee(nome) {
        istantanee = null; istantanea = ""; voci = null
        procIst.nome = nome
        procIst.command = [Core.ctl, "--json", "backup", "snapshots", nome]
        procIst.running = false; procIst.running = true
    }
    Process {
        id: procLs
        stdout: StdioCollector { onStreamFinished: { try { imp.voci = JSON.parse(text) } catch (e) { imp.voci = [] } } }
        stderr: StdioCollector { onStreamFinished: if (text.trim()) { imp.errore = text.trim().replace(/^corewmctl:\s*/, ""); imp.erroreDi = imp.aperto } }
    }
    function sfoglia(id, dir) {
        istantanea = id; cartella = dir; voci = null
        procLs.command = [Core.ctl, "--json", "backup", "ls", aperto, id, dir]
        procLs.running = false; procLs.running = true
    }

    function misura(b) {
        if (b === undefined || b === null) return ""
        const u = ["B", "KB", "MB", "GB", "TB"]
        let i = 0
        while (b >= 1024 && i < u.length - 1) { b /= 1024; i++ }
        return (i ? b.toFixed(1) : b) + " " + u[i]
    }
    function quando(t) { return t ? Qt.formatDateTime(new Date(t), "yyyy-MM-dd HH:mm") : "" }
    function pianificazione(p) { return Core.tr(p.schedule === "daily" ? "ui.bk_ogni_giorno" : p.schedule === "weekly" ? "ui.bk_ogni_settimana" : "ui.bk_a_mano") }

    // --- editor ------------------------------------------------------------------------------
    function apriEditor(p) {
        nuovo = !p
        const x = p || { name: "", repository: "", password: "file", sources: ["~"], excludes: ["~/.cache", "~/.local/share/Trash", "node_modules", ".venv", "*.tmp"], schedule: "daily", keep: { daily: 7, weekly: 4, monthly: 6, yearly: 2 } }
        edNome.testo = x.name
        edRepo.testo = x.repository
        edModo.valore = x.password.startsWith("pass:") ? "pass" : "file"
        edVoce.testo = x.password.startsWith("pass:") ? x.password.slice(5) : ""
        edPw.testo = ""; edPw2.testo = ""
        cartelle = x.sources.slice()
        esclusi = x.excludes.slice()
        edPianifica.valore = x.schedule
        edGiorni.testo = String(x.keep.daily); edSettimane.testo = String(x.keep.weekly)
        edMesi.testo = String(x.keep.monthly); edAnni.testo = String(x.keep.yearly)
        modifica = true
        errore = ""; erroreDi = ""
        tScorri.start()
    }
    // l'editor si apre in fondo: la pagina ci scorre
    Timer { id: tScorri; interval: 50; onTriggered: imp.contentY = Math.max(0, Math.min(editor.y - 12, imp.contentHeight - imp.height)) }
    function salvaEditor() {
        const nome = edNome.testo.trim()
        if (edModo.valore === "file" && (edPw.testo !== "" || nuovo) && edPw.testo !== edPw2.testo) { errore = Core.tr("ui.bk_password_diverse"); erroreDi = "editor"; return }
        const p = {
            name: nome, repository: edRepo.testo.trim(),
            password: edModo.valore === "pass" ? "pass:" + edVoce.testo.trim() : "file",
            sources: cartelle, excludes: esclusi, schedule: edPianifica.valore,
            keep: { daily: parseInt(edGiorni.testo) || 0, weekly: parseInt(edSettimane.testo) || 0, monthly: parseInt(edMesi.testo) || 0, yearly: parseInt(edAnni.testo) || 0 }
        }
        let passi = [{ argv: ["backup", "save"], segreto: JSON.stringify(p) }]
        if (edModo.valore === "file" && edPw.testo !== "")
            passi.push({ argv: ["backup", "password", nome], segreto: edPw.testo })
        // collega o crea il repository
        passi.push({ argv: ["backup", "init", nome], poi: d => { imp.modifica = false; imp.annuncia(nome, Core.tr(d && d.created ? "ui.bk_creato" : "ui.bk_collegato")) } })
        catena("editor", passi)
    }

    Column {
        id: col
        width: imp.width
        spacing: 12

        Titoletto { width: col.width; testo: "ui.bk_titolo" }
        Nota { width: col.width; visible: !imp.restic; text: Core.tr("ui.bk_senza_restic") }
        Nota { width: col.width; visible: imp.restic && imp.profili.length === 0 && !imp.modifica; text: Core.tr("ui.bk_nessuno") }
        Repeater {
            model: imp.profili
            Smussato {
                id: bc
                required property var modelData
                readonly property var p: modelData
                readonly property bool gira: imp.inEsecuzione === p.name
                width: col.width
                height: colB.implicitHeight + 16
                riempimento: Core.c.surface
                Column {
                    id: colB
                    x: 12; y: 8; width: parent.width - 24
                    spacing: 8
                    Item {
                        width: parent.width; height: Core.alto(40)
                        Column {
                            anchors { left: parent.left; right: bottoni.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                            Riga { width: parent.width; text: bc.p.name + "  ·  " + bc.p.repository }
                            Text {
                                width: parent.width; elide: Text.ElideRight
                                font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                                color: bc.p.last && !bc.p.last.ok ? Core.c.critical : bc.p.last && bc.p.last.warning ? Core.c.maintenance : Core.c.dim_text
                                text: imp.pianificazione(bc.p) + (bc.p.next ? " (" + bc.p.next + ")" : "")
                                      + "  ·  " + (!bc.p.has_password ? Core.tr("ui.bk_senza_password")
                                      : !bc.p.last ? Core.tr("ui.bk_mai")
                                      : bc.p.last.ok ? Core.tr("ui.bk_ultimo_ok", imp.quando(bc.p.last.time), bc.p.last.snapshot, imp.misura(bc.p.last.data_added)) + (bc.p.last.warning ? "  ·  " + bc.p.last.warning : "")
                                      : Core.tr("ui.bk_ultimo_errore", imp.quando(bc.p.last.time), bc.p.last.error))
                            }
                        }
                        Row {
                            id: bottoni
                            anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                            spacing: 6
                            Pulsante {
                                implicitHeight: Core.alto(28); dimensione: 11; accento: true
                                visible: !bc.gira
                                enabled: imp.inEsecuzione === "" && bc.p.has_password
                                testo: Core.tr("ui.bk_esegui")
                                onPremuto: imp.esegui(bc.p.name)
                            }
                            Pulsante {
                                implicitHeight: Core.alto(28); dimensione: 11; contorno: true; colore: Core.c.critical
                                visible: bc.gira
                                testo: Core.tr("ui.bk_annulla")
                                onPremuto: Core.backupAnnulla()
                            }
                            Pulsante {
                                implicitHeight: Core.alto(28); dimensione: 11
                                accento: imp.aperto === bc.p.name; contorno: !accento
                                testo: Core.tr("ui.bk_istantanee")
                                onPremuto: { if (imp.aperto === bc.p.name) imp.aperto = ""; else { imp.aperto = bc.p.name; imp.leggiIstantanee(bc.p.name) } }
                            }
                            Pulsante { implicitHeight: Core.alto(28); dimensione: 11; contorno: true; testo: Core.tr("ui.bk_modifica"); onPremuto: imp.apriEditor(bc.p) }
                            Pulsante {
                                implicitHeight: Core.alto(28); dimensione: 11; colore: Core.c.critical
                                contorno: imp.daConfermare !== "togli:" + bc.p.name; accento: !contorno
                                testo: imp.daConfermare === "togli:" + bc.p.name ? Core.tr("ui.bk_conferma") : Core.tr("ui.bk_rimuovi")
                                onPremuto: if (imp.conferma("togli:" + bc.p.name)) imp.catena(bc.p.name, [{ argv: ["backup", "remove", bc.p.name] }])
                            }
                        }
                    }
                    // avanzamento
                    Column {
                        visible: bc.gira && !!imp.avanzamento
                        width: parent.width
                        spacing: 4
                        Rectangle {
                            width: parent.width; height: 6; color: Core.alfa(Core.c.accent, 0.15)
                            Rectangle { width: parent.width * Math.min(1, imp.avanzamento ? imp.avanzamento.percent || 0 : 0); height: parent.height; color: Core.c.accent }
                        }
                        Nota {
                            width: parent.width
                            text: !imp.avanzamento ? "" : Math.round((imp.avanzamento.percent || 0) * 100) + "%  ·  "
                                  + Core.tr("ui.bk_file", imp.avanzamento.files_done || 0, imp.avanzamento.total_files || 0)
                                  + "  ·  " + imp.misura(imp.avanzamento.bytes_done || 0) + " / " + imp.misura(imp.avanzamento.total_bytes || 0)
                                  + (imp.avanzamento.seconds_remaining ? "  ·  " + Core.tr("ui.bk_rimanenti", Math.ceil(imp.avanzamento.seconds_remaining / 60)) : "")
                        }
                    }
                    Nota { width: parent.width; text: Core.tr("ui.bk_cartelle", bc.p.sources.join(", "), bc.p.excludes.length) }
                    // istantanee
                    Column {
                        visible: imp.aperto === bc.p.name
                        width: parent.width
                        spacing: 6
                        Row {
                            spacing: 6
                            Pulsante {
                                implicitHeight: Core.alto(26); dimensione: 11; contorno: true
                                testo: imp.inCorso === "check:" + bc.p.name ? "…" : Core.tr("ui.bk_verifica")
                                onPremuto: imp.catena("check:" + bc.p.name, [{ argv: ["backup", "check", bc.p.name], poi: () => imp.annuncia(bc.p.name, Core.tr("ui.bk_verificato")) }])
                            }
                            Pulsante {
                                implicitHeight: Core.alto(26); dimensione: 11; contorno: true
                                testo: Core.tr("ui.bk_sblocca")
                                onPremuto: imp.catena(bc.p.name, [{ argv: ["backup", "unlock", bc.p.name], poi: () => imp.annuncia(bc.p.name, Core.tr("ui.bk_sbloccato")) }])
                            }
                        }
                        Nota { visible: imp.istantanee === null; text: "…" }
                        Nota { visible: !!imp.istantanee && imp.istantanee.length === 0; text: Core.tr("ui.bk_nessuna_istantanea") }
                        Repeater {
                            model: imp.aperto === bc.p.name && imp.istantanee ? imp.istantanee.slice(0, 50) : []
                            Column {
                                id: ic
                                required property var modelData
                                width: colB.width
                                spacing: 4
                                Item {
                                    width: parent.width; height: Core.alto(28)
                                    Text {
                                        anchors { left: parent.left; leftMargin: 6; right: azIst.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                                        elide: Text.ElideRight; font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                                        color: imp.istantanea === ic.modelData.id ? Core.c.accent : Core.c.text
                                        text: imp.quando(ic.modelData.time) + "   " + ic.modelData.id + "   " + ic.modelData.hostname + "   " + (ic.modelData.paths || []).join(", ")
                                    }
                                    Row {
                                        id: azIst
                                        anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                        spacing: 6
                                        Pulsante {
                                            implicitHeight: Core.alto(24); dimensione: 10
                                            accento: imp.istantanea === ic.modelData.id; contorno: !accento
                                            testo: Core.tr("ui.bk_sfoglia")
                                            onPremuto: if (imp.istantanea === ic.modelData.id) imp.istantanea = ""; else imp.sfoglia(ic.modelData.id, (ic.modelData.paths || ["/"])[0])
                                        }
                                        Pulsante {
                                            implicitHeight: Core.alto(24); dimensione: 10; contorno: true
                                            testo: imp.inCorso === "restore:" + ic.modelData.id ? "…" : Core.tr("ui.bk_ripristina_tutto")
                                            onPremuto: imp.catena("restore:" + ic.modelData.id, [{ argv: ["backup", "restore", bc.p.name, ic.modelData.id], poi: d => imp.annuncia(bc.p.name, Core.tr("ui.bk_ripristinato", d ? d.target : "")) }])
                                        }
                                    }
                                }
                                // contenuto dell'istantanea
                                Column {
                                    visible: imp.istantanea === ic.modelData.id
                                    width: parent.width
                                    spacing: 2
                                    Row {
                                        spacing: 8
                                        Pulsante {
                                            implicitHeight: Core.alto(24); dimensione: 10; contorno: true
                                            enabled: imp.cartella !== "/"
                                            testo: "↑"
                                            onPremuto: imp.sfoglia(ic.modelData.id, imp.cartella.replace(/\/[^\/]*\/?$/, "") || "/")
                                        }
                                        Text { anchors.verticalCenter: parent.verticalCenter; text: imp.cartella; color: Core.c.accent; font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text") }
                                        Pulsante {
                                            implicitHeight: Core.alto(24); dimensione: 10; contorno: true
                                            testo: Core.tr("ui.bk_ripristina_cartella")
                                            onPremuto: imp.catena("restore:" + ic.modelData.id, [{ argv: ["backup", "restore", bc.p.name, ic.modelData.id, "--path", imp.cartella], poi: d => imp.annuncia(bc.p.name, Core.tr("ui.bk_ripristinato", d ? d.target : "")) }])
                                        }
                                    }
                                    Nota { visible: imp.voci === null; text: "…" }
                                    Repeater {
                                        model: imp.istantanea === ic.modelData.id && imp.voci ? imp.voci.slice(0, 300) : []
                                        Item {
                                            required property var modelData
                                            width: colB.width; height: Core.alto(24)
                                            Rectangle { anchors.fill: parent; color: mV.containsMouse ? Core.alfa(Core.c.accent, 0.06) : "transparent" }
                                            Text {
                                                anchors { left: parent.left; leftMargin: 18; right: ripV.left; rightMargin: 8; verticalCenter: parent.verticalCenter }
                                                elide: Text.ElideMiddle; font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                                                color: modelData.type === "dir" ? Core.c.accent : Core.c.text
                                                text: (modelData.type === "dir" ? "▸ " : "  ") + modelData.name + (modelData.type === "file" ? "   " + imp.misura(modelData.size) : "")
                                            }
                                            MouseArea {
                                                id: mV
                                                anchors.fill: parent; hoverEnabled: true
                                                cursorShape: modelData.type === "dir" ? Qt.PointingHandCursor : Qt.ArrowCursor
                                                onClicked: if (modelData.type === "dir") imp.sfoglia(ic.modelData.id, modelData.path)
                                            }
                                            Pulsante {
                                                id: ripV
                                                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                                implicitHeight: Core.alto(20); dimensione: 10; contorno: true
                                                visible: mV.containsMouse || puntato
                                                testo: Core.tr("ui.bk_ripristina")
                                                onPremuto: imp.catena("restore:" + ic.modelData.id, [{ argv: ["backup", "restore", bc.p.name, ic.modelData.id, "--path", modelData.path], poi: d => imp.annuncia(bc.p.name, Core.tr("ui.bk_ripristinato", d ? d.target : "")) }])
                                            }
                                        }
                                    }
                                    Nota { visible: !!imp.voci && imp.voci.length > 300; text: Core.tr("ui.bk_altre", imp.voci ? imp.voci.length - 300 : 0) }
                                }
                            }
                        }
                    }
                    Avviso { width: parent.width; visible: imp.avvisoDi === bc.p.name; text: imp.avviso }
                    Errore {
                        width: parent.width
                        visible: imp.errore !== "" && (imp.erroreDi === bc.p.name || imp.erroreDi === "check:" + bc.p.name || (imp.erroreDi.startsWith("restore:") && imp.aperto === bc.p.name))
                        text: imp.errore
                    }
                }
            }
        }
        Pulsante {
            visible: imp.restic && !imp.modifica
            implicitHeight: Core.alto(30); dimensione: 12; accento: true
            testo: Core.tr("ui.bk_nuovo")
            onPremuto: imp.apriEditor(null)
        }

        // --- editor del profilo ---
        Smussato {
            id: editor
            visible: imp.modifica
            width: col.width
            height: colE.implicitHeight + 24
            riempimento: Core.alfa(Core.c.accent, 0.05)
            Column {
                id: colE
                x: 12; y: 12; width: parent.width - 24
                spacing: 10
                Text { text: Core.tr(imp.nuovo ? "ui.bk_nuovo" : "ui.bk_modifica"); color: Core.c.accent; font.family: Core.car(14, "titles"); font.pixelSize: Core.px(14, "titles"); font.hintingPreference: Core.nitido(14, "titles"); font.letterSpacing: Core.passo(14, "titles", "", 2) }
                Flow {
                    width: parent.width
                    spacing: 10
                    CampoTesto { id: edNome; width: 180; etichetta: Core.tr("ui.bk_nome"); aiuto: "casa, nas…"; Component.onCompleted: input.readOnly = Qt.binding(() => !imp.nuovo) }
                    CampoTesto { id: edRepo; width: 420; etichetta: Core.tr("ui.bk_repository"); aiuto: "/run/media/disco/backup · sftp:nas:/backup · rclone:remoto:backup" }
                }
                Nota { width: parent.width; text: Core.tr("ui.bk_repository_aiuto") }
                Row {
                    spacing: 10
                    Column {
                        spacing: 4
                        Nota { text: Core.tr("ui.bk_password_repo") }
                        Tendina { id: edModo; width: 200; voci: [{ id: "file", text: Core.tr("ui.bk_password_file") }, { id: "pass", text: Core.tr("ui.bk_password_pass") }]; valore: "file"; onScelto: v => valore = v }
                    }
                    CampoTesto { id: edPw; visible: edModo.valore === "file"; width: 200; etichetta: Core.tr("ui.bk_password"); aiuto: imp.nuovo ? "" : Core.tr("ui.bk_vuota_invariata"); Component.onCompleted: input.echoMode = TextInput.Password }
                    CampoTesto { id: edPw2; visible: edModo.valore === "file"; width: 200; etichetta: Core.tr("ui.bk_ripeti"); Component.onCompleted: input.echoMode = TextInput.Password }
                    CampoTesto { id: edVoce; visible: edModo.valore === "pass"; width: 260; etichetta: Core.tr("ui.bk_voce_pass"); aiuto: "backup/nas" }
                }
                Nota { width: parent.width; text: Core.tr("ui.bk_password_aiuto") }
                // cartelle
                Nota { text: Core.tr("ui.bk_da_salvare") }
                Flow {
                    width: parent.width
                    spacing: 6
                    Repeater {
                        model: imp.cartelle
                        Pulsante {
                            required property string modelData
                            required property int index
                            implicitHeight: Core.alto(26); dimensione: 11; contorno: true
                            testo: modelData + "  ×"
                            onPremuto: imp.cartelle = imp.cartelle.filter((x, i) => i !== index)
                        }
                    }
                    CampoTesto { id: nuovaCartella; width: 240; aiuto: "~/Documenti"; onInvio: { if (testo.trim()) { imp.cartelle = imp.cartelle.concat([testo.trim()]); testo = "" } } }
                    Pulsante { implicitHeight: Core.alto(26); dimensione: 11; contorno: true; testo: "+"; onPremuto: { if (nuovaCartella.testo.trim()) { imp.cartelle = imp.cartelle.concat([nuovaCartella.testo.trim()]); nuovaCartella.testo = "" } } }
                }
                Nota { text: Core.tr("ui.bk_esclusi") }
                Flow {
                    width: parent.width
                    spacing: 6
                    Repeater {
                        model: imp.esclusi
                        Pulsante {
                            required property string modelData
                            required property int index
                            implicitHeight: Core.alto(26); dimensione: 11; contorno: true
                            testo: modelData + "  ×"
                            onPremuto: imp.esclusi = imp.esclusi.filter((x, i) => i !== index)
                        }
                    }
                    CampoTesto { id: nuovoEscluso; width: 200; aiuto: "*.iso"; onInvio: { if (testo.trim()) { imp.esclusi = imp.esclusi.concat([testo.trim()]); testo = "" } } }
                    Pulsante { implicitHeight: Core.alto(26); dimensione: 11; contorno: true; testo: "+"; onPremuto: { if (nuovoEscluso.testo.trim()) { imp.esclusi = imp.esclusi.concat([nuovoEscluso.testo.trim()]); nuovoEscluso.testo = "" } } }
                }
                Row {
                    spacing: 10
                    Column {
                        spacing: 4
                        Nota { text: Core.tr("ui.bk_pianifica") }
                        Tendina {
                            id: edPianifica; width: 200
                            voci: [{ id: "off", text: Core.tr("ui.bk_a_mano") }, { id: "daily", text: Core.tr("ui.bk_ogni_giorno") }, { id: "weekly", text: Core.tr("ui.bk_ogni_settimana") }]
                            valore: "daily"; onScelto: v => valore = v
                        }
                    }
                    CampoTesto { id: edGiorni; width: 120; etichetta: Core.tr("ui.bk_giornaliere") }
                    CampoTesto { id: edSettimane; width: 120; etichetta: Core.tr("ui.bk_settimanali") }
                    CampoTesto { id: edMesi; width: 120; etichetta: Core.tr("ui.bk_mensili") }
                    CampoTesto { id: edAnni; width: 120; etichetta: Core.tr("ui.bk_annuali") }
                }
                Nota { width: parent.width; text: Core.tr("ui.bk_pianifica_aiuto") }
                Row {
                    spacing: 10
                    Pulsante { implicitHeight: Core.alto(30); dimensione: 12; accento: true; testo: imp.inCorso === "editor" ? "…" : Core.tr("ui.bk_salva"); onPremuto: imp.salvaEditor() }
                    Pulsante { implicitHeight: Core.alto(30); dimensione: 12; contorno: true; testo: Core.tr("ui.bk_chiudi"); onPremuto: imp.modifica = false }
                }
                Errore { width: parent.width; visible: imp.erroreDi === "editor" && imp.errore !== ""; text: imp.errore }
            }
        }
        Item { width: 1; height: 10 }
    }
}
