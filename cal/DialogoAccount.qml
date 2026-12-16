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
    property string tipo: "caldav"
    property string togliendo: ""           // id dell'account in conferma di rimozione
    signal chiuso()
    visible: aperto
    z: 60

    function apri() {
        aperto = true; togliendo = ""
        Core.risincronizza()
        Core.caricaAccount()
        pannello.forceActiveFocus()
    }
    function chiudi() { if (accesso.running) accesso.running = false; aperto = false; Core.errore = ""; chiuso() }

    readonly property var vociTipo: [
        { id: "caldav", text: "CalDAV", dettaglio: Core.tr("ui.cal_tipo_caldav") },
        { id: "google", text: "Google", dettaglio: Core.tr("ui.cal_tipo_google") },
        { id: "microsoft", text: "Microsoft 365 / Outlook", dettaglio: Core.tr("ui.cal_tipo_microsoft") },
        { id: "ics", text: Core.tr("ui.cal_abbonamento"), dettaglio: Core.tr("ui.cal_tipo_ics") }]
    function nomeTipo(t) { const v = vociTipo.find(x => x.id === t); return v ? v.text : t }

    function aggiungi() {
        const nome = cNome.testo.trim() || nomeTipo(tipo)
        const argv = ["account-add", "--type", tipo, "--name", nome]
        if (tipo === "caldav" || tipo === "ics") {
            if (!cUrl.testo.trim()) { cUrl.errore = true; return }
            argv.push("--url", cUrl.testo.trim())
        }
        if (tipo === "caldav" && cUtente.testo.trim()) argv.push("--user", cUtente.testo.trim())
        if (tipo === "google" || tipo === "microsoft") {
            if (!cClient.testo.trim()) { cClient.errore = true; return }
            argv.push("--client-id", cClient.testo.trim())
        }
        if (tipo === "google" && cSegreto.testo.trim()) argv.push("--client-secret", cSegreto.testo.trim())
        if (tipo === "microsoft" && cTenant.testo.trim()) argv.push("--tenant", cTenant.testo.trim())
        let pw = ""
        if (tipo === "caldav" && cPassword.testo) { argv.push("--password-stdin"); pw = cPassword.testo + "\n" }
        Core.esegui(argv, (c, a) => {
            if (c !== 0 || !a) return
            for (const x of [cNome, cUrl, cUtente, cPassword, cClient, cSegreto, cTenant]) x.testo = ""
            Core.caricaAccount()
            if (a.type === "google" || a.type === "microsoft") d.accedi(a.id)
            else Core.sincronizza(a.id)
        }, pw)
    }

    // accesso OAuth: corewm-cal login stampa una riga con url (e codice per
    // Microsoft) e alla fine {"ok": true}
    property string accessoAccount: ""
    property string accessoUrl: ""
    property string accessoCodice: ""
    function accedi(id) {
        accessoAccount = id; accessoUrl = ""; accessoCodice = ""
        Core.errore = ""
        accesso.command = [Core.cal, "--json", "login", id]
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
                    font.family: Core.fontTitoli; font.pixelSize: 16; font.weight: Font.Bold; font.letterSpacing: 1
                }
                Text {
                    visible: Core.account.length === 0
                    text: Core.tr("ui.cal_nessun_account")
                    color: Core.c.dim_text; width: parent.width; wrapMode: Text.Wrap
                    font.family: Core.fontTitoli; font.pixelSize: 13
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
                                font.family: Core.fontTitoli; font.pixelSize: 13; font.weight: Font.Bold
                            }
                            Text {
                                width: parent.width; elide: Text.ElideRight
                                text: ra.modelData.error ? ra.modelData.error
                                    : (ra.modelData.last_sync ? Core.tr("ui.cal_ultima_sync_il", Core.giornoIso(new Date(ra.modelData.last_sync)) + " " + Core.oraIso(new Date(ra.modelData.last_sync))) : Core.tr("ui.cal_mai_sincronizzato"))
                                      + (ra.modelData.pending ? " · " + Core.tr("ui.cal_in_attesa", ra.modelData.pending) : "")
                                color: ra.modelData.error ? Core.c.critical : Core.c.dim_text
                                font.family: Core.fontMono; font.pixelSize: 11
                            }
                            Text {
                                width: parent.width; elide: Text.ElideMiddle
                                visible: text !== ""
                                text: ra.modelData.url || ra.modelData.user || ""
                                color: Core.c.dim_text
                                font.family: Core.fontMono; font.pixelSize: 11
                            }
                        }
                        Row {
                            id: comandi
                            anchors { right: parent.right; rightMargin: 12; verticalCenter: parent.verticalCenter }
                            spacing: 6
                            Pulsante {
                                visible: ra.modelData.type === "google" || ra.modelData.type === "microsoft"
                                testo: Core.tr("ui.cal_accedi"); dimensione: 11; height: 28
                                onPremuto: d.accedi(ra.modelData.id)
                            }
                            Pulsante { testo: Core.tr("ui.cal_sincronizza"); dimensione: 11; height: 28; onPremuto: Core.sincronizza(ra.modelData.id) }
                            Pulsante {
                                testo: d.togliendo === ra.modelData.id ? Core.tr("ui.cal_rimuovi_davvero") : Core.tr("ui.cal_rimuovi")
                                dimensione: 11; height: 28; colore: Core.c.critical; accento: d.togliendo === ra.modelData.id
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
                            font.family: Core.fontTitoli; font.pixelSize: 13
                        }
                        Text {
                            visible: d.accessoCodice !== ""
                            text: d.accessoCodice
                            color: Core.c.accent
                            font.family: Core.fontMono; font.pixelSize: 24; font.weight: Font.Bold; font.letterSpacing: 4
                            TextEdit { visible: false; id: copia }
                        }
                        Text {
                            width: parent.width; elide: Text.ElideMiddle
                            visible: d.accessoUrl !== ""
                            text: d.accessoUrl; color: Core.c.dim_text
                            font.family: Core.fontMono; font.pixelSize: 11
                        }
                        Row {
                            spacing: 8
                            Pulsante { visible: d.accessoUrl !== ""; testo: Core.tr("ui.cal_apri_browser"); dimensione: 11; height: 28; accento: true; onPremuto: Qt.openUrlExternally(d.accessoUrl) }
                            Pulsante {
                                visible: d.accessoCodice !== ""
                                testo: Core.tr("ui.cal_copia_codice"); dimensione: 11; height: 28
                                onPremuto: { copia.text = d.accessoCodice; copia.selectAll(); copia.copy() }
                            }
                            Pulsante { testo: Core.tr("ui.annulla"); dimensione: 11; height: 28; onPremuto: accesso.running = false }
                        }
                    }
                }
                // nuovo account
                Item { width: 1; height: 4 }
                Text {
                    text: Core.tr("ui.cal_aggiungi_account").toUpperCase()
                    color: Core.c.dim_text
                    font.family: Core.fontTitoli; font.pixelSize: 12; font.letterSpacing: 2
                }
                Row {
                    width: parent.width; spacing: 12
                    Column {
                        width: (parent.width - 12) / 2; spacing: 5
                        Text { text: Core.tr("ui.cal_tipo"); color: Core.c.dim_text; font.family: Core.fontTitoli; font.pixelSize: 12; font.letterSpacing: 2 }
                        Tendina { width: parent.width; voci: d.vociTipo; valore: d.tipo; larghezzaElenco: 380; onScelto: x => d.tipo = x }
                    }
                    CampoTesto { id: cNome; width: (parent.width - 12) / 2; etichetta: Core.tr("ui.cal_nome"); mono: false }
                }
                Text {
                    width: parent.width; wrapMode: Text.Wrap
                    text: d.tipo === "caldav" ? Core.tr("ui.cal_aiuto_caldav") : d.tipo === "google" ? Core.tr("ui.cal_aiuto_google")
                        : d.tipo === "microsoft" ? Core.tr("ui.cal_aiuto_microsoft") : Core.tr("ui.cal_aiuto_ics")
                    color: Core.c.dim_text
                    font.family: Core.fontTitoli; font.pixelSize: 11
                }
                CampoTesto {
                    id: cUrl; width: parent.width
                    visible: d.tipo === "caldav" || d.tipo === "ics"
                    etichetta: d.tipo === "ics" ? Core.tr("ui.cal_url_ics") : Core.tr("ui.cal_url_caldav")
                }
                Row {
                    width: parent.width; spacing: 12
                    visible: d.tipo === "caldav"
                    CampoTesto { id: cUtente; width: (parent.width - 12) / 2; etichetta: Core.tr("ui.cal_utente") }
                    CampoTesto { id: cPassword; width: (parent.width - 12) / 2; etichetta: Core.tr("ui.cal_password"); input.echoMode: TextInput.Password; onInvio: d.aggiungi() }
                }
                CampoTesto {
                    id: cClient; width: parent.width
                    visible: d.tipo === "google" || d.tipo === "microsoft"
                    etichetta: "Client ID"
                }
                CampoTesto {
                    id: cSegreto; width: parent.width
                    visible: d.tipo === "google"
                    etichetta: "Client secret"
                    input.echoMode: TextInput.Password
                }
                CampoTesto {
                    id: cTenant; width: parent.width
                    visible: d.tipo === "microsoft"
                    etichetta: "Tenant"
                    aiuto: Core.tr("ui.cal_tenant_aiuto")
                }
            }
        }
        Item {
            anchors { left: parent.left; right: parent.right; bottom: parent.bottom; margins: 20 }
            height: 34
            Row {
                anchors.right: parent.right
                spacing: 8
                Pulsante { testo: Core.tr("ui.cal_chiudi"); dimensione: 13; onPremuto: d.chiudi() }
                Pulsante { testo: Core.tr("ui.cal_aggiungi"); dimensione: 13; accento: true; onPremuto: d.aggiungi() }
            }
        }
    }
}
