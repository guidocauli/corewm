// Core:File — Guido Cauli <guido.cauli@gmail.com> — Licenza GPL-3.0
//
// Opzioni di visualizzazione e comportamento (come le preferenze di Thunar),
// salvate in [file] di corewm.toml: valgono anche per le prossime finestre.
// Ogni voce è una riga: etichetta a sinistra, controllo a destra
// (interruttore, elenco a tendina, cursore a gradini, elenco di colonne).
import QtQuick
import QtQuick.Window

Item {
    id: o
    property bool aperto: false
    property var finestra: null
    visible: aperto
    // la tastiera resta nel dialogo aperto
    Modale { attivo: o.aperto; fuoco: tasti }
    z: 55
    function chiudi() { aperto = false }
    onApertoChanged: if (aperto) { tasti.forceActiveFocus(); Core.risincronizza(); Core.aggiornaIndice(); servizioStato(); caricaAzioni() }
    // azioni personalizzate: tutte, anche spente e senza il loro programma
    property var tutteAzioni: []
    function caricaAzioni() { Core.richiesta("actions", { recursive: true }, d => { if (d) o.tutteAzioni = d }) }
    function salvaAzione(a) {
        Core.richiesta("action_save", { action: a }, () => { o.caricaAzioni(); Core.caricaAzioni() }, e => o.erroreAzioni = e)
    }
    function togliAzione(id) {
        Core.richiesta("action_remove", { name: id }, () => { o.caricaAzioni(); Core.caricaAzioni() }, e => o.erroreAzioni = e)
    }
    property string erroreAzioni: ""
    // indice dei documenti: servizio, aggiornamento, cartelle
    property var servizio: null             // { installed, running }
    property bool aggiorno: false
    property string esitoIndice: ""
    function servizioStato() {
        if (!Core.indiceAttivo) return
        Core.indiceEsegui(["service", "status"], d => o.servizio = d, () => o.servizio = null)
    }
    function servizioCambia() {
        const azione = servizio && servizio.installed ? "remove" : "install"
        Core.indiceEsegui(["service", azione], () => { o.servizioStato(); Core.aggiornaIndice() },
                          e => { o.esitoIndice = e; o.servizioStato() })
    }
    function aggiornaOra() {
        aggiorno = true; esitoIndice = ""
        Core.indiceEsegui(["update"], d => {
            o.aggiorno = false
            o.esitoIndice = !d ? "" : d.service ? Core.tr("ui.fm_ix_dal_servizio")
                : Core.tr("ui.fm_ix_esito", d.seen, d.indexed, d.removed, Number(d.seconds).toFixed(1))
            Core.aggiornaIndice()
        }, e => { o.aggiorno = false; o.esitoIndice = e })
    }
    // il selettore comune delle cartelle (sopra a tutta la finestra)
    property var _sf: null
    Component { id: cSf; SceltaFile { z: 1000 } }
    function sfogliaCartella() {
        const radice = o.Window.contentItem
        if (!radice) return
        if (!_sf) _sf = cSf.createObject(radice)
        _sf.apriCartella(o.finestra && o.finestra.attivo.luogo === "" ? o.finestra.attivo.percorso : "~", "",
            p => o.cartella("folder-add", p.indexOf("~") === 0 ? Core.home + p.slice(1) : p))
    }
    function cartella(azione, d) {
        Core.indiceEsegui([azione, d], () => { Core.aggiornaIndice(); if (azione === "folder-add" && !(o.servizio && o.servizio.running)) o.aggiornaOra() },
                          e => o.esitoIndice = e)
    }

    // elenco a tendina per un'opzione di [file]
    component SceltaOpz: Tendina {
        property string opzione: ""
        width: parent ? parent.width : 250
        latoIcona: voci.some(v => !!v.icon) ? 18 : 0
        valore: Core.opz(opzione)
        onScelto: v => Core.salvaConfig("file." + opzione, v === Core.serie[opzione] ? "" : v)
    }

    Rectangle { anchors.fill: parent; color: Core.alfa(Core.c.background, 0.6) }
    MouseArea { anchors.fill: parent; acceptedButtons: Qt.AllButtons; onClicked: o.chiudi(); onWheel: w => w.accepted = true }
    Item { id: tasti; Keys.onEscapePressed: o.chiudi() }

    Smussato {
        id: riquadro
        anchors.centerIn: parent
        width: Math.min(parent.width - 40, 760)
        height: parent.height - 40
        riempimento: Core.c.surface
        linea: Core.alfa(Core.c.accent, 0.8)
        MouseArea { anchors.fill: parent; onWheel: w => w.accepted = false }
        Etichetta { x: 0; y: 14; testo: Core.tr("ui.fm_opzioni").toUpperCase(); dimensione: 13 }
        Pulsante {
            anchors { right: parent.right; top: parent.top; margins: 12 }
            implicitHeight: Core.alto(30); dimensione: 11; accento: true
            testo: Core.tr("ui.chiudi")
            onPremuto: o.chiudi()
        }
        Flickable {
            BarraScorrimento {}
            id: scorre
            anchors { fill: parent; topMargin: 56; leftMargin: 20; rightMargin: 20; bottomMargin: 16 }
            contentHeight: col.implicitHeight
            clip: true
            boundsBehavior: Flickable.StopAtBounds
            Column {
                id: col
                width: scorre.width - 8
                spacing: 4
                readonly property int largC: Math.min(260, Math.max(190, width * 0.38))

                // --- vista ---
                Titoletto { width: col.width; testo: "ui.fm_opz_vista" }
                VoceOpz {
                    width: col.width; largControllo: col.largC
                    etichetta: "ui.fm_opz_vista_tipo"; aiuto: "ui.fm_opz_vista_aiuto"
                    SceltaOpz {
                        opzione: "view"
                        voci: ["list", "columns", "icons", "compact"].map(x => ({
                            id: x, text: Core.tr("ui.fm_vista_" + x), icon: Qt.resolvedUrl("icone/vista-" + x + ".svg").toString() }))
                    }
                }
                VoceOpz {
                    width: col.width; largControllo: col.largC
                    etichetta: "ui.fm_opz_icone"; aiuto: "ui.fm_opz_icone_aiuto"
                    Gradini { width: parent.width; opzione: "icons"; valori: [16, 24, 32, 48, 64, 96, 128]; unita: " px" }
                }
                // carattere e corpo di elenchi, colonne, icone e barra dei percorsi
                VoceOpz {
                    width: col.width; largControllo: col.largC
                    etichetta: "ui.fm_opz_carattere"; aiuto: "ui.fm_opz_carattere_aiuto"
                    SceltaOpz {
                        opzione: "font"
                        voci: [{ id: "", text: Core.tr("ui.fm_opz_carattere_default", Core.fontMono) }]
                            .concat(Qt.fontFamilies().map(f => ({ id: f, text: f })))
                    }
                }
                VoceOpz {
                    width: col.width; largControllo: col.largC
                    etichetta: "ui.fm_opz_corpo"
                    Gradini { width: parent.width; opzione: "font_size"; valori: [9, 10, 11, 12, 13, 14, 15, 16, 18, 20, 22, 24]; unita: " px" }
                }
                VoceOpz {
                    width: col.width; largControllo: col.largC
                    etichetta: "ui.fm_opz_doppio"; aiuto: "ui.fm_opz_doppio_aiuto"
                    Interruttore { anchors.right: parent.right; opzione: "dual" }
                }
                VoceOpz {
                    width: col.width; largControllo: col.largC
                    etichetta: "ui.fm_opz_laterale"
                    Interruttore { anchors.right: parent.right; opzione: "sidebar" }
                }
                VoceOpz {
                    width: col.width; largControllo: col.largC
                    etichetta: "ui.fm_opz_anteprima"; aiuto: "ui.fm_opz_anteprima_aiuto"
                    Interruttore {
                        anchors.right: parent.right; opzione: "preview"
                        // nella vista a colonne l'anteprima è già l'ultima colonna
                        enabled: Core.opz("view") !== "columns"
                        opacity: enabled ? 1 : 0.4
                    }
                }
                VoceOpz {
                    width: col.width; largControllo: col.largC
                    etichetta: "ui.fm_opz_miniature"; aiuto: "ui.fm_opz_miniature_aiuto"
                    Interruttore { anchors.right: parent.right; opzione: "thumbnails" }
                }

                // --- ordine e filtro ---
                Titoletto { width: col.width; testo: "ui.fm_opz_ordine" }
                VoceOpz {
                    width: col.width; largControllo: col.largC
                    etichetta: "ui.fm_opz_ordina_per"
                    SceltaOpz {
                        opzione: "order"
                        voci: ["name", "size", "date", "created", "type"].map(x => ({ id: x, text: Core.tr("ui.fm_ord_" + x) }))
                    }
                }
                VoceOpz {
                    width: col.width; largControllo: col.largC
                    etichetta: "ui.fm_opz_verso"
                    SceltaOpz {
                        opzione: "descending"
                        voci: [{ id: "false", text: Core.tr("ui.fm_crescente"), dettaglio: "A → Z" },
                               { id: "true", text: Core.tr("ui.fm_decrescente"), dettaglio: "Z → A" }]
                    }
                }
                VoceOpz {
                    width: col.width; largControllo: col.largC
                    etichetta: "ui.fm_opz_cartelle_prima"
                    Interruttore { anchors.right: parent.right; opzione: "folders_first" }
                }
                VoceOpz {
                    width: col.width; largControllo: col.largC
                    etichetta: "ui.fm_opz_nascosti"
                    Interruttore { anchors.right: parent.right; opzione: "hidden" }
                }

                // --- colonne della vista a lista ---
                Titoletto { width: col.width; testo: "ui.fm_opz_colonne" }
                VoceOpz {
                    width: col.width; largControllo: col.largC
                    etichetta: "ui.fm_opz_colonne_visibili"; aiuto: "ui.fm_opz_colonne_aiuto"
                    Smussato {
                        width: parent.width
                        height: elencoColonne.height + 8
                        smusso: 6
                        riempimento: Core.c.background
                        linea: Core.c.inactive_line
                        Column {
                            id: elencoColonne
                            x: 4; y: 4
                            width: parent.width - 8
                            Repeater {
                                model: ["size", "type", "date", "permissions", "owner"]
                                Rectangle {
                                    id: rigaCol
                                    required property string modelData
                                    readonly property bool acceso: Core.opz("col_" + modelData) === "true"
                                    width: elencoColonne.width
                                    height: Core.alto(30)
                                    color: zonaCol.containsMouse ? Core.alfa(Core.c.accent, 0.08) : "transparent"
                                    Rectangle {
                                        id: casella
                                        x: 8
                                        anchors.verticalCenter: parent.verticalCenter
                                        width: 16; height: 16
                                        color: rigaCol.acceso ? Core.alfa(Core.c.accent, 0.25) : "transparent"
                                        border.width: 1
                                        border.color: rigaCol.acceso ? Core.c.accent : Core.c.inactive_line
                                        Text {
                                            anchors.centerIn: parent
                                            visible: rigaCol.acceso
                                            text: "✓"
                                            color: Core.c.accent
                                            font.pixelSize: Core.px(12, "titles"); font.bold: true
                                        }
                                    }
                                    Text {
                                        anchors { left: casella.right; leftMargin: 10; verticalCenter: parent.verticalCenter }
                                        text: Core.tr("ui.fm_col_" + rigaCol.modelData)
                                        color: rigaCol.acceso ? Core.c.text : Core.c.dim_text
                                        font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
                                    }
                                    MouseArea {
                                        id: zonaCol
                                        anchors.fill: parent
                                        hoverEnabled: true
                                        cursorShape: Qt.PointingHandCursor
                                        onClicked: {
                                            const k = "col_" + rigaCol.modelData, n = rigaCol.acceso ? "false" : "true"
                                            Core.salvaConfig("file." + k, n === Core.serie[k] ? "" : n)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                // --- formati ---
                Titoletto { width: col.width; testo: "ui.fm_opz_formati" }
                VoceOpz {
                    width: col.width; largControllo: col.largC
                    etichetta: "ui.fm_opz_data"
                    SceltaOpz {
                        opzione: "date"
                        voci: [{ id: "relative", text: Core.tr("ui.fm_data_relativa") },
                               { id: "full_date", text: Core.tr("ui.fm_data_completa"), dettaglio: Qt.formatDateTime(new Date(), "d MMM yyyy hh:mm") },
                               { id: "iso", text: Core.tr("ui.fm_data_iso") }]
                    }
                }
                VoceOpz {
                    width: col.width; largControllo: col.largC
                    etichetta: "ui.fm_opz_dimensioni"
                    SceltaOpz {
                        opzione: "sizes"
                        voci: [{ id: "readable", text: Core.tr("ui.fm_dim_leggibili"), dettaglio: "1.5 MB" },
                               { id: "byte", text: Core.tr("ui.fm_dim_byte"), dettaglio: Number(1572864).toLocaleString(Qt.locale(), "f", 0) }]
                    }
                }

                // --- comportamento ---
                Titoletto { width: col.width; testo: "ui.fm_opz_comportamento" }
                VoceOpz {
                    width: col.width; largControllo: col.largC
                    etichetta: "ui.fm_opz_clic"
                    SceltaOpz {
                        opzione: "click"
                        voci: [{ id: "double", text: Core.tr("ui.fm_clic_doppio") }, { id: "single", text: Core.tr("ui.fm_clic_singolo") }]
                    }
                }
                VoceOpz {
                    width: col.width; largControllo: col.largC
                    etichetta: "ui.fm_opz_cestino"; aiuto: "ui.fm_opz_cestino_aiuto"
                    Interruttore { anchors.right: parent.right; opzione: "trash" }
                }
                VoceOpz {
                    width: col.width; largControllo: col.largC
                    etichetta: "ui.fm_opz_conferma"
                    Interruttore { anchors.right: parent.right; opzione: "confirm" }
                }
                VoceOpz {
                    width: col.width; largControllo: col.largC
                    etichetta: "ui.fm_opz_processo"; aiuto: "ui.fm_opz_processo_aiuto"
                    Interruttore { anchors.right: parent.right; opzione: "separate_process" }
                }

                // --- indice dei documenti (Core:Index) ---
                Titoletto { visible: Core.indiceAttivo; width: col.width; testo: "ui.fm_ix_titolo" }
                Text {
                    visible: Core.indiceAttivo
                    width: col.width
                    leftPadding: 10
                    wrapMode: Text.Wrap
                    text: {
                        const s = Core.statoIndice
                        if (!s) return ""
                        return Core.tr("ui.fm_ix_stato", Number(s.documents).toLocaleString(Qt.locale(), "f", 0),
                                       Number(s.words).toLocaleString(Qt.locale(), "f", 0), Core.misura(s.db_size))
                            + (s.last_scan && s.last_scan.indexOf("0001") !== 0 ? "  ·  " + Core.tr("ui.fm_ix_ultimo", Qt.formatDateTime(new Date(s.last_scan), "yyyy-MM-dd hh:mm")) : "")
                    }
                    color: Core.c.dim_text
                    font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                }
                Repeater {
                    model: Core.indiceAttivo && Core.statoIndice ? (Core.statoIndice.folders || []) : []
                    Item {
                        id: rigaCart
                        required property string modelData
                        width: col.width
                        height: Core.alto(26)
                        Text {
                            x: 20; width: parent.width - 60
                            anchors.verticalCenter: parent.verticalCenter
                            elide: Text.ElideMiddle
                            text: rigaCart.modelData.replace(new RegExp("^" + Core.home.replace(/[.*+?^${}()|[\]\\]/g, "\\$&") + "(/|$)"), "~$1")
                            color: Core.c.text
                            font.family: Core.car(12, "text"); font.pixelSize: Core.px(12, "text"); font.hintingPreference: Core.nitido(12, "text"); font.letterSpacing: Core.passo(12, "text")
                        }
                        Text {
                            anchors { right: parent.right; rightMargin: 14; verticalCenter: parent.verticalCenter }
                            text: "✕"
                            color: togliCart.containsMouse ? Core.c.critical : Core.c.dim_text
                            font.pixelSize: Core.px(12, "titles")
                            MouseArea { id: togliCart; anchors.fill: parent; anchors.margins: -5; hoverEnabled: true; cursorShape: Qt.PointingHandCursor; onClicked: o.cartella("folder-remove", rigaCart.modelData) }
                        }
                    }
                }
                Flow {
                    visible: Core.indiceAttivo
                    width: col.width
                    leftPadding: 10
                    spacing: 8
                    Pulsante {
                        implicitHeight: Core.alto(28); dimensione: 11
                        visible: !!o.finestra && o.finestra.attivo.luogo === "" && !!Core.statoIndice
                                 && !(Core.statoIndice.folders || []).some(f => o.finestra.attivo.percorso === f || o.finestra.attivo.percorso.indexOf(f + "/") === 0)
                        testo: Core.tr("ui.fm_ix_aggiungi_cartella", o.finestra ? (o.finestra.attivo.percorso.replace(/^.*\//, "") || "/") : "")
                        onPremuto: o.cartella("folder-add", o.finestra.attivo.percorso)
                    }
                    // una cartella qualsiasi, dal selettore comune
                    Pulsante {
                        implicitHeight: Core.alto(28); dimensione: 11
                        testo: Core.tr("ui.fm_ix_aggiungi_altra")
                        onPremuto: o.sfogliaCartella()
                    }
                    Pulsante {
                        implicitHeight: Core.alto(28); dimensione: 11
                        opacity: o.aggiorno ? 0.5 : 1
                        testo: Core.tr(o.aggiorno ? "ui.fm_ix_aggiorno" : "ui.fm_ix_aggiorna")
                        onPremuto: if (!o.aggiorno) o.aggiornaOra()
                    }
                }
                VoceOpz {
                    visible: Core.indiceAttivo
                    width: col.width; largControllo: col.largC
                    etichetta: "ui.fm_ix_servizio"; aiuto: o.servizio && o.servizio.running ? "ui.fm_ix_servizio_attivo" : "ui.fm_ix_servizio_aiuto"
                    Item {
                        anchors.right: parent.right
                        width: 52; height: Core.alto(26)
                        Rectangle {
                            anchors.fill: parent
                            radius: height / 2
                            readonly property bool acceso: !!o.servizio && o.servizio.installed
                            color: acceso ? Core.alfa(Core.c.accent, 0.25) : Core.c.background
                            border.width: 1
                            border.color: acceso ? Core.c.accent : Core.c.inactive_line
                            Rectangle {
                                width: 18; height: 18; radius: 9; y: 4
                                x: parent.acceso ? parent.width - width - 4 : 4
                                color: parent.acceso ? Core.c.accent : Core.c.dim_text
                                Behavior on x { NumberAnimation { duration: Core.anim } }
                            }
                        }
                        MouseArea { anchors.fill: parent; cursorShape: Qt.PointingHandCursor; onClicked: o.servizioCambia() }
                    }
                }
                Text {
                    visible: Core.indiceAttivo && o.esitoIndice !== ""
                    width: col.width
                    leftPadding: 10
                    wrapMode: Text.Wrap
                    text: o.esitoIndice
                    color: Core.c.dim_text
                    font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                }

                // --- azioni personalizzate ---
                Titoletto { width: col.width; testo: "ui.fm_azioni_titolo" }
                Text {
                    width: col.width
                    leftPadding: 10; bottomPadding: 4
                    wrapMode: Text.Wrap
                    text: Core.tr("ui.fm_azioni_aiuto")
                    color: Core.c.dim_text
                    font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                }
                Repeater {
                    model: o.tutteAzioni
                    Item {
                        required property var modelData
                        readonly property var a: modelData
                        width: col.width
                        height: Core.alto(46)
                        opacity: a.disabled || !a.available ? 0.55 : 1
                        Rectangle { anchors.fill: parent; color: zonaAz.hovered ? Core.alfa(Core.c.accent, 0.04) : "transparent" }
                        HoverHandler { id: zonaAz }
                        Column {
                            x: 10; anchors.verticalCenter: parent.verticalCenter
                            width: parent.width - comandiAz.width - 30
                            spacing: 2
                            Text {
                                width: parent.width; elide: Text.ElideRight
                                text: a.name + (a.root ? "  · sudo" : "") + (a.builtin ? "  · " + Core.tr(a.customized ? "ui.fm_azione_di_serie_cambiata" : "ui.fm_azione_di_serie") : "")
                                      + (!a.available ? "  · " + Core.tr("ui.fm_azione_manca_programma") : "")
                                color: Core.c.text; font.family: Core.car(13, "titles"); font.pixelSize: Core.px(13, "titles"); font.hintingPreference: Core.nitido(13, "titles"); font.letterSpacing: Core.passo(13, "titles")
                            }
                            Text {
                                width: parent.width; elide: Text.ElideRight
                                text: (a.patterns || []).concat(a.mime || []).join(" ") + "  →  " + a.command
                                color: Core.c.dim_text; font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                            }
                        }
                        Row {
                            id: comandiAz
                            anchors { right: parent.right; rightMargin: 6; verticalCenter: parent.verticalCenter }
                            spacing: 6
                            Pulsante {
                                testo: Core.tr(a.disabled ? "ui.fm_azione_attiva" : "ui.fm_azione_spegni"); dimensione: 10; implicitHeight: Core.alto(26)
                                onPremuto: o.salvaAzione(Object.assign({}, a, { disabled: !a.disabled }))
                            }
                            Pulsante {
                                testo: Core.tr("ui.fm_azione_modifica"); dimensione: 10; implicitHeight: Core.alto(26)
                                onPremuto: dialogoAzione.apri(a)
                            }
                            Pulsante {
                                visible: !a.builtin || a.customized
                                testo: Core.tr(a.builtin ? "ui.fm_azione_ripristina" : "ui.fm_azione_togli"); dimensione: 10; implicitHeight: Core.alto(26)
                                colore: a.builtin ? Core.c.accent : Core.c.critical; contorno: true
                                onPremuto: o.togliAzione(a.id)
                            }
                        }
                    }
                }
                Item {
                    width: col.width; height: Core.alto(42)
                    Pulsante {
                        x: 10; anchors.verticalCenter: parent.verticalCenter
                        testo: "+ " + Core.tr("ui.fm_azione_nuova"); dimensione: 11; implicitHeight: Core.alto(28)
                        onPremuto: dialogoAzione.apri(null)
                    }
                    Text {
                        anchors { left: parent.left; leftMargin: 170; right: parent.right; verticalCenter: parent.verticalCenter }
                        text: o.erroreAzioni; elide: Text.ElideRight
                        color: Core.c.critical; font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                    }
                }

                // --- tasti ---
                Titoletto { width: col.width; testo: "ui.fm_opz_tasti" }
                Grid {
                    id: griglia
                    width: col.width
                    columns: 2
                    columnSpacing: 16
                    rowSpacing: 5
                    leftPadding: 10
                    readonly property var righe: Core.tr("ui.fm_tasti_elenco").split("\n").filter(r => r.indexOf("\t") > 0).map(r => r.split("\t"))
                    readonly property int largTasti: 190
                    Repeater {
                        model: griglia.righe.length * 2
                        Text {
                            required property int index
                            readonly property var riga: griglia.righe[Math.floor(index / 2)]
                            readonly property bool tasto: index % 2 === 0
                            width: tasto ? griglia.largTasti : col.width - griglia.largTasti - 26
                            wrapMode: Text.Wrap
                            text: riga ? riga[tasto ? 0 : 1] : ""
                            color: tasto ? Core.c.accent : Core.c.text
                            font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                        }
                    }
                }
                Text {
                    width: col.width
                    topPadding: 10
                    leftPadding: 10
                    wrapMode: Text.Wrap
                    text: Core.tr("ui.fm_opz_tema")
                    color: Core.c.dim_text
                    font.family: Core.car(11, "text"); font.pixelSize: Core.px(11, "text"); font.hintingPreference: Core.nitido(11, "text"); font.letterSpacing: Core.passo(11, "text")
                }
            }
        }
    }
    DialogoAzione { id: dialogoAzione; anchors.fill: parent; onSalva: a => o.salvaAzione(a) }
}
