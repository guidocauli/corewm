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
    title: "Core:WM — " + (Core.hostOpzioni ? Core.hostOpzioni.nome + " · " : "") + Core.tr("ui.host_opzioni")
    implicitWidth: 780
    implicitHeight: Math.min(contenuto.implicitHeight + 140, 900)
    minimumSize: Qt.size(560, 360)
    color: Core.c.fondo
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
    readonly property var tipiNoti: ["hypervisor", "server", "vm", "container", "storage", "database", "web", "rete", "firewall", "workstation"]
    // tavolozza: colori del tema e neon in stile Next
    readonly property var tavolozza: {
        const v = []
        for (const c of [Core.c.produzione, Core.c.test, Core.c.manutenzione, Core.c.accento, Core.c.critico,
                         "#ff3b3b", "#ff8a1f", "#ffe14a", "#7dff4a", "#20e3b2", "#2d9bff", "#7a5cff", "#c35cff", "#ffffff"]) {
            const k = String(c).toLowerCase()
            if (v.indexOf(k) < 0) v.push(k)
        }
        return v
    }
    // gruppi già usati dagli altri host
    readonly property var gruppiNoti: {
        const v = []
        for (const x of Core.hosts) if (x.gruppo && v.indexOf(x.gruppo) < 0) v.push(x.gruppo)
        return v.sort()
    }
    // colore effettivo: scelto, o quello dell'ambiente
    readonly property color coloreAnteprima: colore && /^#[0-9a-fA-F]{6}$/.test(colore) ? colore
        : Core.coloreHost({ stato: manutenzione ? "manutenzione" : ambiente })
    readonly property string statoAnteprima: manutenzione ? "manutenzione" : ambiente

    // Lo stato si carica quando cambia l'host, prima che la finestra compaia.
    function carica() {
        ambiente = h.ambiente || ""
        manutenzione = !!h.manutenzione
        tipo = h.tipo || ""
        protocollo = h.protocollo || "ssh"
        colore = h.colore || ""
        gruppo = h.gruppo || ""
        erroreColore = false
        campoTipo.testo = tipo
        campoScopo.testo = h.scopo || ""
        campoColore.testo = colore
        campoGruppo.testo = gruppo
        campoNote.text = h.note || ""
        campoIndirizzo.testo = h.indirizzo && h.indirizzo !== h.nome ? h.indirizzo : ""
        campoUtente.testo = h.utente || ""
        campoPorta.testo = h.porta ? String(h.porta) : ""
        campoChiave.testo = h.chiave || ""
        campoSalto.testo = h.salto || ""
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
        Core.salvaHost(h.nome, {
            ambiente: ambiente, manutenzione: manutenzione ? "on" : "off",
            tipo: campoTipo.testo.trim(), scopo: campoScopo.testo.trim(), colore: c,
            gruppo: campoGruppo.testo.trim(), note: campoNote.text.trim(),
            indirizzo: campoIndirizzo.testo.trim(), utente: campoUtente.testo.trim(), porta: porta,
            chiave: campoChiave.testo.trim().replace(/\s+/g, ""), salto: campoSalto.testo.trim().replace(/\s+/g, ""),
            // ssh è quello di serie: si scrive solo se cambia un protocollo diverso
            protocollo: protocollo === "ssh" && (h.protocollo || "ssh") === "ssh" ? "" : protocollo
        })
        chiudi()
    }

    Shortcut { sequence: "Escape"; enabled: opzioni.aperto && !sceltaChiave.visible; onActivated: opzioni.chiudi() }

    // --- pezzi riusati ---------------------------------------------------------
    component Titolo: Text {
        color: Core.c.testoTenue
        font.family: Core.fontTitoli; font.pixelSize: 12; font.letterSpacing: 2
    }
    component Aiuto: Text {
        width: parent ? parent.width : 0
        wrapMode: Text.WordWrap
        color: Core.alfa(Core.c.testoTenue, 0.8)
        font.family: Core.fontMono; font.pixelSize: 10
    }
    component Campo: Smussato {
        id: cornice
        property alias testo: dentro.text
        property alias input: dentro
        property string suggerimento: ""
        property bool errore: false
        signal invio()
        signal modificato()
        height: 34; smusso: 7
        riempimento: Core.c.superficie
        linea: errore ? Core.c.critico : (dentro.activeFocus ? Core.c.accento : Core.c.lineaInattiva)
        TextInput {
            id: dentro
            anchors { fill: parent; leftMargin: 12; rightMargin: 12 }
            verticalAlignment: TextInput.AlignVCenter
            color: Core.c.testo
            selectionColor: Core.alfa(Core.c.accento, 0.4)
            font.family: Core.fontMono; font.pixelSize: 13
            clip: true
            activeFocusOnTab: true
            Keys.onReturnPressed: cornice.invio()
            onTextChanged: cornice.modificato()
            Text {
                anchors.verticalCenter: parent.verticalCenter
                visible: !dentro.text && !dentro.activeFocus
                text: cornice.suggerimento
                color: Core.alfa(Core.c.testoTenue, 0.6)
                font: dentro.font
            }
        }
    }
    // scelta a gettoni: piccoli pulsanti, uno acceso
    component Gettone: Pulsante {
        implicitHeight: 26
        dimensione: 12
    }

    Smussato {
        id: riquadro
        anchors.fill: parent
        riempimento: Core.c.fondo
        // il contorno (con la barra del titolo) lo disegna ION: niente cornice doppia
        linea: "transparent"
        smusso: 0
        MouseArea { anchors.fill: parent }  // i clic qui non chiudono

        // titolo e chiusura sono nella barra della finestra (ION)

        // anteprima: la barra del titolo di una finestra su questo host
        Item {
            id: anteprima
            anchors { left: parent.left; right: parent.right; top: parent.top; margins: 20; topMargin: 16 }
            height: 46
            Text {
                id: titoloAnteprima
                text: Core.tr("ui.opz_anteprima")
                color: Core.c.testoTenue
                font.family: Core.fontTitoli; font.pixelSize: 10; font.letterSpacing: 2
            }
            Rectangle {
                anchors { left: parent.left; right: parent.right; top: titoloAnteprima.bottom; topMargin: 4 }
                height: 26
                color: Core.c.superficie
                border.width: opzioni.statoAnteprima || opzioni.colore ? 2 : 1
                border.color: opzioni.statoAnteprima || opzioni.colore ? opzioni.coloreAnteprima : Core.c.lineaInattiva
                Etichetta {
                    x: 0; y: 0; height: 26
                    testo: "root@" + (opzioni.h.nome || "host") + ": ~"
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
                        font.family: Core.fontTitoli; font.pixelSize: 12; font.letterSpacing: 1
                    }
                }
            }
        }

        Flickable {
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
                    Row {
                        spacing: 6
                        Repeater {
                            model: [["produzione", "ui.legenda_produzione"], ["test", "ui.legenda_test"], ["", "ui.ambiente_nessuno"]]
                            Gettone {
                                required property var modelData
                                testo: Core.tr(modelData[1]).toUpperCase()
                                colore: modelData[0] === "" ? Core.c.testoTenue : Core.coloreHost({ stato: modelData[0] })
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
                        Gettone { testo: Core.tr("ui.attivo").toUpperCase(); colore: Core.c.manutenzione; accento: opzioni.manutenzione; onPremuto: opzioni.manutenzione = true }
                        Gettone { testo: Core.tr("ui.disattivo").toUpperCase(); colore: Core.c.testoTenue; accento: !opzioni.manutenzione; onPremuto: opzioni.manutenzione = false }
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
                    Titolo { text: Core.tr("ui.campo_colore"); color: opzioni.erroreColore ? Core.c.critico : Core.c.testoTenue }
                    Grid {
                        columns: 7; spacing: 6
                        // automatico: il colore dell'ambiente
                        Repeater {
                            model: [""].concat(opzioni.tavolozza)
                            Item {
                                id: tassello
                                required property var modelData
                                readonly property bool scelto: campoColore.testo.trim().toLowerCase() === String(modelData).toLowerCase()
                                width: 30; height: 26
                                Hex {
                                    anchors.fill: parent
                                    riempimento: tassello.modelData === "" ? "transparent" : tassello.modelData
                                    tratto: tassello.scelto ? Core.c.testo : (tassello.modelData === "" ? Core.c.testoTenue : "transparent")
                                    spessore: tassello.scelto ? 2 : 1
                                }
                                Text {
                                    visible: tassello.modelData === ""
                                    anchors.centerIn: parent
                                    text: "A"
                                    color: Core.c.testoTenue
                                    font.family: Core.fontTitoli; font.pixelSize: 11; font.bold: true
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
                            border.width: 1; border.color: Core.c.lineaInattiva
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
                    Campo { id: campoIndirizzo; width: parent.width; suggerimento: Core.tr("ui.campo_indirizzo") + " (" + (opzioni.h ? opzioni.h.nome : "") + ")"; onInvio: opzioni.salva() }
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
                            implicitWidth: 44; implicitHeight: 34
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
                        riempimento: Core.c.superficie
                        linea: campoNote.activeFocus ? Core.c.accento : Core.c.lineaInattiva
                        Flickable {
                            anchors { fill: parent; margins: 10 }
                            contentHeight: campoNote.contentHeight
                            clip: true
                            TextEdit {
                                id: campoNote
                                width: parent.width
                                wrapMode: TextEdit.Wrap
                                color: Core.c.testo
                                selectionColor: Core.alfa(Core.c.accento, 0.4)
                                font.family: Core.fontMono; font.pixelSize: 12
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
            color: Core.alfa(Core.c.testoTenue, 0.8)
            font.family: Core.fontMono; font.pixelSize: 10
        }
    }

    // selettore della chiave SSH, sopra le opzioni
    SceltaFile {
        id: sceltaChiave
        filtro: n => !/\.pub$/.test(n) && ["config", "known_hosts", "known_hosts.old", "authorized_keys", "environment"].indexOf(n) < 0
    }
}
