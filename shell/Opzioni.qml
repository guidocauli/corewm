// Core:WM — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
// Opzioni contestuali di un host: ambiente, manutenzione, tipo, scopo,
// colore, gruppo, note. Si apre dal pannello Host (clic destro, OPZIONI) o
// sulla finestra attiva (Super+O). Salva in hosts.local.toml.
// A sinistra i controlli, ognuno con una riga di aiuto; in alto l'anteprima
// della barra del titolo così come la vedranno le finestre dell'host.
import QtQuick
import Quickshell
import Quickshell.Wayland

FloatingWindow {

    // Una finestra come le altre (ION la apre fluttuante: titolo "Core:WM — …").
    id: opzioni
    readonly property bool aperto: Core.opzioniAperte && Core.hostOpzioni !== null
    visible: false
    title: "Core:WM — " + (Core.hostOpzioni ? Core.hostOpzioni.name + " · " : "") + Core.tr("ui.host_opzioni")
    implicitWidth: 780
    implicitHeight: Math.min(contenuto.implicitHeight + 140, 900)
    minimumSize: Qt.size(560, 360)
    color: Core.c.background
    // chiusa da ION: le opzioni sono chiuse
    onVisibleChanged: if (!visible && aperto) Core.opzioniAperte = false
    Component.onCompleted: visible = aperto

    property var h: Core.hostOpzioni || ({})
    // valori in modifica
    property string ambiente: ""
    property bool manutenzione: false
    property string tipo: ""
    // ssh, sftp, ftp, http, https
    property string protocollo: "ssh"
    property string colore: ""
    property string gruppo: ""
    property bool erroreColore: false

    // tipi proposti (si può scrivere qualunque altro tipo)
    readonly property var tipiNoti: ["hypervisor", "server", "vm", "container", "storage", "database", "web", "network", "firewall", "workstation"]
    // tavolozza: colori del tema e neon in stile Next
    readonly property var tavolozza: {
        const v = []
        for (const c of [Core.c.production, Core.c.test, Core.c.maintenance, Core.c.accent, Core.c.critical,
                         "#ff3b3b", "#ff8a1f", "#ffe14a", "#7dff4a", "#20e3b2", "#2d9bff", "#7a5cff", "#c35cff", "#ffffff"]) {
            const k = String(c).toLowerCase()
            if (v.indexOf(k) < 0) v.push(k)
        }
        return v
    }
    // gruppi già usati dagli altri host
    readonly property var gruppiNoti: {
        const v = []
        for (const x of Core.hosts) if (x.group && v.indexOf(x.group) < 0) v.push(x.group)
        return v.sort()
    }
    // colore effettivo: scelto, o quello dell'ambiente
    readonly property color coloreAnteprima: colore && /^#[0-9a-fA-F]{6}$/.test(colore) ? colore
        : Core.coloreHost({ state: manutenzione ? "maintenance" : ambiente })
    readonly property string statoAnteprima: manutenzione ? "maintenance" : ambiente

    // Lo stato si carica quando cambia l'host, prima che la finestra compaia.
    function carica() {
        ambiente = h.environment || ""
        manutenzione = !!h.maintenance
        tipo = h.type || ""
        protocollo = h.protocol || "ssh"
        colore = h.color || ""
        gruppo = h.group || ""
        erroreColore = false
        campoTipo.testo = tipo
        campoScopo.testo = h.purpose || ""
        campoColore.testo = colore
        campoGruppo.testo = gruppo
        campoNote.text = h.notes || ""
        campoIndirizzo.testo = h.address && h.address !== h.name ? h.address : ""
        campoUtente.testo = h.user || ""
        campoPorta.testo = h.port ? String(h.port) : ""
        campoChiave.testo = h.key || ""
        campoSalto.testo = h.jump || ""
        errorePorta = false
    }
    property bool errorePorta: false
    onHChanged: carica()
    onApertoChanged: {
        visible = aperto
        if (aperto) { Qt.callLater(() => campoScopo.input.forceActiveFocus()); Core.risincronizza() }
    }

    function chiudi() { Core.opzioniAperte = false }

    function salva() {
        const c = campoColore.testo.trim()
        if (c && !/^#[0-9a-fA-F]{6}$/.test(c)) { erroreColore = true; campoColore.input.forceActiveFocus(); return }
        const porta = campoPorta.testo.trim()
        if (porta && !(/^[0-9]+$/.test(porta) && +porta >= 1 && +porta <= 65535)) { errorePorta = true; campoPorta.input.forceActiveFocus(); return }
        Core.salvaHost(h.name, {
            environment: ambiente, maintenance: manutenzione ? "on" : "off",
            type: campoTipo.testo.trim(), purpose: campoScopo.testo.trim(), color: c,
            group: campoGruppo.testo.trim(), notes: campoNote.text.trim(),
            address: campoIndirizzo.testo.trim(), user: campoUtente.testo.trim(), port: porta,
            key: campoChiave.testo.trim().replace(/\s+/g, ""), jump: campoSalto.testo.trim().replace(/\s+/g, ""),
            // ssh è quello di serie: si scrive solo se cambia un protocollo diverso
            protocol: protocollo === "ssh" && (h.protocol || "ssh") === "ssh" ? "" : protocollo
        })
        chiudi()
    }

    Shortcut { sequence: "Escape"; enabled: opzioni.aperto && !sceltaChiave.visible; onActivated: opzioni.chiudi() }

    // --- pezzi riusati ---------------------------------------------------------
    component Titolo: Text {
        color: Core.c.dim_text
        font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 2)
    }
    component Aiuto: Text {
        width: parent ? parent.width : 0
        wrapMode: Text.WordWrap
        color: Core.alfa(Core.c.dim_text, 0.8)
        font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
    }
    component Campo: Smussato {
        id: cornice
        property alias testo: dentro.text
        property alias input: dentro
        property string suggerimento: ""
        property bool errore: false
        signal invio()
        signal modificato()
        height: Core.alto(34); smusso: 7
        riempimento: Core.c.surface
        linea: errore ? Core.c.critical : (dentro.activeFocus ? Core.c.accent : Core.c.inactive_line)
        TextInput {
            id: dentro
            anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
            verticalAlignment: TextInput.AlignVCenter
            color: Core.c.text
            selectionColor: Core.alfa(Core.c.accent, 0.4)
            font.family: Core.car(13, "text"); font.pixelSize: Core.px(13, "text"); font.hintingPreference: Core.nitido(13, "text"); font.letterSpacing: Core.passo(13, "text")
            clip: true
            activeFocusOnTab: true
            Keys.onReturnPressed: cornice.invio()
            onTextChanged: cornice.modificato()
            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: !dentro.text && !dentro.activeFocus
                text: cornice.suggerimento
                color: Core.alfa(Core.c.dim_text, 0.6)
                font: dentro.font
            }
        }
    }
    // scelta a gettoni: piccoli pulsanti, uno acceso
    component Gettone: Pulsante {
        implicitHeight: Core.alto(26)
        dimensione: 12
    }

    Smussato {
        id: riquadro
        anchors.fill: parent
        riempimento: Core.c.background
        // il contorno (con la barra del titolo) lo disegna ION: niente cornice doppia
        linea: "transparent"
        smusso: 0
        MouseArea { anchors.fill: parent }  // i clic qui non chiudono

        // titolo e chiusura sono nella barra della finestra (ION)

        // anteprima: la barra del titolo di una finestra su questo host
        Item {
            id: anteprima
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 20; topMargin: 16 }
            height: Core.alto(46)
            Text {
                id: titoloAnteprima
                text: Core.tr("ui.opz_anteprima")
                color: Core.c.dim_text
                font.family: Core.car(10, "titles"); font.pixelSize: Core.px(10, "titles"); font.hintingPreference: Core.nitido(10, "titles"); font.letterSpacing: Core.passo(10, "titles", "", 2)
            }
            Rectangle {
                anchors { left: parent.left; right: parent.right; top: titoloAnteprima.bottom; topMargin: 4 }
                height: Core.alto(26)
                color: Core.c.surface
                border.width: opzioni.statoAnteprima || opzioni.colore ? 2 : 1
                border.color: opzioni.statoAnteprima || opzioni.colore ? opzioni.coloreAnteprima : Core.c.inactive_line
                Etichetta {
                    x: 0; y: 0; height: Core.alto(26)
                    testo: "root@" + (opzioni.h.name || "host") + ": ~"
                    dimensione: 12
                }
                Row {
                    visible: !!(opzioni.statoAnteprima || opzioni.colore)
                    x: 210; anchors.verticalCenter: parent.verticalCenter
                    spacing: 6
                    Hex { width: 12; height: 11; anchors.verticalCenter: parent.verticalCenter; riempimento: opzioni.coloreAnteprima }
                    Text {
                        text: (opzioni.statoAnteprima ? Core.tr("ui.legenda_" + opzioni.statoAnteprima) : "").toUpperCase()
                              + (campoTipo.testo ? "  ·  " + campoTipo.testo.toUpperCase() : "")
                        color: opzioni.coloreAnteprima
                        font.family: Core.car(12, "titles"); font.pixelSize: Core.px(12, "titles"); font.hintingPreference: Core.nitido(12, "titles"); font.letterSpacing: Core.passo(12, "titles", "", 1)
                    }
                }
            }
        }

        Flickable {
            BarraScorrimento {}
            anchors { left: parent.left; right: parent.right; top: anteprima.bottom; bottom: pulsanti.top; margins: 20; topMargin: 14; bottomMargin: 12 }
            contentHeight: contenuto.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds

            Grid {
                id: contenuto
                width: parent.width
                columns: 2
                columnSpacing: 24
                rowSpacing: 18
                readonly property real col: (width - columnSpacing) / 2

                // --- ambiente e manutenzione ---
                Column {
                    width: contenuto.col; spacing: 6
                    Titolo { text: Core.tr("ui.campo_ambiente") }
                    // gli ambienti delle Impostazioni → Ambienti, più "nessuno"
                    Flow {
                        width: parent.width
                        spacing: 6
                        Repeater {
                            model: (Core.ambientiDef || []).map(e => [e.name, e.label || Core.trAmbiente(e.name), e.color])
                                .concat(opzioni.ambiente && !(Core.ambientiDef || []).some(e => e.name === opzioni.ambiente) ? [[opzioni.ambiente, opzioni.ambiente, ""]] : [])
                                .concat([["", Core.tr("ui.ambiente_nessuno"), ""]])
                            Gettone {
                                required property var modelData
                                testo: String(modelData[1]).toUpperCase()
                                colore: modelData[0] === "" ? Core.c.dim_text : (modelData[2] || Core.coloreHost({ state: modelData[0] }))
                                accento: opzioni.ambiente === modelData[0]
                                onPremuto: opzioni.ambiente = modelData[0]
                            }
                        }
                    }
                    Aiuto { text: Core.tr("ui.opz_ambiente_aiuto") }
                }
                Column {
                    width: contenuto.col; spacing: 6
                    Titolo { text: Core.tr("ui.host_manutenzione") }
                    Row {
                        spacing: 6
                        Gettone { testo: Core.tr("ui.attivo").toUpperCase(); colore: Core.c.maintenance; accento: opzioni.manutenzione; onPremuto: opzioni.manutenzione = true }
                        Gettone { testo: Core.tr("ui.disattivo").toUpperCase(); colore: Core.c.dim_text; accento: !opzioni.manutenzione; onPremuto: opzioni.manutenzione = false }
                    }
                    Aiuto { text: Core.tr("ui.opz_manutenzione_aiuto") }
                }

                // --- tipo ---
                Column {
                    width: contenuto.col; spacing: 6
                    Titolo { text: Core.tr("ui.campo_tipo") }
                    Flow {
                        width: parent.width; spacing: 5
                        Repeater {
                            model: opzioni.tipiNoti
                            Gettone {
                                required property var modelData
                                testo: modelData
                                accento: campoTipo.testo.trim().toLowerCase() === modelData
                                onPremuto: campoTipo.testo = modelData
                            }
                        }
                    }
                    Campo { id: campoTipo; width: parent.width; suggerimento: Core.tr("ui.opz_tipo_altro"); onInvio: opzioni.salva() }
                    Aiuto { text: Core.tr("ui.opz_tipo_aiuto") }
                }

                // --- gruppo ---
                Column {
                    width: contenuto.col; spacing: 6
                    Titolo { text: Core.tr("ui.campo_gruppo") }
                    Flow {
                        width: parent.width; spacing: 5
                        visible: opzioni.gruppiNoti.length > 0
                        Repeater {
                            model: opzioni.gruppiNoti
                            Gettone {
                                required property var modelData
                                testo: modelData
                                accento: campoGruppo.testo.trim() === modelData
                                onPremuto: campoGruppo.testo = modelData
                            }
                        }
                    }
                    Campo { id: campoGruppo; width: parent.width; suggerimento: Core.tr("ui.opz_gruppo_nuovo"); onInvio: opzioni.salva() }
                    Aiuto { text: Core.tr("ui.opz_gruppo_aiuto") }
                }

                // --- colore ---
                Column {
                    width: contenuto.col; spacing: 6
                    Titolo { text: Core.tr("ui.campo_colore"); color: opzioni.erroreColore ? Core.c.critical : Core.c.dim_text }
                    Grid {
                        columns: 7; spacing: 6
                        // automatico: il colore dell'ambiente
                        Repeater {
                            model: [""].concat(opzioni.tavolozza)
                            Item {
                                id: tassello
                                required property var modelData
                                readonly property bool scelto: campoColore.testo.trim().toLowerCase() === String(modelData).toLowerCase()
                                width: 30; height: Core.alto(26)
                                Hex {
                                    anchors.fill: parent
                                    riempimento: tassello.modelData === "" ? "transparent" : tassello.modelData
                                    tratto: tassello.scelto ? Core.c.text : (tassello.modelData === "" ? Core.c.dim_text : "transparent")
                                    spessore: tassello.scelto ? 2 : 1
                                }
                                Text {
                                    visible: tassello.modelData === ""
                                    anchors.centerIn: parent
                                    text: "A"
                                    color: Core.c.dim_text
                                    font.family: Core.car(11, "titles"); font.pixelSize: Core.px(11, "titles"); font.hintingPreference: Core.nitido(11, "titles"); font.letterSpacing: Core.passo(11, "titles"); font.bold: true
                                }
                                MouseArea {
                                    anchors.fill: parent
                                    cursorShape: Qt.PointingHandCursor
                                    onClicked: { campoColore.testo = String(tassello.modelData); opzioni.erroreColore = false }
                                }
                            }
                        }
                    }
                    Row {
                        spacing: 8
                        Rectangle {
                            width: 34; height: 34
                            color: /^#[0-9a-fA-F]{6}$/.test(campoColore.testo.trim()) ? campoColore.testo.trim() : "transparent"
                            border.width: 1; border.color: Core.c.inactive_line
                        }
                        Campo {
                            id: campoColore
                            width: contenuto.col - 42
                            suggerimento: Core.tr("ui.opz_colore_auto")
                            errore: opzioni.erroreColore
                            onModificato: opzioni.erroreColore = false
                            onInvio: opzioni.salva()
                        }
                    }
                    Aiuto { text: Core.tr("ui.opz_colore_aiuto") }
                }

                // --- connessione SSH ---
                Column {
                    width: contenuto.col; spacing: 6
                    Titolo { text: Core.tr("ui.opz_connessione") }
                    // protocollo: come si apre l'host (terminale, browser, file manager)
                    Row {
                        spacing: 5
                        Repeater {
                            model: ["ssh", "sftp", "ftp", "http", "https"]
                            Gettone {
                                required property var modelData
                                testo: modelData.toUpperCase()
                                accento: opzioni.protocollo === modelData
                                onPremuto: opzioni.protocollo = modelData
                            }
                        }
                    }
                    Campo { id: campoIndirizzo; width: parent.width; suggerimento: Core.tr("ui.campo_indirizzo") + " (" + (opzioni.h ? opzioni.h.name : "") + ")"; onInvio: opzioni.salva() }
                    Row {
                        width: parent.width; spacing: 6
                        Campo { id: campoUtente; width: parent.width * 0.62; suggerimento: Core.tr("ui.campo_utente"); onInvio: opzioni.salva() }
                        Campo { id: campoPorta; width: parent.width * 0.38 - 6; suggerimento: Core.tr("ui.campo_porta"); errore: opzioni.errorePorta; onInvio: opzioni.salva() }
                    }
                    Row {
                        width: parent.width; spacing: 6
                        Campo { id: campoChiave; width: parent.width - sfoglia.width - 6; suggerimento: Core.tr("ui.campo_chiave"); onInvio: opzioni.salva() }
                        Pulsante {
                            id: sfoglia
                            implicitWidth: 44; implicitHeight: Core.alto(34)
                            testo: "…"
                            onPremuto: sceltaChiave.apri(campoChiave.testo.trim() ? campoChiave.testo.trim().replace(/\/[^\/]*$/, "") : "~/.ssh",
                                                        Core.tr("ui.ssh_scegli_chiave"), p => campoChiave.testo = p)
                        }
                    }
                    Campo { id: campoSalto; width: parent.width; suggerimento: Core.tr("ui.campo_salto"); onInvio: opzioni.salva() }
                    Aiuto { text: Core.tr(opzioni.protocollo === "ssh" || opzioni.protocollo === "sftp" ? "ui.opz_connessione_aiuto" : "ui.opz_connessione_web_aiuto") }
                }

                // --- scopo ---
                Column {
                    width: contenuto.col; spacing: 6
                    Titolo { text: Core.tr("ui.campo_scopo") }
                    Campo { id: campoScopo; width: parent.width; suggerimento: Core.tr("ui.opz_scopo_esempio"); onInvio: opzioni.salva() }
                    Aiuto { text: Core.tr("ui.opz_scopo_aiuto") }
                }

                // --- note (su tutta la larghezza: seconda colonna vuota) ---
                Column {
                    width: contenuto.col; spacing: 6
                    Titolo { text: Core.tr("ui.campo_note") }
                    Smussato {
                        width: parent.width; height: 86; smusso: 7
                        riempimento: Core.c.surface
                        linea: campoNote.activeFocus ? Core.c.accent : Core.c.inactive_line
                        Flickable {
                            BarraScorrimento {}
                            anchors { fill: parent; margins: 10 }
                            contentHeight: campoNote.contentHeight
                            clip: true
                            TextEdit {
                                id: campoNote
                                width: parent.width
                                wrapMode: TextEdit.Wrap
                                color: Core.c.text
                                selectionColor: Core.alfa(Core.c.accent, 0.4)
                                font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                                activeFocusOnTab: true
                            }
                        }
                    }
                    Aiuto { text: Core.tr("ui.opz_note_aiuto") }
                }
            }
        }

        Row {
            id: pulsanti
            anchors { left: parent.left; bottom: parent.bottom; margins: 20 }
            spacing: 8
            Pulsante { testo: Core.tr("ui.salva"); accento: true; onPremuto: opzioni.salva() }
            Pulsante { testo: Core.tr("ui.annulla"); onPremuto: opzioni.chiudi() }
        }
        Text {
            anchors { right: parent.right; bottom: parent.bottom; margins: 22 }
            text: Core.tr("ui.opz_tasti")
            color: Core.alfa(Core.c.dim_text, 0.8)
            font.family: Core.car(10, "text"); font.pixelSize: Core.px(10, "text"); font.hintingPreference: Core.nitido(10, "text"); font.letterSpacing: Core.passo(10, "text")
        }
    }

    // selettore della chiave SSH, sopra le opzioni
    SceltaFile {
        id: sceltaChiave
        filtro: n => !/\.pub$/.test(n) && ["config", "known_hosts", "known_hosts.old", "authorized_keys", "environment"].indexOf(n) < 0
    }
}
