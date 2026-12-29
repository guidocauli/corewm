// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Impostazioni → Rete, su NetworkManager (corewmctl net): stato dei
// dispositivi con indirizzi, Wi‑Fi (reti in vista, password, reti nascoste),
// connessioni salvate (attiva, automatica, IPv4 e DNS, dimentica) e VPN
// (WireGuard .conf, OpenVPN .ovpn). La password va a corewmctl sullo
// standard input, mai sulla riga di comando.
import QtQuick
import Quickshell
import Quickshell.Io

Flickable {
    BarraScorrimento { fuori: 8 }
    onContentYChanged: Core.segnaScorrimento()
    id: imp
    contentHeight: col.implicitHeight
    clip: true

    // { available, error?, state, connectivity, wifi, wifi_hw, devices: [...] }
    property var stato: null
    property var reti: []            // corewmctl net wifi
    property var connessioni: []     // corewmctl net connections
    property bool scansione: false
    property string aperta: ""       // SSID con il campo password aperto
    property string inCorso: ""      // SSID o UUID dell'operazione in corso
    property string errore: ""       // ultimo errore, sotto la sezione
    property string erroreDi: ""     // a che cosa si riferisce (SSID, UUID, "vpn"…)
    property string ipAperto: ""     // UUID con IPv4 e DNS aperti
    property var ip: null            // impostazioni IPv4 lette
    property string daDimenticare: "" // UUID in attesa di conferma
    property bool nascostaAperta: false
    onNascostaApertaChanged: if (!nascostaAperta) campoPwNascosta.testo = ""
    readonly property bool visibile: Core.impostazioniAperte && Core.sezione === "network"
    readonly property bool disponibile: !!(stato && stato.available)

    // --- lettura -------------------------------------------------------------
    Process {
        id: procStato
        command: [Core.ctl, "--json", "net", "status"]
        stdout: StdioCollector {
            onStreamFinished: { try { imp.stato = JSON.parse(text) } catch (e) { imp.stato = { available: false, error: "" } } }
        }
    }
    Process {
        id: procConn
        command: [Core.ctl, "--json", "net", "connections"]
        stdout: StdioCollector {
            onStreamFinished: { try { imp.connessioni = JSON.parse(text) || [] } catch (e) { } }
        }
    }
    Process {
        id: procReti
        property bool nuova: false
        command: [Core.ctl, "--json", "net", "wifi"].concat(nuova ? ["--rescan"] : [])
        stdout: StdioCollector {
            onStreamFinished: { try { imp.reti = JSON.parse(text) || [] } catch (e) { } }
        }
        onExited: imp.scansione = false
    }
    function aggiorna() {
        procStato.running = false; procStato.running = true
        procConn.running = false; procConn.running = true
    }
    function cercaReti(nuova) {
        if (procReti.running) return
        procReti.nuova = !!nuova
        scansione = !!nuova
        procReti.running = true
    }
    // con la pagina aperta: lo stato ogni 3 s, le connessioni salvate ogni
    // 10 s, le reti ogni 15 s (senza scansione nuova: NetworkManager scansiona
    // da sé); tutto subito dopo ogni azione
    Timer {
        interval: 3000; running: imp.visibile; repeat: true; triggeredOnStart: true
        onTriggered: { procStato.running = false; procStato.running = true }
    }
    Timer {
        interval: 10000; running: imp.visibile; repeat: true; triggeredOnStart: true
        onTriggered: if (!procConn.running) procConn.running = true
    }
    Timer {
        interval: 15000; running: imp.visibile && imp.disponibile && imp.stato.wifi; repeat: true; triggeredOnStart: true
        onTriggered: imp.cercaReti(false)
    }

    // --- azioni -------------------------------------------------------------
    // un comando alla volta; alla fine si rilegge tutto
    Process {
        id: procAzione
        property string di: ""
        property string segreto: ""
        stdinEnabled: true
        onStarted: if (segreto !== "") { write(segreto + "\n"); segreto = "" }
        stderr: StdioCollector {
            onStreamFinished: if (text.trim()) { imp.errore = text.trim().replace(/^corewmctl:\s*/, ""); imp.erroreDi = procAzione.di }
        }
        onExited: (codice, st) => {
            if (codice === 0 && imp.erroreDi === procAzione.di) imp.errore = ""
            if (codice === 0 && procAzione.di === imp.aperta) imp.aperta = ""
            if (codice === 0 && procAzione.di === "nascosta") imp.nascostaAperta = false
            // IPv4 e DNS salvati: l'editor si chiude
            if (codice === 0 && procAzione.di === imp.ipAperto && procAzione.command.indexOf("ipv4-set") >= 0) imp.ipAperto = ""
            if (procAzione.di === "proxy") imp.proxySalvato = codice === 0
            imp.inCorso = ""
            imp.aggiorna()
            if (imp.stato && imp.stato.wifi) imp.cercaReti(false)
        }
    }
    function esegui(di, argv, segreto) {
        if (procAzione.running) return
        errore = ""
        erroreDi = ""
        inCorso = di
        procAzione.di = di
        procAzione.segreto = segreto || ""
        procAzione.command = [Core.ctl, "--json", "net"].concat(argv)
        procAzione.running = true
    }
    function connetti(w) {
        if (w.enterprise) { errore = Core.tr("ui.rete_aziendale"); erroreDi = w.ssid; return }
        if (w.known || !w.security) { esegui(w.ssid, ["connect", w.ssid]); return }
        // protetta e nuova: la password
        aperta = w.ssid
    }
    // IPv4 e DNS salvati: un processo a parte (si leggono anche mentre
    // un'azione è in corso)
    Process {
        id: procIp
        stdout: StdioCollector {
            onStreamFinished: { try { imp.ip = JSON.parse(text) } catch (e) { imp.ip = null } }
        }
        stderr: StdioCollector {
            onStreamFinished: if (text.trim()) { imp.errore = text.trim().replace(/^corewmctl:\s*/, ""); imp.erroreDi = imp.ipAperto }
        }
    }
    function leggiIp(uuid) {
        ip = null
        ipAperto = uuid
        procIp.running = false
        procIp.command = [Core.ctl, "--json", "net", "ipv4", uuid]
        procIp.running = true
    }

    // icona del segnale: quattro tacche
    component Segnale: Row {
        property int valore: 0
        spacing: 2
        Repeater {
            model: 4
            Rectangle {
                required property int index
                anchors.bottom: parent.bottom
                width: 3; height: 4 + index * 3
                color: parent.valore >= [1, 30, 55, 75][index] ? Core.c.accent : Core.alfa(Core.c.dim_text, 0.35)
            }
        }
    }
    component Riga: Text {
        color: Core.c.text
        font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text")
        elide: Text.ElideRight
    }
    component Nota: Text {
        color: Core.c.dim_text
        font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
        wrapMode: Text.WordWrap
    }
    component Errore: Text {
        color: Core.c.critical
        font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
        wrapMode: Text.WordWrap
    }

    readonly property var nomiTipi: ({ wifi: "Wi‑Fi", ethernet: "Ethernet", wireguard: "WireGuard", vpn: "VPN", tun: "TUN",
                                       gsm: "Mobile", bt: "Bluetooth", bluetooth: "Bluetooth", bridge: "Bridge", bond: "Bond", vlan: "VLAN" })
    function nomeTipo(t) { return nomiTipi[t] || t }
    function statoDispositivo(s) {
        const k = ({ connected: "ui.rete_connesso", connecting: "ui.rete_in_collegamento", disconnected: "ui.rete_scollegato",
                     unavailable: "ui.rete_non_disponibile" })[s.replace(/ \(.*\)$/, "")]
        return k ? Core.tr(k) : s
    }

    Column {
        id: col
        width: parent.width
        spacing: 14

        Scheda {
            nome: "status"
            // --- stato ----------------------------------------------------------
            Titoletto { width: col.width; testo: "ui.rete_stato" }
            Nota {
                width: col.width
                visible: imp.stato !== null && !imp.disponibile
                color: Core.c.text
                font.pixelSize: Core.px(13, "titles")
                text: Core.tr("ui.rete_assente") + (imp.stato && imp.stato.error ? "\n" + imp.stato.error : "")
            }
            Riga {
                width: col.width
                visible: imp.disponibile
                text: !imp.stato ? "" : Core.tr(({ full: "ui.rete_internet", limited: "ui.rete_limitata", portal: "ui.rete_portale",
                                                   none: "ui.rete_nessuna" })[imp.stato.connectivity] || "ui.rete_sconosciuta")
            }
            Repeater {
                model: imp.disponibile ? imp.stato.devices : []
                Smussato {
                    id: disp
                    required property var modelData
                    width: col.width
                    height: colDisp.implicitHeight + 20
                    smusso: 7
                    riempimento: Core.c.surface
                    linea: modelData.state === "connected" ? Core.alfa(Core.c.accent, 0.6) : Core.c.inactive_line
                    Column {
                        id: colDisp
                        anchors { left: parent.left; right: pulsDisp.left; leftMargin: 14; rightMargin: 10; verticalCenter: parent.verticalCenter }
                        spacing: 4
                        Riga {
                            width: parent.width
                            font.bold: true
                            text: imp.nomeTipo(disp.modelData.type) + "  " + disp.modelData.device + "  ·  " + imp.statoDispositivo(disp.modelData.state)
                                  + (disp.modelData.connection ? "  ·  " + disp.modelData.connection : "")
                        }
                        Nota {
                            width: parent.width
                            visible: text !== ""
                            text: {
                                const d = disp.modelData
                                let r = []
                                if (d.ipv4.length) r.push("IPv4 " + d.ipv4.join(", "))
                                if (d.gateway) r.push(Core.tr("ui.rete_gateway") + " " + d.gateway)
                                if (d.dns.length) r.push("DNS " + d.dns.join(", "))
                                if (d.ipv6.length) r.push("IPv6 " + d.ipv6.join(", "))
                                if (d.mac) r.push("MAC " + d.mac)
                                return r.join("  ·  ")
                            }
                        }
                        Errore { width: parent.width; visible: imp.erroreDi === disp.modelData.device && imp.errore !== ""; text: imp.errore }
                    }
                    Pulsante {
                        id: pulsDisp
                        anchors { right: parent.right; rightMargin: 10; verticalCenter: parent.verticalCenter }
                        visible: ["ethernet", "wifi"].indexOf(disp.modelData.type) >= 0 && disp.modelData.state !== "unavailable"
                        implicitHeight: Core.alto(28); dimensione: 12; contorno: true
                        testo: imp.inCorso === disp.modelData.device ? "…"
                             : Core.tr(disp.modelData.state === "connected" ? "ui.rete_scollega" : "ui.rete_collega")
                        onPremuto: imp.esegui(disp.modelData.device, ["device", disp.modelData.device, disp.modelData.state === "connected" ? "off" : "on"])
                    }
                }
            }

            // --- Wi‑Fi -----------------------------------------------------------
            Titoletto { width: col.width; testo: "ui.rete_wifi"; visible: imp.disponibile && imp.stato.wifi_hw }
            Row {
                visible: imp.disponibile && imp.stato.wifi_hw
                spacing: 10
                Pulsante {
                    implicitHeight: Core.alto(30); dimensione: 12
                    accento: imp.disponibile && imp.stato.wifi
                    contorno: !accento
                    testo: Core.tr(imp.disponibile && imp.stato.wifi ? "ui.rete_wifi_acceso" : "ui.rete_wifi_spento")
                    onPremuto: imp.esegui("radio", ["radio", imp.stato.wifi ? "off" : "on"])
                }
                Pulsante {
                    visible: imp.disponibile && imp.stato.wifi
                    implicitHeight: Core.alto(30); dimensione: 12; contorno: true
                    testo: Core.tr(imp.scansione ? "ui.rete_cerco" : "ui.rete_cerca")
                    onPremuto: imp.cercaReti(true)
                }
                Pulsante {
                    visible: imp.disponibile && imp.stato.wifi
                    implicitHeight: Core.alto(30); dimensione: 12; contorno: true
                    testo: Core.tr("ui.rete_nascosta")
                    onPremuto: { imp.nascostaAperta = !imp.nascostaAperta; if (imp.nascostaAperta) Qt.callLater(() => campoNascosta.input.forceActiveFocus()) }
                }
            }
            // rete nascosta: nome e password
            Column {
                width: col.width
                visible: imp.nascostaAperta && imp.disponibile && imp.stato.wifi
                spacing: 8
                CampoTesto { id: campoNascosta; width: Math.min(col.width, 420); etichetta: Core.tr("ui.rete_nome_rete") }
                CampoTesto {
                    id: campoPwNascosta
                    width: Math.min(col.width, 420)
                    etichetta: Core.tr("ui.rete_password"); aiuto: Core.tr("ui.rete_password_aiuto_nascosta")
                    input.echoMode: TextInput.Password
                    onInvio: connettiNascosta.premuto()
                }
                Row {
                    spacing: 10
                    Pulsante {
                        id: connettiNascosta
                        implicitHeight: Core.alto(30); dimensione: 12; accento: true
                        testo: imp.inCorso === "nascosta" ? Core.tr("ui.rete_collegamento") : Core.tr("ui.rete_connetti")
                        onPremuto: {
                            const n = campoNascosta.testo.trim()
                            if (!n) { campoNascosta.errore = true; return }
                            imp.esegui("nascosta", ["connect", n, "--hidden"].concat(campoPwNascosta.testo ? ["--password-stdin"] : []), campoPwNascosta.testo)
                        }
                    }
                    Pulsante { implicitHeight: Core.alto(30); dimensione: 12; contorno: true; testo: Core.tr("ui.annulla"); onPremuto: imp.nascostaAperta = false }
                }
                Errore { width: col.width; visible: imp.erroreDi === "nascosta" && imp.errore !== ""; text: imp.errore }
            }
            Nota {
                width: col.width
                visible: imp.disponibile && imp.stato.wifi && imp.reti.length === 0
                text: Core.tr(procReti.running ? "ui.rete_cerco" : "ui.rete_nessuna_wifi")
            }
            Repeater {
                model: imp.disponibile && imp.stato.wifi ? imp.reti : []
                Smussato {
                    id: rw
                    required property var modelData
                    readonly property bool apertaQui: imp.aperta === modelData.ssid
                    // la password si svuota a ogni apertura e chiusura
                    onApertaQuiChanged: { campoRw.testo = ""; if (apertaQui) Qt.callLater(() => campoRw.input.forceActiveFocus()) }
                    width: col.width
                    height: colRw.implicitHeight + 16
                    smusso: 7
                    riempimento: modelData.in_use ? Core.alfa(Core.c.accent, 0.10) : Core.c.surface
                    linea: modelData.in_use ? Core.c.accent : Core.c.inactive_line
                    Column {
                        id: colRw
                        anchors { left: parent.left; right: parent.right; leftMargin: 14; rightMargin: 10; top: parent.top; topMargin: 8 }
                        spacing: 8
                        Item {
                            width: parent.width; height: Core.alto(28)
                            Segnale { id: seg; valore: rw.modelData.signal; anchors.verticalCenter: parent.verticalCenter; height: 13 }
                            Column {
                                anchors { left: seg.right; leftMargin: 12; right: azioniRw.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                                Riga {
                                    width: parent.width
                                    font.bold: rw.modelData.in_use
                                    text: rw.modelData.ssid
                                }
                                Nota {
                                    width: parent.width
                                    elide: Text.ElideRight; wrapMode: Text.NoWrap
                                    text: [rw.modelData.security ? "🔒 " + rw.modelData.security : Core.tr("ui.rete_aperta"),
                                           rw.modelData.band, rw.modelData.signal + "%",
                                           rw.modelData.in_use ? Core.tr("ui.rete_connesso") : (rw.modelData.known ? Core.tr("ui.rete_salvata") : "")]
                                          .filter(x => x).join("  ·  ")
                                }
                            }
                            Row {
                                id: azioniRw
                                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                spacing: 8
                                Pulsante {
                                    visible: !rw.apertaQui
                                    implicitHeight: Core.alto(28); dimensione: 12
                                    accento: !rw.modelData.in_use
                                    contorno: rw.modelData.in_use
                                    testo: imp.inCorso === rw.modelData.ssid ? Core.tr("ui.rete_collegamento")
                                         : Core.tr(rw.modelData.in_use ? "ui.rete_scollega" : "ui.rete_connetti")
                                    onPremuto: {
                                        if (imp.inCorso !== "") return
                                        if (rw.modelData.in_use) {
                                            const c = imp.connessioni.find(x => x.ssid === rw.modelData.ssid && x.active)
                                            if (c) imp.esegui(rw.modelData.ssid, ["down", c.uuid])
                                        } else imp.connetti(rw.modelData)
                                    }
                                }
                            }
                        }
                        // password di una rete nuova
                        Column {
                            width: parent.width
                            visible: rw.apertaQui
                            spacing: 8
                            Row {
                                spacing: 10
                                CampoTesto {
                                    id: campoRw
                                    width: Math.min(colRw.width - 220, 360)
                                    etichetta: Core.tr("ui.rete_password")
                                    input.echoMode: mostra.accento ? TextInput.Normal : TextInput.Password
                                    onInvio: vai.premuto()
                                }
                                Pulsante {
                                    id: mostra
                                    anchors.bottom: parent.bottom
                                    implicitHeight: Core.alto(34); dimensione: 12; contorno: !accento
                                    testo: Core.tr("ui.rete_mostra")
                                    onPremuto: accento = !accento
                                }
                            }
                            Row {
                                spacing: 10
                                Pulsante {
                                    id: vai
                                    implicitHeight: Core.alto(30); dimensione: 12; accento: true
                                    testo: imp.inCorso === rw.modelData.ssid ? Core.tr("ui.rete_collegamento") : Core.tr("ui.rete_connetti")
                                    onPremuto: {
                                        if (!campoRw.testo) { campoRw.errore = true; return }
                                        imp.esegui(rw.modelData.ssid, ["connect", rw.modelData.ssid, "--password-stdin"], campoRw.testo)
                                    }
                                }
                                Pulsante {
                                    implicitHeight: Core.alto(30); dimensione: 12; contorno: true
                                    testo: Core.tr("ui.annulla")
                                    onPremuto: imp.aperta = ""
                                }
                            }
                        }
                        Errore { width: parent.width; visible: imp.erroreDi === rw.modelData.ssid && imp.errore !== ""; text: imp.errore }
                    }
                }
            }

        }
        Scheda {
            nome: "saved"
            Nota { width: col.width; visible: imp.stato !== null && !imp.disponibile; text: Core.tr("ui.rete_assente") }
            // --- connessioni salvate -------------------------------------------------
            Titoletto { width: col.width; testo: "ui.rete_salvate"; visible: imp.disponibile }
            Repeater {
                model: imp.disponibile ? imp.connessioni : []
                Smussato {
                    id: cs
                    required property var modelData
                    readonly property bool ipQui: imp.ipAperto === modelData.uuid
                    width: col.width
                    height: colCs.implicitHeight + 16
                    smusso: 7
                    riempimento: Core.c.surface
                    linea: modelData.active ? Core.alfa(Core.c.accent, 0.6) : Core.c.inactive_line
                    Column {
                        id: colCs
                        anchors { left: parent.left; right: parent.right; leftMargin: 14; rightMargin: 10; top: parent.top; topMargin: 8 }
                        spacing: 8
                        Item {
                            width: parent.width; height: Math.max(36, testiCs.implicitHeight)
                            Column {
                                id: testiCs
                                anchors { left: parent.left; right: azioniCs.left; rightMargin: 10; verticalCenter: parent.verticalCenter }
                                Riga { width: parent.width; font.bold: cs.modelData.active; text: cs.modelData.name }
                                Nota {
                                    width: parent.width
                                    elide: Text.ElideRight; wrapMode: Text.NoWrap
                                    text: [imp.nomeTipo(cs.modelData.type), cs.modelData.active ? Core.tr("ui.rete_attiva") + (cs.modelData.device ? " (" + cs.modelData.device + ")" : "") : "",
                                           cs.modelData.autoconnect ? Core.tr("ui.rete_automatica") : Core.tr("ui.rete_manuale"),
                                           cs.modelData.last_used > 0 ? Core.tr("ui.rete_usata", Qt.formatDate(new Date(cs.modelData.last_used * 1000), "yyyy-MM-dd")) : ""]
                                          .filter(x => x).join("  ·  ")
                                }
                            }
                            Row {
                                id: azioniCs
                                anchors { right: parent.right; verticalCenter: parent.verticalCenter }
                                spacing: 6
                                Pulsante {
                                    implicitHeight: Core.alto(28); dimensione: 11; contorno: true
                                    testo: imp.inCorso === cs.modelData.uuid ? "…" : Core.tr(cs.modelData.active ? "ui.rete_disattiva" : "ui.rete_attiva_ora")
                                    onPremuto: imp.esegui(cs.modelData.uuid, [cs.modelData.active ? "down" : "up", cs.modelData.uuid])
                                }
                                Pulsante {
                                    implicitHeight: Core.alto(28); dimensione: 11
                                    accento: cs.modelData.autoconnect; contorno: !accento
                                    testo: Core.tr("ui.rete_auto")
                                    onPremuto: imp.esegui(cs.modelData.uuid, ["autoconnect", cs.modelData.uuid, cs.modelData.autoconnect ? "off" : "on"])
                                }
                                Pulsante {
                                    visible: ["wifi", "ethernet"].indexOf(cs.modelData.type) >= 0
                                    implicitHeight: Core.alto(28); dimensione: 11
                                    accento: cs.ipQui; contorno: !accento
                                    testo: "IPv4 · DNS"
                                    onPremuto: cs.ipQui ? (imp.ipAperto = "") : imp.leggiIp(cs.modelData.uuid)
                                }
                                Pulsante {
                                    implicitHeight: Core.alto(28); dimensione: 11
                                    accento: imp.daDimenticare === cs.modelData.uuid
                                    colore: Core.c.critical
                                    contorno: !accento
                                    testo: Core.tr(imp.daDimenticare === cs.modelData.uuid ? "ui.rete_conferma_dimentica" : "ui.rete_dimentica")
                                    onPremuto: {
                                        if (imp.daDimenticare === cs.modelData.uuid) { imp.daDimenticare = ""; imp.esegui(cs.modelData.uuid, ["forget", cs.modelData.uuid]) }
                                        else { imp.daDimenticare = cs.modelData.uuid; annullaDimentica.restart() }
                                    }
                                }
                            }
                        }
                        // IPv4 e DNS
                        Loader {
                            width: parent.width
                            active: cs.ipQui
                            visible: active
                            sourceComponent: editorIp
                            onLoaded: { item.uuid = cs.modelData.uuid; item.dispositivo = cs.modelData.device || "" }
                        }
                        Errore { width: parent.width; visible: imp.erroreDi === cs.modelData.uuid && imp.errore !== ""; text: imp.errore }
                    }
                }
            }
            Timer { id: annullaDimentica; interval: 4000; onTriggered: imp.daDimenticare = "" }

            // --- VPN -------------------------------------------------------------
            Titoletto { width: col.width; testo: "ui.rete_vpn"; visible: imp.disponibile }
            Nota { width: col.width; visible: imp.disponibile; text: Core.tr("ui.rete_vpn_aiuto") }
            Pulsante {
                visible: imp.disponibile
                implicitHeight: Core.alto(30); dimensione: 12; contorno: true
                testo: imp.inCorso === "vpn" ? "…" : Core.tr("ui.rete_vpn_importa")
                onPremuto: sceltaFile.apri("~", Core.tr("ui.rete_vpn_scegli"), p => imp.esegui("vpn", ["vpn-import", p]),
                                           n => /\.(conf|ovpn)$/i.test(n))
            }
            Errore { width: col.width; visible: imp.erroreDi === "vpn" && imp.errore !== ""; text: imp.errore }

        }
        Scheda {
            nome: "proxy"
            // --- proxy di sistema (anche senza NetworkManager) ---
            Nota { width: col.width; text: Core.tr("ui.rete_proxy_aiuto") }
            Row {
                spacing: 8
                Repeater {
                    model: ["none", "manual", "auto"]
                    Pulsante {
                        required property string modelData
                        implicitHeight: Core.alto(28); dimensione: 11
                        accento: imp.proxyModo === modelData; contorno: !accento
                        testo: Core.tr("ui.rete_proxy_" + modelData)
                        onPremuto: imp.proxyModo = modelData
                    }
                }
            }
            Column {
                spacing: 8
                visible: imp.proxyModo === "manual"
                CampoTesto { id: pxHttp; width: Math.min(col.width, 420); etichetta: "HTTP"; aiuto: "proxy.example.lan:3128" }
                CampoTesto { id: pxHttps; width: Math.min(col.width, 420); etichetta: "HTTPS"; aiuto: Core.tr("ui.rete_proxy_come_http") }
                CampoTesto { id: pxFtp; width: Math.min(col.width, 420); etichetta: "FTP" }
                CampoTesto { id: pxSocks; width: Math.min(col.width, 420); etichetta: "SOCKS"; aiuto: "socks5://host:1080" }
            }
            CampoTesto { id: pxPac; visible: imp.proxyModo === "auto"; width: Math.min(col.width, 420); etichetta: Core.tr("ui.rete_proxy_pac"); aiuto: "http://wpad.example.lan/wpad.dat" }
            CampoTesto { id: pxNo; visible: imp.proxyModo !== "none"; width: Math.min(col.width, 420); etichetta: Core.tr("ui.rete_proxy_esclusi"); aiuto: "localhost, 127.0.0.1, .example.lan" }
            Pulsante {
                implicitHeight: Core.alto(30); dimensione: 12; accento: true
                testo: imp.inCorso === "proxy" ? "…" : Core.tr("ui.rete_proxy_applica")
                onPremuto: {
                    let a = ["proxy-set", imp.proxyModo]
                    if (imp.proxyModo === "manual") {
                        const https = pxHttps.testo.trim() || pxHttp.testo.trim()
                        for (const x of [["--http", pxHttp.testo], ["--https", https], ["--ftp", pxFtp.testo], ["--socks", pxSocks.testo]])
                            if (x[1].trim()) a = a.concat([x[0], x[1].trim()])
                    }
                    if (imp.proxyModo === "auto") a = a.concat(["--pac", pxPac.testo.trim()])
                    if (imp.proxyModo !== "none") a = a.concat(["--no-proxy", pxNo.testo.trim()])
                    imp.esegui("proxy", a)
                }
            }
            Nota { width: col.width; visible: imp.inCorso === "" && imp.erroreDi !== "proxy" && imp.proxySalvato; text: Core.tr("ui.rete_proxy_salvato") }
            Errore { width: col.width; visible: imp.erroreDi === "proxy" && imp.errore !== ""; text: imp.errore }
        }
        Item { width: 1; height: 10 }
    }

    // il proxy salvato (si legge all'apertura della pagina)
    property string proxyModo: "none"
    property bool proxySalvato: false
    Process {
        id: procProxy
        running: true
        command: [Core.ctl, "--json", "net", "proxy"]
        stdout: StdioCollector {
            onStreamFinished: {
                try {
                    const p = JSON.parse(text)
                    imp.proxyModo = p.mode || "none"
                    pxHttp.testo = p.http || ""; pxHttps.testo = p.https && p.https !== p.http ? p.https : ""
                    pxFtp.testo = p.ftp || ""; pxSocks.testo = p.socks || ""; pxPac.testo = p.pac || ""; pxNo.testo = (p.no_proxy || "").replace(/,/g, ", ")
                } catch (e) {}
            }
        }
    }

    Component {
        id: editorIp
        Column {
            id: ed
            property string uuid: ""
            property string dispositivo: ""
            // passando a manuale con i campi vuoti: gli indirizzi di adesso
            onManualeChanged: {
                if (!manuale || indirizzi.testo.trim() !== "" || !imp.stato) return
                const d = (imp.stato.devices || []).find(x => x.device === ed.dispositivo)
                if (!d) return
                indirizzi.testo = d.ipv4.join(", ")
                if (!gw.testo) gw.testo = d.gateway || ""
                if (!dns.testo) dns.testo = d.dns.join(", ")
            }
            property bool manuale: imp.ip ? imp.ip.method === "manual" : false
            property bool dnsAuto: imp.ip ? imp.ip.dns_auto : true
            spacing: 10
            Connections {
                target: imp
                function onIpChanged() {
                    if (!imp.ip) return
                    ed.manuale = imp.ip.method === "manual"
                    ed.dnsAuto = imp.ip.dns_auto
                    indirizzi.testo = imp.ip.addresses.join(", ")
                    gw.testo = imp.ip.gateway
                    dns.testo = imp.ip.dns.join(", ")
                }
            }
            Nota { visible: !imp.ip; text: Core.tr("ui.rete_cerco") }
            Row {
                visible: !!imp.ip
                spacing: 8
                Pulsante { implicitHeight: Core.alto(28); dimensione: 11; accento: !ed.manuale; contorno: !accento; testo: Core.tr("ui.rete_ip_auto"); onPremuto: ed.manuale = false }
                Pulsante { implicitHeight: Core.alto(28); dimensione: 11; accento: ed.manuale; contorno: !accento; testo: Core.tr("ui.rete_ip_manuale"); onPremuto: ed.manuale = true }
            }
            CampoTesto { id: indirizzi; visible: !!imp.ip && ed.manuale; width: Math.min(ed.width, 420); etichetta: Core.tr("ui.rete_indirizzi"); aiuto: "192.168.1.20/24" }
            CampoTesto { id: gw; visible: !!imp.ip && ed.manuale; width: Math.min(ed.width, 420); etichetta: Core.tr("ui.rete_gateway_campo") }
            CampoTesto { id: dns; visible: !!imp.ip; width: Math.min(ed.width, 420); etichetta: "DNS"; aiuto: Core.tr("ui.rete_dns_aiuto") }
            Pulsante {
                visible: !!imp.ip
                implicitHeight: Core.alto(28); dimensione: 11
                accento: ed.dnsAuto; contorno: !accento
                testo: Core.tr("ui.rete_dns_auto")
                onPremuto: ed.dnsAuto = !ed.dnsAuto
            }
            Row {
                visible: !!imp.ip
                spacing: 10
                Pulsante {
                    implicitHeight: Core.alto(30); dimensione: 12; accento: true
                    testo: imp.inCorso === ed.uuid ? "…" : Core.tr("ui.salva")
                    onPremuto: {
                        let a = ["ipv4-set", ed.uuid, "--method", ed.manuale ? "manual" : "auto", "--dns", dns.testo.replace(/\s+/g, ""), "--dns-auto", ed.dnsAuto ? "on" : "off"]
                        if (ed.manuale) a = a.concat(["--address", indirizzi.testo.replace(/\s+/g, ""), "--gateway", gw.testo.trim()])
                        imp.esegui(ed.uuid, a)
                    }
                }
                Pulsante { implicitHeight: Core.alto(30); dimensione: 12; contorno: true; testo: Core.tr("ui.annulla"); onPremuto: imp.ipAperto = "" }
            }
        }
    }
}
