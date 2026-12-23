// Core:Cal — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Gli account: CalDAV (Nextcloud, Radicale, Fastmail, iCloud…), Google,
// Microsoft 365 / Outlook e gli abbonamenti .ics (sola lettura). Per
// ognuno lo stato della sincronia, "Sincronizza", "Accedi" (OAuth) e
// "Rimuovi". Le password vanno nel portachiavi (o in un file privato) via
// stdin: non passano dalla riga di comando.
import QtQuick
import Quickshell.Io

Item {
    id: d
    property bool aperto: false
    // tipo del nuovo account: "email" (dedotto dall'indirizzo) o uno preciso
    property string tipo: "email"
    property string togliendo: ""           // id dell'account in conferma di rimozione
    property var client: ({})               // servizi con il client di Core:Cal
    property var proposta: null             // corewm-cal account-guess
    property bool avanzate: false
    signal chiuso()
    visible: aperto
    z: 60

    function apri() {
        aperto = true; togliendo = ""
        // il modulo riparte vuoto
        for (const x of [cEmail, cNome, cUrl, cUtente, cPassword, cClient, cSegreto, cTenant]) { x.testo = ""; x.errore = false }
        proposta = null; avanzate = false; tipo = "email"
        Core.risincronizza()
        Core.caricaAccount()
        Core.esegui(["oauth-clients"], (c, x) => { if (x) d.client = x })
        pannello.forceActiveFocus()
    }
    function chiudi() { if (accesso.running) accesso.running = false; aperto = false; Core.errore = ""; chiuso() }

    readonly property var vociTipo: [
        { id: "email", text: Core.tr("ui.cal_tipo_email"), dettaglio: Core.tr("ui.cal_tipo_email_d") },
        { id: "google", text: "Gmail / Google", dettaglio: Core.tr("ui.cal_tipo_google") },
        { id: "microsoft", text: "Outlook / Microsoft 365", dettaglio: Core.tr("ui.cal_tipo_microsoft") },
        { id: "caldav", text: "CalDAV", dettaglio: Core.tr("ui.cal_tipo_caldav") },
        { id: "ics", text: Core.tr("ui.cal_abbonamento"), dettaglio: Core.tr("ui.cal_tipo_ics") }]
    function nomeTipo(t) { const v = vociTipo.find(x => x.id === t); return v ? v.text : t }
    // il servizio effettivo: scelto, o dedotto dall'email
    readonly property string servizio: tipo === "email" ? (proposta ? proposta.type : "") : tipo
    readonly property bool oauth: servizio === "google" || servizio === "microsoft"
    // senza il client di Core:Cal il client proprio è obbligatorio
    readonly property bool serveClient: oauth && !d.client[servizio]

    // riconoscimento mentre si scrive l'indirizzo
    Timer {
        id: tIndovina
        interval: 400
        onTriggered: {
            const e = cEmail.testo.trim()
            if (!/^[^@\s]+@[^@\s]+\.[^@\s]+$/.test(e)) { d.proposta = null; return }
            Core.esegui(["account-guess", e], (c, p) => {
                if (!p || e !== cEmail.testo.trim()) return
                d.proposta = p
                if (p.type === "caldav") cUrl.testo = p.url || ""
            })
        }
    }

    function aggiungi() {
        const email = cEmail.testo.trim()
        const s = servizio
        if (tipo === "email" && !s) { cEmail.errore = true; cEmail.input.forceActiveFocus(); return }
        if (!s) return
        const nome = cNome.testo.trim() || email || nomeTipo(s)
        const argv = ["account-add", "--type", s, "--name", nome]
        if (s === "caldav" || s === "ics") {
            if (!cUrl.testo.trim()) { cUrl.errore = true; return }
            argv.push("--url", cUrl.testo.trim())
        }
        // CalDAV: l'utente è l'email se non è scritto; Google e Microsoft:
        // l'email propone l'account nella pagina di accesso
        const utente = s === "caldav" ? (cUtente.testo.trim() || email) : email
        if (utente && s !== "ics") argv.push("--user", utente)
        if (d.oauth && cClient.testo.trim()) argv.push("--client-id", cClient.testo.trim())
        else if (d.serveClient) { d.avanzate = true; cClient.errore = true; return }
        if (s === "google" && cSegreto.testo.trim()) argv.push("--client-secret", cSegreto.testo.trim())
        if (s === "microsoft" && cTenant.testo.trim()) argv.push("--tenant", cTenant.testo.trim())
        let pw = ""
        if (s === "caldav" && cPassword.testo) { argv.push("--password-stdin"); pw = cPassword.testo + "\n" }
        Core.esegui(argv, (c, a) => {
            if (c !== 0 || !a) return
            for (const x of [cEmail, cNome, cUrl, cUtente, cPassword, cClient, cSegreto, cTenant]) x.testo = ""
            d.proposta = null
            Core.caricaAccount()
            if (a.type === "google" || a.type === "microsoft") d.accedi(a.id, false)
            else Core.sincronizza(a.id)
        }, pw)
    }

    // accesso OAuth: corewm-cal login stampa una riga con url (e codice per
    // Microsoft) e alla fine {"ok": true}
    property string accessoAccount: ""
    property string accessoUrl: ""
    property string accessoCodice: ""
    // codice: per Microsoft, accesso con il codice del dispositivo (da un
    // altro computer o telefono)
    function accedi(id, codice) {
        if (accesso.running) accesso.running = false
        accessoAccount = id; accessoUrl = ""; accessoCodice = ""
        Core.errore = ""
        accesso.command = [Core.cal, "--json", "login", id].concat(codice ? ["--device"] : [])
        accesso.running = true
    }
    Process {
        id: accesso
        stdout: SplitParser {
            onRead: riga => {
                let m
                try { m = JSON.parse(riga) } catch (e) { return }
                if (m.url) { d.accessoUrl = m.url; d.accessoCodice = m.code || "" }
                if (m.ok) { const a = d.accessoAccount; d.accessoAccount = ""; Core.avviso = Core.tr("ui.cal_accesso_riuscito"); Core.sincronizza(a) }
            }
        }
        stderr: StdioCollector { onStreamFinished: if (text.trim()) Core.errore = text.trim().replace(/^corewm-cal:\s*/, "") }
        onExited: d.accessoAccount = ""
    }
    function togli(id) {
        if (togliendo !== id) { togliendo = id; return }
        togliendo = ""
        Core.esegui(["account-remove", id], c => { if (c === 0) Core.ricarica() })
    }

    Rectangle { anchors.fill: parent; color: Core.alfa(Core.c.background, 0.7) }
    MouseArea { anchors.fill: parent; onClicked: d.chiudi() }
    Smussato {
        id: pannello
        anchors.centerIn: parent
        width: Math.min(parent.width - 40, 680)
        height: Math.min(parent.height - 40, colonna.implicitHeight + 40 + 50)
        riempimento: Core.c.panel; linea: Core.c.accent
        onHeightChanged: Core.risincronizza()
        Keys.onEscapePressed: d.chiudi()
        MouseArea { anchors.fill: parent }
        Flickable {
            BarraScorrimento {}
            id: scorri
            anchors { fill: parent; margins: 20; bottomMargin: 66 }
            contentHeight: colonna.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: colonna
                width: scorri.width
                spacing: 12
                Text {
                    text: Core.tr("ui.cal_account")
                    color: Core.c.accent
                    font.family: Core.car(16, "titles"); font.pixelSize: Core.px(16, "titles"); font.hintingPreference: Core.nitido(16, "titles"); font.letterSpacing: Core.passo(16, "titles", "", 1); font.weight: Font.Bold
                }
                Text {
                    visible: Core.account.length === 0
                    text: Core.tr("ui.cal_nessun_account")
                    color: Core.c.dim_text; width: parent.width; wrapMode: Text.Wrap
                    font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
                }
                Repeater {
                    model: Core.account
                    Smussato {
                        id: ra
                        required property var modelData
                        width: colonna.width; height: 64; smusso: 6
                        riempimento: Core.c.surface
                        linea: modelData.error ? Core.c.critical : Core.c.inactive_line
                        Column {
                            anchors { left: parent.left; leftMargin: 14; right: comandi.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                            spacing: 3
                            Text {
                                width: parent.width; elide: Text.ElideRight
                                text: ra.modelData.name + "  ·  " + d.nomeTipo(ra.modelData.type)
                                color: Core.c.text
                                font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles"); font.weight: Font.Bold
                            }
                            Text {
                                width: parent.width; elide: Text.ElideRight
                                text: ra.modelData.error ? ra.modelData.error
                                    : (ra.modelData.last_sync ? Core.tr("ui.cal_ultima_sync_il", Core.giornoIso(new Date(ra.modelData.last_sync)) + " " + Core.oraIso(new Date(ra.modelData.last_sync))) : Core.tr("ui.cal_mai_sincronizzato"))
                                      + (ra.modelData.pending ? " · " + Core.tr("ui.cal_in_attesa", ra.modelData.pending) : "")
                                color: ra.modelData.error ? Core.c.critical : Core.c.dim_text
                                font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                            }
                            Text {
                                width: parent.width; elide: Text.ElideMiddle
                                visible: text !== ""
                                text: ra.modelData.url || ra.modelData.user || ""
                                color: Core.c.dim_text
                                font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                            }
                        }
                        Row {
                            id: comandi
                            anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                            spacing: 6
                            Pulsante {
                                visible: ra.modelData.type === "google" || ra.modelData.type === "microsoft"
                                testo: Core.tr("ui.cal_accedi"); dimensione: 11; height: Core.alto(28)
                                onPremuto: d.accedi(ra.modelData.id, false)
                            }
                            Pulsante {
                                visible: ra.modelData.type === "microsoft"
                                testo: Core.tr("ui.cal_con_codice"); dimensione: 11; height: Core.alto(28)
                                onPremuto: d.accedi(ra.modelData.id, true)
                            }
                            Pulsante { testo: Core.tr("ui.cal_sincronizza"); dimensione: 11; height: Core.alto(28); onPremuto: Core.sincronizza(ra.modelData.id) }
                            Pulsante {
                                testo: d.togliendo === ra.modelData.id ? Core.tr("ui.cal_rimuovi_davvero") : Core.tr("ui.cal_rimuovi")
                                dimensione: 11; height: Core.alto(28); colore: Core.c.critical; accento: d.togliendo === ra.modelData.id
                                onPremuto: d.togli(ra.modelData.id)
                            }
                        }
                    }
                }
                // accesso in corso
                Smussato {
                    visible: d.accessoAccount !== ""
                    width: parent.width; height: acc.implicitHeight + 28; smusso: 6
                    riempimento: Core.alfa(Core.c.accent, 0.08); linea: Core.c.accent
                    Column {
                        id: acc
                        anchors { left: parent.left; right: parent.right; top: parent.top; margins: 14 }
                        spacing: 8
                        Text {
                            width: parent.width; wrapMode: Text.Wrap
                            text: !d.accessoUrl ? Core.tr("ui.cal_accesso_attesa")
                                : d.accessoCodice ? Core.tr("ui.cal_accesso_codice") : Core.tr("ui.cal_accesso_browser")
                            color: Core.c.text
                            font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
                        }
                        Text {
                            visible: d.accessoCodice !== ""
                            text: d.accessoCodice
                            color: Core.c.accent
                            font.family: Core.car(24, "text"); font.pixelSize: Core.px(24, "text"); font.hintingPreference: Core.nitido(24, "text"); font.letterSpacing: Core.passo(24, "text", "", 4); font.weight: Font.Bold
                            TextEdit { visible: false; id: copia }
                        }
                        Text {
                            width: parent.width; elide: Text.ElideMiddle
                            visible: d.accessoUrl !== ""
                            text: d.accessoUrl; color: Core.c.dim_text
                            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                        }
                        Row {
                            spacing: 8
                            Pulsante { visible: d.accessoUrl !== ""; testo: Core.tr("ui.cal_apri_browser"); dimensione: 11; height: Core.alto(28); accento: true; onPremuto: Qt.openUrlExternally(d.accessoUrl) }
                            Pulsante {
                                visible: d.accessoCodice !== ""
                                testo: Core.tr("ui.cal_copia_codice"); dimensione: 11; height: Core.alto(28)
                                onPremuto: { copia.text = d.accessoCodice; copia.selectAll(); copia.copy() }
                            }
                            Pulsante { testo: Core.tr("ui.annulla"); dimensione: 11; height: Core.alto(28); onPremuto: accesso.running = false }
                        }
                    }
                }
                // nuovo account
                Item { width: 1; height: 4 }
                Text {
                    text: Core.tr("ui.cal_aggiungi_account").toUpperCase()
                    color: Core.c.dim_text
                    font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2)
                }
                Row {
                    width: parent.width; spacing: 12
                    Column {
                        width: (parent.width - 12) / 2; spacing: 5
                        Text { text: Core.tr("ui.cal_tipo"); color: Core.c.dim_text; font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2) }
                        Tendina { width: parent.width; voci: d.vociTipo; valore: d.tipo; larghezzaElenco: 400; onScelto: x => { d.tipo = x; d.avanzate = false } }
                    }
                    CampoTesto { id: cNome; width: (parent.width - 12) / 2; etichetta: Core.tr("ui.cal_nome"); mono: false; aiuto: Core.tr("ui.cal_nome_aiuto") }
                }
                CampoTesto {
                    id: cEmail; width: parent.width
                    visible: d.tipo !== "ics" && d.tipo !== "caldav"
                    etichetta: Core.tr("ui.cal_email")
                    onModificato: if (d.tipo === "email") tIndovina.restart()
                    onInvio: d.aggiungi()
                }
                // cosa si è capito dall'indirizzo, o come funziona il tipo scelto
                Text {
                    width: parent.width; wrapMode: Text.Wrap
                    visible: text !== ""
                    text: {
                        const s = d.servizio
                        if (d.tipo === "email" && !s) return Core.tr("ui.cal_aiuto_email")
                        if (s === "google") return (d.tipo === "email" ? Core.tr("ui.cal_riconosciuto", "Google") + " " : "")
                                                   + (d.serveClient ? Core.tr("ui.cal_aiuto_client") : Core.tr("ui.cal_aiuto_google_oauth"))
                        if (s === "microsoft") return (d.tipo === "email" ? Core.tr("ui.cal_riconosciuto", "Microsoft") + " " : "")
                                                      + (d.serveClient ? Core.tr("ui.cal_aiuto_client") : Core.tr("ui.cal_aiuto_microsoft_oauth"))
                        if (s === "caldav") return (d.tipo === "email" ? Core.tr("ui.cal_riconosciuto", "CalDAV") + " " : "") + Core.tr("ui.cal_aiuto_caldav")
                        if (s === "ics") return Core.tr("ui.cal_aiuto_ics")
                        return ""
                    }
                    color: d.serveClient ? Core.c.maintenance : Core.c.dim_text
                    font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles")
                }
                CampoTesto {
                    id: cUrl; width: parent.width
                    visible: d.servizio === "caldav" || d.servizio === "ics"
                    etichetta: d.servizio === "ics" ? Core.tr("ui.cal_url_ics") : Core.tr("ui.cal_url_caldav")
                }
                Row {
                    width: parent.width; spacing: 12
                    visible: d.servizio === "caldav"
                    CampoTesto { id: cUtente; width: (parent.width - 12) / 2; etichetta: Core.tr("ui.cal_utente"); aiuto: d.tipo === "email" ? Core.tr("ui.cal_utente_aiuto") : "" }
                    CampoTesto { id: cPassword; width: (parent.width - 12) / 2; etichetta: Core.tr("ui.cal_password"); input.echoMode: TextInput.Password; onInvio: d.aggiungi() }
                }
                // client OAuth proprio: facoltativo se Core:Cal ne ha uno
                Interruttore {
                    visible: d.oauth && !d.serveClient
                    testo: Core.tr("ui.cal_client_proprio")
                    acceso: d.avanzate
                    onCambiato: x => d.avanzate = x
                }
                CampoTesto {
                    id: cClient; width: parent.width
                    visible: d.oauth && (d.avanzate || d.serveClient)
                    etichetta: "Client ID"
                }
                CampoTesto {
                    id: cSegreto; width: parent.width
                    visible: d.servizio === "google" && (d.avanzate || d.serveClient)
                    etichetta: "Client secret"
                    input.echoMode: TextInput.Password
                }
                CampoTesto {
                    id: cTenant; width: parent.width
                    visible: d.servizio === "microsoft" && (d.avanzate || d.serveClient)
                    etichetta: "Tenant"
                    aiuto: Core.tr("ui.cal_tenant_aiuto")
                }
            }
        }
        Item {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 20 }
            height: Core.alto(34)
            Row {
                anchors.right: parent.right
                spacing: 8
                Pulsante { testo: Core.tr("ui.cal_chiudi"); dimensione: 13; onPremuto: d.chiudi() }
                Pulsante { testo: Core.tr("ui.cal_aggiungi"); dimensione: 13; accento: true; onPremuto: d.aggiungi() }
            }
        }
    }
}
